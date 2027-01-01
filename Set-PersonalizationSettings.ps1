function Set-PersonalizationSettings {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$TempDirectory = 'C:\temp'
    )

    Write-Section 'Applying Per-User Windows 11 Personalization Settings'

    $personalizePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
    $dwmPath         = 'HKCU:\Software\Microsoft\Windows\DWM'
    $accentPath      = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent'
    $explorerAdvPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $desktopPath     = 'HKCU:\Control Panel\Desktop'

    # 1. Set current user's TEMP and TMP environment variables to C:\temp and clean up previous user temp folder
    Write-Host "Setting User TEMP/TMP environment variables to $TempDirectory..."
    $previousTempDirs = @(
        [System.Environment]::GetEnvironmentVariable('TEMP', 'User')
        [System.Environment]::GetEnvironmentVariable('TMP', 'User')
        (Join-Path $env:LOCALAPPDATA 'Temp')
    ) | Where-Object { $_ } | ForEach-Object {
        [System.Environment]::ExpandEnvironmentVariables($_).TrimEnd('\')
    } | Select-Object -Unique

    foreach ($varName in @('TEMP', 'TMP')) {
        if ($PSCmdlet.ShouldProcess("User\$varName", "Set environment variable to '$TempDirectory'")) {
            [System.Environment]::SetEnvironmentVariable($varName, $TempDirectory, 'User')
            [System.Environment]::SetEnvironmentVariable($varName, $TempDirectory, 'Process')
        }
    }

    $normalizedTarget = $TempDirectory.TrimEnd('\')
    $userProfileRoot  = $env:USERPROFILE.TrimEnd('\') + '\'
    foreach ($oldTempDir in $previousTempDirs) {
        # Safety guard: only remove folders inside the current user's profile and never the new target folder
        if ($oldTempDir -ieq $normalizedTarget) { continue }
        if (-not $oldTempDir.StartsWith($userProfileRoot, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        if (-not (Test-Path -Path $oldTempDir -PathType Container -ErrorAction SilentlyContinue)) { continue }

        if ($PSCmdlet.ShouldProcess($oldTempDir, 'Delete previous user temp folder')) {
            Write-Host "Cleaning up previous user temp folder: $oldTempDir..."
            Get-ChildItem -Path $oldTempDir -Force -ErrorAction SilentlyContinue |
                Remove-Item -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
            Remove-Item -Path $oldTempDir -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
        }
    }

    # 2. Colors mode: Custom (Windows = Dark, Apps = Light) & disable Transparency effects
    Write-Host 'Setting Custom color mode (Dark Windows, Light Apps) and disabling transparency...'
    Set-RegistryValue -Path $personalizePath -Name 'SystemUsesLightTheme' -Value 0 -Type DWord
    Set-RegistryValue -Path $personalizePath -Name 'AppsUseLightTheme'    -Value 1 -Type DWord
    Set-RegistryValue -Path $personalizePath -Name 'EnableTransparency'   -Value 0 -Type DWord

    # 3. Accent color: #0063B1, shown on Start/taskbar and title bars/window borders
    Write-Host 'Setting accent color (#0063B1) for Start, taskbar, title bars, and window borders...'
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

    Set-RegistryValue -Path $personalizePath -Name 'ColorPrevalence' -Value 1 -Type DWord
    Set-RegistryValue -Path $dwmPath         -Name 'ColorPrevalence' -Value 1 -Type DWord

    # 4. Desktop background: Solid color, Metal blue (#515C6B / RGB 81 92 107)
    Write-Host 'Setting desktop background to solid Metal blue...'
    Set-RegistryValue -Path 'HKCU:\Control Panel\Colors'                                          -Name 'Background'     -Value '81 92 107' -Type String
    Set-RegistryValue -Path $desktopPath                                                          -Name 'WallPaper'      -Value ''          -Type String
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Wallpapers' -Name 'BackgroundType' -Value 1           -Type DWord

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

    # 5. Taskbar: Align left, hide Search box, hide Task View, hide Widgets (HKCU), enable Taskbar "End Task"
    Write-Host 'Configuring taskbar (left alignment; hiding Search, Task View, Widgets; enabling End Task)...'
    Set-RegistryValue -Path $explorerAdvPath                                        -Name 'TaskbarAl'          -Value 0 -Type DWord
    Set-RegistryValue -Path $explorerAdvPath                                        -Name 'ShowTaskViewButton' -Value 0 -Type DWord
    Set-RegistryValue -Path "$explorerAdvPath\TaskbarDeveloperSettings"             -Name 'TaskbarEndTask'     -Value 1 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' -Name 'SearchboxTaskbarMode' -Value 0 -Type DWord
    try {
        Set-RegistryValue -Path $explorerAdvPath -Name 'TaskbarDa' -Value 0 -Type DWord
    } catch [System.UnauthorizedAccessException] {
        # Safe to ignore when UCPD is active because HKLM\SOFTWARE\Policies\Microsoft\Dsh\AllowNewsAndInterests = 0 already hides Widgets
        Write-Host 'TaskbarDa write skipped (UCPD active; Widgets are already disabled via machine policy).' -ForegroundColor DarkGray
    }

    # 6. Screensaver: Blank after 10 minutes (600s), require logon on resume
    Write-Host 'Configuring Blank screensaver (10 minutes, logon screen on resume)...'
    Set-RegistryValue -Path $desktopPath -Name 'SCRNSAVE.EXE'        -Value 'C:\Windows\System32\scrnsave.scr' -Type String
    Set-RegistryValue -Path $desktopPath -Name 'ScreenSaveActive'    -Value '1'                                -Type String
    Set-RegistryValue -Path $desktopPath -Name 'ScreenSaveTimeOut'   -Value '600'                              -Type String
    Set-RegistryValue -Path $desktopPath -Name 'ScreenSaverIsSecure' -Value '1'                                -Type String

    if ($PSCmdlet.ShouldProcess('Screensaver', 'Apply active=1, timeout=600s, secure=1 via Win32 SystemParametersInfo')) {
        if ('Win32.DesktopPersonalization' -as [type]) {
            # Update Win32 in-memory cache + flush to user profile (SPIF_UPDATEINIFILE | SPIF_SENDCHANGE = 0x03)
            [Win32.DesktopPersonalization]::SystemParametersInfo(0x0011, 1,   $null, 0x03) | Out-Null  # SPI_SETSCREENSAVEACTIVE = 1
            [Win32.DesktopPersonalization]::SystemParametersInfo(0x000F, 600, $null, 0x03) | Out-Null  # SPI_SETSCREENSAVETIMEOUT = 600s (10 min)
            [Win32.DesktopPersonalization]::SystemParametersInfo(0x0077, 1,   $null, 0x03) | Out-Null  # SPI_SETSCREENSAVESECURE = 1 (On resume, display logon screen)
        }
    }

    # 7. Lock screen per-user settings: Metal blue background, disable Spotlight/tips, and remove lock screen widgets
    Write-Host 'Setting per-user lock screen background to Metal blue and disabling lock screen widgets...'
    $lockScreenDir   = Join-Path $env:LOCALAPPDATA 'Win11Config'
    $lockScreenFile  = Join-Path $lockScreenDir 'MetalBlue.png'
    # 16x16 solid Metal blue (#515C6B / RGB 81 92 107) PNG
    $metalBlueBase64 = 'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMAAA7DAcdvqGQAAAAdSURBVDhPYwiMyf5PCWZAFyAVjxowasCoAYPFAADvIxcfgu+uDAAAAABJRU5ErkJggg=='

    if ($PSCmdlet.ShouldProcess($lockScreenFile, 'Write solid Metal blue PNG and apply to current user lock screen')) {
        if (-not (Test-Path -Path $lockScreenDir)) {
            New-Item -Path $lockScreenDir -ItemType Directory -Force | Out-Null
        }
        [System.IO.File]::WriteAllBytes($lockScreenFile, [Convert]::FromBase64String($metalBlueBase64))

        # Apply per-user lock screen image via Windows Runtime LockScreen API (no admin required)
        $escapedPath = $lockScreenFile.Replace("'", "''")
        $winRtScript = @"
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime] | Out-Null
[Windows.System.UserProfile.LockScreen,Windows.System.UserProfile,ContentType=WindowsRuntime] | Out-Null
`$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { `$_.Name -eq 'AsTask' -and `$_.GetParameters().Count -eq 1 -and `$_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation``1' })[0]
`$asTaskAction  = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { `$_.Name -eq 'AsTask' -and `$_.GetParameters().Count -eq 1 -and `$_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction' })[0]
`$fileTask = `$asTaskGeneric.MakeGenericMethod([Windows.Storage.StorageFile]).Invoke(`$null, @([Windows.Storage.StorageFile]::GetFileFromPathAsync('$escapedPath')))
`$fileTask.Wait()
`$setTask = `$asTaskAction.Invoke(`$null, @([Windows.System.UserProfile.LockScreen]::SetImageFileAsync(`$fileTask.Result)))
`$setTask.Wait()
"@
        & powershell.exe -NoProfile -NonInteractive -Command $winRtScript
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Failed to apply per-user lock screen image via WinRT (exit code: $LASTEXITCODE)."
        }
    }

    $cdmPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
    Set-RegistryValue -Path $cdmPath -Name 'RotatingLockScreenEnabled'        -Value 0 -Type DWord
    Set-RegistryValue -Path $cdmPath -Name 'RotatingLockScreenOverlayEnabled' -Value 0 -Type DWord
    Set-RegistryValue -Path $cdmPath -Name 'SubscribedContent-338387Enabled'  -Value 0 -Type DWord

    $lockScreenPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Lock Screen'
    Set-RegistryValue -Path $lockScreenPath -Name 'LockScreenWidgetsEnabled' -Value 0  -Type DWord
    Set-RegistryValue -Path $lockScreenPath -Name 'DetailedStatusApp'        -Value '' -Type String

    # 8. Show the full (classic) context menu by default on right-click
    Write-Host 'Enabling classic full right-click context menu...'
    $classicMenuPath = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    Set-RegistryValue -Path $classicMenuPath -Name '(Default)' -Value '' -Type String

    # 9. Disable Dynamic Lighting and foreground app lighting control
    Write-Host 'Disabling Dynamic Lighting and foreground app lighting control...'
    $lightingPath = 'HKCU:\Software\Microsoft\Lighting'
    Set-RegistryValue -Path $lightingPath -Name 'AmbientLightingEnabled'    -Value 0 -Type DWord
    Set-RegistryValue -Path $lightingPath -Name 'ControlledByForegroundApp' -Value 0 -Type DWord

    # 10. File Explorer Folder Options -> View -> Advanced Settings & Control Panel View
    Write-Host 'Configuring File Explorer View, Navigation Pane, Copy Dialog, and Control Panel settings...'
    Set-RegistryValue -Path $explorerAdvPath -Name 'Hidden'                       -Value 1 -Type DWord  # Show hidden files, folders, and drives
    Set-RegistryValue -Path $explorerAdvPath -Name 'HideDrivesWithNoMedia'        -Value 0 -Type DWord  # Uncheck Hide empty drives
    Set-RegistryValue -Path $explorerAdvPath -Name 'HideFileExt'                  -Value 0 -Type DWord  # Uncheck Hide extensions for known file types
    Set-RegistryValue -Path $explorerAdvPath -Name 'ShowEncryptCompressedColor'   -Value 1 -Type DWord  # Show encrypted or compressed NTFS files in color
    Set-RegistryValue -Path $explorerAdvPath -Name 'AutoCheckSelect'              -Value 0 -Type DWord  # Uncheck Use check boxes to select items
    Set-RegistryValue -Path $explorerAdvPath -Name 'SharingWizardOn'              -Value 0 -Type DWord  # Uncheck Use Sharing Wizard (Recommended)
    Set-RegistryValue -Path $explorerAdvPath -Name 'NavPaneShowAllCloudStates'    -Value 1 -Type DWord  # Navigation pane: Always show availability status
    Set-RegistryValue -Path $explorerAdvPath -Name 'NavPaneExpandToCurrentFolder' -Value 1 -Type DWord  # Navigation pane: Expand to open folder
    Set-RegistryValue -Path $explorerAdvPath -Name 'NavPaneShowAllFolders'        -Value 1 -Type DWord  # Navigation pane: Show all folders
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\OperationStatusManager' -Name 'EnthusiastMode' -Value 1 -Type DWord

    $controlPanelPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\ControlPanel'
    Set-RegistryValue -Path $controlPanelPath -Name 'StartupPage'      -Value 1 -Type DWord  # Icons view
    Set-RegistryValue -Path $controlPanelPath -Name 'AllItemsIconView' -Value 0 -Type DWord  # Large icons

    # Disable AutoPlay for removable media
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers' -Name 'DisableAutoplay' -Value 1 -Type DWord

    # Disable Game DVR / Game Bar background capture (per-user)
    Write-Host 'Disabling Game DVR / Game Bar background capture...'
    Set-RegistryValue -Path 'HKCU:\System\GameConfigStore'                                 -Name 'GameDVR_Enabled'           -Value 0 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR'      -Name 'AppCaptureEnabled'         -Value 0 -Type DWord
    Set-RegistryValue -Path 'HKCU:\Software\Microsoft\GameBar'                             -Name 'UseNexusForGameBarEnabled' -Value 0 -Type DWord

    # Enable Storage Sense (weekly cleanup of temp files, Recycle Bin > 30 days, and Downloads > 30 days)
    Write-Host 'Enabling Storage Sense (temp files, Recycle Bin > 30 days, and Downloads > 30 days)...'
    $storageSensePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy'
    Set-RegistryValue -Path $storageSensePath -Name '01'   -Value 1  -Type DWord  # Enable Storage Sense
    Set-RegistryValue -Path $storageSensePath -Name '04'   -Value 1  -Type DWord  # Clean up temporary files
    Set-RegistryValue -Path $storageSensePath -Name '08'   -Value 1  -Type DWord  # Automatically empty Recycle Bin
    Set-RegistryValue -Path $storageSensePath -Name '32'   -Value 1  -Type DWord  # Clean up Downloads folder
    Set-RegistryValue -Path $storageSensePath -Name '256'  -Value 30 -Type DWord  # Delete Recycle Bin files older than 30 days
    Set-RegistryValue -Path $storageSensePath -Name '512'  -Value 30 -Type DWord  # Delete Downloads files not opened for > 30 days
    Set-RegistryValue -Path $storageSensePath -Name '2048' -Value 7  -Type DWord  # Run every 7 days

    # Set Keyboard repeat delay to Short (0 = shortest / ~250 ms; 3 = longest)
    Write-Host 'Setting keyboard repeat delay to Short (0)...'
    Set-RegistryValue -Path 'HKCU:\Control Panel\Keyboard' -Name 'KeyboardDelay' -Value '0' -Type String
    if ($PSCmdlet.ShouldProcess('Keyboard Repeat Delay', 'Apply shortest repeat delay (0) via Win32 SystemParametersInfo')) {
        if ('Win32.DesktopPersonalization' -as [type]) {
            # SPI_SETKEYBOARDDELAY (0x0017), uParam = 0 (Short), SPIF_UPDATEINIFILE | SPIF_SENDCHANGE (0x03)
            [Win32.DesktopPersonalization]::SystemParametersInfo(0x0017, 0, $null, 0x03) | Out-Null
        }
    }

    # 11. 24-hour time format (per-user regional format)
    Write-Host 'Configuring 24-hour time format...'
    $intlPath = 'HKCU:\Control Panel\International'
    Set-RegistryValue -Path $intlPath -Name 'sShortTime'  -Value 'HH:mm'    -Type String
    Set-RegistryValue -Path $intlPath -Name 'sTimeFormat' -Value 'HH:mm:ss' -Type String
    Set-RegistryValue -Path $intlPath -Name 'iTime'       -Value '1'        -Type String
    Set-RegistryValue -Path $intlPath -Name 'iTLZero'     -Value '1'        -Type String

    # 12. Taskbar pinned apps (exact left-to-right order; replaces/unpins everything else)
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

    # 13. Per-App User Customizations

    # --- Microsoft Edge (per-user policies under HKCU + Vertical Tabs in user profile Preferences) ---
    Write-Host 'Configuring Microsoft Edge per-user policies (skip FRE, no import/personalization/telemetry, disable sync, restore tabs, vertical tabs)...'
    $edgePolicyPath = 'HKCU:\SOFTWARE\Policies\Microsoft\Edge'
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

    $edgeProfileDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data\Default'
    $edgePrefsFile  = Join-Path $edgeProfileDir 'Preferences'
    if ($PSCmdlet.ShouldProcess($edgePrefsFile, 'Enable Vertical Tabs in Microsoft Edge Preferences')) {
        Get-Process -Name 'msedge' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

        if (-not (Test-Path -Path $edgeProfileDir)) {
            New-Item -Path $edgeProfileDir -ItemType Directory -Force | Out-Null
        }

        if (Test-Path -Path $edgePrefsFile) {
            $edgePrefs = Get-Content -Path $edgePrefsFile -Raw | ConvertFrom-Json -AsHashtable
        } else {
            $edgePrefs = @{}
        }

        if (-not $edgePrefs.ContainsKey('edge') -or $edgePrefs['edge'] -isnot [hashtable]) {
            $edgePrefs['edge'] = @{}
        }
        if (-not $edgePrefs['edge'].ContainsKey('vertical_tabs') -or $edgePrefs['edge']['vertical_tabs'] -isnot [hashtable]) {
            $edgePrefs['edge']['vertical_tabs'] = @{}
        }

        $edgePrefs['edge']['vertical_tabs']['opened']               = $true
        $edgePrefs['edge']['vertical_tabs']['collapsed']            = $false
        $edgePrefs['edge']['vertical_tabs']['first_opened2']        = $true
        $edgePrefs['edge']['vertical_tabs']['feedback_do_not_show'] = $true

        $edgePrefs | ConvertTo-Json -Depth 20 -Compress | Set-Content -Path $edgePrefsFile -Encoding UTF8
    }

    # --- Microsoft PowerToys ---
    $powerToysExe = @(
        (Join-Path $env:LOCALAPPDATA 'PowerToys\PowerToys.exe')
        (Join-Path $env:ProgramFiles 'PowerToys\PowerToys.exe')
    ) | Where-Object { Test-Path -Path $_ -ErrorAction SilentlyContinue } | Select-Object -First 1

    if ($powerToysExe -or (Test-Path -Path (Join-Path $env:LOCALAPPDATA 'Microsoft\PowerToys') -ErrorAction SilentlyContinue)) {
        Write-Host 'Customizing Microsoft.PowerToys...'

        Set-RegistryValue -Path 'HKCU:\Software\Sysinternals'        -Name 'EulaAccepted' -Value 1 -Type DWord
        Set-RegistryValue -Path 'HKCU:\Software\Sysinternals\ZoomIt' -Name 'EulaAccepted' -Value 1 -Type DWord

        $ptSettingsDir  = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerToys'
        $ptSettingsFile = Join-Path $ptSettingsDir 'settings.json'

        $enabledModules = @(
            'ColorPicker'
            'FindMyMouse'
            'Image Resizer'
            'PowerRename'
            'ZoomIt'
        )

        $knownModules = @(
            'AdvancedPaste', 'AlwaysOnTop', 'Awake', 'CmdNotFound', 'CmdPal',
            'ColorPicker', 'CropAndLock', 'CursorWrap', 'EnvironmentVariables',
            'FancyZones', 'File Explorer Preview', 'FileLocksmith', 'FindMyMouse',
            'Hosts', 'Image Resizer', 'Keyboard Manager', 'LightSwitch',
            'Measure Tool', 'MouseHighlighter', 'MouseJump', 'MousePointerCrosshairs',
            'MouseWithoutBorders', 'NewPlus', 'Peek', 'PowerAccent', 'PowerDisplay',
            'PowerLauncher', 'PowerOcr', 'PowerRename', 'QuickAccent',
            'RegistryPreview', 'Shortcut Guide', 'Video Conference', 'Workspaces',
            'ZoomIt'
        )

        if ($PSCmdlet.ShouldProcess($ptSettingsFile, 'Configure PowerToys enabled utilities and run at startup')) {
            Get-Process -Name 'PowerToys*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

            if (-not (Test-Path -Path $ptSettingsDir)) {
                New-Item -Path $ptSettingsDir -ItemType Directory -Force | Out-Null
            }

            if (Test-Path -Path $ptSettingsFile) {
                $settings = Get-Content -Path $ptSettingsFile -Raw | ConvertFrom-Json -AsHashtable
            } else {
                $settings = @{}
            }

            if (-not $settings.ContainsKey('enabled') -or $null -eq $settings['enabled']) {
                $settings['enabled'] = @{}
            }

            foreach ($key in @($settings['enabled'].Keys)) {
                $settings['enabled'][$key] = $false
            }
            foreach ($mod in $knownModules) {
                $settings['enabled'][$mod] = $false
            }
            foreach ($mod in $enabledModules) {
                $settings['enabled'][$mod] = $true
            }
            $settings['startup'] = $true

            $settings | ConvertTo-Json -Depth 10 | Set-Content -Path $ptSettingsFile -Encoding UTF8
        }

        if ($powerToysExe) {
            Set-RegistryValue -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' -Name 'PowerToys' -Value "`"$powerToysExe`"" -Type String
        }

        if ($PSCmdlet.ShouldProcess('PowerToys Taskbar Icon', 'Always show PowerToys icon in system tray (IsPromoted = 1)')) {
            if ($powerToysExe) {
                Start-Process -FilePath $powerToysExe
            }

            $notifyRoot = 'HKCU:\Control Panel\NotifyIconSettings'
            $promoted   = $false

            for ($attempt = 0; $attempt -lt 10; $attempt++) {
                if (Test-Path -Path $notifyRoot) {
                    $trayKeys = Get-ChildItem -Path $notifyRoot -ErrorAction SilentlyContinue | Where-Object {
                        $exePath = (Get-ItemProperty -Path $_.PSPath -Name 'ExecutablePath' -ErrorAction SilentlyContinue).ExecutablePath
                        $exePath -like '*PowerToys.exe'
                    }
                    if ($trayKeys) {
                        foreach ($key in $trayKeys) {
                            Set-ItemProperty -Path $key.PSPath -Name 'IsPromoted' -Value 1 -Type DWord
                        }
                        $promoted = $true
                        break
                    }
                }
                Start-Sleep -Seconds 1
            }

            if (-not $promoted) {
                Write-Warning 'PowerToys tray icon entry was not found in NotifyIconSettings yet. Re-run after PowerToys finishes starting to pin its tray icon.'
            }
        }
    }

    # --- Default App Associations (Brave, Okular, 7-Zip) ---
    Write-Host 'Configuring default app associations (Brave, Okular, 7-Zip)...'
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )

    try {
        # Ensure 7-Zip per-user ProgIDs exist for common archive formats if 7-Zip is installed
        $sevenZipExe = Join-Path $env:ProgramFiles '7-Zip\7zFM.exe'
        $archiveExts = @('zip', '7z', 'rar', 'tar', 'gz', 'bz2', 'xz')
        if (Test-Path -Path $sevenZipExe) {
            foreach ($ext in $archiveExts) {
                $hklmProgId = "HKLM:\SOFTWARE\Classes\7-Zip.$ext\shell\open\command"
                $hkcuProgId = "HKCU:\Software\Classes\7-Zip.$ext"
                if (-not (Test-Path -Path $hklmProgId) -and -not (Test-Path -Path "$hkcuProgId\shell\open\command")) {
                    Set-RegistryValue -Path $hkcuProgId                      -Name '(Default)' -Value "$($ext.ToUpper()) Archive" -Type String
                    Set-RegistryValue -Path "$hkcuProgId\DefaultIcon"        -Name '(Default)' -Value "`"$sevenZipExe`",0"          -Type String
                    Set-RegistryValue -Path "$hkcuProgId\shell\open\command" -Name '(Default)' -Value "`"$sevenZipExe`" `"%1`""     -Type String
                }
            }
        }

        # Detect installed ProgIDs dynamically using StrictMode-safe lookups (falling back to standard defaults)
        $braveProgId = $null
        foreach ($clientsRoot in @('HKLM:\SOFTWARE\Clients\StartMenuInternet', 'HKCU:\Software\Clients\StartMenuInternet')) {
            if (-not (Test-Path -Path $clientsRoot -ErrorAction SilentlyContinue)) { continue }
            $braveKeys = Get-ChildItem -Path $clientsRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -like '*Brave*' }
            foreach ($key in $braveKeys) {
                $urlAssocPath = Join-Path $key.PSPath 'Capabilities\URLAssociations'
                $candidate    = Get-ItemPropertyValue -Path $urlAssocPath -Name 'https' -ErrorAction SilentlyContinue
                if ($candidate) {
                    $braveProgId = $candidate
                    break
                }
            }
            if ($braveProgId) { break }
        }
        if (-not $braveProgId) { $braveProgId = 'BraveHTML' }

        $okularProgId = $null
        foreach ($hive in @('HKLM:\SOFTWARE', 'HKCU:\Software')) {
            $regApps = Get-ItemProperty -Path "$hive\RegisteredApplications" -ErrorAction SilentlyContinue
            if ($regApps) {
                $okularProp = $regApps.PSObject.Properties | Where-Object { $_.Name -like '*Okular*' } | Select-Object -First 1
                if ($okularProp -and $okularProp.Value) {
                    $rootHive     = if ($hive.StartsWith('HKLM:')) { 'HKLM:' } else { 'HKCU:' }
                    $okularProgId = Get-ItemPropertyValue -Path "$rootHive\$($okularProp.Value)\FileAssociations" -Name '.pdf' -ErrorAction SilentlyContinue
                    if ($okularProgId) { break }
                }
            }
        }
        if (-not $okularProgId) { $okularProgId = 'okular_pdf' }

        $assocDir  = if ($isAdmin) { Join-Path $env:ProgramData 'Win11Config' } else { Join-Path $env:LOCALAPPDATA 'Win11Config' }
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

        if ($PSCmdlet.ShouldProcess($assocFile, 'Write DefaultAppAssociations.xml')) {
            if (-not (Test-Path -Path $assocDir)) {
                New-Item -Path $assocDir -ItemType Directory -Force | Out-Null
            }
            Set-Content -Path $assocFile -Value ($assocLines -join "`r`n") -Encoding UTF8

            if ($isAdmin) {
                & dism.exe /Online /Import-DefaultAppAssociations:"$assocFile" | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    Write-Warning "DISM failed to import DefaultAppAssociations.xml (exit code: $LASTEXITCODE)."
                }
            } else {
                Write-Host 'Skipping DISM default app import (requires Administrator). Set Brave/Okular/7-Zip defaults in Settings -> Apps -> Default apps if needed.' -ForegroundColor DarkGray
            }
        }
    } catch {
        Write-Warning "Failed to configure default app associations: $($_.Exception.Message)"
    }

    # --- Hack Nerd Font & Microsoft Windows Terminal ---
    $ompExe = @(
        (Get-Command -Name 'oh-my-posh' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue)
        (Join-Path $env:LOCALAPPDATA 'Programs\oh-my-posh\bin\oh-my-posh.exe')
        (Join-Path $env:ProgramFiles 'oh-my-posh\bin\oh-my-posh.exe')
    ) | Where-Object { $_ -and (Test-Path -Path $_ -ErrorAction SilentlyContinue) } | Select-Object -First 1

    if ($ompExe) {
        Write-Host 'Installing Hack Nerd Font via Oh My Posh...'
        if ($PSCmdlet.ShouldProcess('Hack Nerd Font', 'Install Nerd Font via oh-my-posh')) {
            & $ompExe font install Hack
            if ($LASTEXITCODE -ne 0) {
                Write-Warning "oh-my-posh font install Hack returned exit code $LASTEXITCODE."
            }
        }
    } else {
        Write-Warning 'oh-my-posh.exe not found; skipping Hack Nerd Font installation.'
    }

    Write-Host 'Setting Windows Terminal default profile to PowerShell 7 and default font to Hack Nerd Font...'
    $wtSettingsDir   = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState'
    $wtSettingsFile  = Join-Path $wtSettingsDir 'settings.json'
    $pwshProfileGuid = '{574e775e-4f2a-5b96-ac1e-a2962a402336}'

    if ($PSCmdlet.ShouldProcess($wtSettingsFile, "Set defaultProfile to PowerShell 7 ($pwshProfileGuid) and default font to Hack Nerd Font")) {
        if (-not (Test-Path -Path $wtSettingsDir)) {
            New-Item -Path $wtSettingsDir -ItemType Directory -Force | Out-Null
        }

        if (Test-Path -Path $wtSettingsFile) {
            $wtSettings = Get-Content -Path $wtSettingsFile -Raw | ConvertFrom-Json -AsHashtable
            if ($wtSettings.ContainsKey('profiles') -and $wtSettings['profiles'] -is [hashtable] -and $wtSettings['profiles'].ContainsKey('list')) {
                $pwshProfile = $wtSettings['profiles']['list'] | Where-Object {
                    $_['source'] -eq 'Windows.Terminal.PowershellCore' -or $_['name'] -eq 'PowerShell'
                } | Select-Object -First 1
                if ($pwshProfile -and $pwshProfile['guid']) {
                    $pwshProfileGuid = $pwshProfile['guid']
                }
            }
        } else {
            $wtSettings = @{}
        }

        if (-not $wtSettings.ContainsKey('profiles') -or $wtSettings['profiles'] -isnot [hashtable]) {
            $wtSettings['profiles'] = @{}
        }
        if (-not $wtSettings['profiles'].ContainsKey('defaults') -or $wtSettings['profiles']['defaults'] -isnot [hashtable]) {
            $wtSettings['profiles']['defaults'] = @{}
        }
        if (-not $wtSettings['profiles']['defaults'].ContainsKey('font') -or $wtSettings['profiles']['defaults']['font'] -isnot [hashtable]) {
            $wtSettings['profiles']['defaults']['font'] = @{}
        }

        $wtSettings['defaultProfile']                       = $pwshProfileGuid
        $wtSettings['profiles']['defaults']['font']['face'] = 'Hack Nerd Font'
        $wtSettings | ConvertTo-Json -Depth 10 | Set-Content -Path $wtSettingsFile -Encoding UTF8
    }

    # --- Oh My Posh (PowerShell 7 current user profile: $PROFILE) ---
    $ompProfileLines = @(
        '$env:VIRTUAL_ENV_DISABLE_PROMPT = 1'
        'oh-my-posh init pwsh --config "negligible" | Invoke-Expression'
    )

    # Target $PROFILE (Microsoft.PowerShell_profile.ps1) and also the local Documents\PowerShell\Microsoft.PowerShell_profile.ps1
    # in case Remove-OneDrive redirected Documents earlier in the same PowerShell session
    $localPsProfile = Join-Path $env:USERPROFILE 'Documents\PowerShell\Microsoft.PowerShell_profile.ps1'
    $profileTargets = @([string]$PROFILE, $localPsProfile) |
        Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
        Select-Object -Unique

    foreach ($psProfilePath in $profileTargets) {
        Write-Host "Configuring Oh My Posh in PowerShell profile: $psProfilePath"
        if ($PSCmdlet.ShouldProcess($psProfilePath, 'Ensure PowerShell profile exists and add Oh My Posh initialization')) {
            if (-not (Test-Path -Path $psProfilePath -PathType Leaf)) {
                New-Item -Path $psProfilePath -Type File -Force | Out-Null
            }

            $existingProfile = Get-Content -Path $psProfilePath -Raw -ErrorAction SilentlyContinue
            foreach ($line in $ompProfileLines) {
                if (-not $existingProfile -or ($existingProfile -notmatch [regex]::Escape($line))) {
                    Add-Content -Path $psProfilePath -Value $line -Encoding UTF8
                }
            }
        }
    }

    # --- Git global defaults ---
    $gitExe = @(
        (Get-Command -Name 'git' -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -ErrorAction SilentlyContinue)
        (Join-Path $env:ProgramFiles 'Git\cmd\git.exe')
    ) | Where-Object { $_ -and (Test-Path -Path $_ -ErrorAction SilentlyContinue) } | Select-Object -First 1

    if ($gitExe) {
        Write-Host 'Configuring Git global defaults...'
        $gitDefaults = [ordered]@{
            'core.longpaths'     = 'true'
            'init.defaultBranch' = 'main'
            'core.autocrlf'      = 'true'
            'credential.helper'  = 'manager'
        }
        foreach ($key in $gitDefaults.Keys) {
            $val = $gitDefaults[$key]
            if ($PSCmdlet.ShouldProcess("git config --global $key", "Set to '$val'")) {
                & $gitExe config --global $key $val
            }
        }
    } else {
        Write-Host 'git.exe not found; skipping Git global defaults.' -ForegroundColor DarkGray
    }

    # --- Open-Shell ---
    $openShellExe = Join-Path $env:ProgramFiles 'Open-Shell\StartMenu.exe'
    $settingsDir  = Join-Path $PWD.Path 'settings'
    $openShellXml = Join-Path $settingsDir 'Open-Shell.xml'

    if ((Test-Path -Path $settingsDir -PathType Container) -and (Test-Path -Path $openShellXml -PathType Leaf)) {
        if (Test-Path -Path $openShellExe -PathType Leaf) {
            Write-Host "Importing Open-Shell settings from $openShellXml..."
            if ($PSCmdlet.ShouldProcess($openShellXml, 'Import Open-Shell settings XML and reload')) {
                Start-Process -FilePath $openShellExe -ArgumentList @('-xml', "`"$openShellXml`"") -Wait
                Start-Process -FilePath $openShellExe -ArgumentList '-reloadsettings' -Wait
            }
        } else {
            Write-Warning "Open-Shell StartMenu.exe not found at '$openShellExe'. Skipping Open-Shell settings import."
        }
    } else {
        Write-Host "Open-Shell settings file not found at '$openShellXml'. Skipping." -ForegroundColor DarkGray
    }

    # 14. Delete desktop shortcuts (.lnk and .url) from current user's Desktop (and Public Desktop if running elevated)
    Write-Host 'Removing desktop shortcuts...'
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator
    )
    $desktopDirs = [System.Collections.Generic.List[string]]@([Environment]::GetFolderPath('Desktop'))
    if ($isAdmin) {
        $desktopDirs.Add([Environment]::GetFolderPath('CommonDesktopDirectory'))
    }

    foreach ($dir in ($desktopDirs | Where-Object { $_ -and (Test-Path -Path $_ -ErrorAction SilentlyContinue) } | Select-Object -Unique)) {
        $shortcuts = Get-ChildItem -Path $dir -File -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in @('.lnk', '.url') }

        foreach ($shortcut in $shortcuts) {
            if ($PSCmdlet.ShouldProcess($shortcut.FullName, 'Delete desktop shortcut')) {
                Remove-Item -Path $shortcut.FullName -Force -ErrorAction SilentlyContinue
            }
        }
    }

    # 15. Restart Windows Explorer so taskbar, pins, colors, Folder Options, time format, and context menu changes take effect immediately
    if ($PSCmdlet.ShouldProcess('explorer', 'Restart Windows Explorer to apply personalization changes')) {
        Write-Host 'Restarting Windows Explorer...'
        Stop-Process -Name 'explorer' -Force -ErrorAction SilentlyContinue
        Start-Process 'explorer.exe'
        # Wait for Explorer's shell broker to initialize before launching ms-settings: URIs
        for ($i = 0; $i -lt 10; $i++) {
            if (Get-Process -Name 'explorer' -ErrorAction SilentlyContinue) { break }
            Start-Sleep -Milliseconds 500
        }
        Start-Sleep -Seconds 3
    }

    # 16. Remind user to confirm default apps for their profile and open Default Apps settings
    Write-Host "`nReminder: Please confirm your default apps in Windows Settings (Brave for web browsing, Okular for .pdf, and 7-Zip for .zip/archives)." -ForegroundColor Yellow
    if ($PSCmdlet.ShouldProcess('ms-settings:defaultapps', 'Open Windows Default Apps settings')) {
        # Launch via explorer.exe so URI activation works reliably from an elevated PowerShell 7 prompt
        Start-Process -FilePath 'explorer.exe' -ArgumentList 'ms-settings:defaultapps'
    }

    Write-Host 'Personalization settings module complete.' -ForegroundColor Green
}
