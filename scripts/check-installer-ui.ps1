# Captures the real wizard when an interactive Windows desktop is available.
# Does not change the system DPI or click Install. Run only on a disposable VM.
param([Parameter(Mandatory=$true)][string]$Installer,
      [Parameter(Mandatory=$true)][string]$OutputDir)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
if (-not [Environment]::UserInteractive) { throw 'No interactive Windows desktop; manual visual verification is required.' }
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class WizardCapture {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
'@
function Find-Wizard($pidBefore) {
    for ($i=0; $i -lt 40; $i++) {
        $p = Get-Process -ErrorAction SilentlyContinue | Where-Object {
            $_.Id -notin $pidBefore -and $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -match 'G134Office'
        } | Select-Object -First 1
        if ($p) { return $p }
        Start-Sleep -Milliseconds 500
    }
    throw 'The wizard window did not appear on the interactive desktop.'
}
function Snapshot($process, [string]$name) {
    $rect = New-Object WizardCapture+RECT
    $handle = $process.MainWindowHandle
    if (-not [WizardCapture]::GetWindowRect($handle,[ref]$rect)) { throw 'Cannot get wizard rectangle.' }
    $width = $rect.Right-$rect.Left; $height=$rect.Bottom-$rect.Top
    if ($width -lt 200 -or $height -lt 200) { throw "Invalid wizard size: $width x $height" }
    $bitmap = New-Object System.Drawing.Bitmap($width,$height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $dc = $graphics.GetHdc()
        try { $ok = [WizardCapture]::PrintWindow($handle,$dc,2) }
        finally { $graphics.ReleaseHdc($dc) }
        if (-not $ok) {
            [WizardCapture]::SetForegroundWindow($handle) | Out-Null
            Start-Sleep -Milliseconds 200
            $graphics.CopyFromScreen($rect.Left,$rect.Top,0,0,$bitmap.Size)
        }
        $colors = @{}
        for ($x=0; $x -lt $width; $x+=16) {
            for ($y=0; $y -lt $height; $y+=16) {
                $colors[$bitmap.GetPixel($x,$y).ToArgb()] = $true
            }
        }
        if ($colors.Count -lt 8) { throw 'Wizard capture is blank or not usable.' }
        $dpi = [WizardCapture]::GetDpiForWindow($handle)
        $bitmap.Save((Join-Path $OutputDir "$name-dpi$dpi.png"),[System.Drawing.Imaging.ImageFormat]::Png)
        Write-Host "$name : $width x $height at DPI $dpi"
    } finally { $graphics.Dispose(); $bitmap.Dispose() }
}
function Find-Control($process,[string]$pattern,[System.Windows.Automation.ControlType]$type) {
    $window = [System.Windows.Automation.AutomationElement]::FromHandle($process.MainWindowHandle)
    $condition = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty,$type)
    $items = $window.FindAll([System.Windows.Automation.TreeScope]::Descendants,$condition)
    foreach ($item in $items) {
        if ($item.Current.Name -match $pattern -and $item.Current.IsEnabled) { return $item }
    }
    return $null
}
function Invoke-Control($item) {
    if ($null -eq $item) { return $false }
    $p = $null
    if ($item.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern,[ref]$p)) { $p.Invoke(); return $true }
    if ($item.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern,[ref]$p)) { $p.Select(); return $true }
    if ($item.TryGetCurrentPattern([System.Windows.Automation.LegacyIAccessiblePattern]::Pattern,[ref]$p)) { $p.DoDefaultAction(); return $true }
    return $false
}
$personalize = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
if (-not (Test-Path -LiteralPath $personalize)) { New-Item -Path $personalize -Force | Out-Null }
$old = (Get-ItemProperty -LiteralPath $personalize -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme
$issues = @()
try {
    foreach ($mode in @('light','dark')) {
        New-ItemProperty -LiteralPath $personalize -Name AppsUseLightTheme -Value ([int]($mode -eq 'light')) -PropertyType DWord -Force | Out-Null
        foreach ($lang in @('english','russian')) {
            $before = @(Get-Process | Select-Object -ExpandProperty Id)
            $launcher = Start-Process -FilePath $Installer -ArgumentList @('/SP-',"/LANG=$lang",'/NORESTART') -PassThru
            $wizard = $null
            try {
                $wizard = Find-Wizard $before
                Snapshot $wizard "$mode-$lang-welcome"
                $next = Find-Control $wizard '^(Next|Далее)' ([System.Windows.Automation.ControlType]::Button)
                if (Invoke-Control $next) {
                    Start-Sleep -Milliseconds 500
                    Snapshot $wizard "$mode-$lang-license"
                    $accept = Find-Control $wizard '^(I accept|Я принимаю)' ([System.Windows.Automation.ControlType]::RadioButton)
                    if ((Invoke-Control $accept) -and (Invoke-Control (Find-Control $wizard '^(Next|Далее)' ([System.Windows.Automation.ControlType]::Button)))) {
                        Start-Sleep -Milliseconds 500
                        Snapshot $wizard "$mode-$lang-directory"
                        if (Invoke-Control (Find-Control $wizard '^(Next|Далее)' ([System.Windows.Automation.ControlType]::Button))) {
                            Start-Sleep -Milliseconds 500
                            Snapshot $wizard "$mode-$lang-components"
                        }
                    }
                }
            } catch {
                $issues += "$mode/$lang : $($_.Exception.Message)"
                Write-Warning $issues[-1]
            } finally {
                # This script never navigates past the component page.
                if ($wizard -and -not $wizard.HasExited) { Stop-Process -Id $wizard.Id -Force -ErrorAction SilentlyContinue }
                if (-not $launcher.HasExited) { Stop-Process -Id $launcher.Id -Force -ErrorAction SilentlyContinue }
            }
        }
    }
} finally {
    if ($null -eq $old) { Remove-ItemProperty -LiteralPath $personalize -Name AppsUseLightTheme -ErrorAction SilentlyContinue }
    else { Set-ItemProperty -LiteralPath $personalize -Name AppsUseLightTheme -Value $old }
}
if ($issues.Count) { $issues | Set-Content -LiteralPath (Join-Path $OutputDir 'capture-limitations.txt'); throw 'Some wizard captures failed.' }
