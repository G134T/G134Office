#define MyAppName "G134Office"
#define MyAppPublisher "Анатолий Новиков"
#define MyAppExeName "G134Office.exe"
#define ProjectDir SourcePath
#define VersionHandle FileOpen(ProjectDir + "\version.txt")
#define MyAppVersion FileRead(VersionHandle)
#call FileClose(VersionHandle)
#define UpdaterExe ProjectDir + "\build\installer-input\G134OfficeUpdater.exe"
#define SourceDir ProjectDir + "\build\package\G134Office"
#define IconFile ProjectDir + "\g134.ico"
#define LiteExe ProjectDir + "\cpp\build\Release\G134OfficeLite.exe"

[Setup]
AppId={{A3C8E1B0-7D14-4F2A-9C61-G134OFFICE0001}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL=https://github.com/G134T/G134Office
AppSupportURL=https://github.com/G134T/G134Office/issues
AppUpdatesURL=https://github.com/G134T/G134Office/releases
LicenseFile={#ProjectDir}\build\installer-input\license.txt
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
OutputDir={#ProjectDir}\build\installer
#ifdef LiteOnly
OutputBaseFilename=G134Office-Lite-Setup-{#MyAppVersion}
AppVerName=G134Office Lite {#MyAppVersion}
#else
OutputBaseFilename=G134Office-Setup-{#MyAppVersion}
#endif
Compression=lzma2
SolidCompression=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\g134.ico
VersionInfoDescription=G134Office — редактор документов и PDF
VersionInfoProductName=G134Office
VersionInfoProductVersion={#MyAppVersion}
VersionInfoCompany={#MyAppPublisher}
VersionInfoCopyright=Copyright © 2026 {#MyAppPublisher}
CloseApplications=yes
ChangesAssociations=yes
RestartApplications=no
WizardStyle=modern dynamic
WizardSizePercent=125,125
DisableWelcomePage=no
SetupLogging=yes
UninstallLogging=yes
SetupMutex=G134Office.Setup,Global\G134Office.Setup
UsePreviousAppDir=yes
UsePreviousSetupType=yes
UsePreviousTasks=yes
ShowLanguageDialog=yes
DisableProgramGroupPage=yes

[Languages]
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[CustomMessages]
russian.ExtraTasksGroup=Дополнительно:
russian.DesktopIconTask=Ярлык на рабочем столе
russian.FormatWordOpenXml=Word: .docx, .docm, .dotx
russian.FormatWordLegacy=Word 97–2003: .doc, .dot
russian.FormatOpenDocument=OpenDocument: .odt, .ott
russian.FormatRichText=Форматированный текст: .rtf
russian.FormatWeb=Веб-страницы: .html, .htm
russian.FormatPdf=PDF: .pdf
russian.FormatText=Текст: .txt, .md, .csv, .xml, .json
russian.FormatBooks=Книги: .fb2, .epub
english.ExtraTasksGroup=Additional options:
english.DesktopIconTask=Create a desktop shortcut
english.FormatWordOpenXml=Word: .docx, .docm, .dotx
english.FormatWordLegacy=Word 97–2003: .doc, .dot
english.FormatOpenDocument=OpenDocument: .odt, .ott
english.FormatRichText=Rich text: .rtf
english.FormatWeb=Web pages: .html, .htm
english.FormatPdf=PDF: .pdf
english.FormatText=Text: .txt, .md, .csv, .xml, .json
english.FormatBooks=Books: .fb2, .epub
russian.TypeFull=Полная версия
russian.TypeLite=Облегчённая версия
russian.ComponentFull=G134Office — документы, PDF и страницы
russian.ComponentLite=G134Office Lite — обычный текст, один exe без Java
russian.LaunchFull=Запустить G134Office
russian.LaunchLite=Запустить G134Office Lite
english.TypeFull=Full version
english.TypeLite=Lite version
english.ComponentFull=G134Office — documents, PDF, and pages
english.ComponentLite=G134Office Lite — plain text, one exe, no Java
english.LaunchFull=Launch G134Office
english.LaunchLite=Launch G134Office Lite
russian.FormatsGroup=Ассоциации (приложения по умолчанию не меняются):
russian.FormatsTask=Добавить в меню «Открыть с помощью»
russian.EditionChange=Для смены полной и облегчённой версий сначала удалите установленную версию через «Установленные приложения». Документы и настройки при обычном удалении сохраняются.
russian.Downgrade=Установлена более новая версия G134Office. Используйте её или более новый установщик. Установленная версия:
russian.FolderChange=Для переноса установленной программы в другую папку сначала удалите прежнюю версию. Для обновления выберите прежнюю папку:
english.FormatsGroup=File associations (keep current default apps):
english.FormatsTask=Add to Open with
english.EditionChange=To switch between Full and Lite, uninstall the installed edition in Installed apps first. Normal uninstall keeps your documents and settings.
english.Downgrade=A newer version of G134Office is installed. Use it or run a newer installer. Installed version:
english.FolderChange=To move an existing installation, uninstall the old edition first. To update, select its existing folder:

[Types]
#ifndef LiteOnly
Name: "full"; Description: "{cm:TypeFull}"
#endif
Name: "lite"; Description: "{cm:TypeLite}"

[Components]
#ifndef LiteOnly
Name: "full"; Description: "{cm:ComponentFull}"; Types: full; Flags: exclusive
#endif
Name: "lite"; Description: "{cm:ComponentLite}"; Types: lite; Flags: exclusive

[Tasks]
Name: "desktopicon"; Description: "{cm:DesktopIconTask}"; GroupDescription: "{cm:ExtraTasksGroup}"; Flags: unchecked
#ifndef LiteOnly
Name: "formats"; Description: "{cm:FormatsTask}"; GroupDescription: "{cm:FormatsGroup}"; Components: full
Name: "formats\wordopenxml"; Description: "{cm:FormatWordOpenXml}"; Components: full
Name: "formats\wordlegacy"; Description: "{cm:FormatWordLegacy}"; Components: full
Name: "formats\opendocument"; Description: "{cm:FormatOpenDocument}"; Components: full
Name: "formats\richtext"; Description: "{cm:FormatRichText}"; Components: full
Name: "formats\web"; Description: "{cm:FormatWeb}"; Components: full
Name: "formats\pdf"; Description: "{cm:FormatPdf}"; Components: full
Name: "formats\text"; Description: "{cm:FormatText}"; Components: full
Name: "formats\books"; Description: "{cm:FormatBooks}"; Components: full
#endif

[Files]
; Keep small common and Lite files separate from the large application image.
Source: "{#IconFile}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ProjectDir}\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#ProjectDir}\NOTICE"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#UpdaterExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#LiteExe}"; DestDir: "{app}"; DestName: "G134OfficeLite.exe"; Components: lite; Flags: ignoreversion solidbreak
#ifndef LiteOnly
Source: "{#SourceDir}\*"; DestDir: "{app}"; Components: full; Flags: ignoreversion recursesubdirs createallsubdirs solidbreak
#endif

[Icons]
#ifndef LiteOnly
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\{#MyAppExeName}"; Components: full
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; WorkingDir: "{app}"; IconFilename: "{app}\{#MyAppExeName}"; Components: full; Tasks: desktopicon
#endif
Name: "{autoprograms}\G134Office Lite"; Filename: "{app}\G134OfficeLite.exe"; WorkingDir: "{app}"; IconFilename: "{app}\G134OfficeLite.exe"; Components: lite
Name: "{autodesktop}\G134Office Lite"; Filename: "{app}\G134OfficeLite.exe"; WorkingDir: "{app}"; IconFilename: "{app}\G134OfficeLite.exe"; Components: lite; Tasks: desktopicon

[Registry]
#ifndef LiteOnly
; Register as an Open with option. Never write the unnamed value of an extension
; or Windows UserChoice: those may belong to another application.
Root: HKA; Components: full; Tasks: formats\wordopenxml; Subkey: "Software\Classes\.docx\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\wordopenxml; Subkey: "Software\Classes\.docm\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\wordopenxml; Subkey: "Software\Classes\.dotx\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\wordlegacy; Subkey: "Software\Classes\.doc\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\wordlegacy; Subkey: "Software\Classes\.dot\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\opendocument; Subkey: "Software\Classes\.odt\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\opendocument; Subkey: "Software\Classes\.ott\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\richtext; Subkey: "Software\Classes\.rtf\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\web; Subkey: "Software\Classes\.html\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\web; Subkey: "Software\Classes\.htm\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\pdf; Subkey: "Software\Classes\.pdf\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\text; Subkey: "Software\Classes\.txt\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\text; Subkey: "Software\Classes\.md\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\text; Subkey: "Software\Classes\.csv\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\text; Subkey: "Software\Classes\.xml\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\text; Subkey: "Software\Classes\.json\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\books; Subkey: "Software\Classes\.fb2\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Tasks: formats\books; Subkey: "Software\Classes\.epub\OpenWithProgids"; ValueType: string; ValueName: "G134Office.Document"; ValueData: ""; Flags: uninsdeletevalue
Root: HKA; Components: full; Subkey: "Software\Classes\G134Office.Document"; ValueType: string; ValueName: ""; ValueData: "G134Office Document"; Flags: uninsdeletekey
Root: HKA; Components: full; Subkey: "Software\Classes\G134Office.Document\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\{#MyAppExeName},0"
Root: HKA; Components: full; Subkey: "Software\Classes\G134Office.Document\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" --open ""%1"""
Root: HKA; Components: full; Subkey: "Software\Classes\Applications\{#MyAppExeName}"; ValueType: string; ValueName: "FriendlyAppName"; ValueData: "G134Office"; Flags: uninsdeletekey
Root: HKA; Components: full; Subkey: "Software\Classes\Applications\{#MyAppExeName}\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" --open ""%1"""

#endif
[Run]
#ifndef LiteOnly
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchFull}"; WorkingDir: "{app}"; Components: full; Flags: nowait postinstall skipifsilent runasoriginaluser
#endif
Filename: "{app}\G134OfficeLite.exe"; Description: "{cm:LaunchLite}"; WorkingDir: "{app}"; Components: lite; Flags: nowait postinstall skipifsilent runasoriginaluser

[Code]
const
  UninstallKey = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{A3C8E1B0-7D14-4F2A-9C61-G134OFFICE0001}_is1';

function IsFullSelected: Boolean;
begin
#ifdef LiteOnly
  Result := False;
#else
  Result := WizardIsComponentSelected('full');
#endif
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  ExistingDir, InstalledVersion: String;
  OldVersion, SetupVersion: Int64;
  HasFull, HasLite: Boolean;
begin
  Result := '';
  if not RegQueryStringValue(HKLM64, UninstallKey, 'InstallLocation', ExistingDir) then
    Exit;
  if ExistingDir = '' then
    Exit;
  HasFull := FileExists(AddBackslash(ExistingDir) + '{#MyAppExeName}');
  HasLite := FileExists(AddBackslash(ExistingDir) + 'G134OfficeLite.exe');
  if not (HasFull or HasLite) then
    Exit;

  if RegQueryStringValue(HKLM64, UninstallKey, 'DisplayVersion', InstalledVersion) and
     StrToVersion(InstalledVersion, OldVersion) and
     StrToVersion('{#MyAppVersion}', SetupVersion) then
    if ComparePackedVersion(OldVersion, SetupVersion) > 0 then
    begin
      Result := CustomMessage('Downgrade') + ' ' + InstalledVersion;
      Exit;
    end;

  { Refuse a mixed installation or a different edition in the same folder.
    Do not recursively delete any existing folders or user documents. }
  if (HasFull and HasLite) or
     (HasFull and WizardIsComponentSelected('lite')) or
     (HasLite and IsFullSelected) then
    Result := CustomMessage('EditionChange')
  else if CompareText(AddBackslash(ExistingDir), AddBackslash(ExpandConstant('{app}'))) <> 0 then
    Result := CustomMessage('FolderChange') + #13#10 + ExistingDir;
end;

procedure RemoveUnselectedAssociation(const Extension, Task: String);
var
  Key: String;
begin
  if IsFullSelected and WizardIsTaskSelected(Task) then
    Exit;
  Key := 'Software\Classes\' + Extension + '\OpenWithProgids';
  if RegValueExists(HKLM64, Key, 'G134Office.Document') then
    if not RegDeleteValue(HKLM64, Key, 'G134Office.Document') then
      Log('Could not remove G134Office OpenWith entry for ' + Extension);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep <> ssPostInstall then
    Exit;

  { Only clean our own named OpenWith registration when a format is deselected. }
  RemoveUnselectedAssociation('.docx', 'formats\wordopenxml');
  RemoveUnselectedAssociation('.docm', 'formats\wordopenxml');
  RemoveUnselectedAssociation('.dotx', 'formats\wordopenxml');
  RemoveUnselectedAssociation('.doc', 'formats\wordlegacy');
  RemoveUnselectedAssociation('.dot', 'formats\wordlegacy');
  RemoveUnselectedAssociation('.odt', 'formats\opendocument');
  RemoveUnselectedAssociation('.ott', 'formats\opendocument');
  RemoveUnselectedAssociation('.rtf', 'formats\richtext');
  RemoveUnselectedAssociation('.html', 'formats\web');
  RemoveUnselectedAssociation('.htm', 'formats\web');
  RemoveUnselectedAssociation('.pdf', 'formats\pdf');
  RemoveUnselectedAssociation('.txt', 'formats\text');
  RemoveUnselectedAssociation('.md', 'formats\text');
  RemoveUnselectedAssociation('.csv', 'formats\text');
  RemoveUnselectedAssociation('.xml', 'formats\text');
  RemoveUnselectedAssociation('.json', 'formats\text');
  RemoveUnselectedAssociation('.fb2', 'formats\books');
  RemoveUnselectedAssociation('.epub', 'formats\books');

  { Do not leave an old desktop shortcut when the optional task is deselected. }
  if not WizardIsTaskSelected('desktopicon') then
  begin
    if IsFullSelected then
      DeleteFile(ExpandConstant('{autodesktop}\{#MyAppName}.lnk'))
    else
      DeleteFile(ExpandConstant('{autodesktop}\G134Office Lite.lnk'));
  end;

  if WizardIsComponentSelected('lite') then
    RegWriteStringValue(HKLM64, UninstallKey, 'DisplayName', 'G134Office Lite')
  else
    RegWriteStringValue(HKLM64, UninstallKey, 'DisplayName', '{#MyAppName}');
end;
