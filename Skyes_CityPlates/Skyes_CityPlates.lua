-- CityPlates (module of Skyes_WoWAssistant core)
-- Settings tab, minimap button and language live in the core;
-- this module keeps its SavedVariables, /cityplates and logic.
--
-- Why: in a capital city, especially near the auction house,
-- hundreds of overhead names (players, pets, minions, NPCs)
-- are the root cause of the lag. Entering a capital city turns
-- overhead names off; leaving restores exactly what you had
-- before. Nameplate bars are left completely untouched.
--
-- How: event-driven only (zone-change events, no polling, no
-- OnUpdate). A single Reconcile() runs on every transport-ish
-- event (zone change, entering world after a loading screen,
-- login, regaining control after a taxi) and compares the
-- desired state -- enabled AND in a capital city AND not on a
-- taxi -- with the active flag, applying/restoring only on a
-- mismatch. That covers walking, portals, hearthstone, mage
-- portals, warlock/meeting-stone summons, boats/zeppelins,
-- instance entry/exit and death release without special cases:
-- whatever the transport, state reconciles to the CURRENT zone.
-- On a taxi flight path decisions defer (flying over a city
-- must not turn names off; leaving by taxi restores on
-- landing, not takeoff), rechecked on PLAYER_CONTROL_GAINED
-- plus one one-shot timer. On entering a city the current
-- overhead-name CVar values are saved (persisted
-- in SavedVariables, so a logout or /reload inside the city
-- still restores correctly later) and set to 0. Interactive and
-- special friendly NPC names (vendors, quest givers, flight
-- masters) and your own name stay visible. On leaving, a saved
-- value is restored only where the CVar still holds the 0 we
-- set -- if you changed a setting yourself while in the city,
-- your change wins. Secure
-- CVars cannot change in combat, so apply/restore defer to
-- PLAYER_REGEN_ENABLED when needed. CVars the client does not
-- know (GetCVar returns nil; Forever may rename some) are
-- skipped, never errored on.
--
-- English, Simplified Chinese (zhCN) and Traditional Chinese
-- (zhTW, Taiwan) are bundled; UI follows the shared core language.

local addonName, ns = ...

local PREFIX = "|cff66ccffCityPlates|r: "
local MODULE_ID = "cityplates"

local defaults = {
    enabled = true,  -- master switch (default on)
    chatLine = true, -- private chat line on off/restore
    headsUp = true,  -- center-screen heads-up on off/restore
    active = false,  -- names currently forced off by us
    saved = {},      -- CVar name -> value before we turned it off
}

local db
local coreEnabled = true -- core General-tab module toggle
local paused = false     -- manual restore: stay off until re-entry
local pending = nil      -- "apply" | "restore" deferred by combat
local taxiRecheck = false -- one-shot landing recheck scheduled

-- Capital cities by map ID. Map IDs are retail IDs as a
-- starting point; Forever IDs are unverified, so zone names
-- below are the fallback.
local CITY_MAP_IDS = {
    [84] = true,  -- Stormwind
    [85] = true,  -- Orgrimmar
    [87] = true,  -- Ironforge
    [88] = true,  -- Thunder Bluff
    [89] = true,  -- Darnassus
    [90] = true,  -- Undercity
    [103] = true, -- Exodar
    [110] = true, -- Silvermoon
    [111] = true, -- Shattrath
    [125] = true, -- Dalaran
}

-- Capital-city zone names in every bundled locale (detection
-- data from locales/*.json, generated Locales/detection.lua):
-- GetZoneText follows the client locale, so a zhCN client
-- reports the Chinese name and must match it here. Detection
-- only -- messages show the raw zone text as the client
-- reports it.
local CITY_NAMES = {}
for _, name in ipairs(
    (ns.DetectionPatterns or {}).cityNames or {}) do
    CITY_NAMES[name] = true
end

-- CVars we turn off in a city: overhead name text only (the
-- Blizzard "Names" settings), pets included. Nameplate-bar
-- CVars are deliberately NOT managed and stay untouched.
-- Any the client does not know are skipped (GetCVar nil).
-- Also not managed, so they stay visible in a city:
-- UnitNameInteractiveNPC and UnitNameFriendlySpecialNPCName
-- (vendors/quest/flight NPCs remain findable) and UnitNameOwn.
local MANAGED_CVARS = {
    "UnitNameFriendlyPlayerName",
    "UnitNameEnemyPlayerName",
    "UnitNameFriendlyPetName",
    "UnitNameEnemyPetName",
    "UnitNameFriendlyMinionName",
    "UnitNameEnemyMinionName",
    "UnitNameFriendlyGuardianName",
    "UnitNameEnemyGuardianName",
    "UnitNameFriendlyTotemName",
    "UnitNameEnemyTotemName",
    "UnitNameNPC",
    "UnitNameHostleNPC", -- Blizzard spelling, not "Hostile"
    "UnitNameNonCombatCreatureName",
    "UnitNamePlayerGuild",
    "UnitNamePlayerPVPTitle",
    "UnitNameGuildTitle",
}

-- Nameplate-bar CVars managed by 0.1.x / early 0.2.0 builds.
-- No longer touched; only used to restore-and-drop any saved
-- originals left over from those versions (see
-- RestoreLegacyPlates), so nobody's plates stay off.
local LEGACY_PLATE_CVARS = {
    nameplateShowAll = true,
    nameplateShowEnemies = true,
    nameplateShowFriends = true,
    nameplateShowEnemyMinions = true,
    nameplateShowEnemyPets = true,
    nameplateShowEnemyGuardians = true,
    nameplateShowEnemyTotems = true,
    nameplateShowEnemyMinus = true,
    nameplateShowFriendlyMinions = true,
    nameplateShowFriendlyPets = true,
    nameplateShowFriendlyGuardians = true,
    nameplateShowFriendlyTotems = true,
    nameplateShowFriendlyNPCs = true,
}

-- Localization: bundled locales, language owned by the core.
ns.Locales = ns.Locales or {}

local function T(key)
    if Skyes_WoWAssistant then
        return Skyes_WoWAssistant:Translate(ns, key)
    end
    return (ns.EnStrings and ns.EnStrings[key]) or key
end

local function NormalizeLanguage(arg)
    if Skyes_WoWAssistant then
        return Skyes_WoWAssistant:NormalizeLanguage(arg)
    end
    return nil
end

local function Print(text)
    print(PREFIX .. text)
end

local function ChatLine(text)
    if db and db.chatLine then
        Print(text)
    end
end

-- Center-screen heads-up toast (same approach as DeathLog's,
-- self-contained here): dark translucent banner, module icon,
-- auto-hides after ~3s. Shown only from ApplyOff/RestoreSettings
-- after the state actually changed, so border flapping, taxi
-- fly-overs and combat-deferred switches never flash it.
local toastFrame, toastSeq = nil, 0
local function ShowHeadsUp(text, restored)
    if not db or not db.headsUp then return end
    if not toastFrame then
        toastFrame = CreateFrame("Frame", nil, UIParent)
        toastFrame:SetPoint("TOP", UIParent, "TOP", 0, -120)
        toastFrame:SetFrameStrata("DIALOG")
        toastFrame:SetClampedToScreen(true)
        toastFrame:EnableMouse(false)
        local bg = toastFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(toastFrame)
        bg:SetColorTexture(0.05, 0.045, 0.04, 0.88)
        local edge = toastFrame:CreateTexture(nil, "BORDER")
        edge:SetPoint("TOPLEFT", toastFrame, "TOPLEFT", 1, -1)
        edge:SetPoint("BOTTOMRIGHT", toastFrame, "BOTTOMRIGHT",
            -1, 1)
        edge:SetColorTexture(0.55, 0.42, 0.2, 0.6)
        local icon = toastFrame:CreateTexture(nil, "ARTWORK")
        icon:SetSize(36, 36)
        icon:SetPoint("LEFT", toastFrame, "LEFT", 10, 0)
        icon:SetTexture(
            "Interface\\AddOns\\Skyes_CityPlates\\icon")
        toastFrame.label = toastFrame:CreateFontString(nil,
            "OVERLAY", "GameFontNormalLarge")
        toastFrame.label:SetPoint("LEFT", icon, "RIGHT", 10, 0)
        toastFrame.label:SetJustifyH("LEFT")
        -- Fade out over the last half second; one-shot only.
        if toastFrame.CreateAnimationGroup then
            local fade = toastFrame:CreateAnimationGroup()
            local alpha = fade:CreateAnimation("Alpha")
            alpha:SetFromAlpha(1)
            alpha:SetToAlpha(0)
            alpha:SetDuration(0.5)
            alpha:SetStartDelay(2.5)
            fade:SetScript("OnFinished", function()
                toastFrame:Hide()
                toastFrame:SetAlpha(1)
            end)
            toastFrame.fade = fade
        end
    end
    if restored then
        toastFrame.label:SetTextColor(0.45, 0.95, 0.5)
    else
        toastFrame.label:SetTextColor(1, 0.75, 0.35)
    end
    toastFrame.label:SetText(text)
    local width = toastFrame.label:GetStringWidth() + 76
    if width < 320 then width = 320 end
    if width > 680 then width = 680 end
    toastFrame:SetSize(width, 54)
    if toastFrame.fade then toastFrame.fade:Stop() end
    toastFrame:SetAlpha(1)
    toastFrame:Show()
    toastSeq = toastSeq + 1
    local seq = toastSeq
    if toastFrame.fade then
        toastFrame.fade:Play()
    elseif C_Timer and C_Timer.After then
        C_Timer.After(3, function()
            if seq == toastSeq and toastFrame then
                toastFrame:Hide()
            end
        end)
    end
end

local function Enabled()
    return db and db.enabled and coreEnabled
end

-- Secret-guarded API reads: degrade to nil, never error/compare
-- a secret value.
local function Readable(value)
    if value == nil then return false end
    if issecretvalue and issecretvalue(value) then return false end
    return true
end

local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or not Readable(value) then return nil end
    return value
end

local function SafeString(value)
    if type(value) == "string" and Readable(value) then
        return value
    end
    return nil
end

-- Returns raw zone/subzone text (client locale), mapID and
-- whether this is a known capital city (map ID, or zone name
-- in any bundled locale as fallback).
local function ZoneInfo()
    local zone = SafeString(Safe(GetZoneText))
    local subzone = SafeString(Safe(GetSubZoneText))
    local mapID = nil
    if C_Map and C_Map.GetBestMapForUnit then
        local id = Safe(C_Map.GetBestMapForUnit, "player")
        if type(id) == "number" then mapID = id end
    end
    local inCity = (mapID and CITY_MAP_IDS[mapID])
        or (zone and CITY_NAMES[zone]) or false
    return zone, subzone, mapID, inCity == true
end

local function InCombat()
    return Safe(InCombatLockdown) == true
end

local function GetManagedCVar(name)
    local value = Safe(GetCVar, name)
    if value == nil then return nil end
    return tostring(value)
end

local function SetManagedCVar(name, value)
    if type(SetCVar) == "function" then
        pcall(SetCVar, name, value)
    end
end

-- One-time cleanup for upgrades from builds that also managed
-- nameplate bars: restore any saved plate originals (only
-- where the CVar still holds the 0 we set; a manual change
-- wins) and drop them from saved. Names stay as they are.
-- Deferred out of combat like every other CVar switch.
local function RestoreLegacyPlates()
    if not db or not db.saved then return end
    local found = false
    for name in pairs(db.saved) do
        if LEGACY_PLATE_CVARS[name] then found = true break end
    end
    if not found then return end
    if InCombat() then
        if not pending then pending = "legacy" end
        return
    end
    for name, value in pairs(db.saved) do
        if LEGACY_PLATE_CVARS[name] then
            if GetManagedCVar(name) == "0" then
                SetManagedCVar(name, value)
            end
            db.saved[name] = nil
        end
    end
end

-- Turn names off, saving current values first. If
-- we are already active (reload/login inside the city, or an
-- upgrade that added CVars), saved originals are kept -- never
-- overwritten with our own zeros -- and only newly managed
-- CVars are saved and turned off, silently.
local function ApplyOff()
    if not db then return end
    if InCombat() then
        if not db.active then pending = "apply" end
        return
    end
    pending = nil
    local wasActive = db.active
    local saved = db.saved or {}
    local changed = false
    for _, name in ipairs(MANAGED_CVARS) do
        if saved[name] == nil then
            local value = GetManagedCVar(name)
            if value ~= nil then
                saved[name] = value
                SetManagedCVar(name, 0)
                changed = true
            end
        end
    end
    db.saved = saved
    db.active = true
    if wasActive then
        if changed and Skyes_WoWAssistant then
            Skyes_WoWAssistant:RefreshSettings()
        end
        return
    end
    local zone = ZoneInfo()
    ChatLine(string.format(T("messages.namesOff"),
        zone or T("common.unknown")))
    if zone then
        ShowHeadsUp(
            string.format(T("messages.headsUpOff"), zone),
            false)
    else
        ShowHeadsUp(T("messages.headsUpOffPlain"), false)
    end
    if Skyes_WoWAssistant then
        Skyes_WoWAssistant:RefreshSettings()
    end
end

-- Restore saved values, but only where the CVar still holds the
-- 0 we set: a manual change made in the city is respected.
local function RestoreSettings()
    if not db or not db.active then return end
    if InCombat() then
        pending = "restore"
        return
    end
    pending = nil
    for name, value in pairs(db.saved or {}) do
        if GetManagedCVar(name) == "0" then
            SetManagedCVar(name, value)
        end
    end
    db.saved = {}
    db.active = false
    ChatLine(T("messages.namesRestored"))
    ShowHeadsUp(T("messages.headsUpOn"), true)
    if Skyes_WoWAssistant then
        Skyes_WoWAssistant:RefreshSettings()
    end
end

local function OnTaxi()
    return Safe(UnitOnTaxi, "player") == true
end

-- Single reconcile entry point for every transport: walking,
-- flight paths, portals, hearthstone, summons by other players
-- (warlock/mage/meeting stone), boats, instance entry/exit,
-- death release, login/reload. Desired state = enabled AND in
-- a capital city AND not paused; apply/restore only on mismatch
-- with the active flag, so border flapping is idempotent and
-- chat prints only on an actual state change. While on a taxi
-- the decision defers entirely: flying through/over a city
-- changes nothing, and leaving by taxi restores on landing.
-- Rechecked on PLAYER_CONTROL_GAINED plus a one-shot timer.
local Reconcile
Reconcile = function()
    if not db then return end
    RestoreLegacyPlates()
    if not Enabled() then
        if db.active then RestoreSettings() end
        return
    end
    if OnTaxi() then
        if not taxiRecheck and C_Timer and C_Timer.After then
            taxiRecheck = true
            C_Timer.After(5, function()
                taxiRecheck = false
                Reconcile()
            end)
        end
        return
    end
    local _, _, _, inCity = ZoneInfo()
    if inCity then
        if not paused then ApplyOff() end
    else
        paused = false
        if db.active then RestoreSettings() end
    end
end

local function StatusText()
    local base = T("settings.title") .. ": "
        .. T(Enabled() and "common.on" or "common.off")
    if db and db.active then
        return base .. " | " .. T("ui.stateOff")
    end
    return base
end

local function StatusLine()
    if not Enabled() then
        return T("ui.statusDisabled")
    end
    local zone, _, _, inCity = ZoneInfo()
    zone = zone or T("common.unknown")
    if db.active then
        return string.format(T("ui.statusInCityOff"), zone)
    elseif inCity and paused then
        return string.format(T("ui.statusPaused"), zone)
    elseif inCity then
        return string.format(T("ui.statusInCity"), zone)
    end
    return string.format(T("ui.statusOutside"), zone)
end

-- Settings tab -----------------------------------------------------------------

local function BuildSettingsTab(_parent, helpers)
    helpers.Header({ key = "settings.introTitle" })
    -- Tip first and bright green with a marker so it stands out
    -- from the gold intro paragraphs below.
    helpers.Note({
        textFn = function()
            return "|cff7dff6a>> " .. T("settings.introTip") .. "|r"
        end,
    })
    helpers.Note({ key = "settings.introWhy" })
    helpers.Note({ key = "settings.introWhat" })
    helpers.Note({ key = "settings.introRestore" })
    helpers.Note({ key = "settings.introManual" })
    helpers.Note({ key = "settings.introTransport" })
    helpers.Checkbox({
        key = "settings.enabled.label",
        tooltipKey = "settings.enabled.tooltip",
        get = function() return db and db.enabled end,
        set = function(value)
            db.enabled = value
            if value then paused = false end
            Reconcile()
        end,
    })
    helpers.Checkbox({
        key = "settings.chatLine.label",
        tooltipKey = "settings.chatLine.tooltip",
        get = function() return db and db.chatLine end,
        set = function(value) db.chatLine = value end,
    })
    helpers.Checkbox({
        key = "settings.headsUp.label",
        tooltipKey = "settings.headsUp.tooltip",
        get = function() return db and db.headsUp end,
        set = function(value) db.headsUp = value end,
    })
    helpers.Note({ textFn = StatusLine })
    helpers.Button({
        key = "settings.restoreNow.label",
        buttonKey = "settings.restoreNow.button",
        tooltipKey = "settings.restoreNow.tooltip",
        onClick = function()
            if db.active then
                paused = true
                RestoreSettings()
            else
                Print(StatusLine())
            end
        end,
    })
end

if Skyes_WoWAssistant then
    Skyes_WoWAssistant:RegisterModule({
        id = MODULE_ID,
        ns = ns,
        minCoreVersion = "1.1.0",
        title = function() return T("settings.title") end,
        buildTab = BuildSettingsTab,
        setEnabled = function(enabled)
            coreEnabled = enabled
            if enabled then paused = false end
            Reconcile()
        end,
        isEnabled = function()
            return coreEnabled and db and db.enabled
        end,
        statusText = StatusText,
    })
end

-- Debug / probe ------------------------------------------------------------------
-- Prints zone/mapID/city detection and each CVar's current and
-- saved value: the probe for unverified Forever map IDs and
-- CVar names. Never prints a secret value.

local function Describe(value)
    if value == nil then return "nil" end
    if not Readable(value) then return "SECRET" end
    return tostring(value)
end

local function PrintDebug()
    local zone, subzone, mapID, inCity = ZoneInfo()
    Print("debug: enabled=" .. Describe(Enabled())
        .. " core=" .. Describe(coreEnabled)
        .. " active=" .. Describe(db.active)
        .. " paused=" .. Describe(paused)
        .. " pending=" .. Describe(pending)
        .. " onTaxi=" .. Describe(OnTaxi()))
    Print("zone=" .. Describe(zone)
        .. " subzone=" .. Describe(subzone)
        .. " mapID=" .. Describe(mapID)
        .. " inCity=" .. Describe(inCity))
    for _, name in ipairs(MANAGED_CVARS) do
        Print(name .. ": current=" .. Describe(GetManagedCVar(name))
            .. " saved="
            .. Describe(db.saved and db.saved[name]))
    end
    for name, value in pairs(db.saved or {}) do
        if LEGACY_PLATE_CVARS[name] then
            Print(name .. ": LEGACY plate, current="
                .. Describe(GetManagedCVar(name))
                .. " saved=" .. Describe(value))
        end
    end
end

local function PrintHelp()
    Print(T("commands.title"))
    print("  /cityplates              - " .. T("commands.open"))
    print("  /cityplates on|off       - " .. T("commands.onOff"))
    print("  /cityplates status       - " .. T("commands.status"))
    print("  /cityplates restore      - " .. T("commands.restore"))
    print("  /cityplates debug        - " .. T("commands.debug"))
    print("  /cityplates lang <code>  - " .. T("commands.lang"))
end

SLASH_CITYPLATES1 = "/cityplates"
SlashCmdList["CITYPLATES"] = function(msg)
    if not db then return end
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""
    rest = rest or ""
    if cmd == "" or cmd == "settings" or cmd == "config" then
        if Skyes_WoWAssistant then
            Skyes_WoWAssistant:OpenSettings(MODULE_ID)
        else
            Print(T("messages.settingsUnavailable"))
        end
    elseif cmd == "help" then
        PrintHelp()
    elseif cmd == "on" then
        db.enabled = true
        paused = false
        Reconcile()
        Print(T("messages.enabled"))
    elseif cmd == "off" then
        db.enabled = false
        Reconcile()
        Print(T("messages.disabled"))
    elseif cmd == "toggle" then
        db.enabled = not db.enabled
        if db.enabled then paused = false end
        Reconcile()
        Print(T(db.enabled and "messages.enabled"
            or "messages.disabled"))
    elseif cmd == "status" then
        Print(StatusLine())
    elseif cmd == "restore" then
        if db.active then
            paused = true
            RestoreSettings()
        else
            Print(StatusLine())
        end
    elseif cmd == "debug" then
        PrintDebug()
    elseif cmd == "lang" then
        local lang = NormalizeLanguage(rest:lower())
        if lang and Skyes_WoWAssistant then
            Skyes_WoWAssistant:SetLanguage(lang)
            Print(string.format(T("messages.language"), lang))
        else
            Print(T("messages.langUsage"))
        end
    else
        PrintHelp()
    end
end

-- Events -------------------------------------------------------------------------

local driver = CreateFrame("Frame")
driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("PLAYER_LOGIN")
driver:RegisterEvent("PLAYER_ENTERING_WORLD")
driver:RegisterEvent("ZONE_CHANGED_NEW_AREA")
driver:RegisterEvent("ZONE_CHANGED")
driver:RegisterEvent("PLAYER_REGEN_ENABLED")
driver:RegisterEvent("PLAYER_CONTROL_GAINED")

driver:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        CityPlatesDB = CityPlatesDB or {}
        db = CityPlatesDB
        for key, value in pairs(defaults) do
            if db[key] == nil then
                db[key] = type(value) == "table" and {} or value
            end
        end
        db.saved = db.saved or {}
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        if Skyes_WoWAssistant then
            coreEnabled = Skyes_WoWAssistant:IsModuleEnabled(MODULE_ID)
        end
        Reconcile()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pending == "apply" then
            pending = nil
            Reconcile()
        elseif pending == "restore" then
            pending = nil
            RestoreSettings()
        elseif pending == "legacy" then
            pending = nil
            Reconcile()
        end
    else
        Reconcile()
    end
end)
