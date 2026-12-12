#!/usr/bin/env python3
"""Validate the monorepo. Stdlib only; exit nonzero on any failure.

Checks:
  1. locales/*.json parse; key parity vs en-US per addon
     (missing keys and extra keys are both failures -- shipped locales
     are complete), placeholder (%s/%d) parity.
  2. Generated Lua is in sync with the JSON: rebuild in a temp copy of
     the repo and diff each addon's Locales/*.lua (all bundled locales
     + detection patterns).
  3. No Chinese characters in core main .lua or Locales/en-US.lua.
     Generated Locales/zh-CN.lua / zh-TW.lua and Locales/detection.lua
     are exempt -- bundled translations live there, not in core code.
  4. Every file listed in each .toc exists; every .lua in an addon
     folder is listed in its .toc.
  5. TOC lint: Interface == 16001; Title/Author/Version present,
     Version strict X.Y.Z; TOC filename matches folder; no duplicate
     file entries; Locales load before main Lua; SavedVariables and
     AddonCompartment globals named in the TOC exist in the Lua;
     IconTexture points at this addon and an icon source exists
     (icon.svg, or assets/skye.webp for the mascot core);
     Dependencies name real sibling addon folders;
     X-Curse-Project-ID, when present, is numeric.
  6. Lua syntax via luac/luac5.1 if available; skipped with a note
     otherwise (CI installs lua5.1).
  7. Icon source exists for each released addon (icon.svg, or the
     mascot assets/skye.webp for Skyes_WoWAssistant).
"""
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASE_LOCALE = "en-US"
CJK = re.compile(r"[一-鿿]")

failures = []
notes = []


def fail(msg):
    failures.append(msg)
    print("FAIL:", msg)


def ok(msg):
    print("ok:  ", msg)


def flatten_ui(ui, prefix=""):
    out = {}
    for key, value in ui.items():
        dotted = f"{prefix}{key}"
        if isinstance(value, dict):
            out.update(flatten_ui(value, dotted + "."))
        else:
            out[dotted] = value
    return out


def placeholders(s):
    return sorted(re.findall(r"%[sdqf]", s))


def core_addons():
    return sorted(p.parent.parent for p in ROOT.glob("*/locales/en-US.json"))


def addon_dirs():
    """Every folder containing a .toc (cores and dev probe)."""
    return sorted({p.parent for p in ROOT.rglob("*.toc")
                   if "tools" not in p.parts})


def parse_toc(toc_path):
    meta, files = {}, []
    for line in toc_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        m = re.match(r"##\s*([^:]+):\s*(.*)", line)
        if m:
            meta[m.group(1).strip()] = m.group(2).strip()
        elif line and not line.startswith("#"):
            files.append(line.replace("\\", "/"))
    return meta, files


def check_locales():
    for addon_dir in core_addons():
        addon = addon_dir.name
        data = {}
        for path in sorted((addon_dir / "locales").glob("*.json")):
            try:
                data[path.stem] = json.loads(
                    path.read_text(encoding="utf-8"))
            except (json.JSONDecodeError, UnicodeDecodeError) as e:
                fail(f"{addon}/locales/{path.name}: does not parse: {e}")
        if BASE_LOCALE not in data:
            fail(f"{addon}: locales/en-US.json missing or unparseable")
            continue
        base_flat = flatten_ui(data[BASE_LOCALE].get("ui", {}))
        for locale, loc in sorted(data.items()):
            if locale == BASE_LOCALE:
                continue
            flat = flatten_ui(loc.get("ui", {}))
            missing = sorted(set(base_flat) - set(flat))
            extra = sorted(set(flat) - set(base_flat))
            if missing:
                fail(f"{addon} {locale}: missing keys: {', '.join(missing)}")
            if extra:
                fail(f"{addon} {locale}: extra keys not in en-US: "
                     f"{', '.join(extra)}")
            for key in sorted(set(base_flat) & set(flat)):
                if placeholders(base_flat[key]) != placeholders(flat[key]):
                    fail(f"{addon} {locale}: placeholder mismatch on {key!r}")
            if not missing and not extra:
                ok(f"{addon} {locale}: key parity with en-US "
                   f"({len(base_flat)} keys)")


def check_generated_in_sync():
    with tempfile.TemporaryDirectory() as tmp:
        copy = Path(tmp) / "repo"
        shutil.copytree(
            ROOT, copy,
            ignore=shutil.ignore_patterns(
                "*.zip", "*.png", "*.tga", "__pycache__", ".git"))
        result = subprocess.run(
            [sys.executable, str(copy / "tools" / "build_locales.py")],
            capture_output=True, text=True)
        if result.returncode != 0:
            fail("build_locales.py failed in temp copy:\n"
                 + result.stdout + result.stderr)
            return
        generated = sorted(
            list(copy.glob("**/Locales/*.lua")))
        stale = []
        for gen in generated:
            rel = gen.relative_to(copy)
            committed = ROOT / rel
            if not committed.exists():
                stale.append(f"{rel} (generated but not committed)")
            elif committed.read_bytes() != gen.read_bytes():
                stale.append(f"{rel} (differs from generated)")
        # Committed generated files the build no longer produces.
        gen_rels = {g.relative_to(copy) for g in generated}
        for committed in sorted(ROOT.glob("**/Locales/*.lua")):
            if committed.relative_to(ROOT) not in gen_rels:
                stale.append(f"{committed.relative_to(ROOT)} "
                             "(committed but no longer generated)")
        if stale:
            fail("generated Lua out of sync -- run "
                 "tools/build_locales.py and commit the result: "
                 + "; ".join(str(s) for s in stale))
        else:
            ok(f"generated Lua in sync ({len(generated)} files)")


def check_no_chinese_in_core():
    for addon_dir in core_addons():
        addon = addon_dir.name
        for path in [addon_dir / f"{addon}.lua",
                     addon_dir / "Locales" / "en-US.lua"]:
            if not path.exists():
                fail(f"{path.relative_to(ROOT)}: missing")
                continue
            text = path.read_text(encoding="utf-8")
            hits = CJK.findall(text)
            if hits:
                fail(f"{path.relative_to(ROOT)}: {len(hits)} Chinese "
                     "characters in core code / English strings "
                     "(translations belong in locales/*.json)")
            else:
                ok(f"{path.relative_to(ROOT)}: no Chinese characters")


def check_tocs():
    for addon_dir in addon_dirs():
        tocs = sorted(addon_dir.glob("*.toc"))
        for toc in tocs:
            meta, files = parse_toc(toc)
            rel = toc.relative_to(ROOT)
            if meta.get("Interface") != "16001":
                fail(f"{rel}: Interface is {meta.get('Interface')!r}, "
                     "expected 16001")
            if not meta.get("Version"):
                fail(f"{rel}: no ## Version")
            elif not re.fullmatch(r"\d+\.\d+\.\d+", meta["Version"]):
                fail(f"{rel}: Version must be X.Y.Z, "
                     f"got {meta['Version']!r}")
            for field in ("Title", "Author"):
                if not meta.get(field):
                    fail(f"{rel}: no ## {field}")
            if toc.stem != addon_dir.name:
                fail(f"{rel}: TOC name must match folder "
                     f"{addon_dir.name!r} (install folder = TOC name)")
            if len(files) != len(set(files)):
                fail(f"{rel}: duplicate file entries in TOC")
            main_lua = f"{addon_dir.name}.lua"
            if main_lua in files:
                main_idx = files.index(main_lua)
                for f in files[main_idx + 1:]:
                    if f.startswith("Locales/"):
                        fail(f"{rel}: {f} listed after {main_lua}; "
                             "locales must load before main Lua")
            lua_text = "\n".join(
                (addon_dir / f).read_text(encoding="utf-8")
                for f in files if f.endswith(".lua")
                and (addon_dir / f).exists())
            for var in re.split(r"[,\s]+", meta.get("SavedVariables", "")):
                if var and var not in lua_text:
                    fail(f"{rel}: SavedVariables {var} never used in Lua")
            for field in ("AddonCompartmentFunc",
                          "AddonCompartmentFuncOnEnter",
                          "AddonCompartmentFuncOnLeave"):
                fn = meta.get(field)
                if fn and f"function {fn}" not in lua_text:
                    fail(f"{rel}: {field} {fn} not defined as a "
                         "global function in Lua")
            icon = meta.get("IconTexture")
            if icon:
                expect = f"Interface\\AddOns\\{addon_dir.name}\\icon"
                if icon != expect:
                    fail(f"{rel}: IconTexture is {icon!r}, "
                         f"expected {expect!r}")
                if not icon_source(addon_dir):
                    fail(f"{rel}: IconTexture set but no icon source "
                         "(icon.svg, or assets/skye.webp for the core)")
            for dep in re.split(r"[,\s]+", meta.get("Dependencies", "")):
                if dep and not (ROOT / dep / f"{dep}.toc").exists():
                    fail(f"{rel}: Dependencies {dep!r} is not a sibling "
                         "addon folder with a matching .toc")
            curse_id = meta.get("X-Curse-Project-ID")
            if curse_id is not None and not curse_id.isdigit():
                fail(f"{rel}: X-Curse-Project-ID must be numeric, "
                     f"got {curse_id!r}")
            for f in files:
                if not (addon_dir / f).exists():
                    fail(f"{rel}: listed file missing on disk: {f}")
            listed = set(files)
            for lua in sorted(addon_dir.rglob("*.lua")):
                rel_lua = lua.relative_to(addon_dir).as_posix()
                if rel_lua not in listed:
                    fail(f"{rel}: .lua not listed in .toc: {rel_lua}")
            ok(f"{rel}: Interface 16001, Version {meta.get('Version')}, "
               f"{len(files)} files listed and present")


def check_lua_syntax():
    luac = shutil.which("luac5.1") or shutil.which("luac")
    lua_files = sorted(
        p for d in addon_dirs() for p in d.rglob("*.lua"))
    if not luac:
        notes.append("luac not available locally -- Lua syntax check "
                     "skipped (CI installs lua5.1 and runs it)")
        print("note:", notes[-1])
        return
    bad = []
    for lua in lua_files:
        r = subprocess.run([luac, "-p", str(lua)],
                           capture_output=True, text=True)
        if r.returncode != 0:
            bad.append(f"{lua.relative_to(ROOT)}: {r.stderr.strip()}")
    if bad:
        for b in bad:
            fail("Lua syntax: " + b)
    else:
        ok(f"Lua syntax ({luac}): {len(lua_files)} files parse")


def icon_source(addon_dir):
    """Icon source of truth: icon.svg, except the core whose mascot
    icon is rendered from assets/skye.webp by tools/make_icons.py."""
    if (addon_dir / "icon.svg").exists():
        return addon_dir / "icon.svg"
    if addon_dir.name == "Skyes_WoWAssistant" \
            and (ROOT / "assets" / "skye.webp").exists():
        return ROOT / "assets" / "skye.webp"
    return None


def check_icons():
    for addon_dir in core_addons():
        source = icon_source(addon_dir)
        if source:
            ok(f"{addon_dir.name} icon source: "
               f"{source.relative_to(ROOT)}")
        else:
            fail(f"{addon_dir.name}: no icon source (icon.svg, or "
                 "assets/skye.webp for the core)")


def check_version_file():
    path = ROOT / "VERSION"
    if not path.exists():
        fail("VERSION file missing")
        return
    value = path.read_text(encoding="utf-8").strip()
    if re.fullmatch(r"\d+\.\d+\.\d+", value):
        ok(f"VERSION {value} (merge to main auto-tags v{value} + releases)")
    else:
        fail(f"VERSION must be X.Y.Z, got {value!r}")


def main():
    check_version_file()
    check_locales()
    check_generated_in_sync()
    check_no_chinese_in_core()
    check_tocs()
    check_lua_syntax()
    check_icons()
    print()
    if failures:
        print(f"VALIDATION FAILED: {len(failures)} problem(s)")
        return 1
    print("VALIDATION PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
