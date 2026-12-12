# Environment setup for SkyesWoWAddons development (Windows).
# Installs everything needed so that:
#   - test deploy works        (deploy-test.ps1 / tools/deploy_test.py)
#   - build + validation works (build-validate.ps1: locales, validate,
#                               luacheck, luac, icons/zips)
#   - VS Code formatting works (StyLua)
#
# Usage:
#   .\env-setup.ps1            # check, install what's missing, verify
#   .\env-setup.ps1 -Check     # only report what's missing
#   .\env-setup.ps1 -Yes       # non-interactive (also installs Scoop)
# If execution policy blocks scripts:
#   powershell -ExecutionPolicy Bypass -File .\env-setup.ps1
param([switch]$Check, [switch]$Yes)
$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path

function Have($name) { [bool](Get-Command $name -ErrorAction SilentlyContinue) }
$missing = @()
function Need($name, $present) {
    if (-not $present) { $script:missing += $name; Write-Host "missing: $name" }
}

Write-Host "== checking tools"
$hasPy = (Have "py") -or (Have "python")
Need "python3" $hasPy
if ($hasPy) {
    $pyCmd = if (Have "py") { @("py", "-3") } else { @("python") }
    & $pyCmd[0] $pyCmd[1..($pyCmd.Count-1)] -c "import PIL" 2>$null
    Need "Pillow" ($LASTEXITCODE -eq 0)
}
Need "luacheck" (Have "luacheck")
Need "luac5.1" ((Have "luac5.1") -or (Have "luac"))
Need "stylua" (Have "stylua")

if ($missing.Count -eq 0) {
    Write-Host "all tools present"
} elseif ($Check) {
    Write-Host ("missing: " + ($missing -join " "))
    Write-Host "run .\env-setup.ps1 to install"
    exit 1
} else {
    Write-Host ("installing: " + ($missing -join " "))
    if (-not (Have "winget")) {
        Write-Host "winget not found. Install App Installer from the Microsoft Store first." -ForegroundColor Red
        exit 1
    }
    $wingetArgs = @("--exact", "--accept-package-agreements", "--accept-source-agreements")
    if (-not $hasPy) {
        winget install --id Python.Python.3.12 @wingetArgs
    }
    if (-not (Have "stylua")) {
        winget install --id JohnnyMorganz.StyLua @wingetArgs
    }
    # Lua 5.1 + luacheck on Windows come from Scoop (no winget package).
    if (-not ((Have "luacheck") -and ((Have "luac5.1") -or (Have "luac")))) {
        if (-not (Have "scoop")) {
            if ($Yes) {
                Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
                Invoke-RestMethod -Uri https://get.scoop.sh | Invoke-Expression
            } else {
                Write-Host "Scoop not found (needed for lua51 + luacheck)." -ForegroundColor Yellow
                Write-Host "Install Scoop (https://scoop.sh) or rerun with -Yes."
                exit 1
            }
        }
        scoop install lua51 luacheck
    }
    # Refresh PATH for this session so new tools are visible
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
                [System.Environment]::GetEnvironmentVariable("Path", "User")
    if (Have "py") { py -3 -m pip install --user --upgrade Pillow }
    else { python -m pip install --user --upgrade Pillow }
}

Write-Host "== versions"
if (Have "py") { py -3 --version; py -3 -c "import PIL; print('Pillow', PIL.__version__)" }
else { python --version; python -c "import PIL; print('Pillow', PIL.__version__)" }
if (Have "luacheck") { luacheck --version | Select-Object -First 1 }
if (Have "luac5.1") { luac5.1 -v } elseif (Have "luac") { luac -v }
if (Have "stylua") { stylua --version }

Write-Host "== smoke test: build + validation (incl. lint)"
& "$Root\build-validate.ps1" --require-lint
exit $LASTEXITCODE
