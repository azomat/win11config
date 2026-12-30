function Install-WingetApps {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        # Replace or edit these entries with your preferred apps (find IDs via: winget search "<name>")
        # Each entry can be a plain Winget ID string or a hashtable: @{ Id = '...'; Custom = '...'; ExtraArgs = @(...) }
        [object[]]$AppIds = @(
            @{ Id = 'Open-Shell.Open-Shell-Menu'; Custom = 'ADDLOCAL=StartMenu' }
            "Microsoft.WindowsTerminal"
            "JanDeDobbeleer.OhMyPosh"
            "Microsoft.PowerToys"
            "7zip.7zip"
            "Notepad++.Notepad++"
            "Brave.Brave"
            "SiberSystems.RoboForm"
            "KDE.Okular"
            "Adobe.Acrobat.Reader.32-bit"
            "dotPDN.PaintDotNet"
            "JGraph.Draw"
            "Inkscape.Inkscape"
            "VideoLAN.VLC"
            "Doist.Todoist"
            "OpenWhisperSystems.Signal"
            "Telegram.TelegramDesktop"
            "Git.Git"
            "Microsoft.VisualStudioCode"
        )
    )

    Write-Section 'Installing Preferred Applications via Winget'

    # 1. Verify Winget is available (and try registering App Installer if missing on a brand-new PC)
    if (-not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess('Microsoft.DesktopAppInstaller', 'Register App Installer (Winget)')) {
            Write-Host 'Winget not found in PATH. Attempting to register App Installer...'
            Add-AppxPackage -RegisterByFamilyName -MainPackage 'Microsoft.DesktopAppInstaller_8wekyb3d8bbwe' -ErrorAction SilentlyContinue
        }

        if (-not (Get-Command -Name 'winget' -ErrorAction SilentlyContinue)) {
            Write-Warning 'Winget is still unavailable. Update "App Installer" from the Microsoft Store and re-run this module.'
            return
        }
    }

    # 2. Refresh Winget sources so a fresh install has an up-to-date package catalog
    if ($PSCmdlet.ShouldProcess('Winget catalog', 'Update package sources')) {
        Write-Host 'Updating Winget sources...'
        & winget source update --disable-interactivity | Out-Null
    }

    # 3. Check and install each package
    $failedApps = [System.Collections.Generic.List[string]]::new()

    foreach ($entry in $AppIds) {
        if ($entry -is [hashtable]) {
            $id        = $entry['Id']
            $custom    = $entry['Custom']
            $extraArgs = $entry['ExtraArgs']
        } else {
            $id        = [string]$entry
            $custom    = $null
            $extraArgs = $null
        }

        # Skip if already installed (keeps the script idempotent on re-runs)
        & winget list --id $id --exact --accept-source-agreements --disable-interactivity *> $null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "Already installed, skipping: $id" -ForegroundColor DarkGray
            continue
        }

        if ($PSCmdlet.ShouldProcess($id, 'Install application via Winget')) {
            Write-Host "Installing $id..."
            $wingetArgs = [System.Collections.Generic.List[string]]@(
                'install'
                '--id', $id
                '--exact'
                '--silent'
                '--accept-package-agreements'
                '--accept-source-agreements'
                '--disable-interactivity'
            )

            if ($custom) {
                $wingetArgs.Add('--custom')
                $wingetArgs.Add($custom)
            }
            if ($extraArgs) {
                foreach ($arg in @($extraArgs)) {
                    $wingetArgs.Add([string]$arg)
                }
            }

            & winget @wingetArgs
            $exitCode = $LASTEXITCODE

            # 0 = Success; -1978335189 (0x8A15002B) = Already installed / no newer version available
            if ($exitCode -eq 0) {
                Write-Host "Installed: $id" -ForegroundColor Green
            } elseif ($exitCode -eq -1978335189) {
                Write-Host "Already up to date: $id" -ForegroundColor DarkGray
            } else {
                Write-Warning "Failed to install $id (Winget exit code: $exitCode)"
                $failedApps.Add($id)
            }
        }
    }

    if ($failedApps.Count -gt 0) {
        Write-Warning ("The following apps failed to install: $($failedApps -join ', ')")
    }

    # 4. Per-App Customizations
    Write-Host "`nApplying per-app customizations..." -ForegroundColor Cyan

    # --- Microsoft.PowerToys ---
    $powerToysExe = @(
        (Join-Path $env:LOCALAPPDATA 'PowerToys\PowerToys.exe')
        (Join-Path $env:ProgramFiles 'PowerToys\PowerToys.exe')
    ) | Where-Object { Test-Path -Path $_ } | Select-Object -First 1

    $hasPowerToys = $powerToysExe -or ($AppIds | Where-Object {
        ($_ -is [hashtable] -and $_['Id'] -eq 'Microsoft.PowerToys') -or ($_ -eq 'Microsoft.PowerToys')
    })
    if ($hasPowerToys) {
        Write-Host 'Customizing Microsoft.PowerToys...'

        # 4a. Silently accept EULA / terms for ZoomIt (Sysinternals) and Sysinternals utilities
        Set-RegistryValue -Path 'HKCU:\Software\Sysinternals'        -Name 'EulaAccepted' -Value 1 -Type DWord
        Set-RegistryValue -Path 'HKCU:\Software\Sysinternals\ZoomIt' -Name 'EulaAccepted' -Value 1 -Type DWord

        # 4b. Disable all PowerToys utilities except Color Picker, Find My Mouse, Image Resizer, PowerRename, and ZoomIt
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

        if ($PSCmdlet.ShouldProcess($ptSettingsFile, 'Configure PowerToys enabled utilities (enable only ColorPicker, FindMyMouse, Image Resizer, PowerRename, ZoomIt)')) {
            # Stop PowerToys if running so it does not overwrite settings.json on exit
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

            # Disable all existing keys and all known PowerToys modules first
            foreach ($key in @($settings['enabled'].Keys)) {
                $settings['enabled'][$key] = $false
            }
            foreach ($mod in $knownModules) {
                $settings['enabled'][$mod] = $false
            }

            # Enable only the requested utilities
            foreach ($mod in $enabledModules) {
                $settings['enabled'][$mod] = $true
            }

            $settings | ConvertTo-Json -Depth 10 | Set-Content -Path $ptSettingsFile -Encoding UTF8
        }

        # 4c. Set PowerToys taskbar tray icon to always show (IsPromoted = 1)
        if ($PSCmdlet.ShouldProcess('PowerToys Taskbar Icon', 'Always show PowerToys icon in system tray (IsPromoted = 1)')) {
            if ($powerToysExe) {
                # Start PowerToys so it applies settings.json and registers its NotifyIconSettings entry
                Start-Process -FilePath $powerToysExe
            }

            $notifyRoot = 'HKCU:\Control Panel\NotifyIconSettings'
            $promoted   = $false

            # Poll briefly for Explorer to create PowerToys' NotifyIconSettings subkey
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

    try {
        # Ensure 7-Zip ProgIDs exist for common archive formats if 7-Zip is installed (write to HKCU:\Software\Classes to avoid HKLM ACL denials)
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

        # Detect installed ProgIDs dynamically (falling back to standard defaults)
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

        # Point Windows DefaultAssociationsConfiguration policy to the XML
        Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name 'DefaultAssociationsConfiguration' -Value $assocFile -Type String
    } catch {
        Write-Warning "Failed to configure default app associations: $($_.Exception.Message)"
    }

    # --- Microsoft.WindowsTerminal ---
    Write-Host 'Setting Windows Terminal default profile to PowerShell 7...'
    $wtSettingsDir   = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState'
    $wtSettingsFile  = Join-Path $wtSettingsDir 'settings.json'
    # Deterministic GUID generated by Windows Terminal for PowerShell 7 (Windows.Terminal.PowershellCore)
    $pwshProfileGuid = '{574e775e-4f2a-5b96-ac1e-a2962a402336}'

    if ($PSCmdlet.ShouldProcess($wtSettingsFile, "Set defaultProfile to PowerShell 7 ($pwshProfileGuid)")) {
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

        $wtSettings['defaultProfile'] = $pwshProfileGuid
        $wtSettings | ConvertTo-Json -Depth 10 | Set-Content -Path $wtSettingsFile -Encoding UTF8
    }

    Write-Host 'Winget app installation module complete.' -ForegroundColor Green
}