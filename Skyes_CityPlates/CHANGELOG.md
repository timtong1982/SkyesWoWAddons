# Changelog

## 0.2.0 — 2026-12-25

- **Names only.** Testing showed overhead **names** (players,
  pets, minions, NPCs) are the root cause of capital-city lag,
  so City Plates now manages only the Blizzard "Names"
  settings: friendly/enemy player, pet, minion, guardian and
  totem names, NPC and non-combat creature names, guild and
  PvP titles. Nameplate bars are left completely untouched.
- Same save/set-off/restore-exact logic; manual changes in the
  city still win. Interactive and special friendly NPC names
  (vendors, quest givers, flight masters) and your own name stay
  visible.
- Upgrading from 0.1.x (which managed nameplate bars): any
  saved plate originals are restored once on load/reconcile
  (only where the CVar still holds the off value we set) and
  dropped, so nobody's plates stay off.
- Settings, status, chat and heads-up wording updated to
  names-only (en/zhCN/zhTW): "Names OFF — capital city
  (lag saver)".
- Tip added to README and settings intro: keep names shown in
  game settings for the field; the addon turns them off in
  capital cities and back on when you leave. In settings the tip
  sits right under the intro title, bright green with a »
  marker so it stands out from the intro paragraphs.

## 0.1.1 — 2026-12-25

- Published on CurseForge (project 1904210); TOC now carries
  `X-Curse-Project-ID` so addon managers can match updates.

## 0.1.0 — 2026-12-25

- First release. New **module of Skye's WoW Assistant** (core addon
  required): folder `Skyes_CityPlates`, SavedVariables
  `CityPlatesDB`, settings on its tab in the core window
  (`/skye cityplates`), slash command `/cityplates`.
- Entering a capital city turns nameplates off (players, pets,
  minions, guardians, totems, minus mobs, friendly NPCs) to cut
  auction-house lag; leaving restores your previous settings.
  Originals persist in SavedVariables across logout/`/reload`;
  manual changes made in the city are respected, never
  overwritten.
- Transport-proof reconcile: flights (no change while flying over
  a city, restore on landing), portals, hearthstone, summons by
  other players, boats, instance entry/exit and death release all
  reconcile to the current zone. Combat defers the switch until
  combat ends. Event-driven, no polling.
- Settings tab explains why and how, with enable + chat-line
  toggles, a live status line and a restore-now button.
- Center-screen heads-up message (default on, own toggle) when
  nameplates turn off in a city (with the city name) and when they
  are restored on leaving; auto-hides after ~3 seconds, shown only
  on an actual switch.
  `/cityplates debug` probes zone/mapID/CVar readability.
- City detection by map ID plus a flat capital-city name list
  (en/zhCN/zhTW detection data) so zone matching works on any
  client language; messages show the zone name as the client
  reports it.
