# Windows 11 Configuration

## Invoke-Win11SystemBootstrap.ps1

Stage 1 (one-time, run by `sysman` in Windows PowerShell 5.1 as Administrator, or via `Run-Win11SystemBootstrap.bat`).

| Change | Description |
| --- | --- |
| Install PowerShell 7 | Checks for `pwsh`; if missing, ensures Winget (App Installer) is registered and silently installs `Microsoft.PowerShell`. |
| Create `C:\temp` | Creates `C:\temp` if it does not already exist. |
| System `TEMP` / `TMP` Variables | Sets the Machine-scope `TEMP` and `TMP` environment variables to `C:\temp`. |
| Fixed 8 GB Pagefile | Disables `AutomaticManagedPagefile` and configures `C:\pagefile.sys` with both `InitialSize` and `MaximumSize` set to `8192` MB. |
| Disable Remote Assistance | Sets `fAllowToGetHelp = 0` under `HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance`. |
| Enable Remote Desktop (with NLA) | On non-Home editions, sets `fDenyTSConnections = 0`, enables Network Level Authentication (`UserAuthentication = 1`), and enables the `Remote Desktop` Windows Firewall rule group. |
| Windows Update Advanced Options | Enables "Receive updates for other Microsoft products" (via `Microsoft.Update.ServiceManager` COM + `AllowMUUpdateService = 1`) and "Notify me when a restart is required to finish updating" (`RestartNotificationsAllowed2 = 1`). |
| Enable Win32 Long Paths | Sets `LongPathsEnabled = 1` under `HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem` to support paths longer than 260 characters. |
| Temporarily Disable `UCPD` | Sets the `UCPD` service to Disabled (`Start = 4`) and disables the `UCPD velocity` scheduled task so Stage 2 can apply Widgets policies after reboot. |
| Automatic Reboot | Closes the transcript log and restarts the computer so the pagefile and `UCPD` changes take effect (skippable with `-NoReboot`). |

## Invoke-Win11SystemSetup.ps1

Stage 2 (one-time, run by `sysman` after reboot in PowerShell 7 as Administrator, or via `Run-Win11SystemSetup.bat`).

| Change | Description |
| --- | --- |
| Balanced Power Plan & Power Mode | Activates `SCHEME_BALANCED` and sets the active Power Mode overlay to **Best Performance** via `powrprof.dll` (leaving **Balanced** as default on battery). |
| Display & Sleep Timeouts | Sets `monitor-timeout-ac`, `monitor-timeout-dc`, `standby-timeout-ac`, and `standby-timeout-dc` to `0` (Never) via `powercfg`. |
| Disable Energy Saver | Sets `SUB_ENERGYSAVER` `ESBATTTHRESHOLD` to `0` (Never) on both AC and DC. |
| Power Button Action | Configures `SUB_BUTTONS` `PBUTTONACTION` to `3` (Shut down) on both AC and DC. |
| Disable Hibernation on Desktops | Checks `Win32_Battery` and runs `powercfg /h off` on desktop systems to reclaim SSD space (leaves hibernation enabled on laptops). |
| Disable Widgets (Machine Policy) | Sets `AllowNewsAndInterests = 0` and `DisableWidgetsOnLockScreen = 1` under `HKLM:\SOFTWARE\Policies\Microsoft\Dsh`. |
| System Time Zone | Sets the system time zone to US Eastern (`Eastern Standard Time`). |
| Defender PUA & Network Protection | Enables Windows Defender PUA Protection and Network Protection via `Set-MpPreference`. |
| Disable LLMNR | Sets `EnableMulticast = 0` under `HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\DNSClient` to reduce local-network credential capture risk. |
| BitLocker Status Check | Checks BitLocker / Device Encryption on `$env:SystemDrive` and logs a warning if protection is not active. |
| Hardware-Accelerated GPU Scheduling | Sets `HwSchMode = 2` under `HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers`. |
| Windows Developer Mode | Sets `AllowDevelopmentWithoutDevLicense = 1` under `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock`. |
| Sudo for Windows | Enables Sudo for Windows (`sudo config --enable normal`) when `sudo.exe` is present. |
| OpenSSH `ssh-agent` Service | Sets the `ssh-agent` service startup type to `Automatic` and starts it. |
| Public Desktop Shortcut Cleanup | Removes `.lnk` and `.url` shortcuts from the Public Desktop (`CommonDesktopDirectory`). |
| Re-enable `UCPD` | Restores `UCPD` service startup to Manual (`Start = 3`) and re-enables the `UCPD velocity` scheduled task. |

## Invoke-Win11UserConfig.ps1

Stage 3 (per-user, run by `sysman` and then by each new user in PowerShell 7 as Administrator, or via `Run-Win11UserConfig.bat`).

| Change | Description |
| --- | --- |
| Privacy & Telemetry Hardening | Disables diagnostic telemetry, feedback notifications, `DiagTrack`/`dmwappushservice`, Advertising ID, Activity Feed, Windows Copilot, Start recommendations, Search web suggestions, and Content Delivery tips/sponsored apps. |
| Remove OneDrive | Migrates local files out of OneDrive, redirects User Shell Folders to `%USERPROFILE%`, blocks OneDrive/KFM via policy, runs the OneDrive uninstaller, removes sidebar pins/startup entries/scheduled tasks, and strips `OneDriveSetup` from the Default User hive. |
| Remove Windows Bloatware | Removes a curated list of built-in Windows 11 Appx packages, deprovisions them via `dism.exe`, and sets `CloudContent` policies to prevent automatic reinstalls. |
| Install Winget Apps | Reads `settings\winget-apps.json` and silently installs each listed application via Winget (including per-app `--custom` flags such as Open-Shell's `ADDLOCAL=StartMenu`), skipping already-installed packages. |
| Interactive Non-Winget Apps | Prompts the user to install Microsoft 365 Personal/Family (Home) or Microsoft 365 Business/Enterprise (mutually exclusive), downloads the official Click-to-Run bootstrapper to `C:\temp` (for later Storage Sense cleanup), and launches it non-blocking. |
| User `TEMP` / `TMP` & Cleanup | Sets the User-scope `TEMP` and `TMP` environment variables to `C:\temp` and force-deletes the user's previous temp folder without prompting. |
| Colors, Theme & Transparency | Sets Custom color mode (Dark Windows, Light Apps), disables transparency, sets accent color to `#0063B1`, and shows accent color on Start, taskbar, title bars, and window borders. |
| Desktop Background | Sets the desktop background to Solid color **Metal blue** (`#515C6B` / RGB `81 92 107`) and applies it live via the Win32 API. |
| Taskbar Settings | Aligns the taskbar to the left, hides Search box, Task View, and Widgets, and enables Taskbar **End Task** (`TaskbarEndTask = 1`). |
| Screensaver | Configures the Blank screensaver (`scrnsave.scr`) after 10 minutes (`600` seconds) with logon screen required on resume. |
| Lock Screen | Applies a per-user solid Metal blue PNG via the WinRT `LockScreen` API, disables Spotlight/tips, and removes lock screen widgets. |
| Classic Right-Click Context Menu | Restores the full right-click context menu by default via `HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32`. |
| Disable Dynamic Lighting | Disables Dynamic Lighting (`AmbientLightingEnabled = 0`) and foreground app lighting control (`ControlledByForegroundApp = 0`). |
| File Explorer & Control Panel View | Shows hidden files/folders/drives, shows file extensions and empty drives, colors encrypted/compressed NTFS files, disables item check boxes and Sharing Wizard, configures Navigation Pane (availability status, expand to open folder, show all folders), expands copy dialog details (`EnthusiastMode = 1`), and sets Control Panel to **View by: Large icons**. |
| AutoPlay, Game DVR & Storage Sense | Disables AutoPlay for removable media and per-user Game DVR/Game Bar capture; enables weekly Storage Sense cleanup for temp files, 30-day Recycle Bin, and Downloads not opened for > 30 days. |
| Keyboard Repeat Delay | Sets `KeyboardDelay = 0` (Short) and applies it immediately via Win32 `SystemParametersInfo`. |
| 24-Hour Time Format | Configures per-user regional time format to `HH:mm` / `HH:mm:ss` (`iTime = 1`, `iTLZero = 1`). |
| Taskbar Pinned Apps | Writes `LayoutModification.xml` (`PinListPlacement="Replace"`) and clears the `Taskband` cache to pin 12 apps in exact left-to-right order (Control Panel, File Explorer, Windows Terminal, Signal, Telegram, Brave, Edge, Notepad++, VS Code, Snipping Tool, Paint.NET, Todoist) and unpin everything else. |
| Microsoft Edge Configuration | Sets per-user `HKCU` Edge policies to skip first-run experience, disable auto-import/personalization/telemetry/sync/MSN feed, restore previous session tabs, and enable Vertical Tabs in `Preferences`. |
| Microsoft PowerToys Configuration | Accepts Sysinternals/ZoomIt EULA, enables only Color Picker, Find My Mouse, Image Resizer, PowerRename, and ZoomIt, configures PowerToys to run at startup, and pins its system tray icon (`IsPromoted = 1`). |
| Default App Associations | Registers per-user `7-Zip.<ext>` ProgIDs, writes/imports `DefaultAppAssociations.xml` (Brave, Okular, 7-Zip), prints a reminder, and opens `ms-settings:defaultapps`. |
| Hack Nerd Font & Windows Terminal | Installs **Hack Nerd Font** via `oh-my-posh font install Hack`, sets Windows Terminal's default profile to PowerShell 7, and sets `Hack Nerd Font` as the default font for all profiles. |
| Oh My Posh PowerShell Profile | Creates `$PROFILE` if missing and adds `$env:VIRTUAL_ENV_DISABLE_PROMPT = 1` and `oh-my-posh init pwsh --config "negligible" \| Invoke-Expression`. |
| Git Global Defaults | Configures `core.longpaths = true`, `init.defaultBranch = main`, `core.autocrlf = true`, and `credential.helper = manager`. |
| Open-Shell Settings Import | If `settings\Open-Shell.xml` exists, imports and reloads settings via `StartMenu.exe`. |
| Desktop Shortcut Cleanup & Explorer Restart | Removes `.lnk` and `.url` shortcuts from the user's Desktop (and Public Desktop when elevated) and restarts `explorer.exe`. |

### Download

You can download a zip file with all the scripts on a new Windows system by going to a command prompt and running this command - note that the zip file name corresoponds to the branch name, so if you are using a different branch, change the zip file name accordingly:

```dos
curl -L -o "win11config.zip" "https://github.com/azomat/win11config/archive/refs/heads/develop.zip"
```

Then extract the zip file to a folder of your choice and run the three main .bat files in turn:

1. Run-Win11SystemBootstrap.bat (Note that this file forces a restart as soon as it completes)
2. Run-Win11SystemSetup.bat
3. Run-Win11UserConfig.bat (Note that the user will be prompted about app installations; this is the only part of the process that requires user interaction, and it is blocking.)

### Execution Policy

If you do not use the .bat files but instead decide to directly run the PowerShell scripts, you will need to change the PowerShell execution policies to allow the scripts to run.

For Invoke-SystemBootstrap.ps1, which requires Windows PowerShell 5.1, you can do this by opening Windows PowerShell 5.1 as an administrator and running the following command:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine -Force
```

For Invoke-Win11SystemSetup.ps1 and Invoke-Win11UserConfig.ps1, which require PowerShell 7, you can do this by opening PowerShell 7 as an administrator and running the following command (winget-installed PowerShell 7 does not allow scope LocalMachine, which is why CurrentUser is used instead):

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
```
