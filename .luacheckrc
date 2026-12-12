-- Luacheck config for SkyesWoWAddons (WoW Forever, Lua 5.1).
-- Run: luacheck Skyes_WoWAssistant Skyes_RangeFacingAlert Skyes_TankAggroDisplay dev
-- CI runs the same command; warnings fail the build.
-- Generated Locales/*.lua are excluded (build_locales.py output).

std = "lua51"
max_line_length = 120
exclude_files = {
    "**/Locales/*.lua",
}

-- WoW API / FrameXML globals this repo uses. Add a name here ONLY if
-- it is a real WoW global (check warcraft.wiki.gg), never to silence
-- a typo. Keep alphabetical.
read_globals = {
    SlashCmdList = { read_only = false, other_fields = true },
    SkyeWoWProbeDB = { read_only = false },
    "C_AddOns",
    "C_Item",
    "C_NamePlate",
    "C_Spell",
    "C_UnitAuras",
    "ColorPickerFrame",
    "CreateFrame",
    "CreateSettingsButtonInitializer",
    "GameFontNormal",
    "GameFontNormalLarge",
    "GameTooltip",
    "GetBuildInfo",
    "GetCursorPosition",
    "GetGameMessageInfo",
    "GetLocale",
    "GetTime",
    "IsInGroup",
    "IsMouseButtonDown",
    "IsInRaid",
    "Minimap",
    "PlaySound",
    "SOUNDKIT",
    "Settings",
    "UIParent",
    "UnitAffectingCombat",
    "UnitCanAttack",
    "UnitExists",
    "UnitHealth",
    "UnitIsDead",
    "UnitIsUnit",
    "UnitName",
    "UnitThreatSituation",
    UISpecialFrames = { read_only = false, other_fields = true },
    "WOW_PROJECT_CAMELOT",
    "WOW_PROJECT_ID",
    "canaccessvalue",
    "issecretvalue",
}

-- Globals the addons intentionally define: SavedVariables, slash
-- command registrations, and TOC-named Addon Compartment callbacks.
globals = {
    SlashCmdList = { read_only = false, other_fields = true },
    SkyeWoWProbeDB = { read_only = false },
    Skyes_WoWAssistant = { read_only = false, other_fields = true },
    Skyes_WoWAssistantDB = { read_only = false },
    RangeFacingAlertDB = { read_only = false },
    TankAggroDisplayDB = { read_only = false },
    "SLASH_RANGEFACINGALERT1",
    "SLASH_SKYEWOWASSISTANT1",
    "SLASH_SKYEWOWPROBE1",
    "SLASH_TANKAGGRODISPLAY1",
    "SLASH_TANKAGGRODISPLAY2",
    "Skyes_WoWAssistant_OnAddonCompartmentClick",
    "Skyes_WoWAssistant_OnAddonCompartmentEnter",
    "Skyes_WoWAssistant_OnAddonCompartmentLeave",
}

-- Blizzard global strings read via _G[...] in Skyes_RangeFacingAlert are
-- accessed dynamically, so they need no entries here.
