@echo off
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Stop-LocalHost.ps1"
if errorlevel 1 pause
endlocal
