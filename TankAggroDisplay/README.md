# <img src="icon.svg" width="40" alt=""> Tank Aggro Display

Shows, on every enemy nameplate, whether that enemy is actually on
you — the question every tank asks mid-pull and can't answer from the
health bars alone.

Part of [Skye's WoW Addons](../README.md) for **World of Warcraft:
Forever** (Interface 16001). English, Simplified Chinese (zhCN) and
Traditional Chinese (zhTW, Taiwan) are bundled — the UI follows your
client locale automatically, nothing extra to install.

## Purpose

While tanking a pack you often can't tell which mobs are hitting you,
which are about to peel onto the healer, and which you never had.
This addon puts the answer on each enemy's nameplate health bar: a
shield/warning icon to the left of the bar plus a colored border
around it.

| Indicator | Meaning |
|---|---|
| Green shield + green border | On you, secure |
| Yellow shield + yellow border | On you, but someone is close to pulling it off you |
| Red mark + red border | **Not on you** — lost it, or never had it |

## Install

1. Unzip `TankAggroDisplay-<version>.zip` (or copy this folder) into
   `World of Warcraft\_forever_\Interface\AddOns\` so you have
   `Interface\AddOns\TankAggroDisplay\TankAggroDisplay.toc`.
2. Fully restart the client (new folders and `.toc` changes are only
   picked up at startup), then enable **Tank Aggro Display** on the
   character screen.
3. Turn enemy nameplates on: Options → Interface → Nameplates, or
   press **V**. No nameplates, nothing to draw on.
4. That's it — English / zhCN / zhTW are bundled and follow your
   client locale. Override with `/tad lang auto|en|zhCN|zhTW`.

## How to use

Pull a pack in a group and read the colors: green is fine, yellow
means build threat on that mob now, red means taunt or go get it.
Settings live in the native panel — **Esc → Options → AddOns → Tank
Aggro Display** — or click the shield minimap button (or the
addon-compartment entry), or type `/tad`.

| Setting | Default | Notes |
|---|---|---|
| Enabled | on | Master switch |
| Only in combat | **on** | Only show while you are fighting |
| Only in a group | off | Solo, everything targets you anyway; on = hide the indicator when solo |
| Show green when secure | on | Off = only yellow/red warnings |
| Colored border | on | Border around the enemy health bar |
| Icon size | 20 | Slider 12–40 |
| Show minimap button | on | Click for settings, drag along the minimap edge to move |

### Slash commands

| Command | What it does |
|---|---|
| `/tad` (or `/tankaggro`) | Open settings |
| `/tad on` / `/tad off` | Enable / disable |
| `/tad combat` | Toggle only-in-combat |
| `/tad group` | Toggle only-in-group |
| `/tad minimap` | Toggle the minimap button |
| `/tad lang auto\|en\|zhCN\|zhTW` | UI language (`auto` follows the client locale; legacy `zh` = zhCN) |
| `/tad reset` | Back to defaults |
| `/tad help` | List commands |

## Troubleshooting

No indicators? Check, in order: enemy nameplates are on (V), you are
in combat (only-in-combat is on by default), and the addon is enabled
on the character screen. Run `/tad debug` while targeting an enemy in
combat for a full gate/threat readout. Idle mobs that aren't in combat
intentionally show nothing.

## How it works

`UnitThreatSituation("player", unit)` returns the threat status per
nameplate (3 = tanking securely, 2 = tanking insecurely, 0–1 = not
tanking, nil = not on its threat table). The detailed threat numbers
are secret values on Forever and are never read; the status code is
guarded with `issecretvalue()` / `canaccessvalue()` before any
comparison, and a secret status hides the indicator instead of
erroring. As a cross-check, the enemy's target (`unit.."target"`) is
compared with the player when that answer is readable. The addon
draws its own overlay frame next to the health bar and never modifies
Blizzard's nameplate widgets; visible plates are polled a few times a
second. No combat-log parsing; it never casts, targets, or taunts
for you.

## Development

Repo root is one level up; run tools from there.

- **Strings:** edit `locales/en-US.json` / `zh-CN.json` / `zh-TW.json`
  (source of truth — see [locales/README.md](locales/README.md) and
  [docs/localization.md](../docs/localization.md)), then
  `python3 tools/build_locales.py`. Never edit generated
  `Locales/*.lua`. All locales' UI strings are bundled in the addon;
  this addon has no detection patterns.
- **Validate:** `python3 tools/validate.py` — locale parity,
  generated-file freshness, TOC checks, no Chinese text in core code
  or English strings.
  CI runs it (plus `luac5.1` syntax) on every PR.
- **Icon:** `python3 tools/make_icons.py` renders `icon.png` /
  `icon.tga` from `icon.svg` (binaries are gitignored; zips carry the
  `.tga`). The icon is circular-safe for the minimap addon
  compartment grid.
- **Release zip:** `python3 tools/build_zips.py`.
- **Version bump:** `## Version:` in `TankAggroDisplay.toc` + a
  `CHANGELOG.md` entry, together.
- **Workflow:** `main` is protected — branch → pull request →
  validate CI green → 1 approving review → merge. No direct commits
  to `main`, no force-pushes, for anyone.

## License

MIT — see [../LICENSE](../LICENSE).
