function Set-PersonalizationSettings {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Applying Windows 11 Personalization Settings'

    $personalizePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    $dwmPath         = 'HKCU:\Software\Microsoft\Windows\DWM'
    $accentPath      = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    $explorerAdvPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $desktopPath     = 'HKCU:\Control Panel\Desktop'
    $dshPolicyPath   = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'

    # 1. Colors mode: Custom (Windows = Dark, Apps = Light) & disable Transparency effects
    Write-Host 'Setting Custom color mode (Dark Windows, Light Apps) and disabling transparency...'
    Set-RegistryValue -Path $personalizePath -Name 'SystemUsesLightTheme' -Value 0 -Type DWord
    Set-RegistryValue -Path $personalizePath -Name 'AppsUseLightTheme'    -Value 1 -Type DWord
    Set-RegistryValue -Path $personalizePath -Name 'EnableTransparency'   -Value 0 -Type DWord

    # 2. Accent color: #0063B1, shown on Start/taskbar and title bars/window borders
    Write-Host 'Setting accent color (#0063B1) for Start, taskbar, title bars, and window borders...'
    # Disable automatic accent color extraction from wallpaper
    Set-RegistryValue -Path $desktopPath -Name 'AutoColorization' -Value 0 -Type DWord

    # #0063B1 (RGB 0, 99, 177): ABGR = 0xFFB16300, ARGB (with DWM alpha 0xC4) = 0xC40063B1
    $accentAbgr = [int]0xFFB16300
    $accentArgb = [int]0xC40063B1
    $accentPalette = [byte[]]@(
        0x99, 0xD1, 0xFF, 0x00, # Light3
        0x66, 0xB8, 0xFA, 0x00, # Light2
        0x33, 0x99, 0xEB, 0x00, # Light1
        0x00, 0x63, 0xB1, 0x00, # Base (#0063B1)
        0x00, 0x4E, 0x8C, 0x00, # Dark1
        0x00, 0x39, 0x66, 0x00, # Dark2
        0x00, 0x24, 0x40, 0x00, # Dark3
        0x00, 0x63, 0xB1, 0x00  # Accent
    )

    Set-RegistryValue -Path $dwmPath    -Name 'AccentColor'           -Value $accentAbgr    -Type DWord
    Set-RegistryValue -Path $dwmPath    -Name 'ColorizationColor'     -Value $accentArgb    -Type DWord
    Set-RegistryValue -Path $dwmPath    -Name 'ColorizationAfterglow' -Value $accentArgb    -Type DWord
    Set-RegistryValue -Path $accentPath -Name 'AccentColorMenu'       -Value $accentAbgr    -Type DWord
    Set-RegistryValue -Path $accentPath -Name 'StartColorMenu'        -Value $accentAbgr    -Type DWord
    Set-RegistryValue -Path $accentPath -Name 'AccentPalette'         -Value $accentPalette -Type Binary

    # Show accent color on Start & taskbar (Personalize) and title bars & window borders (DWM)
    Set-RegistryValue -Path $personalizePath -Name 'ColorPrevalence' -Value 1 -Type DWord
    Set-RegistryValue -Path $dwmPath         -Name 'ColorPrevalence' -Value 1 -Type DWord

    # 3. Desktop background: Solid color, Metal blue (#515C6B / RGB 81 92 107)
    Write-Host 'Setting desktop background to solid Metal blue...'
    Set-RegistryValue -Path 'HKCU:\Control Panel\Colors'                                   -Name 'Background'     -Value '81 92 107' -Type String
    Set-RegistryValue -Path $desktopPath                                                   -Name 'WallPaper'      -Value ''          -Type String
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers' -Name 'BackgroundType' -Value 1    -Type DWord

    if ($PSCmdlet.ShouldProcess('Desktop Background', 'Apply solid Metal blue desktop background via Win32 API')) {
        if (-not ('Win32.DesktopPersonalization' -as [type])) {
            Add-Type -Namespace 'Win32' -Name 'DesktopPersonalization' -MemberDefinition @'
                [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
                public static extern bool SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);

                [DllImport("user32.dll", SetLastError = true)]
                public static extern bool SetSysColors(int cElements, int[] lpaElements, int[] lpaRgbValues);
'@
        }

        # SPI_SETDESKWALLPAPER (0x0014), SPIF_UPDATEINIFILE | SPIF_SENDCHANGE (0x03)
        [Win32.DesktopPersonalization]::SystemParametersInfo(0x0014, 0, '', 0x03) | Out-Null
        # COLOR_DESKTOP (1), COLORREF BGR for RGB(81, 92, 107) = 0x006B5C51
        [Win32.DesktopPersonalization]::SetSysColors(1, [int[]]@(1), [int[]]@(0x006B5C51)) | Out-Null
    }

    # 4. Taskbar: Align left, hide Search box, hide Task View, hide Widgets
    Write-Host 'Configuring taskbar (left alignment; hiding Search, Task View, and Widgets)...'
    Set-RegistryValue -Path $explorerAdvPath -Name 'TaskbarAl'          -Value 0 -Type DWord
    Set-RegistryValue -Path $explorerAdvPath -Name 'ShowTaskViewButton' -Value 0 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'SearchboxTaskbarMode' -Value 0 -Type DWord
    try {
        Set-RegistryValue -Path $explorerAdvPath -Name 'TaskbarDa'             -Value 0 -Type DWord
        Set-RegistryValue -Path $dshPolicyPath   -Name 'AllowNewsAndInterests' -Value 0 -Type DWord
    } catch [System.UnauthorizedAccessException] {
        Write-Warning 'Blocked by UCPD while hiding taskbar Widgets. Run Invoke-Win11Bootstrap.ps1 and reboot first, then re-run.'
    }

    # 5. Screensaver: Blank after 10 minutes (600s), require logon on resume
    Write-Host 'Configuring Blank screensaver (10 minutes, logon screen on resume)...'
    Set-RegistryValue -Path $desktopPath -Name 'SCRNSAVE.EXE'        -Value 'C:\Windows\System32\scrnsave.scr' -Type String
    Set-RegistryValue -Path $desktopPath -Name 'ScreenSaveActive'    -Value '1'                                -Type String
    Set-RegistryValue -Path $desktopPath -Name 'ScreenSaveTimeOut'   -Value '600'                              -Type String
    Set-RegistryValue -Path $desktopPath -Name 'ScreenSaverIsSecure' -Value '1'                                -Type String

    # 6. Lock screen: Match desktop Metal blue background & remove all lock screen widgets
    Write-Host 'Setting lock screen background to Metal blue and removing lock screen widgets...'
    $lockScreenDir    = Join-Path $env:ProgramData 'Win11Config'
    $lockScreenFile   = Join-Path $lockScreenDir 'MetalBlue.png'
    # 16x16 solid Metal blue (#515C6B / RGB 81 92 107) PNG
    $metalBlueBase64  = 'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAAdSURBVDhPYwiMyf5PCWZAFyAVjxowasCoAYPFAADvIxcfgu+uDAAAAABJRU5ErkJggg=='

    if ($PSCmdlet.ShouldProcess($lockScreenFile, 'Write solid Metal blue PNG for lock screen')) {
        if (-not (Test-Path -Path $lockScreenDir)) {
            New-Item -Path $lockScreenDir -ItemType Directory -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes($lockScreenFile, [Convert]::FromBase64String($metalBlueBase64))
    }

    # Disable Windows Spotlight and lock screen tips/fun facts
    $cdmPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    Set-RegistryValue -Path $cdmPath -Name 'RotatingLockScreenEnabled'        -Value 0 -Type DWord
    Set-RegistryValue -Path $cdmPath -Name 'RotatingLockScreenOverlayEnabled' -Value 0 -Type DWord
    Set-RegistryValue -Path $cdmPath -Name 'SubscribedContent-338387Enabled'  -Value 0 -Type DWord

    # Apply the Metal blue image to the lock screen via PersonalizationCSP
    $cspPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'
    Set-RegistryValue -Path $cspPath -Name 'LockScreenImagePath'   -Value $lockScreenFile -Type String
    Set-RegistryValue -Path $cspPath -Name 'LockScreenImageUrl'    -Value $lockScreenFile -Type String
    Set-RegistryValue -Path $cspPath -Name 'LockScreenImageStatus' -Value 1               -Type DWord

    # Remove all lock screen widgets (user setting + 24H2 machine policy)
    $lockScreenPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lock Screen'
    Set-RegistryValue -Path $lockScreenPath -Name 'LockScreenWidgetsEnabled' -Value 0  -Type DWord
    Set-RegistryValue -Path $lockScreenPath -Name 'DetailedStatusApp'        -Value '' -Type String
    try {
        Set-RegistryValue -Path $dshPolicyPath -Name 'DisableWidgetsOnLockScreen' -Value 1 -Type DWord
    } catch [System.UnauthorizedAccessException] {
        Write-Warning 'Blocked by UCPD while setting DisableWidgetsOnLockScreen. Run Invoke-Win11Bootstrap.ps1 and reboot first, then re-run.'
    }

    # 7. Show the full (classic) context menu by default on right-click
    Write-Host 'Enabling classic full right-click context menu...'
    $classicMenuPath = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    Set-RegistryValue -Path $classicMenuPath -Name '(Default)' -Value '' -Type String

    # 8. Disable Dynamic Lighting and foreground app lighting control
    Write-Host 'Disabling Dynamic Lighting and foreground app lighting control...'
    $lightingPath = 'HKCU:\Software\Microsoft\Lighting'
    Set-RegistryValue -Path $lightingPath -Name 'AmbientLightingEnabled'    -Value 0 -Type DWord
    Set-RegistryValue -Path $lightingPath -Name 'ControlledByForegroundApp' -Value 0 -Type DWord

    # 9. File Explorer Folder Options -> View -> Advanced Settings
    Write-Host 'Configuring File Explorer View & Navigation Pane settings...'
    Set-RegistryValue -Path $explorerAdvPath -Name 'Hidden'                       -Value 1 -Type DWord  # Show hidden files, folders, and drives
    Set-RegistryValue -Path $explorerAdvPath -Name 'HideDrivesWithNoMedia'        -Value 0 -Type DWord  # Uncheck Hide empty drives
    Set-RegistryValue -Path $explorerAdvPath -Name 'HideFileExt'                  -Value 0 -Type DWord  # Uncheck Hide extensions for known file types
    Set-RegistryValue -Path $explorerAdvPath -Name 'ShowEncryptCompressedColor'   -Value 1 -Type DWord  # Show encrypted or compressed NTFS files in color
    Set-RegistryValue -Path $explorerAdvPath -Name 'AutoCheckSelect'              -Value 0 -Type DWord  # Uncheck Use check boxes to select items
    Set-RegistryValue -Path $explorerAdvPath -Name 'SharingWizardOn'              -Value 0 -Type DWord  # Uncheck Use Sharing Wizard (Recommended)
    Set-RegistryValue -Path $explorerAdvPath -Name 'NavPaneShowAllCloudStates'    -Value 1 -Type DWord  # Navigation pane: Always show availability status
    Set-RegistryValue -Path $explorerAdvPath -Name 'NavPaneExpandToCurrentFolder' -Value 1 -Type DWord  # Navigation pane: Expand to open folder
    Set-RegistryValue -Path $explorerAdvPath -Name 'NavPaneShowAllFolders'        -Value 1 -Type DWord  # Navigation pane: Show all folders
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\OperationStatusManager' -Name 'EnthusiastMode' -Value 1 -Type DWord  # Always show full details in File Explorer copy/move dialog

    # 10. Time zone (US Eastern - New York) and 24-hour time format
    Write-Host 'Setting time zone to US Eastern (New York) and configuring 24-hour time format...'
    if ($PSCmdlet.ShouldProcess('Time Zone', "Set time zone to 'Eastern Standard Time'")) {
        Set-TimeZone -Id 'Eastern Standard Time'
    }

    $intlPath = 'HKCU:\Control Panel\International'
    Set-RegistryValue -Path $intlPath -Name 'sShortTime'  -Value 'HH:mm'    -Type String
    Set-RegistryValue -Path $intlPath -Name 'sTimeFormat' -Value 'HH:mm:ss' -Type String
    Set-RegistryValue -Path $intlPath -Name 'iTime'       -Value '1'        -Type String
    Set-RegistryValue -Path $intlPath -Name 'iTLZero'     -Value '1'        -Type String

    # 11. Taskbar pinned apps (exact left-to-right order; replaces/unpins everything else)
    Write-Host 'Configuring taskbar pinned apps layout...'
    $startMenuRoots = @(
        (Join-Path $env:ALLUSERSPROFILE 'Microsoft\Windows\Start Menu\Programs')
        (Join-Path $env:APPDATA         'Microsoft\Windows\Start Menu\Programs')
    )

    $resolveStartMenuLink = {
        param(
            [Parameter(Mandatory)][string[]]$Patterns,
            [Parameter(Mandatory)][string]$Fallback
        )

        foreach ($root in $startMenuRoots) {
            if (-not (Test-Path -Path $root -ErrorAction SilentlyContinue)) { continue }
            foreach ($pattern in $Patterns) {
                $found = Get-ChildItem -Path $root -Filter $pattern -Recurse -File -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($found) {
                    return $found.FullName
                }
            }
        }
        return $Fallback
    }

    $pinEntries = [System.Collections.Generic.List[string]]::new()
    $addDesktopId = {
        param([string]$Id)
        $pinEntries.Add("        <taskbar:DesktopApp DesktopApplicationID=`"$([System.Security.SecurityElement]::Escape($Id))`" />")
    }
    $addUwa = {
        param([string]$Aumid)
        $pinEntries.Add("        <taskbar:UWA AppUserModelID=`"$([System.Security.SecurityElement]::Escape($Aumid))`" />")
    }
    $addDesktopLink = {
        param([string[]]$Patterns, [string]$Fallback)
        $linkPath = & $resolveStartMenuLink -Patterns $Patterns -Fallback $Fallback
        $pinEntries.Add("        <taskbar:DesktopApp DesktopApplicationLinkPath=`"$([System.Security.SecurityElement]::Escape($linkPath))`" />")
    }

    # Exact left-to-right order:
    & $addDesktopId   'Microsoft.Windows.ControlPanel'                                                                        # 1. Control Panel
    & $addDesktopId   'Microsoft.Windows.Explorer'                                                                            # 2. File Explorer
    & $addUwa         'Microsoft.WindowsTerminal_8wekyb3d8bbwe!App'                                                           # 3. Windows Terminal
    & $addDesktopLink @('Signal.lnk')              '%APPDATA%\Microsoft\Windows\Start Menu\Programs\Signal.lnk'               # 4. Signal
    & $addDesktopLink @('Telegram.lnk')            '%APPDATA%\Microsoft\Windows\Start Menu\Programs\Telegram Desktop\Telegram.lnk' # 5. Telegram
    & $addDesktopLink @('Brave.lnk')               '%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\Brave.lnk'        # 6. Brave
    & $addDesktopId   'MSEdge'                                                                                                # 7. Edge
    & $addDesktopLink @('Notepad++.lnk')           '%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\Notepad++.lnk'    # 8. Notepad++
    & $addDesktopLink @('Visual Studio Code.lnk')  '%APPDATA%\Microsoft\Windows\Start Menu\Programs\Visual Studio Code\Visual Studio Code.lnk' # 9. Visual Studio Code
    & $addUwa         'Microsoft.ScreenSketch_8wekyb3d8bbwe!App'                                                              # 10. Snipping Tool
    & $addDesktopLink @('paint.net.lnk', 'Paint.NET.lnk') '%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\paint.net.lnk' # 11. Paint.NET
    & $addDesktopLink @('Todoist.lnk')             '%APPDATA%\Microsoft\Windows\Start Menu\Programs\Todoist.lnk'              # 12. Todoist

    # Note: Do not include XML comments inside LayoutModification.xml (Windows 11 24H2 parser can reject them)
    $layoutXml = @(
        '<?xml version="1.0" encoding="utf-8"?>'
        '<LayoutModificationTemplate'
        '    xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification"'
        '    xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout"'
        '    xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout"'
        '    xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout"'
        '    Version="1">'
        '  <CustomTaskbarLayoutCollection PinListPlacement="Replace">'
        '    <defaultlayout:TaskbarLayout>'
        '      <taskbar:TaskbarPinList>'
        $pinEntries
        '      </taskbar:TaskbarPinList>'
        '    </defaultlayout:TaskbarLayout>'
        '  </CustomTaskbarLayoutCollection>'
        '</LayoutModificationTemplate>'
    ) -join "`r`n"

    $shellLayoutDir  = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Shell'
    $shellLayoutFile = Join-Path $shellLayoutDir 'LayoutModification.xml'
    $taskbandRegPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband'
    $pinnedLinksDir  = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'

    if ($PSCmdlet.ShouldProcess($shellLayoutFile, 'Write taskbar LayoutModification.xml and reset Taskband cache')) {
        if (-not (Test-Path -Path $shellLayoutDir)) {
            New-Item -Path $shellLayoutDir -ItemType Directory -Force | Out-Null
        }
        [System.IO.File]::WriteAllText($shellLayoutFile, $layoutXml, [System.Text.UTF8Encoding]::new($false))

        if (Test-Path -Path $taskbandRegPath) {
            Remove-Item -Path $taskbandRegPath -Recurse -Force -ErrorAction SilentlyContinue
        }
        if (Test-Path -Path $pinnedLinksDir) {
            Get-ChildItem -Path $pinnedLinksDir -File -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
        }
    }

    # 12. Microsoft Edge: Skip first-run experience, disable import/personalization/data sharing, and restore previous session tabs
    Write-Host 'Configuring Microsoft Edge policies (skip FRE, no import/personalization/telemetry, restore previous tabs)...'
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
    Set-RegistryValue -Path $edgePolicyPath -Name 'RestoreOnStartup'                              -Value 1 -Type DWord  # 1 = Restore tabs from previous session

    # 13. Delete all desktop shortcuts (.lnk and .url) from both User Desktop and Public Desktop
    Write-Host 'Removing desktop shortcuts...'
    $desktopDirs = @(
        [Environment]::GetFolderPath('Desktop')
        [Environment]::GetFolderPath('CommonDesktopDirectory')
    ) | Where-Object { $_ -and (Test-Path -Path $_ -ErrorAction SilentlyContinue) } | Select-Object -Unique

    foreach ($dir in $desktopDirs) {
        $shortcuts = Get-ChildItem -Path $dir -File -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in @('.lnk', '.url') }

        foreach ($shortcut in $shortcuts) {
            if ($PSCmdlet.ShouldProcess($shortcut.FullName, 'Delete desktop shortcut')) {
                Remove-Item -Path $shortcut.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # 14. Restart Windows Explorer so taskbar, pins, colors, Folder Options, time format, and context menu changes take effect immediately
    if ($PSCmdlet.ShouldProcess('explorer', 'Restart Windows Explorer to apply personalization changes')) {
        Write-Host 'Restarting Windows Explorer...'
        Stop-Process -Name 'explorer' -Force -ErrorAction SilentlyContinue
        Start-Process 'explorer.exe'
    }

    Write-Host 'Personalization settings module complete.' -ForegroundColor Green
}
