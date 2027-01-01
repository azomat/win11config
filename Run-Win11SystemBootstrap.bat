@echo off
setlocal

:: Stage 1 (One-Time, Run by sysman): System Bootstrap in Windows PowerShell 5.1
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

:: Allow unsigned local scripts in Windows PowerShell 5.1 (machine-wide)
powershell.exe -NoProfile -Command "Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force"

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Invoke-Win11SystemBootstrap.ps1" %*
exit /b %errorlevel%
