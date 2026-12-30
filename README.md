### Download

You can download a zip file with all the scripts on a new Windows system by going to a command prompt and running this command - note that the zip file name corresoponds to the branch name, so if you are using a different branch, change the zip file name accordingly:

```dos
curl -L -o "win11config.zip" "https://github.com/azomat/win11config/archive/refs/heads/develop.zip"
```

Then extract the zip file to a folder of your choice and run the two main .bat files in turn:
1. Run-Win11Bootstrap.bat

### Execution Policy

If you do not use the .bat files but instead decide to directly run the PowerShell scripts, you may need to change the execution policy to allow the script to run. You can do this by opening Windows PowerShell 5.1 as an administrator and running the following command:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope LocalMachine -Force
```

Then after you run the bootstrap script that installs PowerShell 7, you can run the following in PowerShell 7 (winget installed PowerShell 7 does not allow scope LocalMachine):

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force
```
