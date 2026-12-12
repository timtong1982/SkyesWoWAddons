# Language packs

Translations for [Skye's WoW Addons](../README.md) ship as separate
language-pack addons, one folder per client locale:

```
locales/
  zhCN/                     <- Chinese (zhCN) pack
    SkyesWoWAddons_zhCN.toc
    Locales/
  deDE/                     <- future example
    SkyesWoWAddons_deDE.toc
    Locales/
```

The locale folder itself is the pack source -- no redundant inner
folder. `tools/build_zips.py` packages it into the release zip under
the addon name (`SkyesWoWAddons_zhCN/`), which is what lands in
`World of Warcraft\_forever_\Interface\AddOns\` and matches the
`.toc` name, as WoW requires.

## How it works

- Core addons ([RangeFacingAlert](../RangeFacingAlert/),
  [TankAggroDisplay](../TankAggroDisplay/)) are English-only and fully
  functional without any pack.
- A pack declares the cores in `## OptionalDeps`, so it loads after
  them, checks the client locale (`GetLocale()`), and injects its
  translated UI strings into each core's locale registry. On a client
  it doesn't serve, it does nothing.
- Error-*detection* patterns are not in the packs: they stay in the
  core addons for all locales, so detection works on any client. Packs
  only change the language of what the addons say.
- String source of truth is JSON in each addon
  (`<Addon>/locales/en-US.json`, `zh-CN.json`, ...);
  `tools/build_locales.py` generates the pack Lua under
  `locales/<clientLocale>/Locales/`.
  Never edit the generated Lua.

## Adding a language

Full guide: [docs/localization.md](../docs/localization.md). Short
version:

1. Add `locales/<language>-<REGION>.json` (e.g. `de-DE.json`) to each
   core addon, translated values only, keys unchanged.
2. Run `python3 tools/build_locales.py` from the repo root — it
   creates `locales/deDE/Locales/<Addon>.de-DE.lua`.
3. Create `locales/deDE/SkyesWoWAddons_deDE.toc`
   modeled on the zhCN pack's, plus a README for the pack.
4. Register the pack in `tools/build_zips.py` and the root README
   addon table.
5. `python3 tools/validate.py`, then branch → pull request → review →
   merge (main is protected).
