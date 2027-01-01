@echo off
setlocal
cd /d "%~dp0"
set "runner=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" set "runner=%ProgramFiles%\PowerShell\7\pwsh.exe"
"%runner%" -NoLogo -NoProfile -STA -File "%~dp0Open-Console.ps1"
if errorlevel 1 pause
