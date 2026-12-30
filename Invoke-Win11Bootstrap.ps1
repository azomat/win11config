#Requires -Version 5.1
#Requires -RunAsAdministrator

[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$NoReboot,
    [string]$LogDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = if ($PSScriptRoot) { $PSScriptRoot } else { $PWD.Path }
if (-not $LogDirectory) {
    $LogDirectory = Join-Path $scriptRoot 'Logs'
}

#region Helpers

function Write-Section {
    param([string]$Message)
    Write-Host "`n=== $Message ===" -ForegroundColor Cyan
}

function Install-PowerShell7 {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Installing PowerShell 7'

    if (Get-Command -Name 'pwsh' -ErrorAction SilentlyContinue) {
        Write-Host 'PowerShell 7 (pwsh) is already installed. Skipping.' -ForegroundColor DarkGray
        return
    }

    # Ensure Winget is available (register App Installer if missing on a fresh Windows 11 PC)
    if (-not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess('Microsoft.DesktopAppInstaller', 'Register App Installer (Winget)')) {
            Write-Host 'Winget not found in PATH. Attempting to register App Installer...'
            Add-AppxPackage -RegisterByFamilyName -MainPackage 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -ErrorAction SilentlyContinue
        }

        if (-not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue)) {
            throw 'Winget is unavailable. Update "App Installer" from the Microsoft Store or install PowerShell 7 manually, then re-run.'
        }
    }

    if ($PSCmdlet.ShouldProcess('Microsoft.PowerShell', 'Install PowerShell 7 via Winget')) {
        Write-Host 'Updating Winget sources...'
        & winget source update --disable-interactivity | Out-Null

        Write-Host 'Installing Microsoft.PowerShell...'
        $wingetArgs = @(
            'install'
            '--id', 'Microsoft.PowerShell'
            '--exact'
            '--silent'
            '--accept-package-agreements'
            '--accept-source-agreements'
            '--disable-interactivity'
        )

        & winget @wingetArgs
        $exitCode = $LASTEXITCODE

        # 0 = Success; -1978335189 (0x8A15002B) = Already installed / no newer version available
        if ($exitCode -eq 0) {
            Write-Host 'PowerShell 7 installed successfully.' -ForegroundColor Green
        } elseif ($exitCode -eq -1978335189) {
            Write-Host 'PowerShell 7 is already up to date.' -ForegroundColor DarkGray
        } else {
            throw "Failed to install Microsoft.PowerShell (Winget exit code: $exitCode)"
        }
    }
}

#endregion

#region Modules

. (Join-Path $scriptRoot 'Set-SystemSettings.ps1')

#endregion

#region Execution

# Always create the log directory and transcript, even during a -WhatIf dry run
if (-not (Test-Path -Path $LogDirectory)) {
    New-Item -Path $LogDirectory -ItemType Directory -Force -WhatIf:$false | Out-Null
}

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$modeTag   = if ($WhatIfPreference) { 'DRYRUN' } else { 'RUN' }
$logFile   = Join-Path $LogDirectory "Win11Bootstrap_${modeTag}_${timestamp}.log"
$completed = $false

Start-Transcript -Path $logFile -WhatIf:$false | Out-Null

try {
    Write-Host "Windows 11 Bootstrap Script started ($modeTag mode)" -ForegroundColor Yellow
    Write-Host "Log file: $logFile"

    Install-PowerShell7
    Set-SystemSettings

    $completed = $true
    Write-Host "`nBootstrap steps finished." -ForegroundColor Green
} finally {
    Stop-Transcript -WhatIf:$false | Out-Null
}

if ($completed -and -not $NoReboot) {
    if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Restart computer to apply pagefile and environment changes')) {
        Write-Host 'Rebooting system now...' -ForegroundColor Yellow
        Restart-Computer -Force
    }
} elseif ($completed -and $NoReboot) {
    Write-Host 'Reboot skipped (-NoReboot specified). Please reboot before running Invoke-Win11Config.ps1 in PowerShell 7.' -ForegroundColor Yellow
}

#endregion
