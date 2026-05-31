@echo off
REM ===========================================================================
REM  BlueShield launcher
REM  Double-click this file to start the toolkit. It bypasses the PowerShell
REM  execution policy for this single run and the script then self-elevates
REM  to Administrator (a UAC prompt will appear).
REM ===========================================================================
setlocal
set "PS1=%~dp0BlueShield.ps1"

if not exist "%PS1%" (
    echo [ERROR] BlueShield.ps1 was not found next to this launcher.
    echo Expected: "%PS1%"
    pause
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS1%" %*
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo BlueShield exited with code %ERRORLEVEL%.
    pause
)
endlocal
