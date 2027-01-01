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

    # 3. Machine-wide security hardening (Defender PUA & Network Protection, LLMNR disabled, BitLocker check)
    Write-Host 'Applying machine-wide security hardening...'
    if (Get-Command -Name 'Set-MpPreference' -ErrorAction SilentlyContinue) {
        if ($PSCmdlet.ShouldProcess('Windows Defender', 'Enable PUA Protection and Network Protection')) {
            try {
                Set-MpPreference -PUAProtection Enabled -EnableNetworkProtection Enabled -ErrorAction Stop
            } catch {
                Write-Warning "Could not update Windows Defender preferences (may be managed by Tamper Protection or third-party AV): $($_.Exception.Message)"
            }
        }
    } else {
        Write-Warning 'Set-MpPreference cmdlet not available; skipping Windows Defender PUA/Network Protection.'
    }

    # Disable LLMNR (Link-Local Multicast Name Resolution) to prevent local-network credential capture
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient' -Name 'EnableMulticast' -Value 0 -Type DWord

    # Check BitLocker / Device Encryption status on the system drive
    if (Get-Command -Name 'Get-BitLockerVolume' -ErrorAction SilentlyContinue) {
        try {
            $sysVol = Get-BitLockerVolume -MountPoint $env:SystemDrive -ErrorAction Stop
            if ($sysVol.ProtectionStatus -ne 'On') {
                Write-Warning "BitLocker / Device Encryption is NOT active on $env:SystemDrive (VolumeStatus: $($sysVol.VolumeStatus), ProtectionStatus: $($sysVol.ProtectionStatus)). Enable encryption if this is a laptop or portable device."
            } else {
                Write-Host "BitLocker protection is active on $env:SystemDrive." -ForegroundColor Green
            }
        } catch {
            Write-Warning "Could not check BitLocker status on $($env:SystemDrive): $($_.Exception.Message)"
        }
    }

    # 4. Performance: Enable Hardware-Accelerated GPU Scheduling (HAGS)
    Write-Host 'Enabling Hardware-Accelerated GPU Scheduling (HAGS)...'
    Set-RegistryValue -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -Value 2 -Type DWord

    # 5. Developer, Cloud & AI system settings (Developer Mode, Sudo for Windows, ssh-agent)
    Write-Host 'Configuring Windows Developer Mode, Sudo for Windows, and ssh-agent...'
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -Name 'AllowDevelopmentWithoutDevLicense' -Value 1 -Type DWord

    if (Get-Command -Name 'sudo' -ErrorAction SilentlyContinue) {
        if ($PSCmdlet.ShouldProcess('Sudo for Windows', 'Enable sudo (normal mode)')) {
            & sudo config --enable normal | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "Failed to enable Sudo for Windows (exit code: $LASTEXITCODE)."
            }
        }
    } else {
        Write-Host 'Sudo for Windows (sudo.exe) not found on this OS build. Skipping.' -ForegroundColor DarkGray
    }

    $sshAgent = Get-Service -Name 'ssh-agent' -ErrorAction SilentlyContinue
    if ($sshAgent) {
        if ($sshAgent.StartType -ne 'Automatic' -and $PSCmdlet.ShouldProcess('ssh-agent', 'Set service StartupType to Automatic')) {
            Set-Service -Name 'ssh-agent' -StartupType Automatic -ErrorAction SilentlyContinue
        }
        if ($sshAgent.Status -ne 'Running' -and $PSCmdlet.ShouldProcess('ssh-agent', 'Start service')) {
            Start-Service -Name 'ssh-agent' -ErrorAction SilentlyContinue
        }
    } else {
        Write-Warning 'OpenSSH Authentication Agent (ssh-agent) service not found. Install the OpenSSH Client optional feature if needed.'
    }

    # 6. Delete shortcuts from Public Desktop (applies to all users)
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
