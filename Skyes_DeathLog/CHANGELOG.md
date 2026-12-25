# Changelog

## 0.3.1 — 2026-12-25

- Published on CurseForge (project 1904195); TOC now carries
  `X-Curse-Project-ID` so addon managers can match updates.

## 0.3.0 — 2026-12-25

- **Per-character records:** PvP deaths, BG/Arena deaths, group
  runs and healer marks live in `DeathLogCharDB`
  (SavedVariablesPerCharacter) — each character has its own log
  and starts empty. Settings stay account-wide in `DeathLogDB`.
  Clear data clears only the current character.
- Healer stat bar labels clarified: Runs / Deaths per run /
  Countable deaths / Clean runs.
- Settings tab opens with a brief plain-language intro: what
  Death Log records, what each tab shows, and what countable /
  excused / deaths-per-run mean.
- "Open Death Log" gold button moved to the very top of the
  settings tab for immediate access.

## 0.2.0 — 2026-12-24

- **Party death snapshots:** when anyone dies in a dungeon/raid
  run, the whole team is snapshotted (name, class, race, level,
  role, alive, health %, mana %, in range) with boss/trash, death
  order and wipe flag. Event-driven only — no polling, no
  performance cost between deaths. Toggle in settings (on).
- **Role analysis hints** per death: healer (dead / OOM / low
  mana / out of range / possible heal miss), tank (died first /
  spike / possible aggro loss / low HP), DPS (died first /
  possible low DPS on long fights). Hints with reasons, never
  certain blame; unknown fields stay unknown.
- Group Runs detail shows the death timeline with party snapshot
  lines; your own death chat line carries the short analysis hint.
- **Visual log detail:** death timeline cards with analysis chips
  (green/yellow/red), party rows with HP/mana bars and role badges,
  countable/excused chips, healer stat bars, PvP helper damage
  bars — readable at a glance instead of text walls.
- **Guild + same-guild mark:** snapshots/roster/healer records
  store each member's guild and whether they were in your guild
  at that moment; same-guild members get a gold mark in the UI.
- Settings "Open Death Log" is a prominent gold button; the log
  footer sync button now reads "Sync + Reload UI (save)" so the
  reload is explicit.
- `/deathlog debug` now probes party health/mana readability.
- **BG/Arena tab:** battleground/arena deaths (still off by
  default) have their own tab and ledger, separate from field
  PvP. `/deathlog bg` (or `arena`) opens the tab.
- **Per-tab retention:** each tab keeps only its most recent
  records (default 150, maximum 500, oldest removed first);
  existing settings above 500 are clamped.
- **Export removed for privacy:** the copyable text export (footer
  button and `/deathlog export`) is gone. Records of other
  players stay local in SavedVariables only — no export, no
  sharing.

## 0.1.0 — 2026-12-24

- First release. New **module of Skye's WoW Assistant** (core addon
  required): folder `Skyes_DeathLog`, SavedVariables `DeathLogDB`,
  settings on its tab in the core window (`/skye deathlog`), log
  window via `/deathlog` (alias `/dl`).
- **Field PvP death log:** who killed you (name, class/race/level/
  guild/faction when seen before death), when, where (zone/subzone +
  map coordinates), killing spell and damage, helpers, and how many
  times that player has killed you. Read from Blizzard's Death Recap
  (`C_DeathRecap`) after death — no combat-log parsing.
- **Group run log:** every 5-man/raid instance run is recorded (even
  clean runs). When you are not the healer and die, the death is
  logged with time, boss or trash, killing source/spell, and the
  healer on duty (name/class/level, alive, mana, in range), tagged
  countable or excused as healer evidence. Party deaths, healer
  deaths and boss kills are counted per run; a healer change starts
  a new run segment.
- **Healer reputation:** per-healer runs, your deaths per run,
  countable deaths, clean runs. Caution is suggested by stats;
  **Avoid is only ever your manual mark**. A private heads-up toast
  warns you when a marked/caution healer joins your group or at
  instance entry. Nothing is announced to other players, nothing is
  shared or uploaded; records stay in your SavedVariables.
- Log window with PvP Deaths / Group Runs / Healers tabs, expandable
  rows, Mark Avoid/Caution/Good buttons, and a Sync button
  (out-of-combat `/reload` to flush SavedVariables).
- English, Simplified Chinese (zhCN) and Traditional Chinese
  (zhTW, Taiwan) bundled; UI follows the shared core language.
- `/deathlog debug` prints the capture gates and whether Death
  Recap / role / healer fields are readable or secret on your
  client (never prints secret values).
