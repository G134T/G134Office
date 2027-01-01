# Windows CI only. Installs and uninstalls the freshly built installer on an
# ephemeral runner; do not run on a computer with G134Office already installed.
param([Parameter(Mandatory = $true)][string]$Installer, [Parameter(Mandatory = $true)][string]$LiteInstaller)
$ErrorActionPreference = 'Stop'
$root = Join-Path $env:RUNNER_TEMP 'G134Office installer smoke'
$target = Join-Path $root 'app'
$logDir = Join-Path $root 'logs'
$uninstallKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\{A3C8E1B0-7D14-4F2A-9C61-G134OFFICE0001}_is1'
$desktopLink = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'G134Office.lnk'
$installerPath = (Resolve-Path -LiteralPath $Installer).Path
$litePath = (Resolve-Path -LiteralPath $LiteInstaller).Path

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
}

function Get-DefaultAssociation([string]$Extension) {
    $key = Get-Item -LiteralPath "HKLM:\SOFTWARE\Classes\$Extension" -ErrorAction SilentlyContinue
    if ($null -eq $key) { return $null }
    return $key.GetValue('')
}

function Test-OpenWith([string]$Extension) {
    $key = Get-Item -LiteralPath "HKLM:\SOFTWARE\Classes\$Extension\OpenWithProgids" -ErrorAction SilentlyContinue
    return ($null -ne $key -and $key.GetValueNames() -contains 'G134Office.Document')
}

function Run-Setup([string]$Type, [string]$Tasks, [string]$Name, [bool]$ExpectSuccess = $true, [string]$SetupPath = $installerPath) {
    $log = Join-Path $logDir "$Name.log"
    $arguments = @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-',
        '/LANG=english', "/TYPE=$Type", "/TASKS=$Tasks", ('/DIR="{0}"' -f $target),
        ('/LOG="{0}"' -f $log))
    $process = Start-Process -FilePath $SetupPath -ArgumentList $arguments -PassThru -Wait
    Write-Host "$Name setup exit code: $($process.ExitCode)"
    if ($ExpectSuccess -and $process.ExitCode -ne 0) { throw "$Name failed; see $log" }
    if (-not $ExpectSuccess -and $process.ExitCode -eq 0) { throw "$Name should have been rejected" }
}

function Run-Uninstall([string]$Name) {
    $uninstallers = @(Get-ChildItem -LiteralPath $target -Filter 'unins*.exe' -File)
    Assert-True ($uninstallers.Count -eq 1) 'Expected exactly one installed uninstaller'
    $log = Join-Path $logDir "$Name.log"
    $p = Start-Process -FilePath $uninstallers[0].FullName -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', ('/LOG="{0}"' -f $log)) -PassThru -Wait
    Assert-True ($p.ExitCode -eq 0) "Uninstall failed: $($p.ExitCode)"
    Assert-True (-not (Test-Path -LiteralPath $uninstallKey)) 'Uninstall registration was not removed'
}

Assert-True (-not (Test-Path -LiteralPath $uninstallKey)) 'A G134Office installation already exists. Use a disposable runner.'
Assert-True (-not (Test-Path -LiteralPath $target)) 'Smoke-test target already exists.'
New-Item -ItemType Directory -Path $logDir -Force | Out-Null
$docxDefault = Get-DefaultAssociation '.docx'
$pdfDefault = Get-DefaultAssociation '.pdf'
$txtDefault = Get-DefaultAssociation '.txt'

try {
    Run-Setup 'full' 'desktopicon,formats\wordopenxml,formats\text' 'full-install'
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134Office.exe')) 'Full executable missing'
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134OfficeUpdater.exe')) 'Updater missing in Full'
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'runtime\lib\modules')) 'Bundled Java runtime missing'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'G134OfficeLite.exe'))) 'Lite was unexpectedly installed'
    Assert-True (Test-Path -LiteralPath $desktopLink) 'Requested desktop shortcut missing'
    Assert-True (Test-OpenWith '.docx') 'DOCX OpenWith entry was not registered'
    Assert-True (Test-OpenWith '.txt') 'TXT OpenWith entry was not registered'
    Assert-True ((Get-DefaultAssociation '.txt') -eq $txtDefault) 'TXT default handler changed'
    $expectedCommand = '"{0}" --open "%1"' -f (Join-Path $target 'G134Office.exe')
    foreach ($key in @('G134Office.Document', 'Applications\G134Office.exe')) {
        $command = (Get-Item -LiteralPath "HKLM:\SOFTWARE\Classes\$key\shell\open\command").GetValue('')
        Assert-True ($command -eq $expectedCommand) "Invalid shell command for $key"
    }
    Assert-True (-not (Test-OpenWith '.pdf')) 'Unselected PDF format was registered'
    Assert-True ((Get-DefaultAssociation '.docx') -eq $docxDefault) 'DOCX default handler changed'

    # Switching editions in place must fail without damaging the existing install.
    Run-Setup 'lite' '' 'blocked-edition-switch' $false
    Run-Setup 'lite' '' 'blocked-standalone-lite-over-full' $false $litePath
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134Office.exe')) 'Full install was damaged'

    # Temporarily simulate a more recent installed version to exercise the guard.
    $actualVersion = (Get-ItemProperty -LiteralPath $uninstallKey).DisplayVersion
    try {
        Set-ItemProperty -LiteralPath $uninstallKey -Name DisplayVersion -Value '9999.0.0'
        Run-Setup 'full' 'formats\pdf' 'blocked-downgrade' $false
    } finally {
        Set-ItemProperty -LiteralPath $uninstallKey -Name DisplayVersion -Value $actualVersion
    }

    $keep = Join-Path $target 'user-document.txt'
    Set-Content -LiteralPath $keep -Value 'Do not delete'
    Run-Setup 'full' 'formats\pdf' 'full-reinstall'
    Assert-True (Test-Path -LiteralPath $keep) 'Reinstall deleted user content'
    Assert-True (-not (Test-OpenWith '.docx')) 'Deselected DOCX association remained'
    Assert-True (-not (Test-OpenWith '.txt')) 'Deselected TXT association remained'
    Assert-True (Test-OpenWith '.pdf') 'Newly selected PDF association missing'
    Assert-True (-not (Test-Path -LiteralPath $desktopLink)) 'Deselected shortcut remained'
    Assert-True ((Get-DefaultAssociation '.pdf') -eq $pdfDefault) 'PDF default handler changed'

    Run-Uninstall 'full-uninstall'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'G134Office.exe'))) 'Full executable remained'
    Assert-True (-not (Test-OpenWith '.pdf')) 'PDF OpenWith entry remained after uninstall'
    Assert-True (-not (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Classes\Applications\G134Office.exe')) 'Application command remained after uninstall'
    Assert-True ((Get-DefaultAssociation '.txt') -eq $txtDefault) 'TXT default changed after uninstall'
    Assert-True ((Get-DefaultAssociation '.docx') -eq $docxDefault) 'DOCX default changed after uninstall'
    Assert-True ((Get-DefaultAssociation '.pdf') -eq $pdfDefault) 'PDF default changed after uninstall'
    Assert-True (Test-Path -LiteralPath $keep) 'Uninstall deleted user content'
    Remove-Item -LiteralPath $keep
    # A separate path avoids racing delayed self-deletion of the uninstaller.
    $target = Join-Path $root 'lite'
    Run-Setup 'lite' '' 'lite-install'
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134OfficeLite.exe')) 'Lite executable missing'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'G134Office.exe'))) 'Full executable was unexpectedly installed'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'runtime'))) 'Lite unexpectedly includes Java runtime'
    Assert-True (-not (Test-OpenWith '.docx')) 'Lite unexpectedly added DOCX association'
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134OfficeUpdater.exe')) 'Updater missing in Lite'
    Run-Setup 'lite' '' 'standalone-lite-upgrade' $true $litePath
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134OfficeLite.exe')) 'Standalone Lite failed to update bundled Lite'
    Run-Uninstall 'lite-uninstall'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'G134OfficeLite.exe'))) 'Lite executable remained'
    $target = Join-Path $root 'standalone-lite'
    Run-Setup 'lite' '' 'standalone-lite-install' $true $litePath
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134OfficeLite.exe')) 'Standalone Lite executable missing'
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'G134OfficeUpdater.exe')) 'Standalone Lite updater missing'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $target 'runtime'))) 'Standalone Lite contains Java'
    Run-Uninstall 'standalone-lite-uninstall'
    Assert-True ((Get-Item -LiteralPath $litePath).Length -lt 25MB) 'Standalone Lite installer is too large'
    Write-Host 'Installer smoke tests passed.'
} finally {
    # Never recursively delete the installation directory. The ephemeral runner
    # will be discarded, and the logs are available even if a test fails.
    if (Test-Path -LiteralPath $uninstallKey) {
        Write-Warning 'Installation remains on this disposable runner after failure.'
    }
}
