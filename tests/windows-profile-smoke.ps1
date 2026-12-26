# Native integration test. ONLY run in a disposable Windows account / CI runner.
$ErrorActionPreference = 'Stop'
if ($env:EUROZONE_ALLOW_OS_TESTS -ne '1') { throw 'Set EUROZONE_ALLOW_OS_TESTS=1 only in a disposable test account. This test changes user settings.' }
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$scriptPath = Join-Path $repoRoot 'eurozone.ps1'
$windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$regExe = Join-Path $env:SystemRoot 'System32\reg.exe'
# Use the long path. Windows PowerShell expands the 8.3 TEMP alias in startup commands.
$tempRoot = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('eurozone-native-test-' + [guid]::NewGuid().ToString('N'))
$configDir = Join-Path $tempRoot 'profile with spaces'
$installDir = Join-Path $tempRoot 'installed copy'
$backupFile = Join-Path $configDir 'profile.backup.reg'
$modeFile = Join-Path $configDir 'mode'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$international = 'HKCU:\Control Panel\International'
$nativeInternational = 'HKCU\Control Panel\International'
$hadRunEntry = $false
$originalRunEntry = $null
try {
    $originalRunEntry = Get-ItemPropertyValue -LiteralPath $runKey -Name eurozone -ErrorAction Stop
    $hadRunEntry = $true
} catch { }
New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
$originalSnapshot = Join-Path $tempRoot 'original.reg'
& $regExe export $nativeInternational $originalSnapshot /y | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Could not protect test account regional settings' }
$profiles = Import-Csv -LiteralPath (Join-Path $repoRoot 'eurozone-profiles.tsv') -Delimiter '|'
foreach ($profile in $profiles) { [void][Globalization.CultureInfo]::GetCultureInfo($profile.culture) }

function Get-NativeRegionState {
    $command = '$i=Get-ItemProperty -LiteralPath "HKCU:\Control Panel\International"; [pscustomobject]@{Culture=(Get-Culture).Name; CurrencyCode=[int][char]$i.sCurrency; Measure=[string]$i.iMeasure; Paper=[string]$i.iPaperSize; Weekday=[string]$i.iFirstDayOfWeek; Week=[string]$i.iFirstWeekOfYear; Time=[string]$i.sTimeFormat; ShortTime=[string]$i.sShortTime; Calendar=[string]$i.iCalendarType; Digits=[string]$i.iCurrDigits} | ConvertTo-Json -Compress'
    $raw = & $windowsPowerShell -NoProfile -Command $command
    if ($LASTEXITCODE -ne 0) { throw 'Could not read Windows regional settings' }
    return ($raw | ConvertFrom-Json)
}
function Invoke-Eurozone([string[]]$Arguments, [switch]$Installed) {
    $path = if ($Installed) { Join-Path $installDir 'eurozone.ps1' } else { $scriptPath }
    & $windowsPowerShell -NoProfile -ExecutionPolicy Bypass -File $path @Arguments --config-dir $configDir --install-dir $installDir
    if ($LASTEXITCODE -ne 0) { throw "eurozone.ps1 failed with exit code $LASTEXITCODE" }
}
function Assert-European($State, [string]$Culture) {
    if ($State.Culture -ne $Culture) { throw "Expected $Culture; got $($State.Culture)" }
    if ($State.CurrencyCode -ne 8364 -or $State.Digits -ne '2') { throw 'Expected euro with two fractional digits' }
    if ($State.Measure -ne '0') { throw "Expected metric (0, not US=1); got $($State.Measure)" }
    if ($State.Paper -ne '9') { throw 'Expected A4 paper (9)' }
    if ($State.Weekday -ne '0' -or $State.Week -ne '2') { throw 'Expected Monday and ISO first-week rule' }
    if ($State.Time -cne 'HH:mm:ss' -or $State.ShortTime -cne 'HH:mm') { throw 'Expected 24-hour clock patterns' }
    if ($State.Calendar -ne '1') { throw 'Expected Gregorian calendar' }
}
try {
    # Deliberately non-European custom values; restore must preserve them all.
    $baselineValues = @{iMeasure='1'; iPaperSize='1'; iFirstDayOfWeek='6'; iFirstWeekOfYear='0'; sTimeFormat='h:mm:ss tt'; sShortTime='h:mm tt'; iCurrDigits='3'}
    foreach ($name in $baselineValues.Keys) { New-ItemProperty -LiteralPath $international -Name $name -Value $baselineValues[$name] -PropertyType String -Force | Out-Null }
    $before = Get-NativeRegionState | ConvertTo-Json -Compress
    $languageBefore = (Get-WinUserLanguageList | ConvertTo-Json -Depth 5 -Compress)
    $timezoneBefore = (Get-TimeZone).Id

    Invoke-Eurozone @('--preview', 'DE')
    if (Test-Path $configDir) { throw 'Preview created config directory' }
    Invoke-Eurozone @('--setup')
    Assert-European (Get-NativeRegionState) 'en-IE'
    if (-not (Test-Path $backupFile)) { throw 'No regional backup' }
    $backupHash = (Get-FileHash $backupFile).Hash
    if (Test-Path $installDir) { throw 'Regional setup installed keyboard startup' }

    Invoke-Eurozone @('--profile', 'FR')
    Assert-European (Get-NativeRegionState) 'fr-FR'
    if ((Get-FileHash $backupFile).Hash -ne $backupHash) { throw 'Switch overwrote original backup' }
    if ((Get-WinUserLanguageList | ConvertTo-Json -Depth 5 -Compress) -ne $languageBefore -or (Get-TimeZone).Id -ne $timezoneBefore) { throw 'Language/input/timezone changed' }

    Invoke-Eurozone @('--restore-profile')
    if ((Get-NativeRegionState | ConvertTo-Json -Compress) -ne $before) { throw 'Restore did not return all regional values to the baseline' }
    if (Test-Path $backupFile) { throw 'Successful restore kept consumed backup' }

    Invoke-Eurozone @('4')
    if (Test-Path $installDir) { throw 'Quit installed startup' }
    $uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Eurozone'
    $shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Eurozone.lnk'
    if ((Test-Path $shortcut) -or (Test-Path $uninstallKey) -or $hadRunEntry) {
        throw 'Use a disposable account without an existing Eurozone install'
    }
    $exe = Join-Path $installDir 'Eurozone.exe'
    function Run-App([string]$Action, [int]$Expected = 0) {
        $p = [Diagnostics.Process]::Start($exe, $Action)
        if (-not $p.WaitForExit(15000)) { throw "Timeout waiting for $Action" }
        if ($p.ExitCode -ne $Expected) { throw "Unexpected $Action exit code $($p.ExitCode): $(Get-Content (Join-Path $configDir 'hook.log') -ErrorAction SilentlyContinue)" }
    }
    function Wait-Active {
        for ($i = 0; $i -lt 20; $i++) {
            $query = [Diagnostics.Process]::Start($exe, '--status')
            if ($query.WaitForExit(3000) -and $query.ExitCode -eq 0) { return }
            Start-Sleep -Milliseconds 200
        }
        throw 'Sign-in launch did not register Shift+4'
    }
    function Assert-NoStartup {
        if ((Get-ItemProperty -LiteralPath $runKey -ErrorAction SilentlyContinue).eurozone) { throw 'Unexpected startup entry' }
    }

    # Use the actual standalone release executable in a disposable profile.
    $setup = Join-Path $repoRoot 'Eurozone.exe'
    if (-not (Test-Path $setup)) {
        $setup = Join-Path $tempRoot 'Eurozone.exe'
        & (Join-Path $repoRoot 'windows\build.ps1') -OutputPath $setup
    }
    $info = [Diagnostics.ProcessStartInfo]::new($setup, '--install')
    $info.UseShellExecute = $false
    $info.EnvironmentVariables['LOCALAPPDATA'] = $tempRoot
    $info.EnvironmentVariables['APPDATA'] = Join-Path $tempRoot 'roaming'
    $installer = [Diagnostics.Process]::Start($info)
    if (-not $installer.WaitForExit(30000) -or $installer.ExitCode -ne 0) { throw 'Standalone setup failed' }
    $defaultDir = Join-Path $tempRoot 'eurozone'
    foreach ($file in 'eurozone.ps1','eurozone.cmd','eurozone-profiles.tsv') {
        if ((Get-FileHash (Join-Path $defaultDir $file)).Hash -ne (Get-FileHash (Join-Path $repoRoot $file)).Hash) {
            throw "Wrong embedded payload: $file"
        }
    }
    & $windowsPowerShell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $defaultDir 'eurozone.ps1') --uninstall
    if ($LASTEXITCODE -ne 0 -or (Test-Path $defaultDir)) { throw 'Default uninstall failed' }

    Invoke-Eurozone @('--install')
    $registration = Get-ItemProperty -LiteralPath $uninstallKey
    if ($registration.InstallLocation -ne $installDir -or $registration.UninstallString -notmatch '--uninstall') { throw "Installed Apps registration failed. Expected $installDir, found $($registration.InstallLocation) and $($registration.UninstallString)" }
    if ((New-Object -ComObject WScript.Shell).CreateShortcut($shortcut).TargetPath -ne $exe) { throw 'Missing Start menu target' }
    Assert-NoStartup
    Run-App '--status' 1
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Probe {
    [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr h, int id, uint flags, uint key);
    [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr h, int id);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, [Out] int[] rect);
    [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int id, IntPtr w, IntPtr l);
    public static IntPtr Button(IntPtr window) { return FindWindowEx(window, IntPtr.Zero, null, "Turn off"); }
    public static void Press() {
        keybd_event(0x10, 0, 0, UIntPtr.Zero);
        keybd_event(0x34, 0, 0, UIntPtr.Zero);
        keybd_event(0x34, 0, 2, UIntPtr.Zero);
        keybd_event(0x10, 0, 2, UIntPtr.Zero);
    }
}
'@
    # Hold the shortcut in another process. Never report a failed bind as on.
    if (-not [Probe]::RegisterHotKey([IntPtr]::Zero, 51, 4, 0x34)) { throw 'Could not reserve Shift+4 for conflict test' }
    try {
        Run-App '--on' 1
        Run-App '--status' 1
        Assert-NoStartup
        if ((Test-Path $modeFile) -and (Get-Content $modeFile) -eq 'euro') { throw 'Failed enable saved euro mode' }
    } finally { [void][Probe]::UnregisterHotKey([IntPtr]::Zero, 51) }

    Invoke-Eurozone @('euro') -Installed
    Invoke-Eurozone @('--on') -Installed
    Run-App '--status'
    $runEntry = Get-ItemPropertyValue -LiteralPath $runKey -Name eurozone
    if ($runEntry -ne ('"{0}" --startup' -f $exe) -or $runEntry.Length -gt 260) { throw "Invalid startup command: $runEntry" }
    if ((Get-Content $modeFile) -ne 'euro') { throw 'No saved choice' }
    if ([Probe]::RegisterHotKey([IntPtr]::Zero, 51, 4, 0x34)) { throw 'Eurozone did not reserve Shift+4' }

    # Stop every app process, then execute exactly what Windows runs at login.
    Run-App '--shutdown'
    Start-Sleep -Milliseconds 500
    Run-App '--status' 1
    $hostApp = [Diagnostics.Process]::Start($exe, '--startup')
    Wait-Active
    Run-App '--startup' # repeat login must not spawn another hook
    if ($hostApp.HasExited) { throw 'Startup failed to keep running' }
    function Open-Window {
        Run-App '--app'
        for ($i = 0; $i -lt 50; $i++) {
            $hostApp.Refresh()
            if ($hostApp.MainWindowHandle -ne [IntPtr]::Zero -and [Probe]::IsWindowVisible($hostApp.MainWindowHandle)) { return }
            Start-Sleep -Milliseconds 100
        }
        throw "The installed window failed to open: $(Get-Content (Join-Path $configDir 'hook.log') -ErrorAction SilentlyContinue)"
    }
    Open-Window

    # Windows hosted agents may have no interactive input desktop.
    Add-Type -AssemblyName System.Windows.Forms
    $form = [Windows.Forms.Form]::new()
    $box = [Windows.Forms.TextBox]::new()
    $form.Controls.Add($box)
    $form.Show()
    [void][Probe]::SetForegroundWindow($form.Handle)
    [void]$box.Focus()
    [Windows.Forms.Application]::DoEvents()
    try {
        if ([Probe]::GetForegroundWindow() -eq $form.Handle -and $box.Focused) {
            [Probe]::Press()
            for ($i = 0; $i -lt 50 -and -not $box.Text; $i++) {
                Start-Sleep -Milliseconds 40
                [Windows.Forms.Application]::DoEvents()
            }
            if ($box.Text -cne [string][char]0x20ac) { throw "Shift+4 typed '$($box.Text)' instead of euro" }
            'Windows end-to-end Shift+4 typed U+20AC PASS'
        } else { Write-Warning 'No foreground desktop. Skipping synthetic keystroke only.' }
    } finally { $form.Dispose() }

    # Exercise the visible control and preserve its client area for layout review.
    $window = $hostApp.MainWindowHandle
    $rect = [int[]]::new(4)
    if (-not [Probe]::GetClientRect($window, $rect)) { throw 'Missing app client area' }
    if ($env:GITHUB_ACTIONS -eq 'true') {
        $bitmap = [Drawing.Bitmap]::new($rect[2], $rect[3])
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        $dc = $graphics.GetHdc()
        try { $printed = [Probe]::PrintWindow($window, $dc, 1) }
        finally { $graphics.ReleaseHdc($dc); $graphics.Dispose() }
        if ($printed) { $bitmap.Save((Join-Path $repoRoot 'Eurozone-window.png'), [Drawing.Imaging.ImageFormat]::Png) }
        $bitmap.Dispose()
    }
    $button = [Probe]::Button($window)
    if ($button -eq [IntPtr]::Zero) { throw 'Missing Turn off button' }
    [void][Probe]::SendMessage($button, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero) # BM_CLICK
    Run-App '--status' 1
    Assert-NoStartup
    [void][Probe]::SendMessage($button, 0x00F5, [IntPtr]::Zero, [IntPtr]::Zero)
    Run-App '--status'
    [void][Probe]::SendMessage($window, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) # WM_CLOSE
    Run-App '--status' # closing the window must preserve the shortcut
    if ([Probe]::IsWindowVisible($window)) { throw 'The window did not close to the tray' }
    Open-Window
    # SC_CLOSE is the system menu / title bar path, as distinct from a plain WM_CLOSE.
    [void][Probe]::SendMessage($hostApp.MainWindowHandle, 0x0112, [IntPtr]0xF060, [IntPtr]::Zero)
    Run-App '--status'
    Open-Window
    'Windows visible button toggle, close to tray and reopen PASS'
    Invoke-Eurozone @('--off') -Installed
    Run-App '--status' 1
    if ((Get-Content $modeFile) -ne 'dollar') { throw 'Off did not stick' }
    Assert-NoStartup
    if (-not [Probe]::RegisterHotKey([IntPtr]::Zero, 51, 4, 0x34)) { throw 'Off did not release the shortcut' }
    [void][Probe]::UnregisterHotKey([IntPtr]::Zero, 51)
    [void][Probe]::SendMessage($hostApp.MainWindowHandle, 0x0112, [IntPtr]0xF060, [IntPtr]::Zero)
    if (-not $hostApp.WaitForExit(5000)) { throw 'Closing with the shortcut off left a process' }
    Run-App '--startup'
    Run-App '--status' 1
    Invoke-Eurozone @('--on') -Installed
    Set-Content -LiteralPath $backupFile -Value 'preserve this backup'
    Invoke-Eurozone @('--install') -Installed
    Run-App '--status'
    Invoke-Eurozone @('--uninstall') -Installed
    Assert-NoStartup
    if ((Test-Path $shortcut) -or (Test-Path $uninstallKey) -or (Test-Path $exe) -or (Test-Path $modeFile)) { throw 'Uninstall incomplete' }
    if ((Get-Content $backupFile) -ne 'preserve this backup') { throw 'Uninstall lost regional backup' }
    'Windows native regional settings, app install, conflict, restart, on/off, upgrade and uninstall PASS'
} finally {
    if ($exe -and (Test-Path $exe)) {
        $cleanup = [Diagnostics.Process]::Start($exe, '--shutdown')
        [void]$cleanup.WaitForExit(5000)
    }
    if (Test-Path $originalSnapshot) {
        Remove-Item -LiteralPath $international -Recurse -Force
        & $regExe import $originalSnapshot | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Failed to recover test account! Keep $originalSnapshot" }
    }
    if ($hadRunEntry) { Set-ItemProperty -LiteralPath $runKey -Name eurozone -Value $originalRunEntry }
    else { Remove-ItemProperty -LiteralPath $runKey -Name eurozone -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
