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

    # 2. Set System (Machine) TEMP and TMP environment variables to C:\temp
    #    (Per-user TEMP/TMP variables are set in Invoke-Win11UserConfig.ps1 for each user)
    Write-Host "Setting System (Machine) TEMP/TMP environment variables to $TempDirectory..."
    foreach ($varName in @('TEMP', 'TMP')) {
        if ($PSCmdlet.ShouldProcess("Machine\$varName", "Set environment variable to '$TempDirectory'")) {
            [System.Environment]::SetEnvironmentVariable($varName, $TempDirectory, 'Machine')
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

    # Local helper so Set-SystemSettings works cleanly from Invoke-Win11Bootstrap.ps1 without external helpers
    $setRegDWord = {
        param(
            [Parameter(Mandatory)][string]$Path,
            [Parameter(Mandatory)][string]$Name,
            [Parameter(Mandatory)][int]$Value
        )

        if ($PSCmdlet.ShouldProcess("$Path\$Name", "Set DWord = '$Value'")) {
            if (-not (Test-Path -Path $Path)) {
                New-Item -Path $Path -Force | Out-Null
            }
            Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type DWord
        }
    }

    # 4. Disable "Allow Remote Assistance connections to this computer"
    Write-Host 'Disabling Remote Assistance connections...'
    & $setRegDWord -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' -Name 'fAllowToGetHelp' -Value 0

    # 5. Enable Remote Desktop (with Network Level Authentication) if the Windows 11 edition supports hosting RDP
    $editionId = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name 'EditionID' -ErrorAction SilentlyContinue).EditionID
    if ($editionId -and ($editionId -notlike 'Core*')) {
        Write-Host "Windows edition '$editionId' supports Remote Desktop. Enabling RDP (with NLA)..."
        & $setRegDWord -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name 'fDenyTSConnections' -Value 0
        & $setRegDWord -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server\WinStations\RDP-Tcp' -Name 'UserAuthentication' -Value 1

        if ($PSCmdlet.ShouldProcess('Remote Desktop', 'Enable Windows Firewall rule group')) {
            Enable-NetFirewallRule -DisplayGroup 'Remote Desktop' -ErrorAction SilentlyContinue
        }
    } else {
        Write-Host "Windows edition '$editionId' does not support Remote Desktop host. Skipping Remote Desktop configuration." -ForegroundColor DarkGray
    }

    # 6. Windows Update -> Advanced options
    Write-Host 'Configuring Windows Update advanced options...'
    # Turn on "Receive updates for other Microsoft products" (COM ServiceManager + UX registry toggle)
    $wuUxPath    = 'HKLM:\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings'
    $muServiceId = '7971f918-a847-4430-9279-4a52d1efe18d'
    if ($PSCmdlet.ShouldProcess('Microsoft Update Service', 'Enable receiving updates for other Microsoft products')) {
        $serviceManager = New-Object -ComObject 'Microsoft.Update.ServiceManager'
        $isRegistered   = $serviceManager.Services | Where-Object { $_.ServiceID -eq $muServiceId -and $_.IsRegisteredWithAU }
        if (-not $isRegistered) {
            $serviceManager.AddService2($muServiceId, 7, '') | Out-Null
        } else {
            Write-Host 'Microsoft Update service is already registered with Automatic Updates.' -ForegroundColor DarkGray
        }
    }
    & $setRegDWord -Path $wuUxPath -Name 'AllowMUUpdateService' -Value 1

    # Turn on "Notify me when a restart is required to finish updating"
    & $setRegDWord -Path $wuUxPath -Name 'RestartNotificationsAllowed2' -Value 1

    # 7. Enable Win32 Long Paths (> 260 characters) for dev/cloud/AI tooling
    Write-Host 'Enabling Win32 Long Paths...'
    & $setRegDWord -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name 'LongPathsEnabled' -Value 1

    # 8. Temporarily disable UCPD (UserChoice Protection Driver) so post-reboot setup can apply Widgets policies
    #    (Invoke-Win11SystemSetup.ps1 re-enables UCPD once machine-wide setup completes)
    $ucpdRegPath = 'HKLM:\SYSTEM\CurrentControlSet\Services\UCPD'
    if (Test-Path -Path $ucpdRegPath) {
        Write-Host 'Temporarily disabling UCPD driver for post-reboot configuration...'
        & $setRegDWord -Path $ucpdRegPath -Name 'Start' -Value 4

        if ($PSCmdlet.ShouldProcess('\Microsoft\Windows\AppxDeploymentClient\UCPD velocity', 'Disable scheduled task')) {
            Disable-ScheduledTask -TaskPath '\Microsoft\Windows\AppxDeploymentClient\' -TaskName 'UCPD velocity' -ErrorAction SilentlyContinue | Out-Null
        }
    }

    Write-Host 'System settings module complete.' -ForegroundColor Green
}
