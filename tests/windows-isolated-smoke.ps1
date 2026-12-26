Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent (Split-Path -Parent $PSCommandPath)
$scriptPath = Join-Path $repoRoot 'eurozone.ps1'
$tokens = $null
$parseErrors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors | Out-String) }
$functions = $ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] }, $false)
foreach ($function in $functions) { . ([scriptblock]::Create($function.Extent.Text)) }

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('eurozone-isolated-' + [guid]::NewGuid().ToString('N'))
$ConfDir = Join-Path $tempRoot 'config with spaces'
$ProfileActiveFile = Join-Path $ConfDir 'profile.active'
$ProfileBackupFile = Join-Path $ConfDir 'profile.backup.reg'
$ProfileCatalog = Join-Path $repoRoot 'eurozone-profiles.tsv'
$InternationalKey = Join-Path $tempRoot 'fake-registry'
$GeoKey = Join-Path $InternationalKey 'Geo'
$InternationalRegistryKey = 'MOCK\International'
$script:FakeRegistry = @{ "$InternationalKey|LocaleName" = 'en-US'; "$InternationalKey|iMeasure" = '1'; "$InternationalKey|custom-value" = 42 }
$script:FailName = ''
$script:FailImport = $false

function Set-Culture($CultureInfo) { $script:FakeRegistry["$InternationalKey|LocaleName"] = $CultureInfo.Name }
function Set-WinHomeLocation($GeoId) { $script:FakeRegistry["$GeoKey|Nation"] = [string]$GeoId }
function New-ItemProperty {
    [CmdletBinding()] param($LiteralPath, $Name, $Value, $PropertyType, [switch]$Force)
    if ($script:FailName -eq $Name) { $script:FailName = ''; throw 'injected settings write failure' }
    if ($PropertyType -ne 'String') { throw 'Regional Windows values must be strings' }
    $script:FakeRegistry["$LiteralPath|$Name"] = $Value
}
function Get-ItemPropertyValue {
    [CmdletBinding()] param($LiteralPath, $Name)
    return $script:FakeRegistry["$LiteralPath|$Name"]
}
function Export-RegionSnapshot([string]$Path) {
    if (Test-Path -LiteralPath $Path) { throw 'Snapshot would overwrite baseline' }
    $script:FakeRegistry | Export-Clixml -LiteralPath $Path
}
function Assert-RegionBackup {
    if (-not [IO.File]::Exists($ProfileBackupFile)) { throw 'No backup' }
    $null = Import-Clixml -LiteralPath $ProfileBackupFile
}
function Import-RegionSnapshot([string]$Path) {
    if ($script:FailImport -and $Path -eq $ProfileBackupFile) {
        $script:FailImport = $false
        $script:FakeRegistry.Clear()
        throw 'injected restore failure'
    }
    $script:FakeRegistry = Import-Clixml -LiteralPath $Path
}
$script:Notices = 0
function Send-RegionChangeNotice { $script:Notices++ }
function Assert([bool]$Condition, [string]$Message) { if (-not $Condition) { throw $Message } }
function State {
    return (($script:FakeRegistry.GetEnumerator() | Sort-Object Key | ForEach-Object { '{0}={1}:{2}' -f $_.Key, $_.Value.GetType().Name, $_.Value }) -join "`n")
}
function Expect-Failure([scriptblock]$Action, [string]$Message) {
    $failed = $false
    try { & $Action } catch { $failed = $true }
    Assert $failed $Message
}
try {
    $baseline = State
    $profiles = @(Get-RegionProfiles)
    Assert ($profiles.Count -eq 31) 'Unexpected profile catalog size'
    foreach ($profile in $profiles) {
        $plan = Get-RegionPlan $profile.id
        Assert ($plan.Values.iMeasure -eq '0') 'Metric regression: Windows 1 is US, not metric'
        Assert ($plan.Values.iPaperSize -eq '9') 'A4 missing'
        Assert ($plan.Values.iFirstDayOfWeek -eq '0' -and $plan.Values.iFirstWeekOfYear -eq '2') 'Monday/ISO week missing'
        Assert ($plan.Values.sShortTime -ceq 'HH:mm' -and $plan.Values.sTimeFormat -ceq 'HH:mm:ss') '24-hour clock missing'
        Assert ($plan.Values.iCurrDigits -eq '2' -and [int][char]$plan.Values.sCurrency -eq 8364) 'Euro formatting missing'
        Assert ($plan.Values.iCalendarType -eq '1') 'Gregorian calendar missing'
        Assert ($plan.Region.GeoId -gt 0) 'Home country missing'
    }
    Show-RegionPreview 'DE'
    Assert (-not (Test-Path $ConfDir)) 'Read-only plan/preview created config'
    Expect-Failure { Get-RegionPlan 'unknown-country' } 'Invalid profile accepted'
    Assert ((State) -ceq $baseline) 'Preview changed fake OS state'

    $pathSetup = $ast.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -eq '$InstallDir'
    } | Select-Object -First 1
    Assert ($null -ne $pathSetup) 'Could not isolate the argument parser'
    New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
    $parserPath = Join-Path $tempRoot 'parser-only.ps1'
    $prefix = [IO.File]::ReadAllText($scriptPath).Substring(0, $pathSetup.Extent.StartOffset)
    [IO.File]::WriteAllText($parserPath, ($prefix + "`nexit 0`n"))
    $hostExe = (Get-Process -Id $PID).Path
    $invalidCases = @(
        @('--profile'), @('--setup','DE','stray'), @('--preview','DE','stray'),
        @('--restore-profile','stray'), @('--list-profiles','stray'),
        @('--verify-profile','bad'), @('--convert','bad'), @('--doctor','bad'), @('--install','bad'), @('--off','bad'), @('--app','bad'), @('--uninstall','bad'), @('--unknown'), @('--config-dir'), @('--install-dir'),
        @('--profile','--help'), @('--preview','--help'),
        @('--config-dir','one','--config-dir','two','--help')
    )
    foreach ($case in $invalidCases) {
        $null = & $hostExe -NoProfile -File $parserPath @case
        Assert ($LASTEXITCODE -ne 0) ('Parser accepted: ' + ($case -join ' '))
    }
    foreach ($case in @(@('--preview','DE'), @('--version'), @('--install'), @('--uninstall'), @('--on'), @('--off'), @('--app'), @('--status'), @('--verify-profile'), @('--doctor'), @('--convert'), @('7'), @('restore-profile'))) {
        $null = & $hostExe -NoProfile -File $parserPath @case
        Assert ($LASTEXITCODE -eq 0) ('Parser rejected: ' + ($case -join ' '))
    }
    Assert (-not (Test-Path $ConfDir)) 'Argument parsing created configuration'

    $sample = Join-Path $tempRoot 'registry.reg'
    $sampleRegistry = @'
Windows Registry Editor Version 5.00

[HKEY_CURRENT_USER\Control Panel\International]
"LocaleName"="es-ES"
"sDecimal"=","
"sCurrency"="EUR"
"sShortDate"="dd\\MM\\yyyy"
"sTimeFormat"="h \"h\" mm"
"sPositiveSign"=""
"not-owned"=dword:00000002

[HKEY_CURRENT_USER\Control Panel\International\Geo]
"Nation"="217"
"Name"="ES"

[HKEY_CURRENT_USER\Control Panel\International\User Profile]
"LocaleName"="wrong"
[HKEY_CURRENT_USER\Software\Test]
"sDecimal"="wrong"
'@
    [IO.File]::WriteAllText($sample, $sampleRegistry, [Text.Encoding]::Unicode)
    $read = Read-RegionSnapshot $sample
    Assert ($read.International.LocaleName -ceq 'es-ES' -and $read.International.sDecimal -ceq ',') 'Included unrelated sections'
    Assert ($read.International.sTimeFormat -ceq 'h "h" mm' -and $read.International.sShortDate -ceq 'dd\MM\yyyy') 'Escaped text decoded incorrectly'
    Assert ($read.International.sPositiveSign -ceq '' -and $read.Geo.Name -ceq 'ES') 'Missing empty string or country'
    Assert (-not $read.International.ContainsKey('not-owned')) 'Unowned registry name included'
    foreach ($name in $plan.Values.Keys) {
        Assert ($name -in (Get-RegionFieldNames)) "No restoration rule for $name"
    }
    foreach ($malformed in @('empty', $sampleRegistry.Replace('sDecimal','sDecimalMissing'),
        $sampleRegistry.Replace('"sCurrency"="EUR"', '"sCurrency"=dword:00000001'))) {
        [IO.File]::WriteAllText($sample, $malformed, [Text.Encoding]::Unicode)
        Expect-Failure { Read-RegionSnapshot $sample } 'Malformed regional snapshot accepted'
    }
    Expect-Failure { Confirm-RegionProfile } 'Verification accepted a missing profile'

    Set-RegionProfile 'IE-EN'
    Confirm-RegionProfile
    Assert (Test-Path $ProfileBackupFile) 'Baseline not saved'
    Assert ($script:Notices -eq 1) 'Apply did not notify running applications'
    $backupBytes = [Convert]::ToBase64String([IO.File]::ReadAllBytes($ProfileBackupFile))
    $first = State
    $held = [IO.File]::Open((Join-Path $ConfDir '.profile.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    try { Expect-Failure { Set-RegionProfile 'FR' } 'Concurrent change was allowed' }
    finally { $held.Dispose() }
    Assert ((State) -ceq $first) 'Concurrent switch touched settings'
    [IO.File]::WriteAllText($ProfileBackupFile, 'broken')
    Expect-Failure { Set-RegionProfile 'DE' } 'Switched with a broken backup'
    Expect-Failure { Restore-RegionProfile } 'Restored a broken backup'
    Assert ((State) -ceq $first) 'Invalid backup touched settings'
    [IO.File]::WriteAllBytes($ProfileBackupFile, [Convert]::FromBase64String($backupBytes))
    $firstActive = [IO.File]::ReadAllText($ProfileActiveFile)
    $script:FailName = 'sTimeFormat'
    Expect-Failure { Set-RegionProfile 'FR' } 'Injected apply failure was swallowed'
    Assert ((State) -ceq $first) 'Failed switch did not roll back all settings'
    Assert ([IO.File]::ReadAllText($ProfileActiveFile) -ceq $firstActive) 'Failed switch changed active metadata'
    Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes($ProfileBackupFile)) -eq $backupBytes) 'Switch replaced original backup'

    Set-RegionProfile 'FR'
    Assert ($script:FakeRegistry["$InternationalKey|LocaleName"] -eq 'fr-FR') 'Profile switch did not apply culture'
    Assert ([Convert]::ToBase64String([IO.File]::ReadAllBytes($ProfileBackupFile)) -eq $backupBytes) 'Successful switch replaced original backup'
    Confirm-RegionProfile
    $script:FakeRegistry["$InternationalKey|iMeasure"] = '1'
    Expect-Failure { Confirm-RegionProfile } 'Verification missed a manual change to measurement units'
    $script:FakeRegistry["$InternationalKey|iMeasure"] = '0'
    $second = State
    $script:FailImport = $true
    Expect-Failure { Restore-RegionProfile } 'Injected restore failure was swallowed'
    Assert ((State) -ceq $second) 'Failed restore did not recover current settings'
    Assert (Test-Path $ProfileBackupFile) 'Failed restore consumed backup'
    Assert (Test-Path $ProfileActiveFile) 'Failed restore lost active metadata'

    Restore-RegionProfile
    Assert ((State) -ceq $baseline) 'Restore lost original types/values or kept added values'
    Assert (-not (Test-Path $ProfileBackupFile)) 'Successful restore did not consume backup'
    Assert ($script:Notices -eq 5) 'Rollback or restore did not notify running applications'
    Assert (-not (Test-Path $ProfileActiveFile)) 'Successful restore left active metadata'
    Expect-Failure { Restore-RegionProfile } 'Restore accepted missing backup'
    'Isolated Windows plans, preview, apply/switch/restore and rollback PASS'
} finally {
    Microsoft.PowerShell.Management\Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
