# Builds Android APKs (universal + per-ABI) and an App Bundle.
# Usage (PowerShell):  .\scripts\build_android.ps1
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

flutter pub get
flutter test
flutter build apk --release
flutter build apk --release --split-per-abi
flutter build appbundle --release

New-Item -ItemType Directory -Force -Path dist | Out-Null
Copy-Item build\app\outputs\flutter-apk\app-release.apk dist\SmartVoiceReader-universal.apk -Force
Get-ChildItem build\app\outputs\flutter-apk\app-*-release.apk | ForEach-Object {
    Copy-Item $_.FullName ("dist\SmartVoiceReader-" + $_.Name.Replace('app-', '').Replace('-release', '')) -Force
}
Copy-Item build\app\outputs\bundle\release\app-release.aab dist\SmartVoiceReader.aab -Force
Get-ChildItem dist
