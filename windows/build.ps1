# Windows 10/11, using the .NET Framework compiler shipped with Windows.
param([Parameter(Mandatory)][string]$OutputPath)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$csc = Join-Path $env:SystemRoot 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
$resources = foreach ($name in 'eurozone.ps1','eurozone.cmd','eurozone-profiles.tsv') {
    '/resource:{0},{1}' -f (Join-Path $root $name), $name
}
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /codepage:65001 /warnaserror /reference:System.Windows.Forms.dll /reference:System.Drawing.dll "/win32icon:$PSScriptRoot\Eurozone.ico" "/out:$OutputPath" @resources "$PSScriptRoot\Eurozone.cs" "$PSScriptRoot\MainWindow.cs" "$PSScriptRoot\Setup.cs"
if ($LASTEXITCODE -ne 0) { throw 'Could not build Eurozone.exe with the Windows .NET Framework compiler.' }
