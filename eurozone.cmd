@echo off
REM Eurozone for Windows 10 and 11
setlocal
set "SCRIPT=%~dp0eurozone.ps1"
if not exist "%SCRIPT%" (
  echo error: eurozone.ps1 missing next to eurozone.cmd
  exit /b 1
)
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not "%~1"=="" goto cli
"%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%" --app
if errorlevel 1 pause
exit /b %ERRORLEVEL%
:cli
"%PS%" -NoProfile -STA -ExecutionPolicy Bypass -File "%SCRIPT%" %*
exit /b %ERRORLEVEL%
