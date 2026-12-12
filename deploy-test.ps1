# Deploy addons into local WoW for testing (Windows).
#   .\deploy-test.ps1                 # both addons, auto-detect WoW
#   .\deploy-test.ps1 rfa --watch      # one addon, redeploy on change
#   .\deploy-test.ps1 --wow-path "D:\World of Warcraft" --save
# If script execution is blocked:  powershell -ExecutionPolicy Bypass -File .\deploy-test.ps1
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Rest
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$py = Get-Command py -ErrorAction SilentlyContinue
if ($py) { & py -3 "$root\tools\deploy_test.py" @Rest }
else { & python "$root\tools\deploy_test.py" @Rest }
exit $LASTEXITCODE
