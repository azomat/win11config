#Requires -Version 7.0
#Requires -RunAsAdministrator

[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Only,
    [string[]]$Skip,
    [string]$LogDirectory = (Join-Path ($PSScriptRoot ? $PSScriptRoot : $PWD.Path) 'Logs')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

#region Helpers

function Write-Section {
    param([string]$Message)
    Write-Message -MessageData "`n=== $Message ===" -ForegroundColor Cyan
}

function Set-RegistryValue {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)]$Value,
        [ValidateSet('String', 'ExpandString', 'DWord', 'QWord', 'Binary', 'MultiString')]
        [string]$Type = 'DWord'
    )

    if ($PSCmdlet.ShouldProcess("$Path\$Name", "Set $Type = '$Value'")) {
        if (-not (Test-Path -Path $Path)) {
            New-Item -Path $Path -Force | Out-Null
        }
        Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type $Type
    }
}

#endregion

#region Modules

function Remove-OneDriveCompletely {
    [CmdletBinding(SupportsShouldProcess)]
    param()

    Write-Section 'Disabling OneDrive Backups & Uninstalling OneDrive'

    # 1. Define local Known Folder targets and their OneDrive KFM registry GUIDs
    $knownFolders = @(
        @{ Name = 'Desktop';     Guid = '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}'; SubFolder = 'Desktop' }
        @{ Name = 'Personal';    Guid = '{F42EE2D3-909F-4907-8871-4C22FC0BF756}'; SubFolder = 'Documents' }
        @{ Name = 'My Pictures'; Guid = '{0DDD015D-B06C-45D5-8C4C-F59713854639}'; SubFolder = 'Pictures' }
        @{ Name = 'My Music';    Guid = '{A0C69A99-21C8-4671-8703-7934162FCF1D}'; SubFolder = 'Music' }
        @{ Name = 'My Video';    Guid = '{35286A68-3C57-41A1-BBB1-0EAE73D76C95}'; SubFolder = 'Videos' }
    )

    # 2. Ensure local folders exist and migrate any files out of OneDrive while it is still running
    $oneDriveRoot = $env:OneDrive ?? (Join-Path $env:USERPROFILE 'OneDrive')

    foreach ($folder in $knownFolders) {
        $localPath = Join-Path $env:USERPROFILE $folder.SubFolder
        if (-not (Test-Path $localPath)) {
            if ($PSCmdlet.ShouldProcess($localPath, 'Create local directory')) {
                New-Item -Path $localPath -ItemType Directory -Force | Out-Null
            }
        }

        if ($oneDriveRoot -and (Test-Path $oneDriveRoot)) {
            $odFolder = Join-Path $oneDriveRoot $folder.SubFolder
            if (Test-Path $odFolder) {
                if ($PSCmdlet.ShouldProcess($odFolder, "Pin files locally and move to $localPath")) {
                    Write-Host "Migrating files from $odFolder to $localPath..."
                    & attrib.exe +P -U "$odFolder\*" /S /D 2>$null
                    Get-ChildItem -Path $odFolder -Force -ErrorAction SilentlyContinue | ForEach-Object {
                        $dest = Join-Path $localPath $_.Name
                        if (-not (Test-Path $dest)) {
                            Move-Item -Path $_.FullName -Destination $localPath -Force -ErrorAction SilentlyContinue
                        }
                    }
                }
            }
        }
    }

    # 3. Point Windows Shell Folders back to local %USERPROFILE% paths
    Write-Host 'Redirecting User Shell Folders to local storage...'
    $userShellPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $shellPath     = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders'

    foreach ($folder in $knownFolders) {
        $expandValue = "%USERPROFILE%\$($folder.SubFolder)"
        $literalPath = Join-Path $env:USERPROFILE $folder.SubFolder

        Set-RegistryValue -Path $userShellPath -Name $folder.Name -Value $expandValue -Type ExpandString
        Set-RegistryValue -Path $userShellPath -Name $folder.Guid -Value $expandValue -Type ExpandString
        Set-RegistryValue -Path $shellPath     -Name $folder.Name -Value $literalPath -Type String
    }

    # 4. Block OneDrive & Known Folder Move (KFM) via machine policies
    Write-Host 'Applying Group Policy registry keys to disable OneDrive...'
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive' -Name 'DisableFileSyncNGSC' -Value 1 -Type DWord
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive'         -Name 'KFMBlockOptIn'       -Value 1 -Type DWord
    Set-RegistryValue -Path 'HKLM:\SOFTWARE\Policies\Microsoft\OneDrive'         -Name 'DisablePersonalSync' -Value 1 -Type DWord

    # 5. Stop OneDrive and run the official uninstaller
    Write-Host 'Stopping OneDrive and running uninstaller...'
    $odProc = Get-Process -Name 'OneDrive' -ErrorAction SilentlyContinue
    if ($odProc -and $PSCmdlet.ShouldProcess('OneDrive.exe', 'Stop process')) {
        $odProc | Stop-Process -Force
    }

    $setupCandidates = @(
        (Join-Path $env:SystemRoot 'System32\OneDriveSetup.exe'),
        (Join-Path $env:SystemRoot 'SysWOW64\OneDriveSetup.exe'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive\OneDriveSetup.exe')
    )

    foreach ($setup in $setupCandidates) {
        if (Test-Path $setup) {
            if ($PSCmdlet.ShouldProcess($setup, 'Run /uninstall')) {
                Start-Process -FilePath $setup -ArgumentList '/uninstall' -Wait -NoNewWindow
            }
        }
    }

    $appxPackages = Get-AppxPackage -AllUsers '*OneDrive*' -ErrorAction SilentlyContinue
    foreach ($pkg in $appxPackages) {
        if ($PSCmdlet.ShouldProcess($pkg.PackageFullName, 'Remove AppxPackage')) {
            Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction SilentlyContinue
        }
    }

    # 6. Remove Explorer sidebar pin, startup entries, and scheduled tasks
    Write-Host 'Cleaning up Explorer sidebar, startup entries, and scheduled tasks...'
    $clsidPaths = @(
        'HKCU:\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}',
        'HKCU:\Software\Classes\WOW6432Node\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
    )
    foreach ($clsid in $clsidPaths) {
        Set-RegistryValue -Path $clsid -Name 'System.IsPinnedToNameSpaceTree' -Value 0 -Type DWord
    }

    $hkcuRun = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
    foreach ($runValue in @('OneDrive', 'OneDriveSetup')) {
        if (Get-ItemProperty -Path $hkcuRun -Name $runValue -ErrorAction SilentlyContinue) {
            if ($PSCmdlet.ShouldProcess("$hkcuRun\$runValue", 'Remove startup entry')) {
                Remove-ItemProperty -Path $hkcuRun -Name $runValue -ErrorAction SilentlyContinue
            }
        }
    }

    $odTasks = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like '*OneDrive*' }
    foreach ($task in $odTasks) {
        if ($PSCmdlet.ShouldProcess($task.TaskName, 'Unregister scheduled task')) {
            Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -Confirm:$false -ErrorAction SilentlyContinue
        }
    }

    # Prevent new user accounts on this PC from auto-installing OneDrive
    $defaultHive = 'C:\Users\Default\NTUSER.DAT'
    if (Test-Path $defaultHive) {
        if ($PSCmdlet.ShouldProcess($defaultHive, 'Remove OneDriveSetup Run value from Default User hive')) {
            & reg.exe load 'HKU\DefaultUser' $defaultHive 2>$null | Out-Null
            & reg.exe delete 'HKU\DefaultUser\Software\Microsoft\Windows\CurrentVersion\Run' /v 'OneDriveSetup' /f 2>$null | Out-Null
            [GC]::Collect()
            [GC]::WaitForPendingFinalizers()
            & reg.exe unload 'HKU\DefaultUser' 2>$null | Out-Null
        }
    }

    # 7. Remove leftover OneDrive directories (only delete user OneDrive folder if empty)
    Write-Host 'Removing leftover OneDrive directories...'
    $cleanupPaths = @(
        (Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive'),
        (Join-Path $env:PROGRAMDATA  'Microsoft OneDrive'),
        (Join-Path $env:SystemDrive  'OneDriveTemp')
    )
    foreach ($path in $cleanupPaths) {
        if (Test-Path $path) {
            if ($PSCmdlet.ShouldProcess($path, 'Remove directory recursively')) {
                Remove-Item -Path $path -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }

    if ($oneDriveRoot -and (Test-Path $oneDriveRoot)) {
        $remaining = Get-ChildItem -Path $oneDriveRoot -Force -ErrorAction SilentlyContinue
        if (-not $remaining) {
            if ($PSCmdlet.ShouldProcess($oneDriveRoot, 'Remove empty user OneDrive folder')) {
                Remove-Item -Path $oneDriveRoot -Force -ErrorAction SilentlyContinue
            }
        } else {
            Write-Warning "Left $oneDriveRoot in place because it still contains files."
        }
    }

    # 8. Restart Explorer so shell folder paths and sidebar changes take effect immediately
    if ($PSCmdlet.ShouldProcess('explorer.exe', 'Restart Windows Explorer')) {
        Write-Host 'Restarting Windows Explorer...'
        Stop-Process -Name 'explorer' -Force -ErrorAction SilentlyContinue
        Start-Process 'explorer.exe'
    }

    Write-Host 'OneDrive module complete.' -ForegroundColor Green
}

#endregion

#region Execution Plan

$modules = @(
    @{ Name = 'OneDrive'; Action = { Remove-OneDriveCompletely } }
    # Add future modules here, e.g.:
    # @{ Name = 'Bloatware'; Action = { Remove-WindowsBloatware } }
    # @{ Name = 'Privacy';   Action = { Set-PrivacyDefaults } }
)

# Always create the log directory and transcript, even during a -WhatIf dry run
if (-not (Test-Path $LogDirectory)) {
    New-Item -Path $LogDirectory -ItemType Directory -Force -WhatIf:$false | Out-Null
}

$timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$modeTag   = $WhatIfPreference ? 'DRYRUN' : 'RUN'
$logFile   = Join-Path $LogDirectory "Win11Config_${modeTag}_${timestamp}.log"

Start-Transcript -Path $logFile -WhatIf:$false | Out-Null

try {
    Write-Host "Windows 11 Config Script started ($modeTag mode)" -ForegroundColor Yellow
    Write-Host "Log file: $logFile"

    foreach ($mod in $modules) {
        if ($Only -and ($mod.Name -notin $Only)) {
            Write-Host "Skipping [$($mod.Name)] (not in -Only list)." -ForegroundColor DarkGray
            continue
        }
        if ($Skip -and ($mod.Name -in $Skip)) {
            Write-Host "Skipping [$($mod.Name)] (excluded by -Skip)." -ForegroundColor DarkGray
            continue
        }

        try {
            & $mod.Action
        } catch {
            Write-Error "Module [$($mod.Name)] failed: $_"
        }
    }

    Write-Host "`nAll selected modules finished." -ForegroundColor Green
} finally {
    Stop-Transcript -WhatIf:$false | Out-Null
}

#endregion