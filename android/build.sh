#!/usr/bin/env bash
# Compila KristalMobile.apk a partir del repo (lo usa el workflow).
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/mobile
BT=$(ls -d "$ANDROID_HOME"/build-tools/* | sort -V | tail -1)
JAR=$(ls -d "$ANDROID_HOME"/platforms/android-* | sort -V | tail -1)/android.jar
rm -rf "$OUT" && mkdir -p "$OUT/classes" "$OUT/dex"
javac -source 8 -target 8 -bootclasspath "$JAR" -d "$OUT/classes" android/java/org/kristal/port/ModsProvider.java
"$BT/d8" --min-api 21 --lib "$JAR" --output "$OUT/dex" "$OUT"/classes/org/kristal/port/*.class
zip -qr9 "$OUT/game.love" . -x 'android/*' 'build/*' 'docs/*' 'lib/*' 'luadoc_meta/*' '.git/*' '.github/*'
curl -fsSL -o "$OUT/base.apk" https://github.com/love2d/love-android/releases/download/11.5a/love-11.5-android-embed.apk
python3 android/apk_mod.py "$OUT/base.apk" "$OUT/game.love" "$OUT/nuevo.apk" "Kristal Mobile" org.kristal.port "$OUT/dex/classes.dex"
"$BT/zipalign" -p -f 4 "$OUT/nuevo.apk" "$OUT/alineado.apk"
"$BT/apksigner" sign --ks "$KEYSTORE" --ks-pass pass:android --out "$OUT/KristalMobile.apk" "$OUT/alineado.apk"
