@echo off
setlocal

:: Stage 3 (Per-User, Elevated): User Configuration, Apps & Personalization in PowerShell 7
:: Self-elevate via UAC if not already running as Administrator
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator privileges...
    if "%~1"=="" (
        powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    ) else (
        powershell.exe -NoProfile -Command "Start-Process -FilePath '%~f0' -ArgumentList '%*' -Verb RunAs"
    )
    exit /b
)

:: Ensure working directory is the repository folder (UAC elevation defaults to System32)
cd /d "%~dp0"

where pwsh.exe >nul 2>&1
if %errorlevel% neq 0 (
    echo PowerShell 7 ^(pwsh.exe^) was not found in PATH.
    echo Please run Run-Win11SystemBootstrap.bat first and reboot, then try again.
    exit /b 1
)

:: Allow unsigned local PowerShell 7 scripts (including the Oh My Posh profile) for this user
:: Note: MSIX/Winget-installed PowerShell 7 blocks -Scope LocalMachine (WindowsApps is read-only), so -Scope CurrentUser is used here
pwsh.exe -NoProfile -Command "Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force"

pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Invoke-Win11UserConfig.ps1" %*
exit /b %errorlevel%
