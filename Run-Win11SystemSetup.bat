@echo off
setlocal

:: Stage 2 (One-Time, Run by sysman after reboot): Machine-Wide System Setup in PowerShell 7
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
    echo.
    pause
    exit /b 1
)

pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Invoke-Win11SystemSetup.ps1" %*
set "EXIT_CODE=%errorlevel%"

echo.
pause
exit /b %EXIT_CODE%
