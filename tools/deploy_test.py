#!/usr/bin/env python3
"""Deploy addons from this repo clone into a local WoW install for testing.

Windows and macOS, stdlib only (Python 3.9+). Copies only runtime files
(.toc, .lua, icon.tga) into Interface/AddOns/<Addon>/, replacing the
previous test copy. SavedVariables live elsewhere and are never touched.

Examples:
  python tools/deploy_test.py                  # auto-detect, core + modules
  python tools/deploy_test.py rfa              # core + RangeFacingAlert module
  python tools/deploy_test.py deathlog         # core + DeathLog module
  python tools/deploy_test.py core             # just the core
  python tools/deploy_test.py all probe        # core + modules + dev probe
  python tools/deploy_test.py --wow-path "D:\\World of Warcraft" --save
  python tools/deploy_test.py --watch          # redeploy on every change
  python tools/deploy_test.py --dry-run

Path resolution order: --addons-dir / --wow-path, then env WOW_ADDONS_DIR /
WOW_PATH, then .wow-deploy.local.json in the repo root (written by --save,
gitignored), then common install locations, then an interactive prompt.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONFIG = ROOT / ".wow-deploy.local.json"

CORE = "Skyes_WoWAssistant"
ADDONS = {
    CORE: ROOT / CORE,
    "Skyes_RangeFacingAlert": ROOT / "Skyes_RangeFacingAlert",
    "Skyes_TankAggroDisplay": ROOT / "Skyes_TankAggroDisplay",
    "Skyes_DeathLog": ROOT / "Skyes_DeathLog",
    "Skyes_CityPlates": ROOT / "Skyes_CityPlates",
    "SkyeWoWProbe": ROOT / "dev" / "SkyeWoWProbe",
}
ALIASES = {
    "core": CORE, "assistant": CORE, "skye": CORE,
    "skyes_wowassistant": CORE,
    "rfa": "Skyes_RangeFacingAlert", "range": "Skyes_RangeFacingAlert",
    "rangefacingalert": "Skyes_RangeFacingAlert",
    "skyes_rangefacingalert": "Skyes_RangeFacingAlert",
    "tad": "Skyes_TankAggroDisplay", "tank": "Skyes_TankAggroDisplay",
    "tankaggrodisplay": "Skyes_TankAggroDisplay",
    "skyes_tankaggrodisplay": "Skyes_TankAggroDisplay",
    "deathlog": "Skyes_DeathLog", "dl": "Skyes_DeathLog",
    "skyes_deathlog": "Skyes_DeathLog",
    "cityplates": "Skyes_CityPlates", "plates": "Skyes_CityPlates",
    "skyes_cityplates": "Skyes_CityPlates",
    "probe": "SkyeWoWProbe", "skyeprobe": "SkyeWoWProbe",
    "skyewowprobe": "SkyeWoWProbe",
}
# Retired folders --remove-legacy deletes: the old language pack and
# the pre-1.0.0 unprefixed module folders (superseded by Skyes_*).
LEGACY_FOLDERS = ["SkyesWoWAddons_zhCN", "RangeFacingAlert",
                  "TankAggroDisplay"]


def runtime_files(addon_dir):
    """Files that belong in Interface/AddOns/<Addon>/ (same set as zips)."""
    return sorted(
        p for p in addon_dir.rglob("*")
        if p.is_file()
        and (p.suffix in (".toc", ".lua") or p.name == "icon.tga")
        and p.relative_to(addon_dir).parts[0] != "locales")


def normalize_to_addons_dir(raw, flavor):
    """Accept an AddOns dir, a flavor dir, or a WoW root; return AddOns dir."""
    p = Path(os.path.expandvars(os.path.expanduser(str(raw))))
    if not p.is_dir():
        return None
    # Existing folders win, flavor-specific first: a WoW root contains
    # _forever_/Interface/AddOns, while a flavor folder contains
    # Interface/AddOns directly.
    candidates = [
        p / flavor / "Interface" / "AddOns",          # WoW root
        p / "Interface" / "AddOns",                   # .../_forever_
        p / "AddOns",                                 # .../Interface
        p,                                            # .../Interface/AddOns
    ]
    for c in candidates:
        if c.is_dir() and c.name.lower() == "addons" \
                and c.parent.name.lower() == "interface":
            return c
    # Nothing exists yet: treat p as the WoW root and build the path
    # (deploy creates it). A bare Interface/AddOns path is taken as-is.
    if p.name.lower() == "addons" and p.parent.name.lower() == "interface":
        return p
    if p.name.lower() == "interface":
        return p / "AddOns"
    if p.name.lower() == flavor.lower():
        return p / "Interface" / "AddOns"
    return p / flavor / "Interface" / "AddOns"


def auto_candidates(flavor):
    roots = []
    if sys.platform.startswith("win"):
        for drive in "CDEFG":
            for rel in (r"Program Files (x86)\World of Warcraft",
                        r"Program Files\World of Warcraft",
                        r"World of Warcraft",
                        r"Games\World of Warcraft",
                        r"Battle.net\World of Warcraft"):
                roots.append(Path(f"{drive}:\\") / rel)
    elif sys.platform == "darwin":
        roots += [Path("/Applications/World of Warcraft"),
                  Path.home() / "Applications" / "World of Warcraft"]
    else:  # Linux / Wine, best effort
        roots += [Path.home() / ".wine/drive_c/Program Files (x86)"
                  / "World of Warcraft"]
    return [r / flavor / "Interface" / "AddOns" for r in roots]


def resolve_addons_dir(args):
    explicit = args.addons_dir or args.wow_path
    if explicit:
        found = normalize_to_addons_dir(explicit, args.flavor)
        if not found:
            sys.exit(f"error: cannot find Interface/AddOns under {explicit!r}\n"
                     f"  expected e.g. .../World of Warcraft/{args.flavor}"
                     "/Interface/AddOns")
        return found
    for env in ("WOW_ADDONS_DIR", "WOW_PATH"):
        if os.environ.get(env):
            found = normalize_to_addons_dir(os.environ[env], args.flavor)
            if found:
                return found
            print(f"warning: ${env}={os.environ[env]!r} has no "
                  "Interface/AddOns, ignoring")
    if CONFIG.exists():
        try:
            saved = json.loads(CONFIG.read_text(encoding="utf-8"))
            found = normalize_to_addons_dir(saved["addons_dir"], args.flavor)
            if found:
                return found
        except (ValueError, KeyError, OSError) as e:
            print(f"warning: ignoring unreadable {CONFIG.name}: {e}")
    for cand in auto_candidates(args.flavor):
        if cand.is_dir():
            return cand
    if sys.stdin.isatty():
        print("WoW install not auto-detected.")
        raw = input("Path to World of Warcraft folder (or Interface/AddOns): ")
        found = normalize_to_addons_dir(raw.strip().strip('"'), args.flavor)
        if found:
            args.save = True  # remember it for next time
            return found
    sys.exit("error: WoW install not found. Pass --wow-path <folder> "
             "(add --save to remember it), or set WOW_PATH.")


def save_config(addons_dir):
    CONFIG.write_text(json.dumps({"addons_dir": str(addons_dir)}, indent=2)
                      + "\n", encoding="utf-8")
    print(f"saved WoW path to {CONFIG.name} (gitignored)")


def run_build():
    for script in ("build_locales.py", "make_icons.py"):
        print(f"running tools/{script} ...")
        r = subprocess.run([sys.executable, str(ROOT / "tools" / script)])
        if r.returncode != 0:
            if script == "make_icons.py":
                print("warning: icon render failed (Pillow missing? "
                      "pip install Pillow) -- deploying without fresh icons")
            else:
                sys.exit(f"error: tools/{script} failed")


def ensure_icons(names, args):
    """icon.tga is gitignored/generated; a fresh clone has none and
    deploying without it leaves a blank minimap icon. Render it
    automatically; fail loud if that is impossible."""
    missing = [n for n in names if n != "SkyeWoWProbe"
               and not (ADDONS[n] / "icon.tga").exists()]
    if not missing:
        return
    print(f"icon.tga missing for {', '.join(missing)} -- "
          "rendering via tools/make_icons.py ...")
    r = subprocess.run([sys.executable, str(ROOT / "tools" / "make_icons.py")])
    still = [n for n in missing if not (ADDONS[n] / "icon.tga").exists()]
    if r.returncode != 0 or still:
        msg = ("error: could not render icon.tga (Pillow missing? run "
               "env-setup) -- deploying now would leave a blank "
               "minimap icon")
        if args.allow_missing_icon:
            print("warning: " + msg + "; continuing "
                  "(--allow-missing-icon)")
        else:
            sys.exit(msg + ". Fix the environment or pass "
                     "--allow-missing-icon.")


def deploy_one(name, addons_dir, dry_run, force):
    src = ADDONS[name]
    files = runtime_files(src)
    if not any(p.suffix == ".toc" for p in files):
        sys.exit(f"error: {src} has no .toc -- wrong repo layout?")
    if name != "SkyeWoWProbe" and not (src / "icon.tga").exists():
        print(f"warning: {name}/icon.tga missing -- minimap icon "
              "will be blank")
    dest = addons_dir / name
    if dest.exists() and any(dest.iterdir()) \
            and not (dest / f"{name}.toc").exists() and not force:
        sys.exit(f"error: {dest} exists but has no {name}.toc -- refusing "
                 "to overwrite an unknown folder (use --force if sure)")
    verb = "would deploy" if dry_run else "deploying"
    print(f"{verb} {name}: {len(files)} files -> {dest}")
    for p in files:
        print(f"  {name}/{p.relative_to(src).as_posix()}")
    if dry_run:
        return
    if dest.exists():
        shutil.rmtree(dest)
    for p in files:
        target = dest / p.relative_to(src)
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(p, target)


def deploy(names, addons_dir, args):
    if not args.dry_run:
        addons_dir.mkdir(parents=True, exist_ok=True)
    for name in names:
        deploy_one(name, addons_dir, args.dry_run, args.force)
    for legacy_name in LEGACY_FOLDERS:
        legacy = addons_dir / legacy_name
        if not legacy.exists():
            continue
        if args.remove_legacy:
            print(f"{'would remove' if args.dry_run else 'removing'} "
                  f"legacy folder {legacy}")
            if not args.dry_run:
                shutil.rmtree(legacy)
        else:
            print(f"note: legacy {legacy_name} folder still installed "
                  "-- superseded; delete it or pass --remove-legacy")


def snapshot(names):
    state = {}
    for name in names:
        for p in runtime_files(ADDONS[name]):
            state[str(p)] = p.stat().st_mtime_ns
    return state


def main():
    ap = argparse.ArgumentParser(
        description="Deploy addons from this clone into local WoW for testing.")
    ap.add_argument("addons", nargs="*", default=["all"],
                    help="all (default: core + all modules), core, rfa, tad, "
                    "deathlog, probe, or addon names (modules pull in the core)")
    ap.add_argument("--wow-path", help="World of Warcraft folder "
                    "(or flavor / Interface / AddOns folder)")
    ap.add_argument("--addons-dir", help="Interface/AddOns folder directly")
    ap.add_argument("--flavor", default="_forever_",
                    help="client flavor folder (default _forever_)")
    ap.add_argument("--save", action="store_true",
                    help="remember the WoW path in .wow-deploy.local.json")
    ap.add_argument("--build", action="store_true",
                    help="run build_locales.py + make_icons.py first "
                    "(icons are auto-rendered when missing even "
                    "without this flag)")
    ap.add_argument("--allow-missing-icon", action="store_true",
                    help="deploy even if icon.tga cannot be rendered "
                    "(minimap icon will be blank)")
    ap.add_argument("--watch", action="store_true",
                    help="keep running; redeploy whenever a file changes")
    ap.add_argument("--remove-legacy", action="store_true",
                    help="delete retired folders (SkyesWoWAddons_zhCN, "
                    "RangeFacingAlert, TankAggroDisplay)")
    ap.add_argument("--dry-run", action="store_true",
                    help="print what would happen, copy nothing")
    ap.add_argument("--force", action="store_true",
                    help="overwrite a destination folder even without a .toc")
    args = ap.parse_args()

    names = []
    for token in args.addons:
        key = token.lower()
        if key == "all":
            names += [CORE, "Skyes_RangeFacingAlert",
                      "Skyes_TankAggroDisplay", "Skyes_DeathLog",
                      "Skyes_CityPlates"]
        elif key in ALIASES:
            names.append(ALIASES[key])
        else:
            sys.exit(f"error: unknown addon {token!r} "
                     "(use all, core, rfa, tad, deathlog, cityplates, probe)")
    # Modules depend on the core; deploying one without it would
    # leave a broken install, so always pull the core in first.
    if any(n.startswith("Skyes_") and n != CORE for n in names) \
            and CORE not in names:
        names.insert(0, CORE)
    names = list(dict.fromkeys(names))

    addons_dir = resolve_addons_dir(args)
    print(f"WoW AddOns: {addons_dir}")
    if args.save and not args.dry_run:
        save_config(addons_dir)
    if args.build:
        run_build()
    ensure_icons(names, args)
    deploy(names, addons_dir, args)
    if args.watch:
        print("watching for changes (Ctrl+C to stop) -- /reload in game "
              "after Lua edits; full restart after .toc/new-file changes")
        state = snapshot(names)
        try:
            while True:
                time.sleep(1)
                new = snapshot(names)
                if new != state:
                    state = new
                    print(f"[{time.strftime('%H:%M:%S')}] change detected")
                    if args.build:
                        run_build()
                    deploy(names, addons_dir, args)
        except KeyboardInterrupt:
            print("\nstopped")
    else:
        print("done. In game: /reload for Lua edits; full client restart "
              "if .toc or the file list changed.")


if __name__ == "__main__":
    main()
