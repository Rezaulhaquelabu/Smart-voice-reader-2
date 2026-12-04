; Inno Setup script for Smart Voice Reader (Windows 10/11, x64)
; Build the app first:   flutter build windows --release
; Then compile:          "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\smart_voice_reader.iss
; Output:                dist\SmartVoiceReader-Setup-<version>.exe

#define AppName "Smart voice reader by Dr. Reza"
#define AppVersion "1.0.0"
#define AppPublisher "Dr. Reza"
#define AppExe "smart_voice_reader.exe"
#define BuildDir "..\build\windows\x64\runner\Release"

[Setup]
AppId={{6B0E4C1A-4B7D-4F3E-9C61-2F7A9D5E8B31}
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
OutputDir=..\dist
OutputBaseFilename=SmartVoiceReader-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#BuildDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
