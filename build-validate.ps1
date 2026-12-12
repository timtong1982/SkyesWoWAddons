# Local build + validation (Windows): same checks as CI.
#   .\build-validate.ps1                  # build locales, validate, lint
#   .\build-validate.ps1 --zips           # + icons and release zips
#   .\build-validate.ps1 --require-lint   # fail if luacheck missing
# If execution policy blocks scripts:
#   powershell -ExecutionPolicy Bypass -File .\build-validate.ps1
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$py = Get-Command py -ErrorAction SilentlyContinue
if ($py) { & py -3 "$Root\tools\build_validate.py" @args }
else { & python "$Root\tools\build_validate.py" @args }
exit $LASTEXITCODE
