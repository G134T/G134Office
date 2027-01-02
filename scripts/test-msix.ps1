# Smoke test of the two DEV MSIX packages on a disposable GitHub-hosted Windows runner.
# The temporary self-signed key is never exported or used for distribution.
[CmdletBinding()]
param([string]$PackageDirectory = 'build/msix/dev')
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($env:GITHUB_ACTIONS -ne 'true' -or [string]::IsNullOrWhiteSpace($env:RUNNER_TEMP)) { throw 'Run this test only on a disposable GitHub Actions Windows runner.' }
$repo = Split-Path -Parent $PSScriptRoot
$version = (Get-Content -LiteralPath (Join-Path $repo 'version.txt') -Raw).Trim() + '.0'
$root = Join-Path $env:RUNNER_TEMP ('g134-msix-test-' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $root
$subject = 'CN=G134Office MSIX Development Test'
$certificate = $null
$installed = @()
$processes = @()
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Assert-True([bool]$Condition,[string]$Text) { if (-not $Condition) { throw $Text } }
function Get-SignTool {
    $sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    foreach ($dir in @(Get-ChildItem -LiteralPath $sdk -Directory | Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } | Sort-Object { [version]$_.Name } -Descending)) {
        $tool = Join-Path $dir.FullName 'x64\signtool.exe'
        if (Test-Path -LiteralPath $tool -PathType Leaf) { return $tool }
    }
    throw 'Windows SDK signtool.exe not found.'
}

function Test-Archive([string]$Source, [string]$Edition) {
    $archive = [IO.Compression.ZipFile]::OpenRead($Source)
    try {
        $names = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\','/') })
        $exe = if ($Edition -eq 'Full') { 'G134Office.exe' } else { 'G134OfficeLite.exe' }
        foreach ($entry in @('AppxManifest.xml','AppxBlockMap.xml','[Content_Types].xml','Assets/StoreLogo.png','Assets/Square44x44Logo.png','Assets/Square150x150Logo.png','store-channel.marker','LICENSE','NOTICE',$exe)) {
            Assert-True ($names -ccontains $entry) "${Edition}: missing $entry"
        }
        Assert-True (-not ($names -match '(^|/)G134OfficeUpdater\.exe$')) 'Updater leaked into the MSIX.'
        Assert-True (-not ($names -contains 'AppxSignature.p7x')) 'Expected unmodified unsigned development package.'
        if ($Edition -eq 'Full') { Assert-True ($names -contains 'runtime/lib/modules') 'Full is missing the bundled runtime.' }
        else {
            Assert-True (-not ($names -match '^runtime/|\.jar$')) 'Lite unexpectedly includes Java.'
            Assert-True ((Get-Item -LiteralPath $Source).Length -lt 25MB) 'Lite MSIX exceeds 25 MiB.'
        }
        $reader = [IO.StreamReader]::new($archive.GetEntry('AppxManifest.xml').Open())
        try { [xml]$manifest = $reader.ReadToEnd() } finally { $reader.Dispose() }
        $ns = New-Object System.Xml.XmlNamespaceManager($manifest.NameTable)
        $ns.AddNamespace('m','http://schemas.microsoft.com/appx/manifest/foundation/windows10')
        $ns.AddNamespace('uap','http://schemas.microsoft.com/appx/manifest/uap/windows10')
        $ns.AddNamespace('rescap','http://schemas.microsoft.com/appx/manifest/foundation/windows10/restrictedcapabilities')
        $id = $manifest.SelectSingleNode('/m:Package/m:Identity',$ns)
        $app = $manifest.SelectSingleNode('/m:Package/m:Applications/m:Application',$ns)
        Assert-True ($id.GetAttribute('Name') -eq "G134Office.$Edition.Development") 'Wrong or unsafe test identity.'
        Assert-True ($id.GetAttribute('Publisher') -eq $subject) 'Wrong or unsafe test publisher.'
        Assert-True ($id.GetAttribute('Version') -eq $version) 'Wrong MSIX version.'
        Assert-True ($id.GetAttribute('ProcessorArchitecture') -eq 'x64') 'Wrong architecture.'
        Assert-True ($app.GetAttribute('Executable') -eq $exe -and $app.GetAttribute('EntryPoint') -eq 'Windows.FullTrustApplication') 'Wrong entry point.'
        Assert-True ($null -ne $manifest.SelectSingleNode('/m:Package/m:Capabilities/rescap:Capability[@Name="runFullTrust"]',$ns)) 'Missing runFullTrust.'
        Assert-True ($null -ne $app.SelectSingleNode('m:Extensions/uap:Extension/uap:FileTypeAssociation/uap:SupportedFileTypes/uap:FileType[text()=".txt"]',$ns)) 'Missing .txt association.'
        Write-Host "$Edition archive identity, version, associations, assets and payload passed."
    } finally { $archive.Dispose() }
}


# MSIX redirects writes in LocalAppData into the package's LocalCache. In some
# runner sessions the app window is not on PowerShell's desktop, so use the
# application's existing open-success evidence as the mandatory assertion.
function Get-OpenEvidenceFiles([string]$Edition,[string]$Family,[uint32]$ProcessId) {
    $data = Join-Path $env:LOCALAPPDATA 'G134Office'
    $packageData = Join-Path $env:LOCALAPPDATA "Packages\$Family"
    $filter = if ($Edition -eq 'Full') { "startup-$ProcessId-*.log" } else { 'lite-recent.txt' }
    foreach ($directory in @($data,$packageData)) {
        if (Test-Path -LiteralPath $directory -PathType Container) {
            Get-ChildItem -LiteralPath $directory -Filter $filter -File -Recurse -ErrorAction SilentlyContinue
        }
    }
}

function Test-DocumentOpened([string]$Edition,[string]$Family,[uint32]$ProcessId,[string]$File) {
    foreach ($evidence in @(Get-OpenEvidenceFiles $Edition $Family $ProcessId)) {
        $lines = @(Get-Content -LiteralPath $evidence.FullName -Encoding UTF8 -ErrorAction SilentlyContinue)
        $expected = if ($Edition -eq 'Full') { "Document opened: $File" } else { $File }
        if ($lines -contains $expected) {
            if ($Edition -eq 'Full' -and -not ($lines -contains 'Main window ready')) { continue }
            Write-Host "$Edition open-success evidence: $($evidence.FullName)"
            return $true
        }
    }
    return $false
}

# Activate using the package AUMID, not by executing the uninstalled payload.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class G134MsixActivation {
    [ComImport, Guid("45BA127D-10A8-46EA-8AB7-56EA9078943C")]
    private class ApplicationActivationManager { }
    [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("2E941141-7F97-4756-BA1D-9DECDE894A3D")]
    private interface IApplicationActivationManager {
        [PreserveSig] int ActivateApplication([MarshalAs(UnmanagedType.LPWStr)] string aumid,
            [MarshalAs(UnmanagedType.LPWStr)] string arguments, uint options, out uint pid);
    }
    public static uint Activate(string aumid, string arguments) {
        var manager = (IApplicationActivationManager)new ApplicationActivationManager();
        try {
            uint pid;
            Marshal.ThrowExceptionForHR(manager.ActivateApplication(aumid, arguments, 0, out pid));
            return pid;
        } finally { Marshal.ReleaseComObject(manager); }
    }
}
'@

try {
    foreach ($edition in @('Full','Lite')) {
        if (Get-AppxPackage -Name "G134Office.$edition.Development") { throw 'Test identity already installed; refusing to alter existing installation.' }
        $source = (Resolve-Path -LiteralPath (Join-Path $PackageDirectory "G134Office-$edition-$version-x64-dev-test.msix")).Path
        Test-Archive $source $edition
    }
    $certificate = New-SelfSignedCertificate -Type CodeSigningCert -Subject $subject -KeyAlgorithm RSA -KeyLength 2048 -HashAlgorithm SHA256 -KeyExportPolicy NonExportable -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddDays(1)
    $cer = Join-Path $root 'temporary.cer'
    $null = Export-Certificate -Cert $certificate -FilePath $cer
    $null = Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople'
    $signtool = Get-SignTool
    foreach ($edition in @('Full','Lite')) {
        $source = (Resolve-Path -LiteralPath (Join-Path $PackageDirectory "G134Office-$edition-$version-x64-dev-test.msix")).Path
        $signed = Join-Path $root "$edition-test-signed.msix"
        Copy-Item -LiteralPath $source -Destination $signed
        & $signtool sign /fd SHA256 /s My /sha1 $certificate.Thumbprint $signed
        if ($LASTEXITCODE -ne 0) { throw "Test signing failed for $edition." }
        Add-AppxPackage -Path $signed -ErrorAction Stop
        $package = Get-AppxPackage -Name "G134Office.$edition.Development"
        Assert-True ($null -ne $package -and $package.Version.ToString() -eq $version) "Package registration failed for $edition."
        $installed += $package.PackageFullName
        $app = if ($edition -eq 'Full') { 'G134Office.exe' } else { 'G134OfficeLite.exe' }
        Assert-True (Test-Path -LiteralPath (Join-Path $package.InstallLocation $app)) 'Installed app payload is missing.'
        Write-Host "$edition installed: $($package.PackageFullName)"
    }
    # Both products must be installed side by side, with separate identities.
    Assert-True ($installed.Count -eq 2) 'Expected two independently registered editions.'
    $failures = @()
    foreach ($edition in @('Full','Lite')) {
        $editionProcesses = @()
        $package = Get-AppxPackage -Name "G134Office.$edition.Development"
        $file = Join-Path $root ("G134Office $edition " + [char]0x0442 + [char]0x0435 + [char]0x0441 + [char]0x0442 + '.txt')
        [IO.File]::WriteAllText($file, 'MSIX package activation test', [Text.UTF8Encoding]::new($false))
        try {
            $processId = [G134MsixActivation]::Activate("$($package.PackageFamilyName)!App", ('"{0}"' -f $file))
            $editionProcesses += $processId
            $processes += $processId
            $expectedTitle = [IO.Path]::GetFileName($file)
            $expectedProcess = if ($edition -eq 'Full') { 'G134Office' } else { 'G134OfficeLite' }
            $expectedImage = Join-Path $package.InstallLocation ($expectedProcess + '.exe')
            $deadline = (Get-Date).AddSeconds(90)
            $opened = $false
            $process = $null
            Write-Host "Activated ${edition}: PID=$processId; runner session=$((Get-Process -Id $PID).SessionId); interactive=$([Environment]::UserInteractive)"
            do {
                # jpackage's Windows launcher can start a second copy of its own
                # executable, holding the first process alive with no main window.
                # Follow only its own child with the exact installed image path.
                if ($edition -eq 'Full') {
                    $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId = $processId" -ErrorAction SilentlyContinue)
                    foreach ($child in $children) {
                        if ($child.ExecutablePath -eq $expectedImage -and $editionProcesses -notcontains $child.ProcessId) {
                            $editionProcesses += $child.ProcessId
                            $processes += $child.ProcessId
                            Write-Host "Found packaged JVM launcher child: $($child.ProcessId)"
                        }
                    }
                }
                foreach ($candidateId in $editionProcesses) {
                    $candidate = Get-Process -Id $candidateId -ErrorAction SilentlyContinue
                    if ($null -eq $candidate) { continue }
                    $candidate.Refresh()
                    Assert-True ($candidate.ProcessName -eq $expectedProcess -and $candidate.Path -eq $expectedImage) "Unexpected activated process: $($candidate.Path)"
                    if (Test-DocumentOpened $edition $package.PackageFamilyName $candidateId $file) {
                        $process = $candidate
                        $opened = $true
                        break
                    }
                }
                if ($opened) { break }
                Start-Sleep -Seconds 2
            } while ((Get-Date) -lt $deadline)
            if (-not $opened) {
                foreach ($candidateId in $editionProcesses) {
                    $candidate = Get-Process -Id $candidateId -ErrorAction SilentlyContinue
                    if ($null -ne $candidate) { Write-Host "PID=$candidateId; app session=$($candidate.SessionId); image=$($candidate.Path); title=$($candidate.MainWindowTitle)" }
                    foreach ($evidence in @(Get-OpenEvidenceFiles $edition $package.PackageFamilyName $candidateId)) {
                        Write-Host "Diagnostic: $($evidence.FullName)"
                        Get-Content -LiteralPath $evidence.FullName -Encoding UTF8 -Tail 80 -ErrorAction SilentlyContinue | Write-Host
                    }
                }
                throw "$edition did not confirm opening the test document after package activation."
            }
            if ($process.MainWindowTitle -and $process.MainWindowTitle.Contains($expectedTitle)) {
                Write-Host "$edition window title also confirmed."
            } else {
                Write-Warning "$edition title not visible to runner; manual interactive UI verification required."
            }
            Write-Host "$edition packaged activation and text file opening passed."
            $closing = $process.CloseMainWindow()
            if ($closing) { $null = $process.WaitForExit(10000) }
        } catch {
            $failures += "$edition - $($_.Exception.Message)"
            Write-Warning $failures[-1]
        } finally {
            foreach ($candidateId in $editionProcesses) { Stop-Process -Id $candidateId -Force -ErrorAction SilentlyContinue }
        }
    }
    foreach ($fullName in $installed) { Remove-AppxPackage -Package $fullName -ErrorAction Stop }
    foreach ($edition in @('Full','Lite')) { Assert-True ($null -eq (Get-AppxPackage -Name "G134Office.$edition.Development")) "Uninstall failed for $edition." }
    Write-Host 'Both MSIX packages uninstalled.'
    if ($failures.Count -gt 0) { throw ('Packaged activation checks failed: ' + ($failures -join '; ')) }
    Write-Host 'Both MSIX packages passed registration, independent installation, activation, opening a text file and uninstallation.'
} finally {
    foreach ($processId in $processes) { Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue }
    foreach ($fullName in $installed) { Remove-AppxPackage -Package $fullName -ErrorAction SilentlyContinue }
    if ($null -ne $certificate) {
        Remove-Item -LiteralPath "Cert:\LocalMachine\TrustedPeople\$($certificate.Thumbprint)" -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath "Cert:\CurrentUser\My\$($certificate.Thumbprint)" -DeleteKey -ErrorAction SilentlyContinue
    }
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
