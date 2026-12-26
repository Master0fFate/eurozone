Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$Version = "3.2.0"
if ($env:EUROZONE_GUI -eq '1') { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }

$script:UserArgs = New-Object 'System.Collections.Generic.List[string]'
$script:ConfigDirOverride = $null
$script:InstallDirOverride = $null
try {
    for ($i = 0; $i -lt $args.Count; $i++) {
        $arg = [string]$args[$i]
        if ($arg -in @('--config-dir', '--install-dir')) {
            if ($i + 1 -ge $args.Count -or [string]::IsNullOrWhiteSpace([string]$args[$i + 1]) -or
                ([string]$args[$i + 1]).StartsWith('--')) { throw "missing path for $arg" }
            $value = [string]$args[++$i]
            if ($arg -eq '--config-dir') {
                if ($script:ConfigDirOverride) { throw 'duplicate --config-dir' }
                $script:ConfigDirOverride = $value
            } else {
                if ($script:InstallDirOverride) { throw 'duplicate --install-dir' }
                $script:InstallDirOverride = $value
            }
        } else { [void]$script:UserArgs.Add($arg) }
    }
    $allArgs = @($script:UserArgs.ToArray())
    $cmd = if ($allArgs.Count) { $allArgs[0].ToLowerInvariant() } else { '' }
    if ($allArgs.Count -gt 0 -and [string]::IsNullOrWhiteSpace($cmd)) { throw 'empty command; use --help' }
    switch ($cmd) {
        '--profile' { if ($allArgs.Count -ne 2) { throw '--profile requires exactly one profile ID' } }
        { $_ -in @('--setup', '--preview') } {
            if ($allArgs.Count -gt 2) { throw "$cmd accepts at most one profile ID" }
        }
        { $_ -in @('', '--help', '-h', '--version', '--list-profiles', '--restore-profile', '--install', '--app', '--menu', '--uninstall', '--status', '--startup', '--on', '--off',
                '--convert', '--doctor', '--verify-profile', '8',
                '1', 'euro', 'eur', '2', 'dollar', 'usd', '3', '4', 'quit',
                '5', 'profile', '6', 'restore-profile', '7') } {
            if ($allArgs.Count -gt 1) { throw "unexpected arguments after $cmd" }
        }
        default { throw "unknown command '$cmd'; use --help" }
    }
    if ($cmd -in @('--profile', '--setup', '--preview') -and $allArgs.Count -eq 2) {
        if ([string]::IsNullOrWhiteSpace($allArgs[1]) -or $allArgs[1].StartsWith('-')) {
            throw "invalid profile ID; use --list-profiles"
        }
    }
} catch { Write-Host ("argument error: " + $_.Exception.Message); exit 2 }

$InstallDir = if ($script:InstallDirOverride) { [IO.Path]::GetFullPath($script:InstallDirOverride) }
    elseif ([IO.File]::Exists((Join-Path $PSScriptRoot 'config.path'))) { $PSScriptRoot }
    else { Join-Path $env:LOCALAPPDATA 'eurozone' }
$configPath = Join-Path $InstallDir 'config.path'
$ConfDir = if ($script:ConfigDirOverride) { [IO.Path]::GetFullPath($script:ConfigDirOverride) }
    elseif ([IO.File]::Exists($configPath)) { [IO.File]::ReadAllText($configPath).Trim() }
    else { Join-Path $env:APPDATA 'eurozone' }
$AppExe = Join-Path $InstallDir 'Eurozone.exe'
$Shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'Eurozone.lnk'
$UninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Eurozone'
$ModeFile = Join-Path $ConfDir "mode"
$ShortcutFile = Join-Path $ConfDir "shortcut"
$ProfileActiveFile = Join-Path $ConfDir "profile.active"
$ProfileBackupFile = Join-Path $ConfDir "profile.backup.reg"
$ProfileCatalog = Join-Path $PSScriptRoot "eurozone-profiles.tsv"
$InternationalKey = "HKCU:\Control Panel\International"
$InternationalRegistryKey = "HKCU\Control Panel\International"
$PidFile = Join-Path $ConfDir "hook.pid"
$InstalledScript = Join-Path $InstallDir "eurozone.ps1"
$RunKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"
$RunValue = "eurozone"
$WindowsPowerShell = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

function Initialize-EzConfig {
    if (-not (Test-Path -LiteralPath $ConfDir)) {
        New-Item -ItemType Directory -Path $ConfDir -Force | Out-Null
    }
}

function Test-EzAdmin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = New-Object Security.Principal.WindowsPrincipal($id)
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-EzColor {
    if ($env:NO_COLOR) { return $false }
    return $true
}

function Write-Ez {
    param([string]$Text, [ConsoleColor]$Color = "Cyan")
    if (Test-EzColor) { Write-Host $Text -ForegroundColor $Color }
    else { Write-Host $Text }
}

function Write-Banner {
    $ring = @(
        "                    *",
        "               *         *",
        "           *                 *",
        "         *                     *",
        "           *                 *",
        "               *         *",
        "                    *"
    )
    $mark = @(
        "  ____  _   _  ____    ___   _____  ___   _   _  ____",
        " |  __|| | | ||  _ \  / _ \ |__  / / _ \ | \ | ||  __|",
        " | |_  | | | || |_) || | | |  / / | | | ||  \| || |_",
        " |  _| | |_| ||  _ < | |_| | / /_ | |_| || |\  ||  _|",
        " |____| \___/ |_| \_\ \___/ /____| \___/ |_| \_||____|"
    )
    foreach ($line in $ring) { Write-Ez $line }
    Write-Host ""
    foreach ($line in $mark) { Write-Ez $line }
}

function Get-Mode {
    if ([IO.File]::Exists($ModeFile) -and [IO.File]::ReadAllText($ModeFile).Trim() -ceq 'euro') { return 'euro' }
    return 'dollar'
}

function Get-Symbol([string]$Mode) {
    if ($Mode -eq "euro") { return [char]0x20AC } else { return "keyboard default" }
}

function Write-Ok([string]$Text) { Write-Ez ("  * " + $Text) }

function Get-RegionProfiles {
    if (-not (Test-Path -LiteralPath $ProfileCatalog)) {
        throw "profile catalog not found: $ProfileCatalog"
    }
    return @(Import-Csv -LiteralPath $ProfileCatalog -Delimiter '|')
}

function Get-RegionProfile([string]$Identifier) {
    $query = $Identifier.Trim()
    $profile = Get-RegionProfiles | Where-Object {
        $_.id -eq $query -or $_.culture -eq $query
    } | Select-Object -First 1
    if (-not $profile) { throw "unknown profile '$query'; use --list-profiles" }
    [void][Globalization.CultureInfo]::GetCultureInfo($profile.culture)
    return $profile
}

function Show-RegionProfiles {
    foreach ($profile in (Get-RegionProfiles)) {
        Write-Host ("  {0,-7} {1,-25} {2}" -f $profile.id, $profile.name, $profile.culture)
    }
}

function Save-ProfileActive([string]$ProfileId, [string]$Culture) {
    $temporary = $ProfileActiveFile + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    $backup = $temporary + '.bak'
    try {
        [IO.File]::WriteAllText($temporary, ("{0}|{1}`r`n" -f $ProfileId, $Culture), [Text.Encoding]::ASCII)
        if ([IO.File]::Exists($ProfileActiveFile)) {
            [IO.File]::Replace($temporary, $ProfileActiveFile, $backup)
        } else {
            [IO.File]::Move($temporary, $ProfileActiveFile)
        }
    } finally {
        Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $backup -Force -ErrorAction SilentlyContinue
    }
}

function Get-RegionPlan([string]$Identifier = 'IE-EN') {
    $profile = Get-RegionProfile $Identifier
    $culture = [Globalization.CultureInfo]::new($profile.culture, $false)
    $calendar = @($culture.OptionalCalendars | Where-Object { $_ -is [Globalization.GregorianCalendar] })[0]
    if (-not $calendar) { throw "Gregorian calendar is unavailable for $($profile.culture)" }
    $culture.DateTimeFormat.Calendar = $calendar
    $culture.DateTimeFormat.FirstDayOfWeek = [DayOfWeek]::Monday
    $culture.DateTimeFormat.CalendarWeekRule = [Globalization.CalendarWeekRule]::FirstFourDayWeek
    $culture.DateTimeFormat.TimeSeparator = ':'
    $culture.DateTimeFormat.ShortTimePattern = 'HH:mm'
    $culture.DateTimeFormat.LongTimePattern = 'HH:mm:ss'
    $culture.NumberFormat.CurrencySymbol = [string][char]0x20AC
    $culture.NumberFormat.CurrencyDecimalDigits = 2
    $region = [Globalization.RegionInfo]::new($culture.Name)
    if ($region.GeoId -le 0) { throw "Windows has no supported home-country ID for $($culture.Name)" }
    $number = $culture.NumberFormat
    $date = $culture.DateTimeFormat
    $numberGroups = ($number.NumberGroupSizes -join ';')
    if ($number.NumberGroupSizes[-1] -ne 0) { $numberGroups += ';0' }
    $moneyGroups = ($number.CurrencyGroupSizes -join ';')
    if ($number.CurrencyGroupSizes[-1] -ne 0) { $moneyGroups += ';0' }
    $values = [ordered]@{
        sDecimal = $number.NumberDecimalSeparator
        sThousand = $number.NumberGroupSeparator
        sGrouping = $numberGroups
        iDigits = [string]$number.NumberDecimalDigits
        iNegNumber = [string]$number.NumberNegativePattern
        sNegativeSign = $number.NegativeSign
        sPositiveSign = $number.PositiveSign
        sCurrency = [string][char]0x20AC
        sMonDecimalSep = $number.CurrencyDecimalSeparator
        sMonThousandSep = $number.CurrencyGroupSeparator
        sMonGrouping = $moneyGroups
        iCurrency = [string]$number.CurrencyPositivePattern
        iNegCurr = [string]$number.CurrencyNegativePattern
        iCurrDigits = '2'
        iIntlCurrDigits = '2'
        sShortDate = $date.ShortDatePattern
        sLongDate = $date.LongDatePattern
        sYearMonth = $date.YearMonthPattern
        sDate = $date.DateSeparator
        sTime = ':'
        sShortTime = 'HH:mm'
        sTimeFormat = 'HH:mm:ss'
        iTime = '1'
        iTimePrefix = '0'
        iTLZero = '1'
        iMeasure = '0'
        iFirstDayOfWeek = '0'
        iFirstWeekOfYear = '2'
        iCalendarType = [string][int]$calendar.CalendarType
        iPaperSize = '9'
    }
    return [pscustomobject]@{ Profile = $profile; Culture = $culture; Region = $region; Values = $values }
}

function Show-RegionPreview([string]$Identifier = 'IE-EN') {
    $plan = Get-RegionPlan $Identifier
    $sample = [datetime]::new(2026, 12, 31, 17, 45, 30)
    Write-Host ("  European setup: {0} ({1})" -f $plan.Profile.name, $plan.Culture.Name)
    Write-Host ("  Date     {0} | {1}" -f $sample.ToString('d', $plan.Culture), $sample.ToString('D', $plan.Culture))
    Write-Host ("  Time     {0} | {1} (24-hour)" -f $sample.ToString('t', $plan.Culture), $sample.ToString('T', $plan.Culture))
    Write-Host ("  Number   {0}" -f (1234567.89).ToString('N', $plan.Culture))
    Write-Host ("  Currency {0} | {1} (EUR symbol, two decimals)" -f (1234567.89).ToString('C', $plan.Culture), (-1234.56).ToString('C', $plan.Culture))
    Write-Host ("  Patterns date={0}; time=HH:mm / HH:mm:ss" -f $plan.Values.sShortDate)
    Write-Host '  Metric; Monday first; ISO first week (four-day rule); Gregorian; A4 paper.'
    Write-Host ("  Home country: {0} (GeoID {1}). Current Windows user only." -f $plan.Region.EnglishName, $plan.Region.GeoId)
    Write-Host '  Unchanged: display language, input layouts, Shift+4, startup, time zone, system/admin settings.'
    Write-Host '  Celsius: Windows has no supported global preference; choose Celsius in each app.'
    Write-Host '  Apps/printer drivers may override formats, week rules or paper size; restart apps/sign out as needed.'
    if ($plan.Region.ISOCurrencySymbol -ne 'EUR') {
        Write-Host ("  Windows locale metadata still reports {0}; EUR symbol is forced, not the OS ISO currency code." -f $plan.Region.ISOCurrencySymbol)
    }
    Write-Host '  Preview is read-only. Apply saves the original regional registry (including home country) for restore.'
}

function Export-RegionSnapshot([string]$Path) {
    $temporary = $Path + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
    try {
        $regExe = Join-Path $env:SystemRoot 'System32\reg.exe'
        & $regExe export $InternationalRegistryKey $temporary /y | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not [IO.File]::Exists($temporary)) {
            throw 'could not back up the current Windows regional registry; nothing was applied'
        }
        $null = Read-RegionSnapshot $temporary
        [IO.File]::Move($temporary, $Path)
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Get-RegionFieldNames {
    return @(
        'Locale','LocaleName','s1159','s2359','sCountry','sCurrency','sDate','sDecimal','sGrouping',
        'sLanguage','sList','sLongDate','sMonDecimalSep','sMonGrouping','sMonThousandSep','sNativeDigits',
        'sNegativeSign','sPositiveSign','sShortDate','sThousand','sTime','sTimeFormat','sShortTime',
        'sYearMonth','sMonthDay','iCalendarType','iCountry','iCurrDigits','iCurrency','iDate',
        'iFirstDayOfWeek','iFirstWeekOfYear','iLZero','iMeasure','iNegCurr','iNegNumber','iPaperSize',
        'iTime','iTimePrefix','iTLZero','iDigits','iIntlCurrDigits','NumShape'
    )
}

function Read-RegionSnapshot([string]$Path) {
    if (-not [IO.File]::Exists($Path)) { throw "Regional snapshot missing: $Path" }
    $lines = [IO.File]::ReadAllLines($Path)
    if ($lines.Count -lt 4 -or $lines[0] -ne 'Windows Registry Editor Version 5.00') { throw 'Invalid regional backup header.' }
    $settings = @{ International = @{}; Geo = @{} }
    $allowed = @{ International = Get-RegionFieldNames; Geo = @('Name', 'Nation') }
    $section = ''
    foreach ($line in $lines) {
        if ($line.StartsWith('[')) {
            $section = switch ($line) {
                '[HKEY_CURRENT_USER\Control Panel\International]' { 'International' }
                '[HKEY_CURRENT_USER\Control Panel\International\Geo]' { 'Geo' }
                default { '' }
            }
        } elseif ($section -and $line -match '^"([a-zA-Z0-9]+)"=(.*)$') {
            $name = $Matches[1]
            $encoded = $Matches[2]
            if ($name -notin $allowed[$section]) { continue }
            if ($settings[$section].ContainsKey($name) -or $encoded -notmatch '^"((?:[^"\\]|\\["\\])*)"$') {
                throw "Unsupported regional backup value for $name."
            }
            $settings[$section][$name] = $Matches[1] -replace '\\(["\\])', '$1'
        }
    }
    foreach ($required in 'LocaleName','sDecimal','sCurrency','sShortDate','sTimeFormat') {
        if (-not $settings.International.ContainsKey($required)) { throw "Incomplete regional backup. Missing $required." }
    }
    return $settings
}

function Import-RegionSnapshot([string]$Path) {
    $settings = Read-RegionSnapshot $Path
    $allowed = @{ International = Get-RegionFieldNames; Geo = @('Name', 'Nation') }
    foreach ($section in 'International','Geo') {
        $pathName = 'Control Panel\International'
        if ($section -eq 'Geo') { $pathName += '\Geo' }
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($pathName)
        try {
            foreach ($name in $allowed[$section]) {
                if ($settings[$section].ContainsKey($name)) {
                    $value = $settings[$section][$name]
                    $key.SetValue($name, $value, [Microsoft.Win32.RegistryValueKind]::String)
                    if ($key.GetValue($name) -cne $value) { throw "Could not restore $name." }
                } else {
                    $key.DeleteValue($name, $false)
                }
            }
        } finally { $key.Dispose() }
    }
}

function Assert-RegionPlan($Plan) {
    foreach ($name in $Plan.Values.Keys) {
        $actual = Get-ItemPropertyValue -LiteralPath $InternationalKey -Name $name
        if ([string]$actual -cne [string]$Plan.Values[$name]) { throw "Regional setting differs from $($Plan.Profile.name): $name" }
    }
    $locale = Get-ItemPropertyValue -LiteralPath $InternationalKey -Name LocaleName
    if ($locale -ne $Plan.Culture.Name) { throw 'Windows regional culture differs from the selected profile.' }
    $nation = Get-ItemPropertyValue -LiteralPath (Join-Path $InternationalKey 'Geo') -Name Nation
    if ([string]$nation -ne [string]$Plan.Region.GeoId) { throw 'Home country differs from the selected profile.' }
}

function Assert-RegionBackup {
    if (-not [IO.File]::Exists($ProfileBackupFile)) { throw 'The regional undo backup is missing.' }
    $null = Read-RegionSnapshot $ProfileBackupFile
}

function Confirm-RegionProfile {
    if (-not [IO.File]::Exists($ProfileActiveFile)) { throw 'No saved Eurozone profile. Apply a country profile first.' }
    Assert-RegionBackup
    $pair = [IO.File]::ReadAllText($ProfileActiveFile).Trim().Split('|')
    if ($pair.Count -ne 2) { throw 'The saved profile is invalid.' }
    $plan = Get-RegionPlan $pair[0]
    if ($plan.Culture.Name -ne $pair[1]) { throw 'The saved profile culture is invalid.' }
    Assert-RegionPlan $plan
    Write-Ok ("Windows formats and home country match " + $plan.Profile.name + ".")
}

function Get-EzShortcut {
    if ([IO.File]::Exists($ShortcutFile) -and [IO.File]::ReadAllText($ShortcutFile).Trim() -eq 'ctrl-shift-4') {
        return 'Ctrl+Shift+4'
    }
    return 'Shift+4'
}

function Open-EzConverter {
    $page = Join-Path $PSScriptRoot 'Eurozone-Converter.html'
    if (-not [IO.File]::Exists($page)) { throw 'Extract the entire archive or reinstall Eurozone to open the converter.' }
    Start-Process -FilePath $page
}

function Send-RegionChangeNotice {
    try {
        if (-not ('Eurozone.Native' -as [type])) {
            Add-Type -Namespace Eurozone -Name Native -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);'
        }
        $result = [UIntPtr]::Zero
        [void][Eurozone.Native]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'intl', 2, 1000, [ref]$result)
    } catch { }
}

function Undo-RegionFailure([string]$Snapshot, [string]$Failure) {
    try { Import-RegionSnapshot $Snapshot }
    catch {
        throw ("{0}; ROLLBACK FAILED: {1}. Settings may be partial. Recovery snapshot retained at {2}; original backup at {3}" -f
            $Failure, $_.Exception.Message, $Snapshot, $ProfileBackupFile)
    }
    Send-RegionChangeNotice
    Remove-Item -LiteralPath $Snapshot -Force -ErrorAction SilentlyContinue
    throw "$Failure; previous regional registry recovered. Restart apps/sign out to refresh cached formats."
}

function Invoke-RegionChange([scriptblock]$Action) {
    Initialize-EzConfig
    $path = Join-Path $ConfDir '.profile.lock'
    try {
        $lock = [IO.FileStream]::new($path, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite,
            [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
    } catch [IO.IOException] { throw 'Another regional change is in progress or settings are unavailable.' }
    try { & $Action }
    finally { $lock.Dispose() }
}

function Set-RegionProfile([string]$Identifier) {
    $plan = Get-RegionPlan $Identifier
    $null = Get-Command Set-Culture -ErrorAction Stop
    $null = Get-Command Set-WinHomeLocation -ErrorAction Stop
    Invoke-RegionChange { Set-RegionPlan $plan }
}

function Set-RegionPlan($Plan) {
    if ([IO.File]::Exists($ProfileBackupFile) -or [IO.File]::Exists($ProfileActiveFile)) { Assert-RegionBackup }
    $currentSnapshot = Join-Path $ConfDir ('.profile-current.' + [Guid]::NewGuid().ToString('N') + '.reg')
    Export-RegionSnapshot $currentSnapshot
    try {
        if (-not [IO.File]::Exists($ProfileBackupFile)) {
            $temporary = $ProfileBackupFile + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
            try {
                [IO.File]::Copy($currentSnapshot, $temporary)
                [IO.File]::Move($temporary, $ProfileBackupFile)
            } finally {
                if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
            }
        }
    } catch {
        Remove-Item -LiteralPath $currentSnapshot -Force -ErrorAction SilentlyContinue
        throw
    }
    try {
        Set-Culture -CultureInfo $plan.Culture
        foreach ($name in $plan.Values.Keys) {
            New-ItemProperty -LiteralPath $InternationalKey -Name $name -Value $plan.Values[$name] -PropertyType String -Force | Out-Null
        }
        Set-WinHomeLocation -GeoId $plan.Region.GeoId
        Assert-RegionPlan $plan
        Save-ProfileActive $plan.Profile.id $plan.Culture.Name
    } catch { Undo-RegionFailure $currentSnapshot $_.Exception.Message }
    Remove-Item -LiteralPath $currentSnapshot -Force -ErrorAction SilentlyContinue
    Send-RegionChangeNotice
    Write-Ok ("European setup applied: {0} ({1})" -f $plan.Profile.name, $plan.Culture.Name)
    Write-Ok 'EUR symbol, two decimals; country date/number formats; 24-hour time; metric; Monday/ISO week; Gregorian; A4; home country'
    Write-Ok 'display language, input layouts, keyboard hook, startup and time zone were not changed'
    Write-Ok 'Celsius must be selected per app; apps/printers may override regional defaults'
    if ($plan.Region.ISOCurrencySymbol -ne 'EUR') {
        Write-Host ("  WARNING: Windows locale metadata reports {0}; EUR symbol is forced, not the OS ISO currency code." -f $plan.Region.ISOCurrencySymbol)
    }
    Write-Ok 'restart apps or sign out and back in if formats do not update'
}

function Restore-RegionProfile {
    if (-not [IO.File]::Exists($ProfileBackupFile)) { throw 'no saved Windows regional settings to restore' }
    Invoke-RegionChange { Restore-RegionBackup }
}

function Restore-RegionBackup {
    Assert-RegionBackup
    $currentSnapshot = Join-Path $ConfDir ('.profile-current.' + [Guid]::NewGuid().ToString('N') + '.reg')
    Export-RegionSnapshot $currentSnapshot
    $hadActive = [IO.File]::Exists($ProfileActiveFile)
    $active = if ($hadActive) { ,([IO.File]::ReadAllBytes($ProfileActiveFile)) } else { $null }
    try {
        Import-RegionSnapshot $ProfileBackupFile
        if ([IO.File]::Exists($ProfileActiveFile)) { [IO.File]::Delete($ProfileActiveFile) }
        [IO.File]::Delete($ProfileBackupFile)
    } catch {
        $failure = $_.Exception.Message
        if ($hadActive) {
            try { [IO.File]::WriteAllBytes($ProfileActiveFile, [byte[]]$active) }
            catch { $failure += '; active-profile metadata could not be recovered: ' + $_.Exception.Message }
        }
        Undo-RegionFailure $currentSnapshot $failure
    }
    Remove-Item -LiteralPath $currentSnapshot -Force -ErrorAction SilentlyContinue
    Send-RegionChangeNotice
    Write-Ok 'previous Windows regional settings and home country restored'
    Write-Ok 'restart apps or sign out and back in if formats do not update'
}

function Select-RegionProfile {
    try {
        Show-RegionProfiles
        $choice = (Read-Host '  country/profile ID [IE-EN]').Trim()
        if (-not $choice) { $choice = 'IE-EN' }
        $profile = Get-RegionProfile $choice
        Show-RegionPreview $profile.id
        $confirm = Read-Host '  apply European setup? [y/N]'
        if ($confirm.Trim() -notmatch '^(y|yes)$') {
            Write-Ok 'no regional settings changed'
            return $false
        }
        Set-RegionProfile $profile.id
        return $true
    } catch {
        Write-Ez ('setup failed: ' + $_.Exception.Message) Red
        return $false
    }
}

function Get-StartupCommand {
    return ('"{0}" --startup' -f $AppExe)
}

function Test-EzStartup {
    try { return (Get-ItemPropertyValue -LiteralPath $RunKey -Name $RunValue) -eq (Get-StartupCommand) }
    catch { return $false }
}

function Invoke-EzApp([string]$Action) {
    $p = [Diagnostics.Process]::Start($AppExe, $Action)
    try {
        if (-not $p.WaitForExit(20000)) { throw "Eurozone timed out during $Action" }
        return $p.ExitCode
    } finally { $p.Dispose() }
}

function Test-EzActive {
    return [IO.File]::Exists($AppExe) -and (Invoke-EzApp '--status') -eq 0
}

function Stop-EzApp {
    if ([IO.File]::Exists($AppExe)) {
        if ((Invoke-EzApp '--shutdown') -ne 0) { throw 'Close Eurozone and try again.' }
        foreach ($process in @(Get-Process -Name Eurozone -ErrorAction SilentlyContinue)) {
            if ($process.Path -eq $AppExe -and -not $process.WaitForExit(5000)) {
                throw 'Close Eurozone and try again.'
            }
        }
    }
    if ([IO.File]::Exists($PidFile)) {
        $n = 0
        if ([int]::TryParse([IO.File]::ReadAllText($PidFile).Trim(), [ref]$n) -and $n -gt 0) {
            $old = Get-CimInstance Win32_Process -Filter "ProcessId = $n" -ErrorAction SilentlyContinue
            if ($old -and $old.Name -eq 'powershell.exe' -and
                $old.CommandLine -match '(?i)-File\s+"[^"]*\\eurozone\.ps1"\s+--hook\s' -and
                $old.CommandLine.IndexOf(('--config-dir "{0}"' -f $ConfDir), [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $process = Get-Process -Id $n -ErrorAction SilentlyContinue
                if ($process) {
                    $process.Kill()
                    if (-not $process.WaitForExit(5000)) { throw 'The previous keyboard hook is still running.' }
                }
            }
        }
        [IO.File]::Delete($PidFile)
    }
}

function Install-EzApp {
    $files = @('eurozone.ps1','eurozone.cmd','eurozone-profiles.tsv','Eurozone-Converter.html')
    $sourceExe = Join-Path $PSScriptRoot 'Eurozone.exe'
    $keepStage = $false
    $stage = Join-Path $InstallDir ('.stage-' + [guid]::NewGuid().ToString('N'))
    $null = [IO.Directory]::CreateDirectory($stage)
    try {
        foreach ($file in $files) {
            [IO.File]::Copy((Join-Path $PSScriptRoot $file), (Join-Path $stage $file))
        }
        $stagedExe = Join-Path $stage 'Eurozone.exe'
        if ([IO.File]::Exists($sourceExe)) {
            [IO.File]::Copy($sourceExe, $stagedExe)
        } else {
            & (Join-Path $PSScriptRoot 'windows\build.ps1') -OutputPath $stagedExe
        }
        [IO.File]::WriteAllText((Join-Path $stage 'config.path'), $ConfDir)
        Stop-EzApp
        $published = [Collections.Generic.Stack[string]]::new()
        try {
            foreach ($file in ($files + @('Eurozone.exe', 'config.path'))) {
                $from = Join-Path $stage $file
                $to = Join-Path $InstallDir $file
                if ([IO.File]::Exists($to)) { [IO.File]::Replace($from, $to, "$from.bak") }
                else { [IO.File]::Move($from, $to) }
                $published.Push($file)
            }
        } catch {
            $failure = $_.Exception.Message
            while ($published.Count) {
                $file = $published.Pop()
                $target = Join-Path $InstallDir $file
                $prior = Join-Path $stage "$file.bak"
                try {
                    if ([IO.File]::Exists($prior)) { [IO.File]::Replace($prior, $target, "$prior.discard") }
                    else { [IO.File]::Delete($target) }
                } catch {
                    $keepStage = $true
                    $failure += ". Recovery files retained at $stage"
                }
            }
            if ([IO.File]::Exists($AppExe) -and (Get-Mode) -eq 'euro') {
                Start-Process -FilePath $AppExe -ArgumentList '--startup'
            }
            throw $failure
        }
    } finally {
        if (-not $keepStage) { Remove-Item -LiteralPath $stage -Force -Recurse -ErrorAction SilentlyContinue }
    }

    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $Shortcut))
    $link = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
    $link.TargetPath = $AppExe
    $link.WorkingDirectory = $InstallDir
    $link.Description = 'Euro shortcut, regional settings and converter'
    $link.IconLocation = "$AppExe,0"
    $link.Save()
    $uninstall = '"{0}" -NoProfile -STA -ExecutionPolicy Bypass -File "{1}" --uninstall' -f $WindowsPowerShell, $InstalledScript
    $null = New-Item -Path $UninstallKey -Force
    $properties = @{
        DisplayName = 'Eurozone'
        DisplayVersion = $Version
        Publisher = 'Master0fFate'
        DisplayIcon = $AppExe
        InstallLocation = $InstallDir
        UninstallString = $uninstall
        URLInfoAbout = 'https://github.com/Master0fFate/eurozone'
    }
    foreach ($name in $properties.Keys) {
        Set-ItemProperty -LiteralPath $UninstallKey -Name $name -Value $properties[$name]
    }
    foreach ($name in 'NoModify','NoRepair') {
        New-ItemProperty -LiteralPath $UninstallKey -Name $name -PropertyType DWord -Value 1 -Force | Out-Null
    }
    if ((Get-Mode) -eq 'euro') {
        if (-not (Test-Path -LiteralPath $RunKey)) { $null = New-Item -Path $RunKey -Force }
        Set-ItemProperty -LiteralPath $RunKey -Name $RunValue -Value (Get-StartupCommand)
    } else {
        Remove-ItemProperty -LiteralPath $RunKey -Name $RunValue -ErrorAction SilentlyContinue
    }
    Write-Ok "Eurozone $Version installed for this user"
}

function Uninstall-EzApp {
    if (-not [IO.File]::Exists((Join-Path $InstallDir 'config.path'))) {
        throw 'Eurozone is not installed in this directory.'
    }
    Stop-EzApp
    Remove-ItemProperty -LiteralPath $RunKey -Name $RunValue -ErrorAction SilentlyContinue
    if ([IO.File]::Exists($Shortcut)) { [IO.File]::Delete($Shortcut) }
    if ([IO.File]::Exists($ModeFile)) { [IO.File]::Delete($ModeFile) }
    if ([IO.File]::Exists($ShortcutFile)) { [IO.File]::Delete($ShortcutFile) }
    foreach ($file in 'Eurozone.exe','Eurozone-Converter.html','eurozone-profiles.tsv','eurozone.cmd','eurozone.ps1','config.path') {
        [IO.File]::Delete((Join-Path $InstallDir $file))
    }
    try { [IO.Directory]::Delete($InstallDir) } catch [IO.IOException] { }
    if (Test-Path -LiteralPath $UninstallKey) { Remove-Item -LiteralPath $UninstallKey -Recurse -Force }
    Write-Ok 'Eurozone removed. Regional settings and any regional backup have been kept.'
}

function Set-KeyboardMode([string]$Mode) {
    if (-not [IO.File]::Exists($AppExe)) { Install-EzApp }
    $action = if ($Mode -eq 'euro') { '--on' } else { '--off' }
    if ((Invoke-EzApp $action) -ne 0) {
        $log = Join-Path $ConfDir 'hook.log'
        if ([IO.File]::Exists($log)) { throw [IO.File]::ReadAllText($log) }
        throw 'Could not change the shortcut. Open Eurozone from Start for details.'
    }
    if ($Mode -eq 'euro') { Write-Ok ((Get-EzShortcut) + ' types €. Eurozone will start when you sign in.') }
    else { Write-Ok 'Keyboard default restored. Startup removed.' }
}

function Show-Doctor([switch]$Pause) {
    Write-Host ""
    Write-Ok "version     $Version"
    Write-Ok ("mode        " + (Get-Mode) + "  " + (Get-EzShortcut))
    Write-Ok ("mode file   " + $ModeFile)
    Write-Ok ("region      " + (Get-Culture).Name)
    if (Test-Path $ProfileActiveFile) { Write-Ok ("profile     " + (Get-Content $ProfileActiveFile -TotalCount 1).Trim()) }
    Write-Ok ("admin       " + (Test-EzAdmin))
    Write-Ok ("windows     " + [Environment]::OSVersion.VersionString)
    Write-Ok ("powershell  " + $PSVersionTable.PSVersion.ToString())
    $hp = Test-EzActive
    if ($hp) { Write-Ok "hook        running" } else { Write-Ok "hook        not running" }
    if (Test-EzStartup) { Write-Ok "startup     registered" } else { Write-Ok "startup     not registered" }
    Write-Host ""
    if ($Pause) {
        Write-Host "  press Enter to go back"
        [void](Read-Host)
    }
}

function Show-Menu {
    $last = ""
    while ($true) {
        Clear-Host
        Write-Banner
        Write-Host ""
        $mode = Get-Mode
        $keys = Get-EzShortcut
        $hp = Test-EzActive
        $hookTxt = if ($hp) { "hook on" } else { "hook off" }
        $culture = (Get-Culture).Name
        $profile = if (Test-Path $ProfileActiveFile) { (Get-Content $ProfileActiveFile -TotalCount 1).Trim() } else { "none" }
        Write-Host ("  now  " + $mode + "  $keys -> " + (Get-Symbol $mode) + "   " + $hookTxt)
        Write-Host ("  region " + $culture + "   profile " + $profile)
        if ($mode -eq 'euro' -and -not (Test-EzAdmin)) { Write-Host "  WARNING  not admin  remap will miss elevated windows" }
        if ($mode -eq 'euro' -and -not $hp) { Write-Host '  WARNING  shortcut inactive. Choose 1 to retry.' }
        if ($last) { Write-Ez ("  " + $last) }
        Write-Host ""
        $a1 = ""
        $a2 = ""
        if ($hp) { $a1 = "  [active]" }
        if (-not $hp) { $a2 = "  [active]" }
        Write-Ez '  7  European setup (recommended; Enter default)'
        Write-Host '     country formats, EUR, 24h, metric, Monday/ISO week, Gregorian, A4'
        Write-Host ''
        Write-Host ("  1  euro     $keys becomes " + [char]0x20AC + $a1)
        Write-Host ("  2  off      keyboard default " + $a2)
        Write-Host "  3  doctor"
        Write-Host "  4  quit"
        Write-Host "  5  country / regional format profile"
        Write-Host "  6  restore previous regional settings"
        Write-Host "  8  currency and unit converter"
        Write-Host ""
        $choice = Read-Host '  choice [7]'
        switch -Regex ($choice.Trim()) {
            "^(1|e|euro)$" {
                try { Set-KeyboardMode 'euro'; $last = 'applied euro keyboard mode' }
                catch { $last = 'keyboard mode failed: ' + $_.Exception.Message }
            }
            "^(2|d|dollar)$" {
                try { Set-KeyboardMode 'dollar'; $last = 'applied dollar keyboard mode' }
                catch { $last = 'keyboard mode failed: ' + $_.Exception.Message }
            }
            "^3$" {
                Clear-Host
                Write-Banner
                Show-Doctor -Pause
            }
            "^(4|q|quit|x|exit)$" {
                return
            }
            '^(5|7)?$' {
                if (Select-RegionProfile) { $last = 'European setup applied' } else { $last = 'setup was not applied' }
            }
            "^6$" {
                try { Restore-RegionProfile; $last = "previous regional settings restored" }
                catch { $last = "restore failed: " + $_.Exception.Message }
            }
            "^8$" {
                try { Open-EzConverter; $last = 'converter opened in your browser' }
                catch { $last = $_.Exception.Message }
            }
            default { $last = 'press Enter for European setup, or type 1-8' }
        }
    }
}

function Show-EzHelp {
    Write-Host "eurozone $Version - per-user European regional setup"
    Write-Host '  --setup [ID]       apply complete setup (default IE-EN)'
    Write-Host '  --preview [ID]     read-only samples and scope (default IE-EN)'
    Write-Host '  --profile ID       same complete setup, explicit country/profile'
    Write-Host '  --list-profiles    list country/profile IDs and locale codes'
    Write-Host '  --verify-profile   check the saved regional profile against Windows'
    Write-Host '  --restore-profile  restore original Windows formats and home country'
    Write-Host '  --convert          open the offline currency and unit converter'
    Write-Host '  --doctor           show regional, keyboard and startup diagnostics'
    Write-Host '  --help             show this help without writes'
    Write-Host '  --version          print the version'
    Write-Host '  --install | --app  install or update for this user, optionally open the app'
    Write-Host '  --uninstall        remove app and startup, keeping regional settings and backup'
    Write-Host '  --on | --off       enable or disable the selected shortcut and sign-in startup (euro | dollar)'
    Write-Host '  --status           check the live shortcut (exit 0 on, 1 off)'
    Write-Host '  no command         menu (Enter: European setup; preview then confirmation)'
    Write-Host '  --config-dir PATH / --install-dir PATH: optional per-user storage paths'
    Write-Host '  Setup: EUR symbol/two decimals, local numbers/dates, HH:mm/HH:mm:ss,'
    Write-Host '  metric, Monday/ISO first week, Gregorian, A4 and home country.'
    Write-Host '  No display language, input layout, time zone, admin or system-wide changes.'
    Write-Host '  Celsius is per-app on Windows. Apps/printers can override regional defaults.'
    Write-Host '  Setup does not install startup or change the keyboard hook.'
}

try {
    switch ($cmd) {
        { $_ -in @('--help', '-h') } { Show-EzHelp }
        '--version' { Write-Host $Version }
        '--list-profiles' { Show-RegionProfiles }
        { $_ -in @('--profile', '--setup', '--preview') } {
            $identifier = if ($allArgs.Count -eq 2) { $allArgs[1] } else { 'IE-EN' }
            if ($cmd -eq '--preview') { Show-RegionPreview $identifier }
            else { Set-RegionProfile $identifier }
        }
        { $_ -in @('--restore-profile', '6', 'restore-profile') } { Restore-RegionProfile }
        { $_ -in @('5', 'profile', '7') } { if (-not (Select-RegionProfile)) { exit 1 } }
        '--install' {
            Install-EzApp
            if ((Get-Mode) -eq 'euro') { Set-KeyboardMode 'euro' }
        }
        '--app' {
            if ($PSCommandPath -ne $InstalledScript -or -not [IO.File]::Exists($AppExe)) { Install-EzApp }
            Start-Process -FilePath $AppExe -WorkingDirectory $InstallDir -ArgumentList '--app'
        }
        '--uninstall' { Uninstall-EzApp }
        '--verify-profile' { Confirm-RegionProfile }
        '--doctor' { Show-Doctor }
        { $_ -in @('--convert', '8') } { Open-EzConverter }
        '--status' {
            if (Test-EzActive) { Write-Ok ((Get-EzShortcut) + ' is on') }
            else { Write-Host 'Shortcut is off'; exit 1 }
        }
        '--startup' {
            if ((Get-Mode) -eq 'euro') { Set-KeyboardMode 'euro' }
            elseif ([IO.File]::Exists($AppExe)) { Set-KeyboardMode 'dollar' }
        }
        { $_ -in @('1', 'euro', 'eur', '--on') } { Set-KeyboardMode 'euro' }
        { $_ -in @('2', 'dollar', 'usd', '--off') } { Set-KeyboardMode 'dollar' }
        '3' { Write-Banner; Show-Doctor -Pause }
        { $_ -in @('4', 'quit') } { }
        { $_ -in @('', '--menu') } { Show-Menu }
    }
    exit 0
} catch { Write-Host ('eurozone failed: ' + $_.Exception.Message); exit 1 }
