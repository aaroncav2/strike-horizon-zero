#!/usr/bin/env bash
set -euo pipefail

APP_VERSION_CODE="2"
APP_VERSION_NAME="2.0.0"

VARS_FILE="android/variables.gradle"
APP_GRADLE="android/app/build.gradle"
GRADLE_PROPS="android/gradle.properties"
MANIFEST="android/app/src/main/AndroidManifest.xml"
RES_DST="android/app/src/main/res"
MAIN_ACTIVITY="android/app/src/main/java/com/aaroncav2/strikehorizonzero/MainActivity.java"

echo "=== 1. Patching Google Play SDK 24 / 36 & Versioning ==="
python3 - << PYEOF
import os, re

# variables.gradle
if os.path.exists("${VARS_FILE}"):
    with open("${VARS_FILE}", "r", encoding="utf-8") as f:
        v = f.read()
    v = re.sub(r'minSdkVersion\s*=\s*\d+', 'minSdkVersion = 24', v)
    v = re.sub(r'compileSdkVersion\s*=\s*\d+', 'compileSdkVersion = 36', v)
    v = re.sub(r'targetSdkVersion\s*=\s*\d+', 'targetSdkVersion = 36', v)
    with open("${VARS_FILE}", "w", encoding="utf-8") as f:
        f.write(v)
    print("Patched variables.gradle -> minSdk=24, compileSdk=36, targetSdk=36")

# app/build.gradle
with open("${APP_GRADLE}", "r", encoding="utf-8") as f:
    g = f.read()
g = re.sub(r'versionCode\s+\d+', 'versionCode ${APP_VERSION_CODE}', g, count=1)
g = re.sub(r'versionName\s+"[^"]*"', 'versionName "${APP_VERSION_NAME}"', g, count=1)
with open("${APP_GRADLE}", "w", encoding="utf-8") as f:
    f.write(g)
print("Patched app/build.gradle -> versionCode=${APP_VERSION_CODE}, versionName=${APP_VERSION_NAME}")

# gradle.properties
props = ""
if os.path.exists("${GRADLE_PROPS}"):
    with open("${GRADLE_PROPS}", "r", encoding="utf-8") as f:
        props = f.read()
if "android.suppressUnsupportedCompileSdk=36" not in props:
    props = props.rstrip() + "\nandroid.suppressUnsupportedCompileSdk=36\n"
    with open("${GRADLE_PROPS}", "w", encoding="utf-8") as f:
        f.write(props)
    print("Added android.suppressUnsupportedCompileSdk=36 to gradle.properties")
PYEOF

echo "=== 2. Patching AndroidManifest.xml (AdMob, AD_ID, TTS <queries>, Portrait) ==="
python3 - << PYEOF
import json, re

with open("www/admob.config.json", "r", encoding="utf-8") as f:
    cfg = json.load(f)
admob_app_id = cfg.get("android", {}).get("appId") or "ca-app-pub-3940256099942544~3347511713"

with open("${MANIFEST}", "r", encoding="utf-8") as f:
    xml = f.read()

perms = [
    'android.permission.INTERNET',
    'android.permission.ACCESS_NETWORK_STATE',
    'com.google.android.gms.permission.AD_ID',
]
for p in perms:
    if p not in xml:
        xml = xml.replace("<application", f'    <uses-permission android:name="{p}" />\n    <application', 1)

if "android.intent.action.TTS_SERVICE" not in xml:
    tts_queries = """    <queries>
        <intent>
            <action android:name="android.intent.action.TTS_SERVICE" />
        </intent>
    </queries>
"""
    xml = xml.replace("<application", tts_queries + "    <application", 1)

if "android:screenOrientation" not in xml:
    xml = re.sub(
        r'(<activity\b[^>]*android:name="[^"]*MainActivity"[^>]*)>',
        r'\1\n            android:screenOrientation="portrait">',
        xml,
        count=1,
    )

meta_tag = (
    '        <meta-data\n'
    '            android:name="com.google.android.gms.ads.APPLICATION_ID"\n'
    f'            android:value="{admob_app_id}" />'
)
if "com.google.android.gms.ads.APPLICATION_ID" in xml:
    xml = re.sub(
        r'<meta-data[^>]*com\.google\.android\.gms\.ads\.APPLICATION_ID[^>]*/>',
        meta_tag.strip(),
        xml,
    )
else:
    xml = xml.replace("</application>", f"{meta_tag}\n    </application>", 1)

with open("${MANIFEST}", "w", encoding="utf-8") as f:
    f.write(xml)
print("Patched AndroidManifest.xml with AdMob App ID:", admob_app_id)
PYEOF

echo "=== 3. Patching MainActivity.java (WebAudio Unlock + Native AndroidTTS) ==="
mkdir -p "$(dirname "${MAIN_ACTIVITY}")"
cat > "${MAIN_ACTIVITY}" << 'JAVAEOF'
package com.aaroncav2.strikehorizonzero;

import android.graphics.Color;
import android.os.Bundle;
import android.speech.tts.TextToSpeech;
import android.view.View;
import android.view.Window;
import android.webkit.JavascriptInterface;
import android.webkit.WebSettings;
import android.webkit.WebView;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.getcapacitor.BridgeActivity;
import java.util.Locale;

public class MainActivity extends BridgeActivity {
    private TextToSpeech tts;
    private boolean ttsReady = false;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        // Keep app strictly inside system bars on Android 15/16 (targetSdk 36)
        // so the top HUD never overlaps the clock/status bar or bottom nav bar.
        Window window = getWindow();
        if (window != null) {
            int bgColor = Color.parseColor("#050B14");
            window.setStatusBarColor(bgColor);
            window.setNavigationBarColor(bgColor);
            WindowInsetsControllerCompat controller =
                WindowCompat.getInsetsController(window, window.getDecorView());
            if (controller != null) {
                controller.setAppearanceLightStatusBars(false);
                controller.setAppearanceLightNavigationBars(false);
            }
        }

        View content = findViewById(android.R.id.content);
        if (content != null) {
            content.setBackgroundColor(Color.parseColor("#050B14"));
            ViewCompat.setOnApplyWindowInsetsListener(content, (v, windowInsets) -> {
                Insets bars = windowInsets.getInsets(
                    WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout()
                );
                v.setPadding(bars.left, bars.top, bars.right, bars.bottom);
                return WindowInsetsCompat.CONSUMED;
            });
            ViewCompat.requestApplyInsets(content);
        }

        tts = new TextToSpeech(this, status -> {
            if (status == TextToSpeech.SUCCESS) {
                int res = tts.setLanguage(Locale.US);
                ttsReady = (res != TextToSpeech.LANG_MISSING_DATA && res != TextToSpeech.LANG_NOT_SUPPORTED);
            }
        });

        WebView webView = getBridge().getWebView();
        if (webView != null) {
            WebSettings settings = webView.getSettings();
            settings.setMediaPlaybackRequiresUserGesture(false);
            webView.addJavascriptInterface(new AndroidTTSBridge(), "AndroidTTS");
        }
    }

    @Override
    public void onDestroy() {
        if (tts != null) {
            tts.stop();
            tts.shutdown();
            tts = null;
        }
        super.onDestroy();
    }

    private class AndroidTTSBridge {
        @JavascriptInterface
        public void speak(String text, float rate, float pitch, boolean flush) {
            if (!ttsReady || tts == null || text == null || text.isEmpty()) return;
            runOnUiThread(() -> {
                if (tts == null) return;
                tts.setSpeechRate(Math.max(0.5f, Math.min(2.0f, rate)));
                tts.setPitch(Math.max(0.5f, Math.min(2.0f, pitch)));
                int mode = flush ? TextToSpeech.QUEUE_FLUSH : TextToSpeech.QUEUE_ADD;
                tts.speak(text, mode, null, "shz_" + System.currentTimeMillis());
            });
        }

        @JavascriptInterface
        public void stop() {
            if (tts == null) return;
            runOnUiThread(() -> {
                if (tts != null) tts.stop();
            });
        }

        @JavascriptInterface
        public boolean isSpeaking() {
            return tts != null && tts.isSpeaking();
        }
    }
}
JAVAEOF
echo "Patched MainActivity.java with native AndroidTTS & WebAudio gesture unlock"

echo "=== 4. Copying Custom Launcher Icons & Adaptive Icon XML ==="
if [ -d "android_icons" ]; then
  cp -rf android_icons/* "${RES_DST}/"
fi

mkdir -p "${RES_DST}/mipmap-anydpi-v26" "${RES_DST}/values"
cat > "${RES_DST}/mipmap-anydpi-v26/ic_launcher.xml" << 'XMLEOF'
<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@color/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
</adaptive-icon>
XMLEOF
cp "${RES_DST}/mipmap-anydpi-v26/ic_launcher.xml" "${RES_DST}/mipmap-anydpi-v26/ic_launcher_round.xml"

cat > "${RES_DST}/values/ic_launcher_background.xml" << 'XMLEOF'
<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">#050B14</color>
</resources>
XMLEOF

echo "All Android patches applied successfully."
