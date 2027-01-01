#Requires -Version 7.0
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Stage 3 (Per-User, Elevated): Applies per-user Windows 11 configuration, apps, and personalization.
.DESCRIPTION
    Runs in PowerShell 7 as Administrator for each user account (starting with sysman,
    then each new Microsoft or work user):
      - Privacy, telemetry, Copilot, Start/Search suggestions, and Content Delivery settings
      - OneDrive backup migration, uninstall, policies, and shell folder cleanup
      - Built-in bloatware removal & DISM deprovisioning
      - Winget application installations (letting Winget pick the default scope; skips already-installed machine apps)
      - Interactive installation of additional non-Winget apps (e.g., Microsoft 365)
      - Per-user TEMP/TMP, theme/colors/accent, Metal blue wallpaper & lock screen, taskbar alignment & pins,
        screensaver, classic context menu, Dynamic Lighting, File Explorer & Control Panel view,
        24-hour time format, Edge policies & Vertical Tabs, PowerToys, default app associations,
        Windows Terminal, Open-Shell, and Desktop shortcut cleanup
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Only,
    [string[]]$Skip,
    [string]$LogDirectory
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptRoot = $PSScriptRoot ? $PSScriptRoot : $PWD.Path

#region Helpers

function Write-Section {
    param([string]$Message)
    Write-Host "`n=== $Message ===" -ForegroundColor Cyan
}

function Set-RegistryValue {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][AllowEmptyString()]$Value,
        [ValidateSet('String', 'ExpandString', 'DWord', 'QWord', 'Binary', 'MultiString')]
        [string]$Type = 'DWord'
    )

    if ($PSCmdlet.ShouldProcess("$Path\$Name", "Set $Type = '$Value'")) {
        if (-not (Test-Path -Path $Path)) {
            New-Item -Path $Path -Force | Out-Null
        }
        Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type $Type
    }
}

#endregion

#region Modules

. (Join-Path $scriptRoot 'Set-PrivacyDefaults.ps1')
. (Join-Path $scriptRoot 'Remove-OneDrive.ps1')
. (Join-Path $scriptRoot 'Remove-WindowsBloatware.ps1')
. (Join-Path $scriptRoot 'Install-WingetApps.ps1')
. (Join-Path $scriptRoot 'Install-Apps.ps1')
. (Join-Path $scriptRoot 'Set-PersonalizationSettings.ps1')

#endregion

#region Execution Plan

$modules = @(
    @{ Name = 'Privacy';         Action = { Set-PrivacyDefaults } }
    @{ Name = 'OneDrive';        Action = { Remove-OneDrive } }
    @{ Name = 'Bloatware';       Action = { Remove-WindowsBloatware } }
    @{ Name = 'WingetApps';      Action = { Install-WingetApps } }
    @{ Name = 'Apps';            Action = { Install-Apps } }
    @{ Name = 'Personalization'; Action = { Set-PersonalizationSettings } }
)

# Default to <repo>\Logs, falling back to %LOCALAPPDATA%\Win11Config\Logs if non-admin user cannot write to repo folder
if (-not $LogDirectory) {
    $candidateLogDir = Join-Path $scriptRoot 'Logs'
    try {
        if (-not (Test-Path -Path $candidateLogDir)) {
            New-Item -Path $candidateLogDir -ItemType Directory -Force -WhatIf:$false | Out-Null
        }
        $probeFile = Join-Path $candidateLogDir ".write_test_$([guid]::NewGuid().ToString('N'))"
        [System.IO.File]::WriteAllText($probeFile, '')
        Remove-Item -Path $probeFile -Force -ErrorAction SilentlyContinue
        $LogDirectory = $candidateLogDir
    } catch {
        $LogDirectory = Join-Path $env:LOCALAPPDATA 'Win11Config\Logs'
    }
}

if (-not (Test-Path -Path $LogDirectory)) {
    New-Item -Path $LogDirectory -ItemType Directory -Force -WhatIf:$false | Out-Null
}

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$modeTag   = $WhatIfPreference ? 'DRYRUN' : 'RUN'
$safeUser  = $env:USERNAME -replace '[^a-zA-Z0-9_-]', '_'
$logFile   = Join-Path $LogDirectory "Win11UserConfig_${safeUser}_${modeTag}_${timestamp}.log"

Start-Transcript -Path $logFile -WhatIf:$false | Out-Null

try {
    Write-Host "Windows 11 User Config (Stage 3) started for user '$env:USERNAME' ($modeTag mode)" -ForegroundColor Yellow
    Write-Host "Log file: $logFile"

    foreach ($mod in $modules) {
        if ($Only -and ($mod.Name -notin $Only)) {
            Write-Host "Skipping [$($mod.Name)] (not in -Only list)." -ForegroundColor DarkGray
            continue
        }
        if ($Skip -and ($mod.Name -in $Skip)) {
            Write-Host "Skipping [$($mod.Name)] (excluded by -Skip)." -ForegroundColor DarkGray
            continue
        }

        try {
            & $mod.Action
        } catch {
            Write-Error "Module [$($mod.Name)] failed: $_"
        }
    }

    Write-Host "`nStage 3 (User Config) finished for '$env:USERNAME'." -ForegroundColor Green
} finally {
    Stop-Transcript | Out-Null
}

#endregion
