[Setup]
AppName=TweaksNebula
AppVersion=1.0.0
AppPublisher=OwTin
DefaultDirName={autopf}\TweaksNebula
DefaultGroupName=TweaksNebula
UninstallDisplayIcon={app}\TweaksNebula.exe
SetupIconFile=C:\Users\Admin\.gemini\antigravity\scratch\nebula-optimizer\nebula.ico
OutputDir=C:\Users\Admin\Desktop
OutputBaseFilename=TweaksNebula-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=lowest

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"

[Tasks]
Name: "desktopicon"; Description: "Crear un acceso directo en el Escritorio"; GroupDescription: "Accesos directos:"

[Files]
Source: "C:\Users\Admin\.gemini\antigravity\scratch\nebula-optimizer\target\release\tweaks-nebula.exe"; DestDir: "{app}"; DestName: "TweaksNebula.exe"; Flags: ignoreversion
Source: "C:\Users\Admin\.gemini\antigravity\scratch\nebula-optimizer\nebula.ico"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\TweaksNebula"; Filename: "{app}\TweaksNebula.exe"; IconFilename: "{app}\nebula.ico"
Name: "{autodesktop}\TweaksNebula"; Filename: "{app}\TweaksNebula.exe"; IconFilename: "{app}\nebula.ico"; Tasks: desktopicon

[Run]
Filename: "{app}\TweaksNebula.exe"; Description: "Abrir TweaksNebula ahora"; Flags: nowait postinstall skipifsilent
