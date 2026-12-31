function Set-SystemDefaults {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Applying Machine-Wide Windows 11 Defaults & Policies'

    # 1. Disable Taskbar & Lock Screen Widgets via machine policy (requires UCPD disabled during bootstrap)
    Write-Host 'Applying machine policies to disable Taskbar and Lock Screen Widgets...'
    $dshPolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'
    try {
        Set-RegistryValue -Path $dshPolicyPath -Name 'AllowNewsAndInterests'      -Value 0 -Type DWord
        Set-RegistryValue -Path $dshPolicyPath -Name 'DisableWidgetsOnLockScreen' -Value 1 -Type DWord
    } catch [System.UnauthorizedAccessException] {
        Write-Warning 'Blocked by UCPD while setting Dsh Widgets policies. Run Invoke-Win11SystemBootstrap.ps1 and reboot first, then re-run.'
    }

    # 2. Time zone (US Eastern - New York)
    Write-Host 'Setting system time zone to US Eastern (New York)...'
    if ($PSCmdlet.ShouldProcess('Time Zone', "Set time zone to 'Eastern Standard Time'")) {
        Set-TimeZone -Id 'Eastern Standard Time'
    }

    # 3. Delete shortcuts from Public Desktop (applies to all users)
    Write-Host 'Removing Public Desktop shortcuts...'
    $publicDesktop = [Environment]::GetFolderPath('CommonDesktopDirectory')
    if ($publicDesktop -and (Test-Path -Path $publicDesktop -ErrorAction SilentlyContinue)) {
        $shortcuts = Get-ChildItem -Path $publicDesktop -File -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in @('.lnk', '.url') }

        foreach ($shortcut in $shortcuts) {
            if ($PSCmdlet.ShouldProcess($shortcut.FullName, 'Delete Public Desktop shortcut')) {
                Remove-Item -Path $shortcut.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }

    Write-Host 'Machine-wide defaults module complete.' -ForegroundColor Green
}
