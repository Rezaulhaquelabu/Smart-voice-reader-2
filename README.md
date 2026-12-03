# Smart Voice Reader — Windows ও Android

বাংলা, English ও العربية লেখা স্বাভাবিক কণ্ঠে পড়ার জন্য Flutter দিয়ে তৈরি সম্পূর্ণ Text‑to‑Speech অ্যাপ।
একই সোর্স কোড থেকে Windows 10/11 (EXE + Installer) এবং Android (APK/AAB) তৈরি হয়।

---

## ১. বৈশিষ্ট্য

| বৈশিষ্ট্য | কীভাবে করা হয়েছে |
|---|---|
| PDF, DOCX, DOC, TXT, EPUB, HTML পড়া | নিজস্ব parser: DOCX/EPUB (zip+XML), **DOC (Word 97‑2003 binary — OLE/CFB + piece table)**, TXT (UTF‑8/UTF‑16/ANSI স্বয়ংক্রিয়), HTML (charset শনাক্ত), PDF (PDFium/pdfrx) |
| ছবি (PNG/JPG) পড়া | OCR দিয়ে |
| ভাষা শনাক্তকরণ | প্রতিটি অক্ষরের Unicode script (Bengali U+0980‑09FF, Arabic U+0600‑06FF…, Latin) দেখে বাক্যের ভেতরেও ভাষা আলাদা করা হয় |
| মিশ্র লেখায় Voice পরিবর্তন | প্রতিটি অংশ নিজের ভাষার ভয়েসে পড়া হয় (Auto চালু/বন্ধ করা যায়) |
| আরবি RTL, হরকত, যতিচিহ্ন | মূল লেখা কখনো বদলানো হয় না; অনুচ্ছেদের দিক (RTL/LTR) প্রথম strong অক্ষর থেকে; হরকত অক্ষুণ্ণ; ، ؛ ؟ আরবি অংশেই থাকে; PDF-এর Arabic presentation forms স্বাভাবিক অক্ষরে রূপান্তর |
| Play / Pause / Resume / Stop / আগের‑পরের বাক্য | প্লেয়ার বার; অনুচ্ছেদে ট্যাপ করলে সেখান থেকে পড়া শুরু |
| Speed 0.5×–2.5× | তাৎক্ষণিক (pitch অপরিবর্তিত) |
| Voice Selection | প্রতিটি ভাষার জন্য আলাদা Engine + Voice, Preview বোতাম |
| Text Highlighting | চলমান বাক্য + চলমান শব্দ; Android ও Windows OneCore-এ ইঞ্জিনের প্রকৃত word‑timing, online ভয়েসে অনুমান-ভিত্তিক |
| OCR | Offline: Tesseract 5 (ben+ara+eng); Online: Google Cloud Vision |
| Offline + Online TTS | নিচের টেবিল দেখুন |
| MP3/WAV সংরক্ষণ | পুরো ডকুমেন্ট বা বর্তমান বাক্য থেকে শেষ পর্যন্ত |
| শেষ অবস্থান মনে রাখা, সাম্প্রতিক ফাইল, ফন্ট সাইজ, Dark mode | আছে |

---

## ২. কোন ভাষা কোন পদ্ধতিতে কাজ করে (Offline / Online)

| ভাষা | Windows Offline | Android Offline | Online (দুই প্ল্যাটফর্মেই) |
|---|---|---|---|
| **English** | ✔ Windows-এ আগে থেকেই আছে (David, Zira, Mark…) | ✔ Google Speech Services | ✔ Azure Neural / Google Cloud |
| **العربية** | ✔ Settings → Time & language → Speech → Add voices → Arabic (Hoda, Naayf) | ✔ Google Speech Services-এ আরবি ভয়েস ডাউনলোড করলে | ✔ Azure (ar‑SA‑Zariyah/Hamed, ar‑EG …) / Google (ar‑XA) |
| **বাংলা** | ✘ **Windows-এ কোনো বাংলা TTS ভয়েস নেই** → Online লাগবে | ✔ Google Speech Services-এ বাংলা (bn‑BD / bn‑IN) ডাউনলোড করলে | ✔ Azure (bn‑BD‑Nabanita/Pradeep, bn‑IN‑Tanishaa/Bashkar) / Google (bn‑IN) |

**নিয়ম:** প্রতিটি ভাষার জন্য Settings-এ ইঞ্জিন বেছে নিন। Online ইঞ্জিন ব্যর্থ হলে (ইন্টারনেট নেই) "Offline fallback" চালু থাকলে ডিভাইসের ভয়েস ব্যবহৃত হয়।
Windows-এ বাংলার জন্য Azure বা Google key দিলে অ্যাপ নিজেই বাংলার ইঞ্জিন Online করে দেয়।

**নিজের ডিভাইসে যাচাই:** মেনু → **Voice check** — প্রতিটি ভাষা × ইঞ্জিনের জন্য কতগুলো ভয়েস আছে, কোনগুলো offline প্রস্তুত, কোনগুলো ডাউনলোড বাকি, তা দেখায় এবং পরীক্ষামূলক বাক্য বাজিয়ে শোনায়।

### ভয়েসের মান (সাধারণ অভিজ্ঞতা)
* Azure Neural ও Google Chirp3‑HD/WaveNet: সবচেয়ে স্বাভাবিক।
* Android Google Speech Services (offline): ভালো, বাংলা ও আরবি দুটোই।
* Windows OneCore (Hoda/Naayf/David/Zira): পরিষ্কার কিন্তু কিছুটা যান্ত্রিক।

### MP3/WAV সংরক্ষণ — কোথায় কী সম্ভব
| | WAV | MP3 |
|---|---|---|
| Windows | ✔ সব ইঞ্জিন | ✔ সব ইঞ্জিন (Windows-এর নিজস্ব Media Foundation MP3 encoder দিয়ে) |
| Android | ✔ সব ইঞ্জিন | ✔ শুধু Online ইঞ্জিন (Azure/Google সরাসরি MP3 দেয়)। Android-এ offline MP3 encoder নেই, তাই offline ভয়েস থাকলে WAV বেছে নিন — অ্যাপ নিজেই সতর্ক করে |

---

## ৩. দ্রুত শুরু (Build Instructions)

### প্রয়োজনীয় সফটওয়্যার
* **Flutter SDK** (stable; প্রজেক্টটি Flutter 3.50 টেমপ্লেট দিয়ে তৈরি, Dart ≥ 3.8)
* Windows বিল্ডের জন্য: Windows 10/11 + **Visual Studio 2022** ("Desktop development with C++" workload)
* Android বিল্ডের জন্য: **Android Studio** (Android SDK 36, JDK 17)
* (ঐচ্ছিক) Installer-এর জন্য **Inno Setup 6**: `winget install JRSoftware.InnoSetup`
* (ঐচ্ছিক) Windows-এ offline OCR-এর জন্য **Tesseract**: `winget install UB-Mannheim.TesseractOCR`

```powershell
flutter doctor            # সব ✔ আছে কিনা দেখুন
cd smart_voice_reader
flutter pub get
flutter test              # core unit tests (ভাষা শনাক্তকরণ, DOC/DOCX/EPUB/HTML, WAV/MP3)
```

### Windows: EXE + Installer
```powershell
flutter build windows --release
# EXE: build\windows\x64\runner\Release\smart_voice_reader.exe (পুরো Release ফোল্ডারটি লাগবে)

# অথবা এক কমান্ডে EXE + portable ZIP + Installer:
.\scripts\build_windows.ps1
# ফলাফল: dist\SmartVoiceReader-Setup-1.0.0.exe, dist\SmartVoiceReader-portable-win64.zip
```
> প্রথম Windows বিল্ডে pdfrx PDFium লাইব্রেরি GitHub থেকে ডাউনলোড করে — ইন্টারনেট লাগবে।
> MSIX চাইলে: `dart run msix:create`

### Android: APK
```powershell
flutter build apk --release                    # build\app\outputs\flutter-apk\app-release.apk
flutter build apk --release --split-per-abi    # ছোট APK (arm64-v8a ইত্যাদি)
# অথবা: .\scripts\build_android.ps1   /   ./scripts/build_android.sh
```

#### Release signing (Play Store / নিজস্ব key)
```powershell
keytool -genkey -v -keystore $env:USERPROFILE\svr-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias svr
```
`android/key.properties` ফাইল তৈরি করুন:
```
storePassword=******
keyPassword=******
keyAlias=svr
storeFile=C:/Users/<you>/svr-release.jks
```
এই ফাইল না থাকলে debug key দিয়ে সাইন হয় (ইনস্টল করা যায়, কিন্তু Play Store-এ নয়)।

### অন্য Flutter ভার্সনে Gradle/CMake ত্রুটি হলে
```powershell
.\scripts\repair_platforms.ps1      # Linux/macOS: ./scripts/repair_platforms.sh
```
এটি আপনার Flutter ভার্সন দিয়ে `android/` ও `windows/` নতুন করে তৈরি করে এবং অ্যাপের পরিবর্তনগুলো (MainActivity.kt, Manifest, Tesseract dependency, আইকন) আবার বসিয়ে দেয়।

---

## ৪. ব্যবহারের আগে সেটআপ

### Android-এ offline বাংলা/আরবি ভয়েস
1. Play Store থেকে **Speech Services by Google** আপডেট করুন।
2. অ্যাপ → Voice check → **Install voice data** → বাংলা (বাংলাদেশ/ভারত) ও আরবি ডাউনলোড।
3. Voice check-এ Re-check চাপলে "Offline ready ✔" দেখাবে।

### Windows-এ আরবি ভয়েস
Settings → Time & language → Speech → **Add voices** → Arabic। এরপর অ্যাপে Voice check → Re-check।

### Online key (ঐচ্ছিক, কিন্তু Windows-এ বাংলার জন্য দরকার)
* **Azure Speech**: portal.azure.com → *Speech service* তৈরি → *Keys and Endpoint* থেকে Key ও Region (যেমন `eastus`, `southeastasia`)। Free (F0) tier আছে।
* **Google Cloud**: console.cloud.google.com → *Cloud Text-to-Speech API* ও *Cloud Vision API* চালু → Credentials → API key। একই key TTS ও online OCR দুটোতেই কাজ করে।
* অ্যাপ → Settings → Online TTS keys-এ বসিয়ে ✔ চাপুন। Key শুধু আপনার ডিভাইসে (SharedPreferences) থাকে।

### OCR (স্ক্যান করা PDF ও ছবি)
* Settings → OCR → **Download** — Tesseract ভাষা মডেল (ben, ara, eng) GitHub-এর অফিসিয়াল `tesseract-ocr/tessdata_best` বা `tessdata_fast` থেকে নামানো হয় (best ≈ 39 MB, fast ≈ 6.4 MB)।
* Android-এ Tesseract অ্যাপের ভেতরেই আছে (Tesseract4Android)।
* Windows-এ `tesseract.exe` লাগবে (`winget install UB-Mannheim.TesseractOCR`); অ্যাপ নিজেই খুঁজে নেয়, না পেলে Settings-এ পথ দিন।
* OCR mode: Auto (আগে offline, না হলে online) / Offline / Online / Off।
* যে PDF পৃষ্ঠায় টেক্সট লেয়ার নেই সেগুলো স্বয়ংক্রিয়ভাবে OCR হয়। পুরো PDF জোর করে OCR করতে: মেনু → **Open with OCR (scanned)** — ভাঙা বাংলা ফন্ট-এনকোডিং বা উল্টো ক্রমের আরবি PDF-এ এটি কাজে লাগে।

---

## ৫. প্রজেক্ট গঠন

```
lib/
  main.dart, app_services.dart
  core/
    text/       lang.dart, language_segmenter.dart (ভাষা শনাক্ত + বাক্য বিভাজন + SpeechText),
                word_estimator.dart, arabic_normalizer.dart
    extract/    txt, docx, doc (OLE/CFB), epub, html, pdf (pdfrx + OCR)
    tts/        tts_models, engine_hub (ইঞ্জিন/ভয়েস নির্বাচন, cache, fallback),
                android_system_engine, windows_system_engine, azure_engine, google_engine
    ocr/        ocr_service (Tesseract offline, Google Vision online, মডেল ডাউনলোড)
    audio/      wav.dart, wav_writer.dart (streaming), mp3.dart (frame concat)
    settings.dart, document.dart, document_loader.dart
  controllers/  reader_controller.dart (play/pause/resume/stop/skip/speed/highlight),
                export_service.dart (MP3/WAV)
  ui/           home, reader_view, player_bar, voice_picker, voice_check, settings, export_dialog
android/app/src/main/kotlin/.../MainActivity.kt   Android TTS (synthesizeToFile + word ranges) ও Tesseract OCR channel
assets/windows/tts_host.ps1                        Windows OneCore/SAPI speech + MP3 encoder (PowerShell 5.1 host)
installer/smart_voice_reader.iss                   Inno Setup installer
scripts/                                           build ও repair স্ক্রিপ্ট
test/core_test.dart + test/fixtures/               unit tests
```

### কীভাবে পড়া হয় (সংক্ষেপে)
1. ফাইল → অনুচ্ছেদ → `LanguageSegmenter` প্রতিটি অনুচ্ছেদকে ভাষা অনুযায়ী টুকরো ও বাক্যে ভাগ করে (মূল লেখার offset সহ)।
2. `EngineHub` প্রতিটি টুকরোর ভাষার জন্য সেটিংস অনুযায়ী ইঞ্জিন/ভয়েস বেছে অডিও ফাইল তৈরি করে (ডিস্কে cache, পরের ২টি বাক্য আগেই তৈরি)।
3. `ReaderController` অডিও বাজায়, গতি বদলায়, এবং ইঞ্জিনের word‑timing (বা অনুমান) দিয়ে শব্দ হাইলাইট করে।
4. Export একই ভয়েস দিয়ে সব টুকরো জুড়ে একটি WAV/MP3 বানায়।

---

## ৬. যা যাচাই করা হয়েছে
* পুরো `lib/` কোড Flutter 3.50 stable ফ্রেমওয়ার্ক ও প্লাগইনগুলোর আসল সোর্সের বিরুদ্ধে `dart analyze` — কোনো error/warning নেই।
* `test/core_test.dart`-এর ২০টি টেস্ট পাস: মিশ্র ভাষা বিভাজন, হরকত সংরক্ষণ, DOC (Unicode ও cp1252), DOCX, EPUB, HTML, UTF‑16 TXT, Arabic presentation forms, WAV resample/merge/streaming, MP3 জোড়া, Azure SSML।
* Tesseract কমান্ড (`-l ben+ara+eng`) বাংলা‑ইংরেজি‑আরবি মিশ্র ছবিতে পরীক্ষা করা হয়েছে।
* Windows ও Android ডিভাইসে চালিয়ে দেখা (Kotlin/Gradle বিল্ড, PowerShell speech host) আপনার মেশিনে প্রথম বিল্ডেই নিশ্চিত হবে — সমস্যা হলে ত্রুটির বার্তাটি পাঠান।

## ৭. সীমাবদ্ধতা (জেনে রাখুন)
* **Bijoy/SutonnyMJ (ANSI) এনকোডিং-এর পুরোনো বাংলা DOC/PDF** ইউনিকোড নয়; লেখা ইংরেজি অক্ষরের মতো দেখাবে। এমন ফাইল আগে Unicode-এ রূপান্তর করুন, অথবা PDF হলে "Open with OCR" ব্যবহার করুন।
* পাসওয়ার্ড‑সুরক্ষিত DOC/PDF খোলা যায় না।
* Online ভয়েসে (Azure/Google REST) শব্দ‑হাইলাইট অডিওর অগ্রগতি থেকে অনুমান করা হয়; বাক্য‑হাইলাইট সবসময় সঠিক।
* Android-এ offline ভয়েস দিয়ে MP3 নয়, WAV তৈরি হয়।

## ৮. লাইসেন্স নোট
Noto Sans Bengali ও Noto Naskh Arabic ফন্ট SIL Open Font License (assets/fonts/OFL.txt)। Tesseract (Apache‑2.0), PDFium/pdfrx (BSD/MIT)।
