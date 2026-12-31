function Install-WingetApps {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$ConfigPath = (Join-Path ($PSScriptRoot ? $PSScriptRoot : $PWD.Path) 'settings\winget-apps.json')
    )

    Write-Section 'Installing Preferred Applications via Winget'

    # 1. Verify and load the Winget apps JSON config
    if (-not (Test-Path -Path $ConfigPath -PathType Leaf)) {
        Write-Warning "Winget apps config file not found at '$ConfigPath'. Skipping application installation."
        return
    }

    Write-Host "Loading application list from: $ConfigPath"
    $apps = @(Get-Content -Path $ConfigPath -Raw | ConvertFrom-Json -AsHashtable)
    if ($apps.Count -eq 0) {
        Write-Host 'No applications listed in config file. Skipping.' -ForegroundColor DarkGray
        return
    }

    # 2. Verify Winget is available (and try registering App Installer if missing on a brand-new PC)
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

    # 3. Refresh Winget sources so a fresh install has an up-to-date package catalog
    if ($PSCmdlet.ShouldProcess('Winget catalog', 'Update package sources')) {
        Write-Host 'Updating Winget sources...'
        & winget source update --disable-interactivity | Out-Null
    }

    # 4. Check and install each package
    $failedApps = [System.Collections.Generic.List[string]]::new()

    foreach ($entry in $apps) {
        if ($entry -is [hashtable]) {
            $id        = $entry['Id']
            $custom    = $entry['Custom']
            $extraArgs = $entry['ExtraArgs']
        } else {
            $id        = [string]$entry
            $custom    = $null
            $extraArgs = $null
        }

        if ([string]::IsNullOrWhiteSpace($id)) {
            continue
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
                $wingetArgs.Add([string]$custom)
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
