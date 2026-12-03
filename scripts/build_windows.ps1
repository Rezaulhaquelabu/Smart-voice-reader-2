# Builds Smart Voice Reader for Windows: release EXE folder, portable ZIP and
# (if Inno Setup 6 is installed) an installer.
# Usage (PowerShell, in the project folder):  .\scripts\build_windows.ps1
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) { throw 'flutter not found in PATH' }

flutter config --enable-windows-desktop | Out-Null
flutter pub get
flutter test
flutter build windows --release

$release = 'build\windows\x64\runner\Release'
if (-not (Test-Path "$release\smart_voice_reader.exe")) { throw 'Build failed: EXE not found' }

New-Item -ItemType Directory -Force -Path dist | Out-Null
$zip = 'dist\SmartVoiceReader-portable-win64.zip'
if (Test-Path $zip) { Remove-Item $zip }
Compress-Archive -Path "$release\*" -DestinationPath $zip
Write-Host "Portable ZIP: $zip"

$iscc = @(
    "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
    "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
    "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($iscc) {
    & $iscc 'installer\smart_voice_reader.iss'
    Write-Host 'Installer created in dist\'
} else {
    Write-Warning 'Inno Setup 6 not found (winget install JRSoftware.InnoSetup). Skipping installer.'
}
