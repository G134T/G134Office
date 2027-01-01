$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$inputDir = Join-Path $root 'build\installer-input'
New-Item -ItemType Directory -Force -Path $inputDir | Out-Null
$version = (Get-Content -LiteralPath (Join-Path $root 'version.txt') -Raw).Trim()
if ($version -notmatch '^\d{1,5}\.\d{1,5}\.\d{1,5}$') { throw "Invalid release version: $version" }
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $csc)) { throw '.NET Framework C# compiler not found.' }
$versionSource = Join-Path $inputDir 'Version.cs'
@"
using System.Reflection;
[assembly: AssemblyTitle("G134Office Updater")]
[assembly: AssemblyVersion("$version.0")]
[assembly: AssemblyFileVersion("$version.0")]
[assembly: AssemblyInformationalVersion("$version")]
internal static class BuildVersion { internal const string Value = "$version"; }
"@ | Set-Content -LiteralPath $versionSource -Encoding UTF8
$core = Join-Path $root 'installer\updater\UpdateService.cs'
$ui = Join-Path $root 'installer\updater\Program.cs'
$tests = Join-Path $root 'installer\updater\Tests.cs'
$exe = Join-Path $inputDir 'G134OfficeUpdater.exe'
$testExe = Join-Path $inputDir 'updater-tests.exe'
$common = @('/nologo', '/optimize+', '/utf8output', '/codepage:65001', '/reference:System.Net.Http.dll', '/reference:System.Web.Extensions.dll')
& $csc @common /target:winexe "/out:$exe" "/win32icon:$(Join-Path $root 'g134.ico')" /reference:System.Windows.Forms.dll /reference:System.Drawing.dll $core $ui $versionSource
if ($LASTEXITCODE -ne 0) { throw 'Updater compilation failed.' }
& $csc @common /target:exe "/out:$testExe" $core $tests $versionSource
if ($LASTEXITCODE -ne 0) { throw 'Updater tests compilation failed.' }
& $testExe
if ($LASTEXITCODE -ne 0) { throw 'Updater tests failed.' }
