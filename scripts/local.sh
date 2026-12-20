#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
if [ ! -d build/whisper ]; then
  git clone --depth 1 --branch v1.8.2 https://github.com/ggml-org/whisper.cpp build/whisper
fi
test "$(git -C build/whisper rev-parse HEAD)" = 4979e04f5dcaccb36057e059bbaed8a2f5288315
cmake -S build/whisper -B build/wbuild -DBUILD_SHARED_LIBS=OFF -DGGML_METAL=OFF -DGGML_OPENMP=OFF -DWHISPER_BUILD_TESTS=OFF
cmake --build build/wbuild --target whisper-cli -j 6
if [ ! -f build/base.bin ]; then
  curl -fsSL https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin -o build/base.bin
fi
echo '465707469ff3a37a2b9b8d8f89f2f99de7299dac  build/base.bin' | shasum -c -
export POINT_LOCAL=1
swift build --scratch-path .build-local --disable-sandbox
bin=$(swift build --scratch-path .build-local --disable-sandbox --show-bin-path)
app="${POINT_DEST:-$HOME/Applications}/Point and Yap Local.app"
if [ -e "$app" ]; then echo "Choose an empty staging directory with POINT_DEST"; exit 1; fi
c="$app/Contents"
mkdir -p "$c/MacOS" "$c/Resources" "$c/Frameworks"
cp "$bin/PointAndYap" build/wbuild/bin/whisper-cli "$c/MacOS/"
cp -R Resources/{Fonts,AppIcon.icns,Sounds,Welcome,skill} "$c/Resources/"
cp build/base.bin "$c/Resources/"
cp build/whisper/LICENSE "$c/Resources/Whisper-LICENSE"
cp LICENSE "$c/Resources/Point-LICENSE"
sed -e 's/com.marcmaurer.pointandyap/local.pointandyap.feedback/' -e 's/>Point and Yap</>Point and Yap Local</g' Resources/Info.plist > "$c/Info.plist"
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD)" "$c/Info.plist"
git rev-parse HEAD > "$c/Resources/Revision"
codesign --force -s - "$c/MacOS/whisper-cli"
codesign --force --entitlements Resources/PointAndYap.entitlements -s - "$app"
codesign --verify --deep --strict "$app"
