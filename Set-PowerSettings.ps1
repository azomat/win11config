function Set-PowerSettings {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Configuring Windows 11 Power Settings'

    $invokePowerCfg = {
        param(
            [Parameter(Mandatory)][string]$Target,
            [Parameter(Mandatory)][string]$Action,
            [Parameter(Mandatory)][string[]]$Arguments
        )

        if ($PSCmdlet.ShouldProcess($Target, $Action)) {
            & powercfg @Arguments
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "powercfg failed (exit code $LASTEXITCODE) for: powercfg $($Arguments -join ' ')"
            }
        }
    }

    # 1. Ensure the Balanced base power plan is active (required for Windows 11 Power Mode overlays)
    Write-Host 'Ensuring Balanced base power plan is active...'
    & $invokePowerCfg -Target 'Power Plan' -Action 'Activate Balanced base power plan (SCHEME_BALANCED)' `
        -Arguments @('/setactive', 'SCHEME_BALANCED')

    # 2. Set Power Mode via native powrprof.dll API (avoids SYSTEM-only ACL on ActiveOverlayAcPowerScheme)
    #    Best Performance = ded574b5-45a0-4f42-8737-46345c09c238; Balanced = 00000000-0000-0000-0000-000000000000 (Windows 11 default on battery)
    Write-Host 'Setting active Power Mode to Best Performance (Balanced remains default on battery)...'
    $bestPerfGuid = [Guid]'ded574b5-45a0-4f42-8737-46345c09c238'

    if ($PSCmdlet.ShouldProcess('Power Mode Overlay', "Set active overlay scheme to Best Performance ($bestPerfGuid)")) {
        if (-not ('Win32.PowerOverlay' -as [type])) {
            Add-Type -Namespace 'Win32' -Name 'PowerOverlay' -MemberDefinition @'
                [DllImport("powrprof.dll", EntryPoint = "PowerSetActiveOverlayScheme")]
                public static extern uint PowerSetActiveOverlayScheme(Guid OverlaySchemeGuid);
'@
        }

        $result = [Win32.PowerOverlay]::PowerSetActiveOverlayScheme($bestPerfGuid)
        if ($result -ne 0) {
            Write-Warning "PowerSetActiveOverlayScheme returned error code $result."
        }
    }

    # 3. Disable "Turn my screen off" on both Plugged In (AC) and Battery (DC)
    Write-Host 'Disabling screen turn-off timeout (AC and DC)...'
    & $invokePowerCfg -Target 'Display Timeout (AC)' -Action 'Set monitor-timeout-ac to Never (0)' `
        -Arguments @('/change', 'monitor-timeout-ac', '0')
    & $invokePowerCfg -Target 'Display Timeout (DC)' -Action 'Set monitor-timeout-dc to Never (0)' `
        -Arguments @('/change', 'monitor-timeout-dc', '0')

    # 4. Disable "Make my device sleep" on both Plugged In (AC) and Battery (DC)
    Write-Host 'Disabling device sleep timeout (AC and DC)...'
    & $invokePowerCfg -Target 'Sleep Timeout (AC)' -Action 'Set standby-timeout-ac to Never (0)' `
        -Arguments @('/change', 'standby-timeout-ac', '0')
    & $invokePowerCfg -Target 'Sleep Timeout (DC)' -Action 'Set standby-timeout-dc to Never (0)' `
        -Arguments @('/change', 'standby-timeout-dc', '0')

    # 5. Disable Energy Saver (set auto-enable threshold to 0% / Never on AC and DC)
    Write-Host 'Disabling Energy Saver (AC and DC)...'
    & $invokePowerCfg -Target 'Energy Saver (AC)' -Action 'Set ESBATTTHRESHOLD to Never (0)' `
        -Arguments @('/setacvalueindex', 'SCHEME_CURRENT', 'SUB_ENERGYSAVER', 'ESBATTTHRESHOLD', '0')
    & $invokePowerCfg -Target 'Energy Saver (DC)' -Action 'Set ESBATTTHRESHOLD to Never (0)' `
        -Arguments @('/setdcvalueindex', 'SCHEME_CURRENT', 'SUB_ENERGYSAVER', 'ESBATTTHRESHOLD', '0')

    # 6. Configure the power button to Shut down (3) when pressed on both AC and DC
    #    Action values: 0 = Do nothing, 1 = Sleep, 2 = Hibernate, 3 = Shut down
    Write-Host 'Configuring power button action to Shut down (AC and DC)...'
    & $invokePowerCfg -Target 'Power Button Action (AC)' -Action 'Set PBUTTONACTION to Shut down (3)' `
        -Arguments @('/setacvalueindex', 'SCHEME_CURRENT', 'SUB_BUTTONS', 'PBUTTONACTION', '3')
    & $invokePowerCfg -Target 'Power Button Action (DC)' -Action 'Set PBUTTONACTION to Shut down (3)' `
        -Arguments @('/setdcvalueindex', 'SCHEME_CURRENT', 'SUB_BUTTONS', 'PBUTTONACTION', '3')

    # 7. Disable Hibernation / Fast Startup on desktop systems (no battery detected) to reclaim SSD space
    $hasBattery = [bool](Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue)
    if (-not $hasBattery) {
        Write-Host 'No battery detected (desktop system). Disabling Hibernation / Fast Startup...'
        & $invokePowerCfg -Target 'Hibernation' -Action 'Disable hibernation (powercfg /h off)' `
            -Arguments @('/h', 'off')
    } else {
        Write-Host 'Battery detected (laptop/mobile system). Keeping hibernation enabled.' -ForegroundColor DarkGray
    }

    # 8. Re-apply the active power scheme so all index changes take effect immediately
    & $invokePowerCfg -Target 'Active Power Scheme' -Action 'Apply updated power scheme settings' `
        -Arguments @('/setactive', 'SCHEME_CURRENT')

    Write-Host 'Power settings module complete.' -ForegroundColor Green
}
