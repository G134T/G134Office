# Windows SDK MakeAppx packaging. Dev packages use a visibly separate test identity.
# Store packages require the exact non-secret Product identity from Partner Center.
[CmdletBinding()]
param(
    [ValidateSet('Dev', 'Store')][string]$Mode = 'Dev',
    [string]$IdentityFile,
    [string]$OutputDirectory = 'build/msix'
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repo = Split-Path -Parent $PSScriptRoot
$version = (Get-Content -LiteralPath (Join-Path $repo 'version.txt') -Raw).Trim()
if ($version -notmatch '^[1-9]\d*\.\d+\.\d+$' -or @($version.Split('.') | Where-Object { [long]$_ -gt 65535 }).Count -ne 0) {
    throw 'version.txt must be a Store-compatible major.minor.patch version (1..65535 major, 0..65535 minor/build).'
}
$packageVersion = "$version.0"
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-SdkTool([string]$FileName) {
    $sdk = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    $candidates = @(Get-ChildItem -LiteralPath $sdk -Directory | Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } | Sort-Object { [version]$_.Name } -Descending)
    foreach ($candidate in $candidates) {
        $tool = Join-Path $candidate.FullName "x64\$FileName"
        if (Test-Path -LiteralPath $tool -PathType Leaf) { return $tool }
    }
    throw "Windows SDK $FileName not found. Install the Windows 10/11 SDK."
}

function Assert-Identity($Id, [string]$Edition) {
    foreach ($key in @('Name', 'Publisher', 'PublisherDisplayName', 'DisplayName')) {
        if ($null -eq $Id.PSObject.Properties[$key]) { throw "$Edition identity is missing $key." }
        $value = $Id.$key
        if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or $value -ne $value.Trim() -or $value -match '^PASTE_|[\r\n]') {
            throw "$Edition identity $key must be copied exactly from Partner Center."
        }
    }
    if ($Id.Name -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]{2,49}$' -or $Id.Name.EndsWith('.')) { throw "$Edition package Name is invalid." }
    try { $null = [System.Security.Cryptography.X509Certificates.X500DistinguishedName]::new($Id.Publisher) }
    catch { throw "$Edition Publisher is not a valid distinguished name." }
    if ($Id.Publisher -notmatch 'CN=' -or $Id.Publisher -match 'OID\.2\.25\.311729368913984317654407730594956997722') { throw "$Edition Publisher is not a Store signing identity." }
    if ($Mode -eq 'Store' -and ($Id.Name -like '*.Development' -or $Id.Publisher -eq 'CN=G134Office MSIX Development Test')) { throw 'Development identities must never be submitted to the Store.' }
}

if ($Mode -eq 'Store') {
    if ([string]::IsNullOrWhiteSpace($IdentityFile)) { throw 'Store mode requires -IdentityFile with actual Full and Lite Partner Center values.' }
    $identities = Get-Content -LiteralPath $IdentityFile -Raw | ConvertFrom-Json
    if ($null -eq $identities.PSObject.Properties['Full'] -or $null -eq $identities.PSObject.Properties['Lite']) { throw 'Identity JSON must contain Full and Lite objects.' }
} else {
    if ($IdentityFile) { throw 'Dev mode does not accept a production identity file.' }
    $identities = [pscustomobject]@{
        Full = [pscustomobject]@{ Name='G134Office.Full.Development'; Publisher='CN=G134Office MSIX Development Test'; PublisherDisplayName='G134Office Development Test'; DisplayName='G134Office Full (Development Test)' }
        Lite = [pscustomobject]@{ Name='G134Office.Lite.Development'; Publisher='CN=G134Office MSIX Development Test'; PublisherDisplayName='G134Office Development Test'; DisplayName='G134Office Lite (Development Test)' }
    }
}
Assert-Identity $identities.Full 'Full'
Assert-Identity $identities.Lite 'Lite'
if ($identities.Full.Name -eq $identities.Lite.Name -or $identities.Full.DisplayName -eq $identities.Lite.DisplayName) { throw 'Full and Lite must use two distinct Store identities and names.' }

if (-not [IO.Path]::IsPathRooted($OutputDirectory)) { $OutputDirectory = Join-Path $repo $OutputDirectory }
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
$null = New-Item -ItemType Directory -Force -Path $OutputDirectory
$makeAppx = Get-SdkTool 'MakeAppx.exe'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.IO.Compression.FileSystem

function New-Logo([string]$Destination, [int]$Size) {
    # Convert the project's existing icon, keeping its alpha channel and proportions.
    $icon = [System.Drawing.Icon]::new((Join-Path $repo 'g134.ico'))
    $source = $icon.ToBitmap()
    $bitmap = [System.Drawing.Bitmap]::new($Size, $Size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $g.Clear([System.Drawing.Color]::Transparent)
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $margin = [int][Math]::Round($Size * 0.06)
        $g.DrawImage($source, [System.Drawing.Rectangle]::new($margin,$margin,$Size-2*$margin,$Size-2*$margin))
        $bitmap.Save($Destination, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally { $g.Dispose(); $bitmap.Dispose(); $source.Dispose(); $icon.Dispose() }
}

function Assert-StoreFullPayload([string]$Path) {
    foreach ($item in @('G134Office.exe','runtime\lib\modules','app')) {
        if (-not (Test-Path -LiteralPath (Join-Path $Path $item))) { throw "Store Full payload missing $item. Run gradlew -PstoreBuild=true release first." }
    }
    $jars = @(Get-ChildItem -LiteralPath (Join-Path $Path 'app') -Filter 'G134Office-*.jar' -File)
    if ($jars.Count -ne 1) { throw 'Expected exactly one G134Office application JAR.' }
    $zip = [IO.Compression.ZipFile]::OpenRead($jars[0].FullName)
    try {
        if ($null -eq $zip.GetEntry('META-INF/g134office-store')) { throw 'Full image was built for the classic channel, not Store. Rebuild with -PstoreBuild=true.' }
        # The production Store variant has a no-op implementation, with no browser database/decryption classes.
        $external = @($zip.Entries | Where-Object { $_.FullName -like 'org/example/fanfic/FicbookBrowserAuth$*' })
        if ($external.Count -ne 0) { throw 'Store Full JAR unexpectedly contains external browser import implementation classes.' }
    } finally { $zip.Dispose() }
}

function New-Package([string]$Edition, $Id) {
    $stage = Join-Path ([IO.Path]::GetTempPath()) ('G134Office-msix-' + [guid]::NewGuid().ToString('N'))
    $null = New-Item -ItemType Directory -Path $stage
    try {
        if ($Edition -eq 'Full') {
            $source = Join-Path $repo 'build/package/G134Office'
            Assert-StoreFullPayload $source
            Get-ChildItem -LiteralPath $source -Force | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $stage -Recurse -Force }
            $exe = 'G134Office.exe'
            $description = 'G134Office Full document and PDF editor'
            $extensions = @('.docx','.docm','.dotx','.doc','.dot','.odt','.ott','.rtf','.html','.htm','.pdf','.fb2','.epub','.txt','.md')
        } else {
            $source = Join-Path $repo 'cpp/build/Release/G134OfficeLite.exe'
            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw 'Build the native Lite editor using cpp/build-lite.ps1 first.' }
            $exe = 'G134OfficeLite.exe'
            if ((Get-Item -LiteralPath $source).VersionInfo.ProductVersion -ne $version) { throw 'Lite payload version does not match version.txt; rebuild Lite.' }
            Copy-Item -LiteralPath $source -Destination (Join-Path $stage $exe)
            $description = 'G134Office Lite text editor'
            $extensions = @('.txt','.md')
        }
        if (@(Get-ChildItem -LiteralPath $stage -Recurse -File -Filter 'G134OfficeUpdater.exe').Count -ne 0) { throw 'Store package must not include the standalone updater.' }
        [IO.File]::WriteAllText((Join-Path $stage 'store-channel.marker'), "Microsoft Store`n", $utf8)
        foreach ($notice in @('LICENSE','NOTICE')) { Copy-Item -LiteralPath (Join-Path $repo $notice) -Destination (Join-Path $stage $notice) -Force }
        $assets = Join-Path $stage 'Assets'
        $null = New-Item -ItemType Directory -Path $assets
        New-Logo (Join-Path $assets 'StoreLogo.png') 50
        New-Logo (Join-Path $assets 'Square44x44Logo.png') 44
        New-Logo (Join-Path $assets 'Square150x150Logo.png') 150

        [xml]$manifest = Get-Content -LiteralPath (Join-Path $repo 'store/AppxManifest.xml') -Raw
        $ns = New-Object System.Xml.XmlNamespaceManager($manifest.NameTable)
        $ns.AddNamespace('m', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')
        $ns.AddNamespace('uap', 'http://schemas.microsoft.com/appx/manifest/uap/windows10')
        $identity = $manifest.SelectSingleNode('/m:Package/m:Identity', $ns)
        $identity.SetAttribute('Name', $Id.Name)
        $identity.SetAttribute('Publisher', $Id.Publisher)
        $identity.SetAttribute('Version', $packageVersion)
        $manifest.SelectSingleNode('/m:Package/m:Properties/m:DisplayName', $ns).InnerText = $Id.DisplayName
        $manifest.SelectSingleNode('/m:Package/m:Properties/m:PublisherDisplayName', $ns).InnerText = $Id.PublisherDisplayName
        $manifest.SelectSingleNode('/m:Package/m:Properties/m:Description', $ns).InnerText = $description
        $app = $manifest.SelectSingleNode('/m:Package/m:Applications/m:Application', $ns)
        $app.SetAttribute('Executable', $exe)
        $visual = $app.SelectSingleNode('uap:VisualElements', $ns)
        $visual.SetAttribute('DisplayName', $Id.DisplayName)
        $visual.SetAttribute('Description', $description)
        $assoc = $app.SelectSingleNode('m:Extensions/uap:Extension/uap:FileTypeAssociation', $ns)
        $assoc.SetAttribute('Name', ('g134office-' + $Edition.ToLowerInvariant() + '-documents'))
        $assoc.SelectSingleNode('uap:DisplayName', $ns).InnerText = "$($Id.DisplayName) documents"
        $types = $assoc.SelectSingleNode('uap:SupportedFileTypes', $ns)
        $types.RemoveAll()
        foreach ($extension in $extensions) {
            $node = $manifest.CreateElement('uap', 'FileType', 'http://schemas.microsoft.com/appx/manifest/uap/windows10')
            $node.InnerText = $extension
            $null = $types.AppendChild($node)
        }
        $manifest.Save((Join-Path $stage 'AppxManifest.xml'))
        $flavor = if ($Mode -eq 'Store') { 'store' } else { 'dev-test' }
        $target = Join-Path $OutputDirectory "G134Office-$Edition-$packageVersion-x64-$flavor.msix"
        # MakeAppx validates the manifest and package structure. Never suppress validation.
        & $makeAppx pack /d $stage /p $target /o
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $target -PathType Leaf)) { throw "MakeAppx failed for $Edition (exit code $LASTEXITCODE)." }
        Write-Host "Built: $target"
        Get-FileHash -LiteralPath $target -Algorithm SHA256 | Format-List | Out-Host
    } finally { Remove-Item -LiteralPath $stage -Recurse -Force }
}

New-Package 'Full' $identities.Full
New-Package 'Lite' $identities.Lite
