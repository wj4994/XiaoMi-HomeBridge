#!/usr/bin/env bash
# HaloTV Bridge 构建脚本
# 用法: ./build.sh [输出APK路径]
# 依赖: Android SDK (build-tools + platform), JDK

set -e

SDK="${ANDROID_SDK_ROOT:-$HOME/DevelopTools/android-sdk}"
BT_DIR="$SDK/build-tools/36.0.0"
AJ="$SDK/platforms/android-36/android.jar"
OUT="${1:-$(cd "$(dirname "$0")" && pwd)/HaloTV-Bridge-v1.apk}"
ROOT="$(cd "$(dirname "$0")" && pwd)"

AAPT2="$BT_DIR/aapt2"
D8="$BT_DIR/d8"
ZIPALIGN="$BT_DIR/zipalign"
APKSIGNER="$BT_DIR/apksigner"

# 密钥配置（自行修改）
KS="$ROOT/build/bridge.jks"
KS_ALIAS="bridge"
KS_PASS="bridge123"

echo "SDK: $SDK"
for f in "$AAPT2" "$D8" "$ZIPALIGN" "$APKSIGNER" "$AJ"; do
  [ -f "$f" ] || { echo "缺少文件: $f"; exit 1; }
done

mkdir -p "$ROOT/build/gen" "$ROOT/build/classes" "$ROOT/build/dex"

echo "[1/6] aapt2 link"
"$AAPT2" link --manifest "$ROOT/AndroidManifest.xml" -I "$AJ" \
  -o "$ROOT/build/base.apk" --java "$ROOT/build/gen" \
  --min-sdk-version 26 --target-sdk-version 34 \
  --version-code 1 --version-name 1.0

echo "[2/6] javac"
javac -source 8 -target 8 -bootclasspath "$AJ" \
  -d "$ROOT/build/classes" \
  "$ROOT/src/com/ts/launcher/HomeActivity.java" \
  "$ROOT/build/gen/com/ts/launcher/R.java"

echo "[3/6] d8"
"$D8" --lib "$AJ" --min-api 26 --output "$ROOT/build/dex" \
  "$ROOT/build/classes/com/ts/launcher"/*.class

echo "[4/6] package dex"
cp "$ROOT/build/dex/classes.dex" "$ROOT/build/"
(cd "$ROOT/build" && zip -q base.apk classes.dex)

echo "[5/6] zipalign"
"$ZIPALIGN" -f 4 "$ROOT/build/base.apk" "$ROOT/build/aligned.apk"

echo "[6/6] apksigner"
if [ ! -f "$KS" ]; then
  keytool -genkeypair -keystore "$KS" -storepass "$KS_PASS" -keypass "$KS_PASS" \
    -alias "$KS_ALIAS" -keyalg RSA -keysize 2048 -validity 10000 \
    -dname "CN=HaloTV Bridge, OU=Personal, O=Personal, L=Unknown, ST=Unknown, C=CN" >/dev/null 2>&1
fi
"$APKSIGNER" sign --ks "$KS" --ks-key-alias "$KS_ALIAS" \
  --ks-pass "pass:$KS_PASS" --key-pass "pass:$KS_PASS" \
  --out "$OUT" "$ROOT/build/aligned.apk"

echo ""
echo "构建完成: $OUT"
shasum -a 256 "$OUT"
ls -lh "$OUT"
