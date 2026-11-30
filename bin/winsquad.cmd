@echo off
rem winsquad launcher: runs the PowerShell CLI with -ExecutionPolicy Bypass,
rem so it works under the default Restricted policy without changing it.
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\src\winsquad.ps1" %*
exit /b %ERRORLEVEL%
