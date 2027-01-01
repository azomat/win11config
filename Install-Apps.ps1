function Install-Apps {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$DownloadDirectory = 'C:\temp'
    )

    Write-Section 'Installing Additional Non-Winget Applications (Interactive)'

    $completedGroups = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

    $confirmInstall = {
        param(
            [Parameter(Mandatory)][string]$AppName,
            [string]$CustomPrompt
        )
        $promptText = if ($CustomPrompt) { $CustomPrompt } else { "Install $AppName? [y/N]" }
        $response   = Read-Host $promptText
        return ($response -match '^(y|yes)$')
    }

    # Define non-Winget app installers below. Add new hashtables to this list as needed.
    # Supported keys:
    #   Name           : Display name shown in logs (and default prompt)
    #   Prompt         : Optional custom prompt text shown to the user
    #   ExclusiveGroup : Optional group name; once one app in the group is approved, later apps in the same group are skipped without prompting
    #   DownloadUrl    : Direct download URL for the installer
    #   FileName       : File name to save to $DownloadDirectory (default: C:\temp)
    #   Arguments      : Optional arguments to pass to the installer
    #   Wait           : $true to wait for the installer to finish; $false to run non-blocking
    $apps = @(
        @{
            Name           = 'Microsoft 365 Personal/Family (Home)'
            Prompt         = 'Install Microsoft 365 Personal/Family (Home)? (Answer No to be offered Business/Enterprise instead) [y/N]'
            ExclusiveGroup = 'Microsoft365'
            DownloadUrl    = 'https://c2rsetup.officeapps.live.com/c2r/download.aspx?ProductreleaseID=O365HomePremRetail&platform=x64&language=en-us&version=O16GA'
            FileName       = 'OfficeSetup-Home.exe'
            Arguments      = $null
            Wait           = $false
        }
        @{
            Name           = 'Microsoft 365 for Business/Enterprise'
            Prompt         = 'Install Microsoft 365 for Business/Enterprise? [y/N]'
            ExclusiveGroup = 'Microsoft365'
            DownloadUrl    = 'https://c2rsetup.officeapps.live.com/c2r/download.aspx?ProductreleaseID=O365ProPlusRetail&platform=x64&language=en-us&version=O16GA'
            FileName       = 'OfficeSetup-Enterprise.exe'
            Arguments      = $null
            Wait           = $false
        }
    )

    foreach ($app in $apps) {
        $appName = $app['Name']
        $group   = $app['ExclusiveGroup']

        if ($group -and $completedGroups.Contains($group)) {
            Write-Host "Skipping $appName (another option in group '$group' was already selected)." -ForegroundColor DarkGray
            continue
        }

        if (-not (& $confirmInstall -AppName $appName -CustomPrompt $app['Prompt'])) {
            Write-Host "Skipping $appName." -ForegroundColor DarkGray
            continue
        }

        if ($group) {
            $completedGroups.Add($group) | Out-Null
        }

        $destPath = Join-Path $DownloadDirectory $app['FileName']

        if ($PSCmdlet.ShouldProcess($destPath, "Download $appName installer from $($app['DownloadUrl'])")) {
            if (-not (Test-Path -Path $DownloadDirectory)) {
                New-Item -Path $DownloadDirectory -ItemType Directory -Force | Out-Null
            }

            Write-Host "Downloading $appName installer to $destPath..."
            try {
                Invoke-WebRequest -Uri $app['DownloadUrl'] -OutFile $destPath
            } catch {
                Write-Warning "Failed to download $appName installer: $($_.Exception.Message)"
                continue
            }
        }

        $launchMode = if ($app['Wait']) { 'blocking' } else { 'non-blocking' }
        if ($PSCmdlet.ShouldProcess($destPath, "Launch $appName installer ($launchMode)")) {
            Write-Host "Starting $appName installer ($launchMode)..."
            $startParams = @{
                FilePath = $destPath
            }
            if ($app['Arguments']) {
                $startParams['ArgumentList'] = $app['Arguments']
            }
            if ($app['Wait']) {
                $startParams['Wait'] = $true
            }

            try {
                Start-Process @startParams
                Write-Host "Launched $appName installer." -ForegroundColor Green
            } catch {
                Write-Warning "Failed to launch $appName installer: $($_.Exception.Message)"
            }
        }
    }

    Write-Host 'Additional app installation module complete.' -ForegroundColor Green
}
