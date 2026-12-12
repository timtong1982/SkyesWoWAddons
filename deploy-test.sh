#!/bin/sh
# Deploy addons into local WoW for testing (macOS / Linux).
#   ./deploy-test.sh                  # both addons, auto-detect WoW
#   ./deploy-test.sh rfa --watch      # one addon, redeploy on change
#   ./deploy-test.sh --wow-path "/Applications/World of Warcraft" --save
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$ROOT/tools/deploy_test.py" "$@"
