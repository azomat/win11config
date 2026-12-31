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

    # 2. Lock screen: Write solid Metal blue (#515C6B) PNG and apply machine-wide via PersonalizationCSP
    Write-Host 'Setting machine-wide lock screen background to solid Metal blue...'
    $lockScreenDir   = Join-Path $env:ProgramData 'Win11Config'
    $lockScreenFile  = Join-Path $lockScreenDir 'MetalBlue.png'
    # 16x16 solid Metal blue (#515C6B / RGB 81 92 107) PNG
    $metalBlueBase64 = 'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAAdSURBVDhPYwiMyf5PCWZAFyAVjxowasCoAYPFAADvIxcfgu+uDAAAAABJRU5ErkJggg=='

    if ($PSCmdlet.ShouldProcess($lockScreenFile, 'Write solid Metal blue PNG for lock screen')) {
        if (-not (Test-Path -Path $lockScreenDir)) {
            New-Item -Path $lockScreenDir -ItemType Directory -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes($lockScreenFile, [Convert]::FromBase64String($metalBlueBase64))
    }

    $cspPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'
    Set-RegistryValue -Path $cspPath -Name 'LockScreenImagePath'   -Value $lockScreenFile -Type String
    Set-RegistryValue -Path $cspPath -Name 'LockScreenImageUrl'    -Value $lockScreenFile -Type String
    Set-RegistryValue -Path $cspPath -Name 'LockScreenImageStatus' -Value 1               -Type DWord

    # 3. Time zone (US Eastern - New York)
    Write-Host 'Setting system time zone to US Eastern (New York)...'
    if ($PSCmdlet.ShouldProcess('Time Zone', "Set time zone to 'Eastern Standard Time'")) {
        Set-TimeZone -Id 'Eastern Standard Time'
    }

    # 4. Microsoft Edge machine-wide policies (skip FRE, no import/personalization/telemetry, disable sync, restore previous tabs, allow vertical tabs)
    Write-Host 'Applying Microsoft Edge machine-wide policies...'
    $edgePolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
    Set-RegistryValue -Path $edgePolicyPath -Name 'HideFirstRunExperience'                        -Value 1 -Type DWord  # Skip first-run setup wizard
    Set-RegistryValue -Path $edgePolicyPath -Name 'AutoImportAtFirstRun'                          -Value 4 -Type DWord  # 4 = AutoImportDisabled (bring over no data)
    Set-RegistryValue -Path $edgePolicyPath -Name 'ImportOnEachLaunch'                            -Value 0 -Type DWord  # Do not import browser data on launch
    Set-RegistryValue -Path $edgePolicyPath -Name 'PersonalizationReportingEnabled'               -Value 0 -Type DWord  # Disable ad/search/news personalization
    Set-RegistryValue -Path $edgePolicyPath -Name 'DiagnosticData'                                -Value 0 -Type DWord  # 0 = Off (no diagnostic data sharing)
    Set-RegistryValue -Path $edgePolicyPath -Name 'MetricsReportingEnabled'                       -Value 0 -Type DWord  # Disable usage/crash metrics reporting
    Set-RegistryValue -Path $edgePolicyPath -Name 'SendSiteInfoToImproveServices'                 -Value 0 -Type DWord  # Do not share visited URLs with Microsoft
    Set-RegistryValue -Path $edgePolicyPath -Name 'SpotlightExperiencesAndRecommendationsEnabled' -Value 0 -Type DWord  # Disable Edge recommendations/personalization
    Set-RegistryValue -Path $edgePolicyPath -Name 'PromotionalTabsEnabled'                        -Value 0 -Type DWord  # Disable welcome/promotional tabs
    Set-RegistryValue -Path $edgePolicyPath -Name 'NewTabPageContentEnabled'                      -Value 0 -Type DWord  # Disable personalized MSN feed on New Tab Page
    Set-RegistryValue -Path $edgePolicyPath -Name 'UserFeedbackAllowed'                           -Value 0 -Type DWord  # Disable feedback prompts
    Set-RegistryValue -Path $edgePolicyPath -Name 'SyncDisabled'                                  -Value 1 -Type DWord  # Disable all Edge profile sync options
    Set-RegistryValue -Path $edgePolicyPath -Name 'RestoreOnStartup'                              -Value 1 -Type DWord  # 1 = Restore tabs from previous session
    Set-RegistryValue -Path $edgePolicyPath -Name 'VerticalTabsAllowed'                           -Value 1 -Type DWord  # Ensure Vertical Tabs are allowed

    # 5. Default App Associations (Brave, Okular, 7-Zip) for all new user profiles via DISM + policy
    Write-Host 'Configuring machine-wide default app associations (Brave, Okular, 7-Zip)...'
    try {
        $archiveExts = @('zip', '7z', 'rar', 'tar', 'gz', 'bz2', 'xz')

        $braveProgId = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Clients\StartMenuInternet\Brave\Capabilities\URLAssociations' -Name 'https' -ErrorAction SilentlyContinue).https
        if (-not $braveProgId) { $braveProgId = 'BraveHTML' }

        $okularProgId = $null
        $regApps = Get-ItemProperty -Path 'HKLM:\SOFTWARE\RegisteredApplications' -ErrorAction SilentlyContinue
        if ($regApps) {
            $okularCapPath = ($regApps.PSObject.Properties | Where-Object { $_.Name -like '*Okular*' } | Select-Object -First 1).Value
            if ($okularCapPath) {
                $okularProgId = (Get-ItemProperty -Path "HKLM:\$okularCapPath\FileAssociations" -Name '.pdf' -ErrorAction SilentlyContinue).'.pdf'
            }
        }
        if (-not $okularProgId) { $okularProgId = 'okular_pdf' }

        $assocDir  = Join-Path $env:ProgramData 'Win11Config'
        $assocFile = Join-Path $assocDir 'DefaultAppAssociations.xml'

        $assocLines = [System.Collections.Generic.List[string]]@(
            '<?xml version="1.0" encoding="UTF-8"?>'
            '<DefaultAssociations>'
            "  <Association Identifier=`"http`" ProgId=`"$braveProgId`" ApplicationName=`"Brave`" />"
            "  <Association Identifier=`"https`" ProgId=`"$braveProgId`" ApplicationName=`"Brave`" />"
            "  <Association Identifier=`".htm`" ProgId=`"$braveProgId`" ApplicationName=`"Brave`" />"
            "  <Association Identifier=`".html`" ProgId=`"$braveProgId`" ApplicationName=`"Brave`" />"
            "  <Association Identifier=`".pdf`" ProgId=`"$okularProgId`" ApplicationName=`"Okular`" />"
        )
        foreach ($ext in $archiveExts) {
            $assocLines.Add("  <Association Identifier=`".$ext`" ProgId=`"7-Zip.$ext`" ApplicationName=`"7-Zip File Manager`" />")
        }
        $assocLines.Add('</DefaultAssociations>')

        if ($PSCmdlet.ShouldProcess($assocFile, 'Write and import DefaultAppAssociations.xml via DISM')) {
            if (-not (Test-Path -Path $assocDir)) {
                New-Item -Path $assocDir -ItemType Directory -Force | Out-Null
            }
            Set-Content -Path $assocFile -Value ($assocLines -join "`r`n") -Encoding UTF8

            & dism.exe /Online /Import-DefaultAppAssociations:"$assocFile" | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "DISM failed to import DefaultAppAssociations.xml (exit code: $LASTEXITCODE)."
            }
        }

        Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'DefaultAssociationsConfiguration' -Value $assocFile -Type String
    } catch {
        Write-Warning "Failed to configure default app associations: $($_.Exception.Message)"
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
