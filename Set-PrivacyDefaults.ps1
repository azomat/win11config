function Set-PrivacyDefaults {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [ValidateSet('Machine', 'User', 'All')]
        [string]$Scope = 'All'
    )

    Write-Section "Hardening Privacy, Telemetry, Copilot & Start Recommendations ($Scope)"

    if ($Scope -in @('Machine', 'All')) {
        # 1. Machine-wide diagnostic data, telemetry, and feedback policies
        Write-Host 'Applying machine-wide telemetry, advertising, activity, and Copilot policies...'
        $dataCollection = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
        Set-RegistryValue -Path $dataCollection -Name 'AllowTelemetry'                 -Value 0 -Type DWord
        Set-RegistryValue -Path $dataCollection -Name 'DoNotShowFeedbackNotifications' -Value 1 -Type DWord

        # Disable telemetry background services
        $telemetryServices = @('DiagTrack', 'dmwappushservice')
        foreach ($svcName in $telemetryServices) {
            $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
            if ($svc) {
                if ($svc.Status -ne 'Stopped' -and $PSCmdlet.ShouldProcess($svcName, 'Stop service')) {
                    Stop-Service -Name $svcName -Force -ErrorAction SilentlyContinue
                }
                if ($svc.StartType -ne 'Disabled' -and $PSCmdlet.ShouldProcess($svcName, 'Disable service startup')) {
                    Set-Service -Name $svcName -StartupType Disabled -ErrorAction SilentlyContinue
                }
            }
        }

        Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo' -Name 'DisabledByGroupPolicy' -Value 1 -Type DWord

        $systemPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
        Set-RegistryValue -Path $systemPolicy -Name 'EnableActivityFeed'    -Value 0 -Type DWord
        Set-RegistryValue -Path $systemPolicy -Name 'PublishUserActivities' -Value 0 -Type DWord
        Set-RegistryValue -Path $systemPolicy -Name 'UploadUserActivities'  -Value 0 -Type DWord

        Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot'  -Value 1 -Type DWord
        Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'       -Name 'HideRecommendedSection' -Value 1 -Type DWord
    }

    if ($Scope -in @('User', 'All')) {
        # 2. Per-user diagnostic feedback, advertising ID, activity tracking, Copilot button, and Start/Search suggestions
        Write-Host 'Applying per-user privacy, Copilot, Start, Search, and Content Delivery settings...'
        Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy'         -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -Type DWord
        Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Siuf\Rules'                             -Name 'NumberOfSIUFInPeriod'                         -Value 0 -Type DWord
        Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled'                                      -Value 0 -Type DWord

        $explorerAdv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
        Set-RegistryValue -Path $explorerAdv -Name 'Start_TrackProgs'           -Value 0 -Type DWord
        Set-RegistryValue -Path $explorerAdv -Name 'ShowCopilotButton'          -Value 0 -Type DWord
        Set-RegistryValue -Path $explorerAdv -Name 'Start_IrisRecommendations'  -Value 0 -Type DWord
        Set-RegistryValue -Path $explorerAdv -Name 'Start_AccountNotifications' -Value 0 -Type DWord

        Set-RegistryValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot'       -Name 'TurnOffWindowsCopilot'       -Value 1 -Type DWord
        Set-RegistryValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'             -Name 'DisableSearchBoxSuggestions' -Value 1 -Type DWord
        Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' -Name 'IsDynamicSearchBoxEnabled'   -Value 0 -Type DWord

        # Suppress Settings app tips, Start tips, and silent consumer/sponsored app installs per user
        $cdmPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
        $cdmSettings = @(
            'ContentDeliveryAllowed'
            'OemPreInstalledAppsEnabled'
            'PreInstalledAppsEnabled'
            'PreInstalledAppsEverEnabled'
            'SilentInstalledAppsEnabled'
            'SubscribedContent-338388Enabled'
            'SubscribedContent-338389Enabled'
            'SubscribedContent-338393Enabled'
            'SubscribedContent-353694Enabled'
            'SubscribedContent-353696Enabled'
            'SystemPaneSuggestionsEnabled'
        )
        foreach ($setting in $cdmSettings) {
            Set-RegistryValue -Path $cdmPath -Name $setting -Value 0 -Type DWord
        }
    }

    Write-Host "Privacy and telemetry module ($Scope) complete." -ForegroundColor Green
}
