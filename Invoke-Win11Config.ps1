#Requires -Version 7.0
#Requires -RunAsAdministrator

[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Only,
    [string[]]$Skip,
    [switch]$NoReboot,
    [string]$LogDirectory = (Join-Path ($PSScriptRoot ? $PSScriptRoot : $PWD.Path) 'Logs')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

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

. .\Set-PowerSettings.ps1
. .\Set-PrivacyDefaults.ps1
. .\Remove-OneDrive.ps1
. .\Remove-WindowsBloatware.ps1
. .\Install-WingetApps.ps1
. .\Set-PersonalizationSettings.ps1

#endregion

#region Execution Plan

$modules = @(
    @{ Name = 'Power';           Action = { Set-PowerSettings } }
    @{ Name = 'Privacy';         Action = { Set-PrivacyDefaults } }
    @{ Name = 'OneDrive';        Action = { Remove-OneDrive } }
    @{ Name = 'Bloatware';       Action = { Remove-WindowsBloatware } }
    @{ Name = 'WingetApps';      Action = { Install-WingetApps } }
    @{ Name = 'Personalization'; Action = { Set-PersonalizationSettings } }
)

# Always create the log directory and transcript, even during a -WhatIf dry run
if (-not (Test-Path $LogDirectory)) {
    New-Item -Path $LogDirectory -ItemType Directory -Force -WhatIf:$false | Out-Null
}

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$modeTag   = $WhatIfPreference ? 'DRYRUN' : 'RUN'
$logFile   = Join-Path $LogDirectory "Win11Config_${modeTag}_${timestamp}.log"
$completed = $false

Start-Transcript -Path $logFile -WhatIf:$false | Out-Null

try {
    Write-Host "Windows 11 Config Script started ($modeTag mode)" -ForegroundColor Yellow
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

    # Re-enable UCPD (UserChoice Protection Driver) if it was disabled during bootstrap
    $ucpdRegPath = 'HKLM:\SYSTEM\CurrentControlSet\Services\UCPD'
    if (Test-Path -Path $ucpdRegPath) {
        Write-Section 'Re-enabling UCPD Driver'
        Set-RegistryValue -Path $ucpdRegPath -Name 'Start' -Value 3 -Type DWord
        if ($PSCmdlet.ShouldProcess('\Microsoft\Windows\AppxDeploymentClient\UCPD velocity', 'Enable scheduled task')) {
            Enable-ScheduledTask -TaskPath '\Microsoft\Windows\AppxDeploymentClient\' -TaskName 'UCPD velocity' -ErrorAction SilentlyContinue | Out-Null
        }
    }

    $completed = $true
    Write-Host "`nAll selected modules finished." -ForegroundColor Green
} finally {
    Stop-Transcript | Out-Null
}

if ($completed -and -not $NoReboot) {
    if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Restart computer to complete Windows 11 configuration')) {
        Write-Host 'Rebooting system now...' -ForegroundColor Yellow
        Restart-Computer -Force
    }
} elseif ($completed -and $NoReboot) {
    Write-Host 'Reboot skipped (-NoReboot specified). Please reboot to finish applying all settings.' -ForegroundColor Yellow
}

#endregion