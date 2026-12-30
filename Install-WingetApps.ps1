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

    Write-Host 'Winget app installation module complete.' -ForegroundColor Green
}