/**
 * Strike Horizon: Zero — Non-Intrusive Interstitial-Only AdMob Controller
 *
 * - NO banner ads (keeps 100% of the flight HUD and controls clear).
 * - Interstitials appear ONLY during menu and between-level transitions
 *   (Next Theater, Retry Sortie, returning to Hangar, or launching a new sortie
 *   after a completed flight).
 * - Non-intrusive pacing:
 *     1. Never shows on app launch or first transition.
 *     2. Requires >= minTransitionsBetweenAds (default 2) transitions AND
 *        >= minCooldownSeconds (default 180s / 3 minutes) since the last ad.
 *     3. Only shows an already-preloaded ad; never stalls or blocks offline play.
 */
(function () {
  const FALLBACK_CONFIG = {
    environment: 'testing',
    isTesting: true,
    bannerEnabled: false,
    interstitialPacing: {
      skipFirstTransition: true,
      minTransitionsBetweenAds: 2,
      minCooldownSeconds: 180
    },
    android: {
      appId: 'ca-app-pub-3940256099942544~3347511713',
      interstitialId: 'ca-app-pub-3940256099942544/1033173712'
    }
  };

  let cfg = FALLBACK_CONFIG;
  let plugin = null;
  let initialized = false;
  let adLoaded = false;
  let isLoading = false;
  let isShowing = false;
  let transitionCount = 0;
  let lastAdAt = 0;

  function isNative() {
    return !!(
      window.Capacitor &&
      typeof window.Capacitor.isNativePlatform === 'function' &&
      window.Capacitor.isNativePlatform()
    );
  }

  function getPlugin() {
    return (window.Capacitor && window.Capacitor.Plugins && window.Capacitor.Plugins.AdMob) || null;
  }

  async function loadConfig() {
    try {
      const res = await fetch('admob.config.json', { cache: 'no-store' });
      if (res.ok) {
        const parsed = await res.json();
        cfg = Object.assign({}, FALLBACK_CONFIG, parsed);
      }
    } catch (_) {}
  }

  async function init() {
    if (initialized) return;
    await loadConfig();
    if (!isNative()) return;

    plugin = getPlugin();
    if (!plugin) return;

    try {
      await plugin.initialize({
        initializeForTesting: !!cfg.isTesting
      });
      initialized = true;

      if (typeof plugin.addListener === 'function') {
        plugin.addListener('onInterstitialAdLoaded', () => {
          adLoaded = true;
          isLoading = false;
        });
        plugin.addListener('onInterstitialAdFailedToLoad', () => {
          adLoaded = false;
          isLoading = false;
        });
        plugin.addListener('onInterstitialAdDismissed', () => {
          isShowing = false;
          adLoaded = false;
          lastAdAt = Date.now();
          setTimeout(preloadInterstitial, 4000);
        });
        plugin.addListener('onInterstitialAdFailedToShow', () => {
          isShowing = false;
          adLoaded = false;
        });
      }

      setTimeout(preloadInterstitial, 3000);
    } catch (err) {
      console.warn('[SHZAds] AdMob init skipped:', err);
    }
  }

  async function preloadInterstitial() {
    if (!initialized || !plugin || adLoaded || isLoading || isShowing) return;
    const adId = cfg.android && cfg.android.interstitialId;
    if (!adId) return;

    isLoading = true;
    try {
      await plugin.prepareInterstitial({
        adId,
        isTesting: !!cfg.isTesting
      });
      adLoaded = true;
    } catch (_) {
      adLoaded = false;
    } finally {
      isLoading = false;
    }
  }

  /**
   * Gate a menu or between-level transition with a non-intrusive interstitial check.
   * Always invokes proceedFn() promptly without blocking gameplay.
   */
  async function runTransition(proceedFn, opts) {
    const done = () => {
      try {
        if (typeof proceedFn === 'function') proceedFn();
      } catch (e) {
        console.error('[SHZAds] Transition error:', e);
      }
    };

    if (!initialized || !plugin || isShowing) {
      done();
      return;
    }

    // Ignore quick pause-aborts (< 25s) so menu hopping stays effortless
    if (opts && opts.reason === 'abort' && (opts.missionSeconds || 0) < 25) {
      done();
      return;
    }

    const pacing = cfg.interstitialPacing || FALLBACK_CONFIG.interstitialPacing;
    transitionCount += 1;

    if (pacing.skipFirstTransition && transitionCount <= 1) {
      preloadInterstitial();
      done();
      return;
    }

    const minSteps = Math.max(1, Number(pacing.minTransitionsBetweenAds) || 2);
    const cooldownMs = Math.max(60, Number(pacing.minCooldownSeconds) || 180) * 1000;
    const elapsed = Date.now() - lastAdAt;
    const canShow = transitionCount >= minSteps && (lastAdAt === 0 || elapsed >= cooldownMs);

    if (!canShow || !adLoaded) {
      if (!adLoaded) preloadInterstitial();
      done();
      return;
    }

    isShowing = true;
    transitionCount = 0;
    lastAdAt = Date.now();
    try {
      await plugin.showInterstitial();
    } catch (_) {
    } finally {
      isShowing = false;
      adLoaded = false;
      setTimeout(preloadInterstitial, 4000);
      done();
    }
  }

  window.SHZAds = { init, preloadInterstitial, runTransition };

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
