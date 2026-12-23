@echo off
rem Lance install.ps1 (double-clic possible). ASCII et fins de ligne CRLF obligatoires.
rem "Bypass" ne vaut que pour cette execution : la strategie de Windows n'est pas modifiee.
setlocal
rem Lance depuis PowerShell 7, powershell.exe heriterait de modules incompatibles.
set "PSModulePath="
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "CODE=%ERRORLEVEL%"
echo.
pause
exit /b %CODE%
