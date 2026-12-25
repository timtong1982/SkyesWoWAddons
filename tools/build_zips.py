#!/usr/bin/env python3
"""Build release zips (default: parent directory; --out DIR to override,
which is what CI uses).

Each zip contains only the addon folder as it should land in
Interface\\AddOns\\: .toc, .lua, Locales/*.lua (generated), icon.tga.
No locales/*.json, no icon.svg/png, no docs/changelogs.

Versions are read from each addon's .toc. Run tools/build_locales.py
and tools/make_icons.py first so generated files are fresh.
"""
import argparse
import re
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Addon folder name -> repo-relative source directory: the core
# (Skyes_WoWAssistant) plus its four module addons, five zips total.
# All supported locales (en, zhCN, zhTW) are bundled inside each
# addon; there is no separate language-pack addon/zip.
ADDONS = {
    "Skyes_WoWAssistant": "Skyes_WoWAssistant",
    "Skyes_RangeFacingAlert": "Skyes_RangeFacingAlert",
    "Skyes_TankAggroDisplay": "Skyes_TankAggroDisplay",
    "Skyes_DeathLog": "Skyes_DeathLog",
    "Skyes_CityPlates": "Skyes_CityPlates",
}


def toc_version(addon_dir):
    toc = next(addon_dir.glob("*.toc"))
    for line in toc.read_text(encoding="utf-8").splitlines():
        m = re.match(r"##\s*Version:\s*(\S+)", line)
        if m:
            return m.group(1)
    raise SystemExit(f"no ## Version in {toc}")


def main():
    ap = argparse.ArgumentParser(description="Build release zips.")
    ap.add_argument("--out", default=str(ROOT.parent),
                    help="output directory (default: repo parent)")
    args = ap.parse_args()
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    for addon, rel_dir in ADDONS.items():
        addon_dir = ROOT / rel_dir
        version = toc_version(addon_dir)
        if not (addon_dir / "icon.tga").exists():
            raise SystemExit(
                f"{addon}/icon.tga missing -- run tools/make_icons.py "
                "(needs Pillow) before building release zips")
        zip_path = out_dir / f"{addon}-{version}.zip"
        files = sorted(
            p for p in addon_dir.rglob("*")
            if p.is_file() and (
                p.suffix in (".toc", ".lua")
                or p.name == "icon.tga")
            # Exclude the addon's own locales/ JSON source dir; the
            # generated Locales/*.lua ship in the zip.
            and p.relative_to(addon_dir).parts[0] != "locales")
        with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as z:
            for p in files:
                z.write(p, f"{addon}/{p.relative_to(addon_dir)}")
        print(f"wrote {zip_path} ({len(files)} files)")
        for p in files:
            print(f"  {addon}/{p.relative_to(addon_dir)}")


if __name__ == "__main__":
    main()
