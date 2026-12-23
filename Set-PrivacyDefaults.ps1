function Set-PrivacyDefaults {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Hardening Privacy, Telemetry, Copilot & Start Recommendations'

    # 1. Diagnostic data, telemetry, and feedback prompts
    Write-Host 'Disabling diagnostic telemetry and feedback prompts...'
    $dataCollection = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
    Set-RegistryValue -Path $dataCollection -Name 'AllowTelemetry'                 -Value 0 -Type DWord
    Set-RegistryValue -Path $dataCollection -Name 'DoNotShowFeedbackNotifications' -Value 1 -Type DWord

    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' -Name 'TailoredExperiencesWithDiagnosticDataEnabled' -Value 0 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Siuf\Rules'                     -Name 'NumberOfSIUFInPeriod'                         -Value 0 -Type DWord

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

    # 2. Advertising ID and activity history tracking
    Write-Host 'Disabling Advertising ID and activity history...'
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' -Name 'Enabled'               -Value 0 -Type DWord
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'       -Name 'DisabledByGroupPolicy' -Value 1 -Type DWord

    $systemPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
    Set-RegistryValue -Path $systemPolicy -Name 'EnableActivityFeed'    -Value 0 -Type DWord
    Set-RegistryValue -Path $systemPolicy -Name 'PublishUserActivities' -Value 0 -Type DWord
    Set-RegistryValue -Path $systemPolicy -Name 'UploadUserActivities'  -Value 0 -Type DWord

    $explorerAdv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-RegistryValue -Path $explorerAdv -Name 'Start_TrackProgs' -Value 0 -Type DWord

    # 3. Disable Windows Copilot (policy + taskbar button)
    Write-Host 'Disabling Windows Copilot...'
    Set-RegistryValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1 -Type DWord
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot' -Name 'TurnOffWindowsCopilot' -Value 1 -Type DWord
    Set-RegistryValue -Path $explorerAdv                                               -Name 'ShowCopilotButton'     -Value 0 -Type DWord

    # 4. Disable Start menu recommendations, account nag badges, and Search Highlights/Bing suggestions
    Write-Host 'Disabling Start recommendations and Search web suggestions...'
    Set-RegistryValue -Path $explorerAdv -Name 'Start_IrisRecommendations'  -Value 0 -Type DWord
    Set-RegistryValue -Path $explorerAdv -Name 'Start_AccountNotifications' -Value 0 -Type DWord

    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'       -Name 'HideRecommendedSection'      -Value 1 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Policies\Microsoft\Windows\Explorer'       -Name 'DisableSearchBoxSuggestions' -Value 1 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' -Name 'IsDynamicSearchBoxEnabled' -Value 0 -Type DWord

    # Suppress remaining Settings app & Start tips
    $cdmPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    foreach ($setting in @('SubscribedContent-338393Enabled', 'SubscribedContent-353694Enabled', 'SubscribedContent-353696Enabled')) {
        Set-RegistryValue -Path $cdmPath -Name $setting -Value 0 -Type DWord
    }

    Write-Host 'Privacy and telemetry module complete.' -ForegroundColor Green
}