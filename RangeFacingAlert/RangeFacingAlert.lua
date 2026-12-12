local addonName, ns = ...

-- Range & Facing Alert
-- The game already tells us why an ability failed: it fires UI_ERROR_MESSAGE
-- with a localized string. We match that string against Blizzard's own
-- global-string constants (so it works in any client language), plus a
-- substring fallback, and turn the small red error text into a big warning.
-- No combat log, no range polling, no protected calls.
-- English base; other languages come from a language-pack addon.
-- See docs/localization.md in the repository.

local PREFIX = "|cffd4a85a[RFA]|r "

local DEFAULTS = {
    enabled = true,
    onlyInCombat = true, -- warnings only while fighting (default on)
    sound = true,
    debug = false,
    size = 44,
    duration = 1.4,
    language = "auto", -- auto | en | zh
    showRange = true,
    showFacing = true,
    showClose = true,
    showBehind = true,
    point = "CENTER",
    relPoint = "CENTER",
    x = 0,
    y = 180,
}

local db
local RegisterSettings -- forward declaration; defined with the settings panel below

-- Localization: English is the base (Locales/en-US.lua, generated from
-- locales/en-US.json). Other languages ship in a separate language-pack
-- addon (e.g. SkyesWoWAddons_zhCN) which injects translated strings into
-- ns.LocaleStrings after this addon loads; we expose that table as a
-- global registry for the pack. Missing keys fall back to English.
ns.LocaleStrings = {}
_G["RangeFacingAlert_Locale"] = ns.LocaleStrings

local function T(key)
    if db and db.language == "en" then
        return (ns.EnStrings and ns.EnStrings[key]) or key
    end
    return ns.LocaleStrings[key]
        or (ns.EnStrings and ns.EnStrings[key])
        or key
end

local function HasLanguagePack()
    return next(ns.LocaleStrings) ~= nil
end

local WARNINGS = {
    range  = { key = "warnings.range",  r = 1.0,  g = 0.25, b = 0.2 },
    facing = { key = "warnings.facing", r = 1.0,  g = 0.75, b = 0.1 },
    close  = { key = "warnings.close",  r = 0.35, g = 0.8,  b = 1.0 },
    behind = { key = "warnings.behind", r = 1.0,  g = 0.75, b = 0.1 },
}

-- Exact matches from Blizzard global strings. These are already localized
-- by the client, so a zhCN client matches zhCN error text automatically.
local exactMatch = {}
local function AddExact(globalName, kind)
    local value = _G[globalName]
    if type(value) == "string" and value ~= "" then
        exactMatch[value] = kind
    end
end

AddExact("ERR_OUT_OF_RANGE", "range")            -- Out of range.
AddExact("ERR_SPELL_OUT_OF_RANGE", "range")      -- Out of range.
AddExact("SPELL_FAILED_OUT_OF_RANGE", "range")   -- Out of range
AddExact("ERR_BADATTACKPOS", "range")            -- You are too far away!
AddExact("ERR_BADATTACKFACING", "facing")        -- You are facing the wrong way!
AddExact("SPELL_FAILED_UNIT_NOT_INFRONT", "facing") -- Target needs to be in front of you
AddExact("SPELL_FAILED_NOT_INFRONT", "facing")   -- You must be in front of your target
AddExact("SPELL_FAILED_TOO_CLOSE", "close")      -- Target too close
AddExact("SPELL_FAILED_NOT_BEHIND", "behind")    -- You must be behind your target
AddExact("SPELL_FAILED_UNIT_NOT_BEHIND", "behind") -- Target needs to be behind you

-- Substring fallback, in case Forever uses a string we did not list.
-- Patterns for every locale ship in core (Locales/detection.lua,
-- generated from locales/*.json) so detection works on any client,
-- with or without a language pack. Checked in order: close first so
-- "too close" never reads as range.
local FALLBACK_ORDER = { "close", "facing", "behind", "range" }

local function Classify(message)
    if type(message) ~= "string" then return nil end
    if type(issecretvalue) == "function" and issecretvalue(message) then
        return nil -- secret string: cannot compare it, do not try
    end
    local kind = exactMatch[message]
    if kind then return kind end
    local lower = string.lower(message)
    local patterns = ns.DetectionPatterns or {}
    for _, kind in ipairs(FALLBACK_ORDER) do
        for _, pattern in ipairs(patterns[kind] or {}) do
            if string.find(lower, pattern, 1, true) then
                return kind
            end
        end
    end
    return nil
end

-- Display frame ------------------------------------------------------------

local frame = CreateFrame("Frame", nil, UIParent)
frame:SetSize(760, 96)
frame:SetFrameStrata("HIGH")
frame:SetClampedToScreen(true)
frame:EnableMouse(false) -- never block clicks while playing
frame:Hide()

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(frame)
bg:SetColorTexture(0, 0, 0, 0.45)

local text = frame:CreateFontString(nil, "OVERLAY")
text:SetPoint("CENTER", frame, "CENTER", 0, 0)
text:SetJustifyH("CENTER")

local function ApplyFont()
    -- Reuse the client's own font so Chinese text renders on a zhCN client.
    local fontPath = GameFontNormal and GameFontNormal:GetFont()
    if fontPath then
        text:SetFont(fontPath, db and db.size or DEFAULTS.size, "OUTLINE")
    else
        text:SetFontObject(GameFontNormalLarge)
    end
end

local function ApplyPosition()
    frame:ClearAllPoints()
    frame:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
end

local hideAt = 0
local lastSoundAt = 0
local unlocked = false

local function ShowWarning(kind)
    local warning = WARNINGS[kind]
    if not warning then return end
    text:SetText(T(warning.key))
    text:SetTextColor(warning.r, warning.g, warning.b)
    ApplyFont()
    frame:SetAlpha(1)
    frame:Show()
    hideAt = GetTime() + (db.duration or DEFAULTS.duration)

    if db.sound and GetTime() - lastSoundAt > 0.9 then
        lastSoundAt = GetTime()
        if SOUNDKIT and SOUNDKIT.RAID_WARNING then
            PlaySound(SOUNDKIT.RAID_WARNING, "Master")
        end
    end
end

frame:SetScript("OnUpdate", function(self)
    if unlocked then return end
    local now = GetTime()
    if now >= hideAt then
        self:Hide()
    elseif hideAt - now < 0.35 then
        self:SetAlpha((hideAt - now) / 0.35)
    else
        -- gentle pulse so it catches the eye without strobing
        self:SetAlpha(0.85 + 0.15 * math.sin(now * 10))
    end
end)

-- Dragging, only while unlocked ---------------------------------------------

frame:SetMovable(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self)
    if unlocked then self:StartMoving() end
end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
end)

local function SetUnlocked(value)
    unlocked = value
    frame:EnableMouse(value)
    if value then
        text:SetText(T("warnings.drag"))
        text:SetTextColor(1, 1, 1)
        ApplyFont()
        frame:SetAlpha(1)
        frame:Show()
    else
        frame:Hide()
    end
end

-- Events ---------------------------------------------------------------------

local events = CreateFrame("Frame")

function events:ADDON_LOADED(loaded)
    if loaded ~= addonName then return end
    RangeFacingAlertDB = RangeFacingAlertDB or {}
    db = RangeFacingAlertDB
    for key, value in pairs(DEFAULTS) do
        if db[key] == nil then db[key] = value end
    end
    ns.db = db
    ApplyPosition()
    ApplyFont()
    -- Settings registration waits for PLAYER_LOGIN so a language pack
    -- (loaded after us via OptionalDeps) can inject translations first
    -- and the panel labels come out localized.
    self:UnregisterEvent("ADDON_LOADED")
end

function events:PLAYER_LOGIN()
    RegisterSettings()
    print(PREFIX .. T("messages.loaded"))
    local locale = GetLocale and GetLocale() or ""
    if (locale == "zhCN" or locale == "zhTW")
        and not HasLanguagePack() and db.language ~= "en" then
        print(PREFIX .. T("messages.langPackMissing"))
    end
end

function events:UI_ERROR_MESSAGE(messageType, message)
    -- Modern clients pass (messageType, message); very old ones passed
    -- only the message. Handle both.
    if type(messageType) == "string" and message == nil then
        message = messageType
        messageType = nil
    end

    if db and db.debug then
        local shown = "<secret>"
        if type(message) == "string"
            and not (type(issecretvalue) == "function" and issecretvalue(message)) then
            shown = message
        end
        print(PREFIX .. "debug type=" .. tostring(messageType) .. " msg=" .. shown)
    end

    if not db or not db.enabled then return end

    if db.onlyInCombat then
        local inCombat = UnitAffectingCombat and UnitAffectingCombat("player")
        -- If the answer ever comes back secret, show the warning rather
        -- than silently swallowing it.
        local secret = type(issecretvalue) == "function" and issecretvalue(inCombat)
        if not secret and not inCombat then return end
    end

    local kind = Classify(message)

    -- If the message itself was secret, ask the game for the plain text
    -- belonging to this message type and classify that instead.
    if not kind and messageType ~= nil and type(GetGameMessageInfo) == "function" then
        local ok, infoText = pcall(GetGameMessageInfo, messageType)
        if ok then
            kind = Classify(infoText)
        end
    end

    local KIND_SETTING = {
        range = "showRange", facing = "showFacing",
        close = "showClose", behind = "showBehind",
    }
    if kind and db[KIND_SETTING[kind]] ~= false then
        ShowWarning(kind)
    end
end

events:SetScript("OnEvent", function(self, event, ...)
    if self[event] then
        self[event](self, ...)
    end
end)

events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("UI_ERROR_MESSAGE")


-- Settings panel (Esc > Options > AddOns) ------------------------------------
-- Native vertical layout; each control binds straight to a key in db, so
-- the panel, slash commands and SavedVariables can never drift apart.

local settingsCategory
local PrintHelp

local function RegisterSettingsInternal()
    local category = Settings.RegisterVerticalLayoutCategory(
        T("settings.title"))
    settingsCategory = category

    local function Checkbox(key)
        local setting = Settings.RegisterAddOnSetting(category,
            "RangeFacingAlert_" .. key, key, db,
            Settings.VarType.Boolean, T("settings." .. key .. ".label"),
            DEFAULTS[key])
        Settings.CreateCheckbox(category, setting,
            T("settings." .. key .. ".tooltip"))
        return setting
    end

    local function Slider(key, minValue, maxValue, step, format, onChanged)
        local setting = Settings.RegisterAddOnSetting(category,
            "RangeFacingAlert_" .. key, key, db,
            Settings.VarType.Number, T("settings." .. key .. ".label"),
            DEFAULTS[key])
        local options = Settings.CreateSliderOptions(minValue, maxValue, step)
        if MinimalSliderWithSteppersMixin and options.SetLabelFormatter then
            options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right,
                function(value) return string.format(format, value) end)
        end
        Settings.CreateSlider(category, setting, options,
            T("settings." .. key .. ".tooltip"))
        if onChanged and setting.SetValueChangedCallback then
            setting:SetValueChangedCallback(onChanged)
        end
        return setting
    end

    Checkbox("enabled")
    Checkbox("onlyInCombat")
    Checkbox("sound")
    Checkbox("showRange")
    Checkbox("showFacing")
    Checkbox("showClose")
    Checkbox("showBehind")

    Slider("size", 24, 72, 2, "%d", function() ApplyFont() end)
    Slider("duration", 0.6, 3.0, 0.1, "%.1f")

    Checkbox("debug")

    Settings.RegisterAddOnCategory(category)
end

function RegisterSettings()
    if not Settings or not Settings.RegisterVerticalLayoutCategory
        or not Settings.RegisterAddOnSetting then
        return -- older client: slash commands still work
    end
    local ok, err = pcall(RegisterSettingsInternal)
    if not ok and db and db.debug then
        print(PREFIX .. string.format(T("messages.settingsFailed"), tostring(err)))
    end
end

local function OpenSettings()
    if settingsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(settingsCategory:GetID())
    else
        PrintHelp()
    end
end
ns.OpenSettings = OpenSettings

-- Addon Compartment (minimap addon menu) entry; names must be global and
-- match the TOC fields.
function RangeFacingAlert_OnAddonCompartmentClick()
    OpenSettings()
end

function RangeFacingAlert_OnAddonCompartmentEnter(addonName, menuButtonFrame)
    GameTooltip:SetOwner(menuButtonFrame or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText(T("settings.title"))
    GameTooltip:AddLine(T("compartment.tooltip"), 1, 1, 1)
    GameTooltip:Show()
end

function RangeFacingAlert_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

-- Slash commands ---------------------------------------------------------------

function PrintHelp()
    local function state(value)
        return T(value and "common.on" or "common.off")
    end
    print(PREFIX .. T("commands.title"))
    print("  /rfa                            - " .. T("commands.openSettings"))
    print("  /rfa test [range|facing|close]  - " .. T("commands.test"))
    print("  /rfa lang auto|en|zh            - " .. T("commands.lang"))
    print("  /rfa combat                     - "
        .. string.format(T("commands.combat"), state(db.onlyInCombat)))
    print("  /rfa unlock | lock              - " .. T("commands.unlock"))
    print("  /rfa size <24-72>               - "
        .. string.format(T("commands.size"), tostring(db.size)))
    print("  /rfa sound                      - "
        .. string.format(T("commands.sound"), state(db.sound)))
    print("  /rfa on | off                   - "
        .. string.format(T("commands.onOff"), state(db.enabled)))
    print("  /rfa debug                      - "
        .. string.format(T("commands.debug"), state(db.debug)))
    print("  /rfa reset                      - " .. T("commands.reset"))
end

SLASH_RANGEFACINGALERT1 = "/rfa"
SlashCmdList["RANGEFACINGALERT"] = function(input)
    local cmd, arg = string.match(string.lower(input or ""), "^%s*(%S*)%s*(%S*)")
    if cmd == "" or cmd == "config" or cmd == "settings" or cmd == "options" then
        OpenSettings()
    elseif cmd == "help" then
        PrintHelp()
    elseif cmd == "lang" then
        if arg == "auto" or arg == "en" or arg == "zh" then
            db.language = arg
            if arg == "zh" and not HasLanguagePack() then
                print(PREFIX .. T("messages.langPackMissing"))
            end
            ShowWarning("range")
        else
            print(PREFIX .. T("messages.langUsage"))
        end
    elseif cmd == "test" then
        ShowWarning(WARNINGS[arg] and arg or "range")
    elseif cmd == "unlock" then
        SetUnlocked(true)
    elseif cmd == "lock" then
        SetUnlocked(false)
        print(PREFIX .. T("messages.locked"))
    elseif cmd == "size" then
        local size = tonumber(arg)
        if size and size >= 24 and size <= 72 then
            db.size = size
            ApplyFont()
            ShowWarning("range")
        else
            print(PREFIX .. T("messages.sizeRange"))
        end
    elseif cmd == "combat" then
        db.onlyInCombat = not db.onlyInCombat
        print(PREFIX .. string.format(T("messages.onlyInCombat"),
            T(db.onlyInCombat and "common.on" or "common.off")))
    elseif cmd == "sound" then
        db.sound = not db.sound
        print(PREFIX .. string.format(T("messages.sound"),
            T(db.sound and "common.on" or "common.off")))
    elseif cmd == "on" then
        db.enabled = true
        print(PREFIX .. T("messages.on"))
    elseif cmd == "off" then
        db.enabled = false
        frame:Hide()
        print(PREFIX .. T("messages.off"))
    elseif cmd == "debug" then
        db.debug = not db.debug
        print(PREFIX .. T(db.debug and "messages.debugOn" or "messages.debugOff"))
    elseif cmd == "reset" then
        for key, value in pairs(DEFAULTS) do
            db[key] = value
        end
        ApplyPosition()
        ApplyFont()
        print(PREFIX .. T("messages.reset"))
    else
        PrintHelp()
    end
end
