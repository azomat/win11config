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

    Write-Host 'Winget app installation module complete.' -ForegroundColor Green
}