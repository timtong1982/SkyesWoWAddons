# <img src="icon.svg" width="40" alt=""> Death Log

> ⚠️ **Requires [Skye's WoW Assistant](https://www.curseforge.com/wow/addons/skyes-wow-assistant) (core addon).** Install the core first — this module will not load without it.

Two questions every tank asks after a death: *who just killed me out
there?* and *was that healer actually bad, or was it me?* Death Log
keeps the receipts for both.

Module of [Skye's WoW Assistant](../Skyes_WoWAssistant/) for
**World of Warcraft: Forever** (Interface 16001) — the core addon is
required. English, Simplified Chinese (zhCN) and Traditional Chinese
(zhTW, Taiwan) are bundled; the shared core language follows your
client locale automatically.

## What it records

**Field PvP deaths.** When a player (or their pet) kills you in the
open world: killer name, class/race/level/guild/faction (when seen
before the death), time, zone/subzone and map coordinates, killing
spell and damage, who helped, and how many times that player has
killed you. Battleground/arena deaths are off by default; when
enabled they go to their own **BG / Arena** tab, separate from
field PvP.

**Group runs (5-man / raid).** Every instance run is recorded — even
clean runs, because without them every healer looks bad. When you are
not the healer and die, the death is logged with time, boss or trash,
what killed you, and the healer on duty (name/class/level, alive,
mana, in range). Each death is tagged **countable** or **excused**
(healer dead / OOM / out of range / one-shot / wipe already happening)
so the evidence is separated from the verdict. **Anyone's** death
in the run snapshots the whole team (class/race/level/role/health/
mana) with healer/tank/DPS analysis hints — event-driven, no
polling. Party deaths, healer deaths and boss kills are counted
per run; if the healer changes
mid-run, a new run segment starts.

**Healer reputation.** Per healer: runs together, your deaths per
run, countable deaths, clean runs, last seen. **Caution** is suggested
by the stats; **Avoid is only ever your own manual mark** — one bad
pug never auto-blacklists anyone. When a marked/caution healer joins
your group or you enter an instance with them, you get a private
heads-up toast before the first pull, while you can still leave.

Everything is private and local: no announcements to other players,
no guild sync, no uploads. **Records are per character**
(`DeathLogCharDB`): each character starts with an empty log and has
its own PvP deaths, runs and healer marks, while settings are shared
account-wide (`DeathLogDB`).
Records are written to disk on `/reload`, logout or exit — the Sync
button reloads the UI out of combat to flush them.

## Install

1. Install the core first: unzip `Skyes_WoWAssistant-<version>.zip`
   into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Unzip `Skyes_DeathLog-<version>.zip` (or copy this folder)
   alongside it so you have
   `Interface\AddOns\Skyes_DeathLog\Skyes_DeathLog.toc`.
3. Fully restart the client (new folders and `.toc` changes are only
   picked up at startup), then enable **Skye's WoW Assistant** and
   **Death Log** on the character screen.
4. English / zhCN / zhTW are bundled and follow your client locale.
   Override with `/deathlog lang auto|en|zhCN|zhTW` (sets the shared
   core language).

## How to use

`/deathlog` (or `/dl`) opens the log window: **PvP Deaths**,
**BG / Arena**, **Group Runs** and **Healers** tabs, dense rows,
click a row to
expand details. In the Healers tab you can Mark Avoid / Caution /
Good / Clear. Footer: **Sync + Reload UI (save)** (flush
SavedVariables via `/reload`) and **Back** (core settings tab).
Records are private and local only — there is no export or sharing
of other players' data.

After a run with deaths you may get a quiet rating prompt
(Avoid / Caution / OK / Good / Skip) — your mark always overrides
the stats. If your group has no assigned roles, target the healer
and type `/deathlog healer` once so deaths are attributed correctly.

Settings live on this module's tab in the core window (`/skye
deathlog`). Enable/disable the whole module on the core's General tab.

| Setting | Default | Notes |
|---|---|---|
| Enabled | on | Master switch |
| Log field PvP deaths | on | Open-world player kills |
| Log group runs | on | 5-man/raid runs + your deaths |
| Party death snapshots | on | Team snapshot + role analysis on any death |
| Chat line on death / warning | on | Private, only you see it |
| Heads-up toast | on | Warns when a flagged healer joins |
| Record battleground/arena deaths | off | Separate BG/Arena tab when on |
| Record runs when I am the healer | off | The ledger judges your healer, not you |
| Rating prompt after a run | on | Avoid/Caution/OK/Good/Skip |
| Max records kept | 150 | Per tab (max 500), most recent only, oldest removed first |

### Slash commands

| Command | What it does |
|---|---|
| `/deathlog` (or `/dl`) | Open the log window |
| `/deathlog pvp` / `bg` / `runs` / `healers` | Open a specific tab (`arena` also works) |
| `/deathlog mark avoid\|caution\|good\|clear [name]` | Mark target (or named player) |
| `/deathlog healer` | Mark target as this group's healer (no-role groups) |
| `/deathlog sync` | Flush SavedVariables (`/reload`, out of combat) |
| `/deathlog debug` | Diagnostics: gates, recap/role readability |
| `/deathlog on` / `off` | Enable / disable |
| `/deathlog lang auto\|en\|zhCN\|zhTW` | UI language (shared core setting) |
| `/deathlog help` | List commands |

## Troubleshooting

No PvP record after a gank? The killer is read from Blizzard's Death
Recap; if the recap is missing or its source is secret, nothing is
recorded rather than guessing. No healer name on a run? Your group
may have no assigned roles — `/deathlog healer` on the healer fixes
attribution. Run `/deathlog debug` for the full gate/readability
readout; it never prints secret values.

## How it works

Forever addons cannot read the combat log, and many combat values
are secret. Death Log snapshots context (time, place, roster, roles,
healer state, boss) at `PLAYER_DEAD`, then reads Blizzard's own
`C_DeathRecap.GetRecapEvents()` with retries and a stale-recap guard;
the first event is the fatal blow. Killer class/guild/level come
from a hostile-player cache built from nameplate/target/focus/
mouseover units before the death. Every API read is
`issecretvalue()`/`canaccessvalue()`-guarded and degrades to
"unknown" instead of erroring or circumventing the restriction.
It never casts, targets, kicks, declines or leaves for you — it
records and reminds, you decide.

## Development

Repo root is one level up; run tools from there.

- **Strings:** edit `locales/en-US.json` / `zh-CN.json` / `zh-TW.json`
  (source of truth — see [locales/README.md](locales/README.md) and
  [docs/localization.md](../docs/localization.md)), then
  `python3 tools/build_locales.py`. Never edit generated
  `Locales/*.lua`.
- **Validate:** `python3 tools/validate.py` — locale parity,
  generated-file freshness, TOC checks, no Chinese text in core code
  or English strings. CI runs it (plus `luac5.1` syntax) on every PR.
- **Icon:** `python3 tools/make_icons.py` renders `icon.png` /
  `icon.tga` from `icon.svg` (binaries are gitignored; zips carry the
  `.tga`). The icon is circular-safe for the addon list. This
  module has no minimap button or compartment entry of its own —
  the core `Skyes_WoWAssistant` owns the shared mascot button.
- **Release zip:** `python3 tools/build_zips.py`.
- **Version bump:** `## Version:` in `Skyes_DeathLog.toc` + a
  `CHANGELOG.md` entry, together.
- **Workflow:** `main` is protected — branch → pull request →
  validate CI green → 1 approving review → merge. No direct commits
  to `main`, no force-pushes, for anyone.

## License

MIT — see [../LICENSE](../LICENSE).
