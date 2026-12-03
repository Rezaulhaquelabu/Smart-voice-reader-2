# Use this ONLY if your Flutter version is much older/newer than 3.50 and the
# android/ or windows/ build files fail (Gradle / AGP / CMake version errors).
# It regenerates the platform folders with YOUR Flutter version and re-applies
# Smart Voice Reader's customizations.
# Usage:  .\scripts\repair_platforms.ps1
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$backup = "platform_backup_$stamp"
New-Item -ItemType Directory -Path $backup | Out-Null
Move-Item android "$backup\android"
Move-Item windows "$backup\windows"

flutter create --platforms=android,windows --org com.smartvoice --project-name smart_voice_reader .

# Restore our own sources and resources
$kt = 'android\app\src\main\kotlin\com\smartvoice\reader'
New-Item -ItemType Directory -Force -Path $kt | Out-Null
Copy-Item "$backup\$kt\MainActivity.kt" "$kt\MainActivity.kt" -Force
Copy-Item "$backup\android\app\src\main\AndroidManifest.xml" 'android\app\src\main\AndroidManifest.xml' -Force
Copy-Item "$backup\android\app\proguard-rules.pro" 'android\app\proguard-rules.pro' -Force
Copy-Item "$backup\android\app\src\main\res\mipmap-*" 'android\app\src\main\res\' -Recurse -Force
Copy-Item "$backup\windows\runner\resources\*" 'windows\runner\resources\' -Force
Copy-Item "$backup\windows\runner\main.cpp" 'windows\runner\main.cpp' -Force
Copy-Item "$backup\windows\runner\Runner.rc" 'windows\runner\Runner.rc' -Force

# Re-apply Gradle additions (JitPack repo + Tesseract4Android)
Add-Content 'android\build.gradle.kts' @'

allprojects {
    repositories {
        maven { url = uri("https://jitpack.io") }
    }
}
'@
Add-Content 'android\app\build.gradle.kts' @'

dependencies {
    implementation("cz.adaptech.tesseract4android:tesseract4android:4.9.0")
}
'@
Write-Host "Done. Old folders kept in $backup"
