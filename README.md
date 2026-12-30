### Execution Policy

If you are running the script on Windows, you may need to change the execution policy to allow the script to run. You can do this by opening Windows PowerShell 5.1 as an administrator and running the following command:

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope LocalMachine -Force
```

Then on PowerShell 7, you can run the following instead (winget installed PowerShell does not allow scope LocalMachine):

```powershell
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force
```
