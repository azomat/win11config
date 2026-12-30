function Set-SystemSettings {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [string]$TempDirectory = 'C:\temp',
        [int]$PageFileSizeMB   = 8192
    )

    Write-Section 'Configuring Windows 11 System Settings'

    # 1. Create C:\temp folder
    Write-Host "Ensuring temp directory exists: $TempDirectory..."
    if (-not (Test-Path -Path $TempDirectory)) {
        if ($PSCmdlet.ShouldProcess($TempDirectory, 'Create temp directory')) {
            New-Item -Path $TempDirectory -ItemType Directory -Force | Out-Null
        }
    } else {
        Write-Host "Directory already exists: $TempDirectory" -ForegroundColor DarkGray
    }

    # 2. Set User and System TEMP (and TMP) environment variables to C:\temp
    Write-Host "Setting User and System TEMP/TMP environment variables to $TempDirectory..."
    foreach ($scope in @('User', 'Machine')) {
        foreach ($varName in @('TEMP', 'TMP')) {
            if ($PSCmdlet.ShouldProcess("$scope\$varName", "Set environment variable to '$TempDirectory'")) {
                [System.Environment]::SetEnvironmentVariable($varName, $TempDirectory, $scope)
            }
        }
    }

    # 3. Configure a fixed-size pagefile (8 GB = 8192 MB initial and maximum)
    Write-Host "Configuring fixed-size pagefile ($PageFileSizeMB MB)..."
    $pageFilePath = 'C:\pagefile.sys'

    if ($PSCmdlet.ShouldProcess($pageFilePath, "Disable AutomaticManagedPagefile and set fixed size ($PageFileSizeMB MB)")) {
        $computerSystem = Get-CimInstance -ClassName Win32_ComputerSystem
        if ($computerSystem.AutomaticManagedPagefile) {
            Set-CimInstance -InputObject $computerSystem -Property @{ AutomaticManagedPagefile = $false }
        }

        $pageFile = Get-CimInstance -ClassName Win32_PageFileSetting -Filter "Name = 'C:\\pagefile.sys'" -ErrorAction SilentlyContinue
        if (-not $pageFile) {
            # Create the entry first, then set sizes (avoids Win32_PageFileSetting creation quirks)
            $pageFile = New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = $pageFilePath }
        }

        Set-CimInstance -InputObject $pageFile -Property @{
            InitialSize = [uint32]$PageFileSizeMB
            MaximumSize = [uint32]$PageFileSizeMB
        }
        Write-Host "Pagefile set to fixed $PageFileSizeMB MB on $pageFilePath (reboot required to take effect)." -ForegroundColor Yellow
    }

    Write-Host 'System settings module complete.' -ForegroundColor Green
}
