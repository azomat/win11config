function Remove-WindowsBloatware {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Removing Built-in Windows 11 Bloatware'

    # Ensure the Appx cmdlets are available in PowerShell 7
    if (-not (Get-Command -Name 'Get-AppxPackage' -ErrorAction SilentlyContinue)) {
        Import-Module -Name Appx -UseWindowsPowerShell -WarningAction SilentlyContinue
    }

    # Curated removal list (keeps essentials like Store, Terminal, Calculator, Notepad, Photos, and Snipping Tool)
    $bloatwareApps = @(
        'Clipchamp.Clipchamp'
        'Microsoft.549981C3F5F10'                # Legacy Cortana
        'Microsoft.BingNews'
        'Microsoft.BingSearch'
        'Microsoft.BingWeather'
        'Microsoft.Copilot'
        'Microsoft.GamingApp'                    # Xbox App
        'Microsoft.GetHelp'
        'Microsoft.Getstarted'                   # Tips
        'Microsoft.OutlookForWindows'            # New Outlook
        'Microsoft.People'
        'Microsoft.PowerAutomateDesktop'
        'Microsoft.MicrosoftStickyNotes'
        'Microsoft.Todos'
        'Microsoft.Windows.DevHome'
        'Microsoft.WindowsAlarms'
        'Microsoft.WindowsFeedbackHub'
        'Microsoft.WindowsMaps'
        'Microsoft.WindowsSoundRecorder'
        'Microsoft.Xbox.TCUI'
        'Microsoft.XboxGameOverlay'
        'Microsoft.XboxGamingOverlay'
        'Microsoft.XboxSpeechToTextOverlay'
        'Microsoft.YourPhone'                    # Phone Link
        'Microsoft.ZuneMusic'                    # Media Player
        'Microsoft.ZuneVideo'                    # Movies & TV
        'MicrosoftCorporationII.MicrosoftFamily'
        'MicrosoftCorporationII.QuickAssist'
        'MicrosoftTeams'
        'MSTeams'
    )

        #'Microsoft.MicrosoftOfficeHub'           # Microsoft 365 Hub
        #'Microsoft.MicrosoftSolitaireCollection'

    # 1. Remove installed packages for all existing users (fall back to current user if -AllUsers is denied)
    Write-Host 'Scanning installed Appx packages...'
    $installedPackages = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue)

    foreach ($appName in $bloatwareApps) {
        $matches = @($installedPackages | Where-Object { $_.Name -like $appName })
        foreach ($pkg in $matches) {
            if ($PSCmdlet.ShouldProcess($pkg.PackageFullName, 'Remove installed Appx package')) {
                Write-Host "Removing installed app: $($pkg.Name)"
                try {
                    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
                } catch {
                    try {
                        Remove-AppxPackage -Package $pkg.PackageFullName -ErrorAction Stop
                    } catch {
                        Write-Warning "Could not remove installed app '$($pkg.Name)': $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    # 2. Remove provisioned packages so they do not install for new user accounts
    Write-Host 'Scanning provisioned Appx packages...'
    $provisionedPackages = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue)

    foreach ($appName in $bloatwareApps) {
        $matches = @($provisionedPackages | Where-Object { $_.DisplayName -like $appName })
        foreach ($pkg in $matches) {
            if ($PSCmdlet.ShouldProcess($pkg.PackageName, 'Remove provisioned Appx package')) {
                Write-Host "Deprovisioning app: $($pkg.DisplayName)"
                try {
                    Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
                } catch {
                    # Fall back to native dism.exe if the PowerShell 7 WinPSCompatSession proxy hits Access Denied
                    & dism.exe /Online /Remove-ProvisionedAppxPackage "/PackageName:$($pkg.PackageName)" /NoRestart | Out-Null
                    if ($LASTEXITCODE -ne 0) {
                        Write-Warning "Could not deprovision app '$($pkg.DisplayName)' (DISM exit code: $LASTEXITCODE): $($_.Exception.Message)"
                    }
                }
            }
        }
    }

    # 3. Prevent Windows from silently reinstalling consumer/sponsored apps
    Write-Host 'Applying policies to block automatic app reinstalls...'
    $cloudContentPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
    Set-RegistryValue -Path $cloudContentPolicy -Name 'DisableWindowsConsumerFeatures' -Value 1 -Type DWord
    Set-RegistryValue -Path $cloudContentPolicy -Name 'DisableCloudOptimizedContent'   -Value 1 -Type DWord

    $cdmPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    $cdmSettings = @(
        'ContentDeliveryAllowed'
        'OemPreInstalledAppsEnabled'
        'PreInstalledAppsEnabled'
        'PreInstalledAppsEverEnabled'
        'SilentInstalledAppsEnabled'
        'SubscribedContent-338388Enabled'
        'SubscribedContent-338389Enabled'
        'SubscribedContent-353694Enabled'
        'SubscribedContent-353696Enabled'
        'SystemPaneSuggestionsEnabled'
    )

    foreach ($setting in $cdmSettings) {
        Set-RegistryValue -Path $cdmPath -Name $setting -Value 0 -Type DWord
    }

    Write-Host 'Bloatware removal module complete.' -ForegroundColor Green
}