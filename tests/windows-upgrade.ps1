$ErrorActionPreference = 'Stop'
if ($env:EUROZONE_ALLOW_OS_TESTS -ne '1' -or $env:GITHUB_ACTIONS -ne 'true') {
    throw 'Only run this test in an isolated GitHub Windows runner.'
}
$root = Split-Path -Parent $PSScriptRoot
$tempRoot = Join-Path $env:RUNNER_TEMP ('eurozone-upgrade-' + [guid]::NewGuid().ToString('N'))
$previous = Join-Path $tempRoot 'previous-setup.exe'
$installed = Join-Path $tempRoot 'eurozone'
$exe = Join-Path $installed 'Eurozone.exe'
$settings = Join-Path $tempRoot 'roaming\eurozone'
$mode = Join-Path $settings 'mode'
$backup = Join-Path $settings 'profile.backup.reg'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$uninstallKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\Eurozone'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$script = Join-Path $installed 'eurozone.ps1'
if ((Test-Path $uninstallKey) -or (Get-ItemProperty -LiteralPath $runKey -ErrorAction SilentlyContinue).eurozone) {
    throw 'An existing Eurozone installation is present.'
}
$null = [IO.Directory]::CreateDirectory($tempRoot)
function Start-TestApp([string]$Path, [string]$Action) {
    $info = [Diagnostics.ProcessStartInfo]::new($Path, $Action)
    $info.UseShellExecute = $false
    $info.EnvironmentVariables['LOCALAPPDATA'] = $tempRoot
    $info.EnvironmentVariables['APPDATA'] = Join-Path $tempRoot 'roaming'
    $process = [Diagnostics.Process]::Start($info)
    try {
        if (-not $process.WaitForExit(40000) -or $process.ExitCode -ne 0) { throw "Failed to run $Path $Action" }
    } finally { $process.Dispose() }
}

function Invoke-Installed([string[]]$Arguments) {
    & $ps -NoProfile -ExecutionPolicy Bypass -File $script @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Installed command failed $Arguments" }
}

try {
    Invoke-WebRequest -Uri 'https://github.com/Master0fFate/eurozone/releases/download/v3.1.0/Eurozone-Setup.exe' -OutFile $previous
    if ((Get-FileHash $previous).Hash -ne '4b3ced47f327469425dcfcfca94b361a3ec055a28e36a815e6db4d2c88ee82c1') {
        throw 'Prior installer does not match the published digest.'
    }
    Start-TestApp $previous '--install'
    if ((Get-ItemPropertyValue $uninstallKey DisplayVersion) -ne '3.1.0') { throw 'Incorrect prior installation' }
    Start-TestApp $exe '--on'
    Start-TestApp $exe '--status'
    Invoke-Installed @('--profile','DE')
    $saved = (Get-FileHash $backup).Hash
    $started = Get-ItemPropertyValue $runKey eurozone
    if ((Get-Content $mode) -ne 'euro' -or $started -ne ('"{0}" --startup' -f $exe)) { throw 'Incomplete prior configuration' }
    Start-TestApp (Join-Path $root 'Eurozone.exe') '--install'
    if ((Get-ItemPropertyValue $uninstallKey DisplayVersion) -ne '3.2.0') { throw 'Upgrade did not replace registration' }
    Start-TestApp $exe '--status'
    if ((Get-Content $mode) -ne 'euro' -or (Get-ItemPropertyValue $runKey eurozone) -ne $started) { throw 'Lost startup or mode' }
    if ((Get-FileHash $backup).Hash -ne $saved) { throw 'Upgrade overwrote the original backup' }
    if (-not (Test-Path (Join-Path $installed 'Eurozone-Converter.html'))) { throw 'Missing converter after upgrade' }
    Invoke-Installed @('--verify-profile')
    Invoke-Installed @('--restore-profile')
    Start-TestApp $exe '--off'
    Invoke-Installed @('--uninstall')
    if ((Test-Path $uninstallKey) -or (Test-Path $exe) -or (Test-Path $backup)) { throw 'Upgraded copy did not uninstall cleanly' }
    'Windows v3.1.0 published installer to v3.2.0 upgrade, active shortcut and region recovery PASS'
} finally {
    if (Test-Path $exe) { Start-TestApp $exe '--shutdown' }
    Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}
