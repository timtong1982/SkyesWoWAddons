#!/usr/bin/env python3
"""Build release zips into the parent directory (~/workspace/wow-addons/).

Each zip contains only the addon folder as it should land in
Interface\\AddOns\\: .toc, .lua, Locales/*.lua (generated), icon.tga.
No locales/*.json, no icon.svg/png, no docs/changelogs.

Versions are read from each addon's .toc. Run tools/build_locales.py
and tools/make_icons.py first so generated files are fresh.
"""
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT.parent
# Addon folder name -> repo-relative source directory. Language packs
# live under locales/<clientLocale>/; the folder name (and zip name)
# stays SkyesWoWAddons_<clientLocale> so in-game install is unchanged.
ADDONS = {
    "RangeFacingAlert": "RangeFacingAlert",
    "TankAggroDisplay": "TankAggroDisplay",
    "SkyesWoWAddons_zhCN": "locales/zhCN/SkyesWoWAddons_zhCN",
}


def toc_version(addon_dir):
    toc = next(addon_dir.glob("*.toc"))
    for line in toc.read_text(encoding="utf-8").splitlines():
        m = re.match(r"##\s*Version:\s*(\S+)", line)
        if m:
            return m.group(1)
    raise SystemExit(f"no ## Version in {toc}")


def main():
    for addon, rel_dir in ADDONS.items():
        addon_dir = ROOT / rel_dir
        version = toc_version(addon_dir)
        zip_path = OUT_DIR / f"{addon}-{version}.zip"
        files = sorted(
            p for p in addon_dir.rglob("*")
            if p.is_file() and (
                p.suffix in (".toc", ".lua")
                or p.name == "icon.tga")
            # Exclude the addon's own locales/ JSON source dir, but
            # not language packs, which live under repo locales/<locale>/.
            and p.relative_to(addon_dir).parts[0] != "locales")
        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
            for p in files:
                z.write(p, f"{addon}/{p.relative_to(addon_dir)}")
        print(f"wrote {zip_path} ({len(files)} files)")
        for p in files:
            print(f"  {addon}/{p.relative_to(addon_dir)}")


if __name__ == "__main__":
    main()
