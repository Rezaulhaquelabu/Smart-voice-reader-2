#!/usr/bin/env bash
# Builds Android APKs (universal + per-ABI) and an App Bundle (Linux/macOS).
set -euo pipefail
cd "$(dirname "$0")/.."

flutter pub get
flutter test
flutter build apk --release
flutter build apk --release --split-per-abi
flutter build appbundle --release

mkdir -p dist
cp build/app/outputs/flutter-apk/app-release.apk dist/SmartVoiceReader-universal.apk
for f in build/app/outputs/flutter-apk/app-*-release.apk; do
  n=$(basename "$f"); n=${n#app-}; n=${n%-release.apk}
  cp "$f" "dist/SmartVoiceReader-$n.apk"
done
cp build/app/outputs/bundle/release/app-release.aab dist/SmartVoiceReader.aab
ls -la dist
