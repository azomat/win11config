#Requires -Version 7.0
#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Stage 2 (One-Time, Run by sysman after reboot): Applies machine-wide Windows 11 configuration.
.DESCRIPTION
    Runs in PowerShell 7 as Administrator after the Stage 1 reboot:
      - Power settings (Balanced plan, Best Performance overlay, timeouts, Energy Saver, Power button)
      - Machine-wide privacy & telemetry policies and services
      - Machine-wide OneDrive uninstall, policies, and Default User hive cleanup
      - Built-in bloatware removal & DISM deprovisioning
      - Machine-wide defaults (Widgets policies, Lock screen Metal blue, Time zone, Edge policies, DISM default apps, Public Desktop cleanup)
      - Re-enables the UCPD driver
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Only,
    [string[]]$Skip,
    [switch]$Reboot,
    [string]$LogDirectory = (Join-Path ($PSScriptRoot ? $PSScriptRoot : $PWD.Path) 'Logs')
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

. (Join-Path $scriptRoot 'Set-PowerSettings.ps1')
. (Join-Path $scriptRoot 'Set-PrivacyDefaults.ps1')
. (Join-Path $scriptRoot 'Remove-OneDrive.ps1')
. (Join-Path $scriptRoot 'Remove-WindowsBloatware.ps1')
. (Join-Path $scriptRoot 'Set-SystemDefaults.ps1')

#endregion

#region Execution Plan

$modules = @(
    @{ Name = 'Power';          Action = { Set-PowerSettings } }
    @{ Name = 'SystemPrivacy';  Action = { Set-PrivacyDefaults -Scope Machine } }
    @{ Name = 'SystemOneDrive'; Action = { Remove-OneDrive -Scope Machine } }
    @{ Name = 'Bloatware';      Action = { Remove-WindowsBloatware } }
    @{ Name = 'SystemDefaults'; Action = { Set-SystemDefaults } }
)

if (-not (Test-Path -Path $LogDirectory)) {
    New-Item -Path $LogDirectory -ItemType Directory -Force -WhatIf:$false | Out-Null
}

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$modeTag   = $WhatIfPreference ? 'DRYRUN' : 'RUN'
$logFile   = Join-Path $LogDirectory "Win11SystemSetup_${modeTag}_${timestamp}.log"
$completed = $false

Start-Transcript -Path $logFile -WhatIf:$false | Out-Null

try {
    Write-Host "Windows 11 System Setup (Stage 2) started ($modeTag mode)" -ForegroundColor Yellow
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

    # Re-enable UCPD (UserChoice Protection Driver) if it was disabled during Stage 1 bootstrap
    $ucpdRegPath = 'HKLM:\SYSTEM\CurrentControlSet\Services\UCPD'
    if (Test-Path -Path $ucpdRegPath) {
        Write-Section 'Re-enabling UCPD Driver'
        Set-RegistryValue -Path $ucpdRegPath -Name 'Start' -Value 3 -Type DWord
        if ($PSCmdlet.ShouldProcess('\Microsoft\Windows\AppxDeploymentClient\UCPD velocity', 'Enable scheduled task')) {
            Enable-ScheduledTask -TaskPath '\Microsoft\Windows\AppxDeploymentClient\' -TaskName 'UCPD velocity' -ErrorAction SilentlyContinue | Out-Null
        }
    }

    $completed = $true
    Write-Host "`nStage 2 (System Setup) finished. Next: run Invoke-Win11UserConfig.ps1 for sysman and for each new user." -ForegroundColor Green
} finally {
    Stop-Transcript | Out-Null
}

if ($completed -and $Reboot) {
    if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Restart computer to complete Stage 2 system setup')) {
        Write-Host 'Rebooting system now...' -ForegroundColor Yellow
        Restart-Computer -Force
    }
}

#endregion
