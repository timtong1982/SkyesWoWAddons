#!/usr/bin/env python3
"""Local build + validation, same checks as CI. Windows/macOS/Linux.

Runs, in order:
  1. tools/build_locales.py   (regenerate Locales/*.lua from JSON)
  2. tools/validate.py        (parity, generated sync, TOC lint)
  3. luacheck                 (lint; skipped with a warning if missing,
                               hard failure with --require-lint)
  4. luac5.1 -p               (Lua syntax; validate.py also does this
                               when luac is present)
  5. optional: make_icons + build_zips (--zips)
  6. optional: deploy_test --dry-run (--deploy-dry-run)

Examples:
  python3 tools/build_validate.py
  python3 tools/build_validate.py --zips --require-lint
  ./build-validate.sh          # macOS wrapper
  .\\build-validate.ps1        # Windows wrapper

Exit code is nonzero if any required step fails. Missing optional
tools are reported plainly, never silently treated as passed.
"""
import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON_DIRS = ["Skyes_WoWAssistant", "Skyes_RangeFacingAlert",
              "Skyes_TankAggroDisplay", "Skyes_DeathLog",
              "Skyes_CityPlates", "dev"]


def run(label, cmd, required=True):
    print(f"\n== {label}: {' '.join(cmd)}")
    r = subprocess.run(cmd, cwd=ROOT)
    if r.returncode != 0:
        print(f"FAIL: {label} exited {r.returncode}")
        if required:
            sys.exit(r.returncode)
        return False
    print(f"ok: {label}")
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--zips", action="store_true",
                    help="also render icons and build release zips to dist/")
    ap.add_argument("--deploy-dry-run", action="store_true",
                    help="also run deploy_test.py all --dry-run")
    ap.add_argument("--require-lint", action="store_true",
                    help="fail if luacheck is not installed")
    ap.add_argument("--skip-locales", action="store_true",
                    help="skip build_locales.py (no string changes)")
    args = ap.parse_args()
    py = sys.executable or "python3"

    if sys.version_info < (3, 9):
        print(f"FAIL: Python 3.9+ required, got {sys.version.split()[0]}. "
              "Run env-setup first.")
        return 1

    if not args.skip_locales:
        run("build locales", [py, "tools/build_locales.py"])
    run("validate", [py, "tools/validate.py"])

    luacheck = shutil.which("luacheck")
    if luacheck:
        run("luacheck", [luacheck] + ADDON_DIRS)
    elif args.require_lint:
        print("\nFAIL: luacheck not installed (--require-lint). "
              "Run env-setup first.")
        return 1
    else:
        print("\nnote: luacheck not installed -- lint SKIPPED locally; "
              "CI will run it. Run env-setup to install.")

    luac = shutil.which("luac5.1") or shutil.which("luac")
    if luac:
        lua_files = sorted(
            str(p.relative_to(ROOT))
            for d in ADDON_DIRS for p in (ROOT / d).rglob("*.lua"))
        run("luac syntax", [luac, "-p"] + lua_files)
    else:
        print("\nnote: luac5.1 not installed -- syntax check SKIPPED "
              "locally; CI will run it. Run env-setup to install.")

    if args.zips:
        run("make icons", [py, "tools/make_icons.py"])
        run("build zips", [py, "tools/build_zips.py", "--out", "dist"])
        for z in sorted((ROOT / "dist").glob("*.zip")):
            print(f"  dist/{z.name} ({z.stat().st_size} bytes)")

    if args.deploy_dry_run:
        run("deploy dry-run",
            [py, "tools/deploy_test.py", "all", "--dry-run"])

    print("\nBUILD + VALIDATION PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
