#!/usr/bin/env bash
# Regenerates android/ (and windows/) with YOUR Flutter version and re-applies
# Smart Voice Reader's changes. Use only if Gradle/AGP/CMake versions fail.
set -euo pipefail
cd "$(dirname "$0")/.."

stamp=$(date +%Y%m%d-%H%M%S)
backup="platform_backup_$stamp"
mkdir -p "$backup"
mv android "$backup/android"
[ -d windows ] && mv windows "$backup/windows"

flutter create --platforms=android,windows --org com.smartvoice --project-name smart_voice_reader .

kt=android/app/src/main/kotlin/com/smartvoice/reader
mkdir -p "$kt"
cp "$backup/$kt/MainActivity.kt" "$kt/MainActivity.kt"
cp "$backup/android/app/src/main/AndroidManifest.xml" android/app/src/main/AndroidManifest.xml
cp "$backup/android/app/proguard-rules.pro" android/app/proguard-rules.pro
cp -r "$backup"/android/app/src/main/res/mipmap-* android/app/src/main/res/
if [ -d "$backup/windows" ]; then
  cp "$backup"/windows/runner/resources/* windows/runner/resources/
  cp "$backup/windows/runner/main.cpp" "$backup/windows/runner/Runner.rc" windows/runner/
fi

cat >> android/build.gradle.kts <<'EOF'

allprojects {
    repositories {
        maven { url = uri("https://jitpack.io") }
    }
}
EOF
cat >> android/app/build.gradle.kts <<'EOF'

dependencies {
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
}
EOF
echo "Done. Old folders kept in $backup"
