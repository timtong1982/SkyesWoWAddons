#!/bin/sh
# Local build + validation (macOS / Linux): same checks as CI.
#   ./build-validate.sh                  # build locales, validate, lint
#   ./build-validate.sh --zips           # + icons and release zips
#   ./build-validate.sh --require-lint   # fail if luacheck missing
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
exec python3 "$ROOT/tools/build_validate.py" "$@"
