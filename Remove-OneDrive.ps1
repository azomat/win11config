function Remove-OneDrive {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [ValidateSet('Machine', 'User', 'All')]
        [string]$Scope = 'All'
    )

    Write-Section "Disabling OneDrive Backups & Uninstalling OneDrive ($Scope)"

    $knownFolders = @(
        @{ Name = 'Desktop';     Guid = '{754AC886-DF64-4CBA-86B5-F7FBF4FBCEF5}'; SubFolder = 'Desktop' }
        @{ Name = 'Personal';    Guid = '{F42EE2D3-909F-4907-8871-4C22FC0BF756}'; SubFolder = 'Documents' }
        @{ Name = 'My Pictures'; Guid = '{0DDD015D-B06C-45D5-8C4C-F59713854639}'; SubFolder = 'Pictures' }
        @{ Name = 'My Music';    Guid = '{A0C69A99-21C8-4671-8703-7934162FCF1D}'; SubFolder = 'Music' }
        @{ Name = 'My Video';    Guid = '{35286A68-3C57-41A1-BBB1-0EAE73D76C95}'; SubFolder = 'Videos' }
    )

    $oneDriveRoot = $env:OneDrive ?? (Join-Path $env:USERPROFILE 'OneDrive')

    # Helper to force-delete a OneDrive cloud placeholder / OneNote .url / desktop.ini file
    $removePlaceholderFile = {
        param([Parameter(Mandatory)][string]$FilePath)
        & attrib.exe -R -H -S -P -U "$FilePath" 2>$null | Out-Null
        & fsutil.exe reparsepoint delete "$FilePath" 2>$null | Out-Null
        Remove-Item -LiteralPath $FilePath -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $FilePath) {
            & cmd.exe /c "del /f /q /a `"$FilePath`"" 2>$null | Out-Null
        }
    }

    if ($Scope -in @('User', 'All')) {
        # 1. Ensure local folders exist and migrate any real user files out of OneDrive while it is still running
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
                            # Skip OneDrive metadata and OneNote web shortcut stubs
                            if ($_.Name -ieq 'desktop.ini' -or $_.Extension -ieq '.url' -or $_.Name -ieq 'Personal Vault.lnk') {
                                return
                            }
                            $dest = Join-Path $localPath $_.Name
                            if (-not (Test-Path $dest)) {
                                Move-Item -LiteralPath $_.FullName -Destination $localPath -Force -ErrorAction SilentlyContinue
                            }
                        }
                    }
                }
            }
        }

        # 2. Point Windows Shell Folders back to local %USERPROFILE% paths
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

        # 3. Remove Explorer sidebar pin and per-user startup entries
        Write-Host 'Removing per-user OneDrive sidebar pin and startup entries...'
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
    }

    if ($Scope -in @('Machine', 'All')) {
        # 4. Block OneDrive & Known Folder Move (KFM) via machine policies
        Write-Host 'Applying machine Group Policy registry keys to disable OneDrive...'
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

        if (-not (Get-Command -Name 'Get-AppxPackage' -ErrorAction SilentlyContinue)) {
            Import-Module -Name Appx -UseWindowsPowerShell -WarningAction SilentlyContinue
        }
        $appxPackages = Get-AppxPackage -AllUsers '*OneDrive*' -ErrorAction SilentlyContinue
        foreach ($pkg in $appxPackages) {
            if ($PSCmdlet.ShouldProcess($pkg.PackageFullName, 'Remove AppxPackage')) {
                try {
                    Remove-AppxPackage -Package $pkg.PackageFullName -AllUsers -ErrorAction Stop
                } catch {
                    Write-Warning "Could not remove OneDrive AppxPackage '$($pkg.Name)': $($_.Exception.Message)"
                }
            }
        }

        # 6. Unregister OneDrive scheduled tasks and strip OneDriveSetup from Default User hive
        $odTasks = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -like '*OneDrive*' }
        foreach ($task in $odTasks) {
            if ($PSCmdlet.ShouldProcess($task.TaskName, 'Unregister scheduled task')) {
                Unregister-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -Confirm:$false -ErrorAction SilentlyContinue
            }
        }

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

        # 7. Remove machine-wide leftover OneDrive directories
        $cleanupPaths = @(
            (Join-Path $env:PROGRAMDATA 'Microsoft OneDrive'),
            (Join-Path $env:SystemDrive 'OneDriveTemp')
        )
        foreach ($path in $cleanupPaths) {
            if (Test-Path $path) {
                if ($PSCmdlet.ShouldProcess($path, 'Remove directory recursively')) {
                    Remove-Item -Path $path -Recurse -Force -ErrorAction SilentlyContinue
                }
            }
        }
    }

    if ($Scope -in @('User', 'All')) {
        # 8. Clean up per-user OneDrive directories AFTER OneDrive.exe has been stopped and uninstalled
        $localOdApp = Join-Path $env:LOCALAPPDATA 'Microsoft\OneDrive'
        if (Test-Path $localOdApp) {
            if ($PSCmdlet.ShouldProcess($localOdApp, 'Remove directory recursively')) {
                Remove-Item -Path $localOdApp -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
            }
        }

        if ($oneDriveRoot -and (Test-Path $oneDriveRoot)) {
            if ($PSCmdlet.ShouldProcess($oneDriveRoot, 'Remove OneNote shortcuts, cloud placeholders, and empty OneDrive folder')) {
                # Remove OneNote web shortcuts (*.url), Personal Vault.lnk, and desktop.ini placeholders that block folder deletion
                $stubFiles = Get-ChildItem -Path $oneDriveRoot -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object {
                    $_.Name -ieq 'desktop.ini' -or $_.Extension -ieq '.url' -or $_.Name -ieq 'Personal Vault.lnk'
                }
                foreach ($stub in $stubFiles) {
                    & $removePlaceholderFile -FilePath $stub.FullName
                }

                # Check if any real user files still remain anywhere inside OneDrive
                $remainingFiles = Get-ChildItem -Path $oneDriveRoot -Recurse -File -Force -ErrorAction SilentlyContinue
                if (-not $remainingFiles) {
                    # Strip reparse points/attributes on subfolders and root, then remove
                    & attrib.exe -R -H -S "$oneDriveRoot\*" /S /D 2>$null | Out-Null
                    & attrib.exe -R -H -S "$oneDriveRoot" 2>$null | Out-Null
                    Get-ChildItem -Path $oneDriveRoot -Recurse -Directory -Force -ErrorAction SilentlyContinue |
                        Sort-Object { $_.FullName.Length } -Descending |
                        ForEach-Object {
                            & fsutil.exe reparsepoint delete $_.FullName 2>$null | Out-Null
                            Remove-Item -LiteralPath $_.FullName -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
                        }
                    & fsutil.exe reparsepoint delete "$oneDriveRoot" 2>$null | Out-Null
                    Remove-Item -LiteralPath $oneDriveRoot -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
                    if (Test-Path -LiteralPath $oneDriveRoot) {
                        & cmd.exe /c "rd /s /q `"$oneDriveRoot`"" 2>$null | Out-Null
                    }
                } else {
                    Write-Warning "Left $oneDriveRoot in place because it still contains user files ($($remainingFiles.Count) file(s))."
                }
            }
        }
    }

    Write-Host "OneDrive module ($Scope) complete." -ForegroundColor Green
}
