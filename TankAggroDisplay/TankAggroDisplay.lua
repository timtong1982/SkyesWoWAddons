-- TankAggroDisplay
-- Shows, on each enemy nameplate, whether that enemy is on you (the tank):
--   green shield + green border  = tanking securely
--   yellow shield + yellow border = tanking, but someone is close to pulling
--   red ! + red border            = NOT on you (lost it / never had it)
--
-- How: UnitThreatSituation("player", unit) returns the threat status
-- (0 = not tanking, low threat; 1 = not tanking, high threat;
--  2 = tanking, insecurely; 3 = tanking securely; nil = not on its
-- threat table). The detailed threat numbers are secret values on
-- Forever/Mainline and are never read here; the status code is guarded
-- with issecretvalue() before any comparison, and a secret status
-- simply hides the indicator instead of erroring.
-- English, Simplified Chinese (zhCN) and Traditional Chinese
-- (zhTW, Taiwan) are bundled; UI follows the client locale.
-- See docs/localization.md in the repository.
-- As a cross-check, the enemy's target (unit.."target") is compared
-- with the player when that answer is readable.

local addonName, ns = ...

local PREFIX = "|cff66ccffTankAggro|r: "

local defaults = {
    enabled = true,
    onlyInCombat = true,  -- only while fighting (default on)
    onlyInGroup = false,  -- off: solo testing must still show state
    showSecure = true,    -- green "secure" state; off = only warn
    showBorder = true,    -- colored border around the health bar
    iconSize = 20,
    showMinimapButton = true,
    minimapAngle = 160,
    language = "auto",    -- auto | en | zhCN | zhTW
}

local db
local UpdateMinimapButton -- forward declaration; defined below
local plates = {} -- unit -> overlay frame

-- Localization: all supported locales are bundled in this addon
-- (Locales/en-US.lua, zh-CN.lua, zh-TW.lua, generated from
-- locales/*.json; no separate language-pack addon). "auto" follows the
-- client locale: zhCN -> Simplified, zhTW -> Traditional (Taiwan),
-- anything else -> English. Missing keys fall back to English.
ns.Locales = ns.Locales or {}

local function ResolveLocale()
    local pref = db and db.language or "auto"
    if pref == "zh" then pref = "zhCN" end -- legacy saved value
    if pref == "en" then return "enUS" end
    if pref == "zhCN" or pref == "zhTW" then return pref end
    local client = GetLocale and GetLocale() or ""
    if client == "zhCN" or client == "zhTW" then return client end
    return "enUS"
end

local function T(key)
    local strings = ns.Locales[ResolveLocale()]
    return (strings and strings[key])
        or (ns.EnStrings and ns.EnStrings[key])
        or key
end

-- Slash-command input is lowercased before it reaches us; normalize
-- back to the canonical saved values. Legacy "zh" means zhCN.
local function NormalizeLanguage(arg)
    if arg == "auto" or arg == "en" then return arg end
    if arg == "zh" or arg == "zhcn" then return "zhCN" end
    if arg == "zhtw" then return "zhTW" end
    return nil
end

-- Readable check: never compare a secret value.
local function Readable(v)
    if v == nil then return false end
    if type(issecretvalue) == "function" and issecretvalue(v) then
        return false
    end
    if type(canaccessvalue) == "function" and not canaccessvalue(v) then
        return false
    end
    return true
end

local COLORS = {
    secure  = { 0.25, 0.95, 0.35 }, -- green: on me, secure
    close   = { 1.00, 0.85, 0.20 }, -- yellow: on me, close to losing
    lost    = { 1.00, 0.25, 0.20 }, -- red: not on me
}

-- Returns "secure" | "close" | "lost" | nil (hide)
local function ThreatState(unit)
    if not db or not db.enabled then return nil end
    if not UnitExists(unit) then return nil end
    if UnitIsDead and UnitIsDead(unit) then return nil end

    local hostile = UnitCanAttack and UnitCanAttack("player", unit)
    if Readable(hostile) and not hostile then return nil end

    if db.onlyInCombat then
        local inCombat = UnitAffectingCombat and UnitAffectingCombat("player")
        if Readable(inCombat) and not inCombat then return nil end
    end
    if db.onlyInGroup then
        local grouped = (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid())
        if Readable(grouped) and not grouped then return nil end
    end

    -- Enemy must itself be in combat, otherwise every idle mob nearby
    -- would light up red.
    local unitCombat = UnitAffectingCombat and UnitAffectingCombat(unit)
    if Readable(unitCombat) and not unitCombat then return nil end

    local status = UnitThreatSituation and UnitThreatSituation("player", unit)
    if Readable(status) then
        if status >= 3 then
            return db.showSecure and "secure" or nil
        elseif status == 2 then
            return "close"
        else
            return "lost" -- 0 or 1: it is not on me
        end
    end

    -- Fallback: is it targeting me? (readable answer only)
    local targetingMe = UnitIsUnit and UnitIsUnit(unit .. "target", "player")
    if Readable(targetingMe) then
        if targetingMe then
            return db.showSecure and "secure" or nil
        end
        -- Targeting someone else while in combat: lost, but only claim
        -- that if it has a target at all.
        local hasTarget = UnitExists(unit .. "target")
        if Readable(hasTarget) and hasTarget then
            return "lost"
        end
    end
    return nil
end

local function MakeOverlay(plate)
    local unitFrame = plate.UnitFrame or plate
    local anchor = unitFrame.healthBar or unitFrame.HealthBar or unitFrame

    local overlay = CreateFrame("Frame", nil, plate)
    overlay:SetFrameStrata("HIGH")
    overlay:SetAllPoints(anchor)

    -- Border: four thin textures around the health bar. Our own frame,
    -- we never touch Blizzard's nameplate widgets.
    overlay.edges = {}
    for i = 1, 4 do
        overlay.edges[i] = overlay:CreateTexture(nil, "OVERLAY")
    end
    local t = 2 -- border thickness
    overlay.edges[1]:SetPoint("TOPLEFT", overlay, "TOPLEFT", -t, t)
    overlay.edges[1]:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", t, t)
    overlay.edges[1]:SetHeight(t)
    overlay.edges[2]:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", -t, -t)
    overlay.edges[2]:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", t, -t)
    overlay.edges[2]:SetHeight(t)
    overlay.edges[3]:SetPoint("TOPLEFT", overlay, "TOPLEFT", -t, t)
    overlay.edges[3]:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", -t, -t)
    overlay.edges[3]:SetWidth(t)
    overlay.edges[4]:SetPoint("TOPRIGHT", overlay, "TOPRIGHT", t, t)
    overlay.edges[4]:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", t, -t)
    overlay.edges[4]:SetWidth(t)

    -- Icon left of the bar: shield when it is on me, "!" when it is not.
    overlay.icon = overlay:CreateTexture(nil, "OVERLAY")
    overlay.icon:SetPoint("RIGHT", overlay, "LEFT", -3, 0)

    overlay:Hide()
    return overlay
end

local function UpdatePlate(unit)
    local overlay = plates[unit]
    if not overlay then return end
    local state = ThreatState(unit)
    if not state then
        overlay:Hide()
        return
    end
    local c = COLORS[state]
    for _, edge in ipairs(overlay.edges) do
        edge:SetColorTexture(c[1], c[2], c[3], db.showBorder and 0.95 or 0)
    end
    local size = db.iconSize or 20
    overlay.icon:SetSize(size, size)
    if state == "lost" then
        -- Red warning mark.
        overlay.icon:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_7")
        overlay.icon:SetTexCoord(0, 1, 0, 1)
        overlay.icon:SetVertexColor(1, 1, 1)
    else
        -- Shield, tinted green/yellow.
        overlay.icon:SetTexture("Interface\\Icons\\INV_Shield_06")
        overlay.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        overlay.icon:SetVertexColor(c[1], c[2], c[3])
    end
    overlay:Show()
end

local function UpdateAll()
    for unit in pairs(plates) do
        UpdatePlate(unit)
    end
end

local driver = CreateFrame("Frame")
driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("NAME_PLATE_UNIT_ADDED")
driver:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
driver:RegisterEvent("PLAYER_REGEN_ENABLED")
driver:RegisterEvent("PLAYER_REGEN_DISABLED")
driver:RegisterEvent("GROUP_ROSTER_UPDATE")
driver:RegisterEvent("PLAYER_LOGIN")

local RegisterSettings -- forward declaration

driver:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        TankAggroDisplayDB = TankAggroDisplayDB or {}
        db = TankAggroDisplayDB
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = v end
        end
        -- 0.2.1 migration: only-in-group used to default on, which made
        -- the addon look dead when tested solo. Flip it off once.
        if (db._v or 1) < 2 then
            db.onlyInGroup = false
            db._v = 2
        end
        if db.language == "zh" then db.language = "zhCN" end -- legacy
        -- Settings registration waits for PLAYER_LOGIN so
        -- SavedVariables (including the language override) are
        -- settled before labels are created.
    elseif event == "PLAYER_LOGIN" then
        if RegisterSettings then pcall(RegisterSettings) end
        UpdateMinimapButton()
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local plate = C_NamePlate and C_NamePlate.GetNamePlateForUnit(arg1)
        if plate then
            plates[arg1] = MakeOverlay(plate)
            UpdatePlate(arg1)
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local overlay = plates[arg1]
        if overlay then
            overlay:Hide()
            overlay:SetParent(nil)
            plates[arg1] = nil
        end
    else
        UpdateAll()
    end
end)

-- Threat/target changes have no single reliable event for every plate,
-- so poll visible plates a few times a second. Plates are few; the
-- checks are cheap and secret-guarded.
local elapsed = 0
driver:SetScript("OnUpdate", function(_, dt)
    if not db then return end
    elapsed = elapsed + dt
    if elapsed < 0.15 then return end
    elapsed = 0
    UpdateAll()
end)

-- Settings panel (native Blizzard Settings, same pattern as
-- RangeFacingAlert). Guarded so slash commands survive API differences.
local settingsCategory

RegisterSettings = function()
    if settingsCategory then return end
    if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end

    local category = Settings.RegisterVerticalLayoutCategory(
        T("settings.title"))
    settingsCategory = category

    local function Checkbox(key)
        local setting = Settings.RegisterAddOnSetting(
            category, "TankAggroDisplay_" .. key, key, db,
            Settings.VarType.Boolean, T("settings." .. key .. ".label"),
            defaults[key])
        Settings.CreateCheckbox(category, setting,
            T("settings." .. key .. ".tooltip"))
        setting:SetValueChangedCallback(function()
            if key == "showMinimapButton" then
                UpdateMinimapButton()
            else
                UpdateAll()
            end
        end)
    end

    Checkbox("enabled")
    Checkbox("onlyInCombat")
    Checkbox("onlyInGroup")
    Checkbox("showSecure")
    Checkbox("showBorder")
    Checkbox("showMinimapButton")

    local sizeSetting = Settings.RegisterAddOnSetting(
        category, "TankAggroDisplay_iconSize", "iconSize", db,
        Settings.VarType.Number, T("settings.iconSize.label"),
        defaults.iconSize)
    Settings.CreateSlider(category, sizeSetting,
        Settings.CreateSliderOptions(12, 40, 1),
        T("settings.iconSize.tooltip"))
    sizeSetting:SetValueChangedCallback(function() UpdateAll() end)

    Settings.RegisterAddOnCategory(category)
end

local function OpenSettings()
    if settingsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(settingsCategory:GetID())
    else
        print(PREFIX .. T("messages.settingsUnavailable"))
    end
end

-- Addon compartment (minimap grid) callbacks: must be globals.
function TankAggroDisplay_OnAddonCompartmentClick()
    OpenSettings()
end

function TankAggroDisplay_OnAddonCompartmentEnter(_addonName, menuButtonFrame)
    GameTooltip:SetOwner(menuButtonFrame or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText(T("settings.title"))
    GameTooltip:AddLine(T("compartment.tooltip"), 1, 1, 1, true)
    GameTooltip:Show()
end

function TankAggroDisplay_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

-- Minimap button ---------------------------------------------------------------
-- Belt-and-suspenders quick access: the TOC addon-compartment entry is
-- kept, but Forever's compartment may not surface it, so we also draw
-- our own button on the minimap edge (no external libs). Left-click
-- opens settings; drag along the edge to reposition (angle saved).
local minimapButton
local minimapDragging = false
local minimapDragMoved = false

local function PositionMinimapButton()
    if not minimapButton or not Minimap then return end
    local angle = math.rad(db.minimapAngle or 160)
    local radius = (Minimap:GetWidth() / 2) + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER",
        math.cos(angle) * radius, math.sin(angle) * radius)
end

UpdateMinimapButton = function()
    if not Minimap or not db then return end
    if db.showMinimapButton == false then
        if minimapButton then minimapButton:Hide() end
        return
    end
    if not minimapButton then
        -- Named frame: minimap-button collectors (Pig, MBB, ...) find
        -- buttons by name; unnamed buttons are invisible to them.
        local button = CreateFrame("Button",
            "TankAggroDisplayMinimapButton", Minimap)
        button:SetSize(31, 31)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(8)
        button:RegisterForClicks("LeftButtonUp")
        button:RegisterForDrag("LeftButton")

        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", -2, 2)
        icon:SetTexture("Interface\\AddOns\\TankAggroDisplay\\icon")
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

        -- Classic gold tracking ring over the icon.
        local border = button:CreateTexture(nil, "OVERLAY")
        border:SetSize(52, 52)
        border:SetPoint("TOPLEFT", 0, 0)
        border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

        local highlight = button:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints(button)
        highlight:SetTexture(
            "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        highlight:SetBlendMode("ADD")

        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(T("settings.title"))
            GameTooltip:AddLine(T("compartment.tooltip"), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function() GameTooltip:Hide() end)
        button:SetScript("OnClick", function()
            if minimapDragMoved then
                minimapDragMoved = false
                return -- that was a drag, not a click
            end
            OpenSettings()
        end)
        button:SetScript("OnDragStart", function()
            minimapDragging = true
            minimapDragMoved = false
        end)
        button:SetScript("OnDragStop", function()
            minimapDragging = false
        end)
        button:SetScript("OnUpdate", function()
            if not minimapDragging then return end
            local scale = UIParent:GetEffectiveScale()
            local cursorX, cursorY = GetCursorPosition()
            cursorX, cursorY = cursorX / scale, cursorY / scale
            local centerX, centerY = Minimap:GetCenter()
            if not centerX then return end
            local dx, dy = cursorX - centerX, cursorY - centerY
            if dx == 0 and dy == 0 then return end
            db.minimapAngle = math.deg(math.atan2(dy, dx))
            minimapDragMoved = true
            PositionMinimapButton()
        end)
        minimapButton = button
        -- Optional LibDBIcon registration for button collectors;
        -- no hard dependency if the library is absent.
        local libDBIcon = LibStub and LibStub("LibDBIcon-1.0", true)
        if libDBIcon and not libDBIcon:IsRegistered("TankAggroDisplay") then
            libDBIcon:Register("TankAggroDisplay", {
                type = "launcher",
                icon = "Interface\\AddOns\\TankAggroDisplay\\icon",
                OnClick = function() OpenSettings() end,
                OnTooltipShow = function(tooltip)
                    tooltip:SetText(T("settings.title"))
                    tooltip:AddLine(T("compartment.tooltip"), 1, 1, 1, true)
                end,
            }, db)
        end
    end
    PositionMinimapButton()
    minimapButton:Show()
end


-- /tad debug: why is nothing showing? Prints every gate and whether
-- the threat answers are readable or secret (never prints secrets).
local function PrintDebug()
    local function yn(v) return v and "yes" or "no" end
    local function describe(v)
        if v == nil then return "nil" end
        if not Readable(v) then return "SECRET" end
        return tostring(v)
    end
    local plateCount = 0
    for _ in pairs(plates) do plateCount = plateCount + 1 end
    print(PREFIX .. "debug: enabled=" .. yn(db.enabled)
        .. " onlyInCombat=" .. yn(db.onlyInCombat)
        .. " onlyInGroup=" .. yn(db.onlyInGroup)
        .. " plates=" .. plateCount)
    print(PREFIX .. "playerCombat=" .. describe(UnitAffectingCombat and UnitAffectingCombat("player"))
        .. " inGroup=" .. describe(IsInGroup and IsInGroup()))
    if UnitExists and UnitExists("target") then
        print(PREFIX .. "target: canAttack=" .. describe(UnitCanAttack and UnitCanAttack("player", "target"))
            .. " inCombat=" .. describe(UnitAffectingCombat and UnitAffectingCombat("target"))
            .. " threatStatus=" .. describe(UnitThreatSituation and UnitThreatSituation("player", "target"))
            .. " targetingMe=" .. describe(UnitIsUnit and UnitIsUnit("targettarget", "player"))
            .. " state=" .. tostring(ThreatState("target")))
    else
        print(PREFIX .. "target: none (target an enemy in combat, then /tad debug)")
    end
end

local function PrintHelp()
    local function state(value)
        return T(value and "common.on" or "common.off")
    end
    print(PREFIX .. T("commands.title"))
    print("  /tad                - " .. T("commands.openSettings"))
    print("  /tad on|off         - " .. T("commands.onOff"))
    print("  /tad combat         - " .. T("commands.combat")
        .. " (" .. state(db.onlyInCombat) .. ")")
    print("  /tad group          - " .. T("commands.group")
        .. " (" .. state(db.onlyInGroup) .. ")")
    print("  /tad debug          - " .. T("commands.debug"))
    print("  /tad minimap        - " .. T("commands.minimap"))
    print("  /tad lang auto|en|zhCN|zhTW")
    print("  /tad reset")
end

SLASH_TANKAGGRODISPLAY1 = "/tad"
SLASH_TANKAGGRODISPLAY2 = "/tankaggro"
SlashCmdList["TANKAGGRODISPLAY"] = function(msg)
    if not db then return end
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd or ""
    if cmd == "" or cmd == "config" or cmd == "settings" or cmd == "options" then
        OpenSettings()
    elseif cmd == "help" then
        PrintHelp()
    elseif cmd == "on" then
        db.enabled = true; UpdateAll()
        print(PREFIX .. T("messages.enabled"))
    elseif cmd == "off" then
        db.enabled = false; UpdateAll()
        print(PREFIX .. T("messages.disabled"))
    elseif cmd == "combat" then
        db.onlyInCombat = not db.onlyInCombat; UpdateAll()
        print(PREFIX .. string.format(T("messages.onlyInCombat"),
            T(db.onlyInCombat and "common.on" or "common.off")))
    elseif cmd == "group" then
        db.onlyInGroup = not db.onlyInGroup; UpdateAll()
        print(PREFIX .. string.format(T("messages.onlyInGroup"),
            T(db.onlyInGroup and "common.on" or "common.off")))
    elseif cmd == "minimap" then
        db.showMinimapButton = not db.showMinimapButton
        UpdateMinimapButton()
        print(PREFIX .. string.format(T("messages.minimap"),
            T(db.showMinimapButton and "common.on" or "common.off")))
    elseif cmd == "debug" then
        PrintDebug()
    elseif cmd == "lang" then
        local lang = NormalizeLanguage(rest)
        if lang then
            db.language = lang
            print(PREFIX .. string.format(T("messages.language"), lang))
        else
            print(PREFIX .. T("messages.langUsage"))
        end
    elseif cmd == "reset" then
        for k, v in pairs(defaults) do db[k] = v end
        UpdateAll()
        print(PREFIX .. T("messages.reset"))
    else
        PrintHelp()
    end
end
