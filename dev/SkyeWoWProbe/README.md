# SkyeWoWProbe (developer diagnostic)

Not a gameplay addon. A tiny probe that prints facts about the client
it runs on, used to ground addon development in what the actual
Forever client does instead of web research alone.

Part of [Skye's WoW Addons](../../README.md), kept under `dev/`
because end users don't need it.

## Purpose

Forever pairs a level-60 world with a modern Mainline-family API, and
the details that matter — exact build/interface version, client
locale, project ID, which values come back as secret values, which
`C_` APIs exist — can only be confirmed in game. `/skprobe` answers
those questions in one paste-able chat dump, e.g. after a Forever
patch changes the interface number or secret-value rules.

## Install

Copy this folder into
`World of Warcraft\_forever_\Interface\AddOns\` so you have
`Interface\AddOns\SkyeWoWProbe\SkyeWoWProbe.toc`, fully restart the
client, and enable **Skye WoW Probe** on the character screen.
Disable or remove it when you're not diagnosing — it does nothing
until called.

## How to use

Type `/skprobe` in chat. It prints, among other things:

- Client build / interface version and TOC version
- Client locale (`GetLocale()`)
- `WOW_PROJECT_ID` / `WOW_PROJECT_CAMELOT`
- Whether `UnitHealth`, `UnitName`, `UnitExists` come back as secret
  values (status only — secret values themselves are never printed or
  compared)
- Presence of key `C_` APIs vs removed Classic-era globals

Copy the output back to whoever is debugging. There are no settings
and no other commands.

## Development

- English only, no locale files — diagnostic output is meant to be
  pasted into a bug report as-is.
- Keep it read-only and side-effect free: report API presence and
  secret status, never compare/print secret values, never call
  protected functions.
- **Validate:** `python3 tools/validate.py` from the repo root (TOC
  Interface/Version checks; CI also syntax-checks the Lua with
  `luac5.1`).
- **Version bump:** `## Version:` in `SkyeWoWProbe.toc`.
- **Workflow:** `main` is protected — branch → pull request →
  validate CI green → 1 approving review → merge. No direct commits
  to `main`, no force-pushes, for anyone.

## License

MIT — see [../../LICENSE](../../LICENSE).
