local addonName, ns = ...

-- Range & Facing Alert
-- The game already tells us why an ability failed: it fires UI_ERROR_MESSAGE
-- with a localized string. We match that string against Blizzard's own
-- global-string constants (so it works in any client language), plus a
-- substring fallback, and turn the small red error text into a big warning.
-- No combat log, no range polling, no protected calls.
-- English, Simplified Chinese (zhCN) and Traditional Chinese
-- (zhTW, Taiwan) are bundled; UI follows the client locale.
-- See docs/localization.md in the repository.

local PREFIX = "|cffd4a85a[RFA]|r "

local DEFAULTS = {
    enabled = true,
    onlyInCombat = true, -- warnings only while fighting (default on)
    sound = true,
    debug = false,
    size = 44,
    duration = 1.4,
    bgAlpha = 0.15, -- background opacity: 0 = fully transparent, 1 = solid
    bgR = 0,
    bgG = 0,
    bgB = 0,
    language = "auto", -- auto | en | zhCN | zhTW
    showRange = true,
    showFacing = true,
    showClose = true,
    showBehind = true,
    showMinimapButton = true,
    minimapAngle = 200,
    point = "CENTER",
    relPoint = "CENTER",
    x = 0,
    y = 180,
}

local db
local UpdateMinimapButton -- forward declaration; defined below
local RegisterSettings -- forward declaration; defined with the settings panel below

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
-- generated from locales/*.json) so detection works on any client.
-- Checked in order: close first so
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
    for _, fallbackKind in ipairs(FALLBACK_ORDER) do
        for _, pattern in ipairs(patterns[fallbackKind] or {}) do
            if string.find(lower, pattern, 1, true) then
                return fallbackKind
            end
        end
    end
    return nil
end

-- Display frame ------------------------------------------------------------

local ApplyFont -- forward declaration; defined below
local hideAt = 0

local frame = CreateFrame("Frame", nil, UIParent)
frame:SetSize(760, 96)
frame:SetFrameStrata("HIGH")
frame:SetClampedToScreen(true)
frame:EnableMouse(false) -- never block clicks while playing
frame:Hide()

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(frame)

local text = frame:CreateFontString(nil, "OVERLAY")
text:SetPoint("CENTER", frame, "CENTER", 0, 10)
text:SetJustifyH("CENTER")

-- Small line under the warning, only used by the settings preview to
-- flag background choices that can hurt gameplay (see BgImpact).
local impactText = frame:CreateFontString(nil, "OVERLAY")
impactText:SetPoint("CENTER", frame, "CENTER", 0, -34)
impactText:SetJustifyH("CENTER")
impactText:Hide()

local function ApplyBackground()
    local r = db and db.bgR or DEFAULTS.bgR
    local g = db and db.bgG or DEFAULTS.bgG
    local b = db and db.bgB or DEFAULTS.bgB
    local a = db and db.bgAlpha or DEFAULTS.bgAlpha
    bg:SetColorTexture(r, g, b, a)
end

-- Returns a locale key when the current background settings may hurt
-- gameplay, else nil. Thresholds: near-solid blocks the view behind
-- the warning; near-invisible leaves the text unreadable over bright
-- scenery; a bright color at real opacity flashes and washes out the
-- warning text itself.
local function BgImpact()
    local a = db and db.bgAlpha or DEFAULTS.bgAlpha
    local r = db and db.bgR or DEFAULTS.bgR
    local g = db and db.bgG or DEFAULTS.bgG
    local b = db and db.bgB or DEFAULTS.bgB
    if a >= 0.8 then return "settings.bgImpact.blocking" end
    if a <= 0.1 then return "settings.bgImpact.invisible" end
    local luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
    if luminance >= 0.65 and a >= 0.35 then
        return "settings.bgImpact.bright"
    end
    return nil
end

local lastImpactKey
local function RefreshBgPreview(announce)
    ApplyBackground()
    local impactKey = BgImpact()
    if impactKey then
        impactText:SetText(T(impactKey))
        impactText:SetTextColor(1, 0.85, 0.2)
        local fontPath = GameFontNormal and GameFontNormal:GetFont()
        if fontPath then impactText:SetFont(fontPath, 16, "OUTLINE") end
        impactText:Show()
        if announce and impactKey ~= lastImpactKey then
            print(PREFIX .. T(impactKey))
        end
    else
        impactText:Hide()
    end
    lastImpactKey = impactKey
end

-- Live preview while adjusting background settings: show the warning
-- frame (with the impact line when risky) without sound.
local function PreviewBackground()
    RefreshBgPreview(true)
    text:SetText(T("warnings.range"))
    text:SetTextColor(WARNINGS.range.r, WARNINGS.range.g, WARNINGS.range.b)
    ApplyFont()
    frame:SetAlpha(1)
    frame:Show()
    hideAt = GetTime() + 2.5
end

function ApplyFont()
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

local lastSoundAt = 0
local unlocked = false

local function ShowWarning(kind)
    local warning = WARNINGS[kind]
    if not warning then return end
    text:SetText(T(warning.key))
    text:SetTextColor(warning.r, warning.g, warning.b)
    impactText:Hide()
    ApplyBackground()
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
        RefreshBgPreview(false)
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
    if db.language == "zh" then db.language = "zhCN" end -- legacy value
    ns.db = db
    ApplyPosition()
    ApplyBackground()
    ApplyFont()
    -- Settings registration waits for PLAYER_LOGIN so SavedVariables
    -- (including the language override) are settled before labels
    -- are created.
    self:UnregisterEvent("ADDON_LOADED")
end

function events.PLAYER_LOGIN()
    RegisterSettings()
    UpdateMinimapButton()
    print(PREFIX .. T("messages.loaded"))
end

function events.UI_ERROR_MESSAGE(_self, messageType, message)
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
    local category, layout = Settings.RegisterVerticalLayoutCategory(
        T("settings.title"))
    settingsCategory = category

    -- Section / warning header rows. Guarded: if the initializer API
    -- is absent on this client, controls still register normally and
    -- the impact warning still shows in the live preview + chat.
    local function Header(textKey, shownPredicate)
        if not layout or not layout.AddInitializer
            or type(CreateSettingsListSectionHeaderInitializer) ~= "function" then
            return
        end
        local ok, initializer = pcall(
            CreateSettingsListSectionHeaderInitializer, T(textKey))
        if not ok or not initializer then return end
        if shownPredicate and initializer.AddShownPredicate then
            pcall(initializer.AddShownPredicate, initializer, shownPredicate)
        end
        pcall(layout.AddInitializer, layout, initializer)
    end

    local function Checkbox(key, onChanged)
        local setting = Settings.RegisterAddOnSetting(category,
            "RangeFacingAlert_" .. key, key, db,
            Settings.VarType.Boolean, T("settings." .. key .. ".label"),
            DEFAULTS[key])
        Settings.CreateCheckbox(category, setting,
            T("settings." .. key .. ".tooltip"))
        if onChanged and setting.SetValueChangedCallback then
            setting:SetValueChangedCallback(onChanged)
        end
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
                function(value)
                    if format == "%.0f%%" then value = value * 100 end
                    return string.format(format, value)
                end)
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

    -- Background transparency + color, with gameplay-impact warnings.
    -- The warning headers show only while the current values are in a
    -- risky range (re-evaluated when the panel redraws); the live
    -- preview under the sliders flags it immediately either way.
    Header("settings.bgHeader")
    Header("settings.bgImpact.blocking",
        function() return BgImpact() == "settings.bgImpact.blocking" end)
    Header("settings.bgImpact.invisible",
        function() return BgImpact() == "settings.bgImpact.invisible" end)
    Header("settings.bgImpact.bright",
        function() return BgImpact() == "settings.bgImpact.bright" end)
    Slider("bgAlpha", 0, 1, 0.05, "%.0f%%",
        function() PreviewBackground() end)
    Slider("bgR", 0, 1, 0.05, "%.0f%%",
        function() PreviewBackground() end)
    Slider("bgG", 0, 1, 0.05, "%.0f%%",
        function() PreviewBackground() end)
    Slider("bgB", 0, 1, 0.05, "%.0f%%",
        function() PreviewBackground() end)

    -- Native color picker button, when the client provides the
    -- button initializer + ColorPickerFrame. RGB sliders above remain
    -- the always-available path.
    if layout and layout.AddInitializer
        and type(CreateSettingsButtonInitializer) == "function"
        and ColorPickerFrame
        and ColorPickerFrame.SetupColorPickerAndShow then
        local function OpenColorPicker()
            local info = {
                r = db.bgR, g = db.bgG, b = db.bgB,
                opacity = db.bgAlpha, hasOpacity = true,
                swatchFunc = function()
                    local r, g, b = ColorPickerFrame:GetColorRGB()
                    db.bgR, db.bgG, db.bgB = r, g, b
                    if ColorPickerFrame.GetColorAlpha then
                        db.bgAlpha = ColorPickerFrame:GetColorAlpha()
                    end
                    PreviewBackground()
                end,
                cancelFunc = function(previous)
                    if previous then
                        db.bgR = previous.r or db.bgR
                        db.bgG = previous.g or db.bgG
                        db.bgB = previous.b or db.bgB
                        db.bgAlpha = previous.opacity or db.bgAlpha
                    end
                    PreviewBackground()
                end,
            }
            ColorPickerFrame:SetupColorPickerAndShow(info)
        end
        local ok, initializer = pcall(CreateSettingsButtonInitializer,
            T("settings.bgColor.label"), T("settings.bgColor.button"),
            OpenColorPicker, T("settings.bgColor.tooltip"), false)
        if ok and initializer then
            pcall(layout.AddInitializer, layout, initializer)
        end
    end

    Checkbox("showMinimapButton", function() UpdateMinimapButton() end)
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

function RangeFacingAlert_OnAddonCompartmentEnter(_addonName, menuButtonFrame)
    GameTooltip:SetOwner(menuButtonFrame or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText(T("settings.title"))
    GameTooltip:AddLine(T("compartment.tooltip"), 1, 1, 1)
    GameTooltip:Show()
end

function RangeFacingAlert_OnAddonCompartmentLeave()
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
    local angle = math.rad(db.minimapAngle or 200)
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
            "RangeFacingAlertMinimapButton", Minimap)
        button:SetSize(31, 31)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(8)
        button:RegisterForClicks("LeftButtonUp")
        button:RegisterForDrag("LeftButton")

        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", -2, 2)
        icon:SetTexture("Interface\\AddOns\\RangeFacingAlert\\icon")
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
        if libDBIcon and not libDBIcon:IsRegistered("RangeFacingAlert") then
            libDBIcon:Register("RangeFacingAlert", {
                type = "launcher",
                icon = "Interface\\AddOns\\RangeFacingAlert\\icon",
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


-- Slash commands ---------------------------------------------------------------

function PrintHelp()
    local function state(value)
        return T(value and "common.on" or "common.off")
    end
    print(PREFIX .. T("commands.title"))
    print("  /rfa                            - " .. T("commands.openSettings"))
    print("  /rfa test [range|facing|close]  - " .. T("commands.test"))
    print("  /rfa lang auto|en|zhCN|zhTW     - " .. T("commands.lang"))
    print("  /rfa minimap                    - "
        .. string.format(T("commands.minimap"),
            state(db.showMinimapButton)))
    print("  /rfa combat                     - "
        .. string.format(T("commands.combat"), state(db.onlyInCombat)))
    print("  /rfa unlock | lock              - " .. T("commands.unlock"))
    print("  /rfa size <24-72>               - "
        .. string.format(T("commands.size"), tostring(db.size)))
    print("  /rfa bg <0-100|RRGGBB>         - " .. T("commands.bg"))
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
        local lang = NormalizeLanguage(arg)
        if lang then
            db.language = lang
            ShowWarning("range")
        else
            print(PREFIX .. T("messages.langUsage"))
        end
    elseif cmd == "minimap" then
        db.showMinimapButton = not db.showMinimapButton
        UpdateMinimapButton()
        print(PREFIX .. string.format(T("messages.minimap"),
            T(db.showMinimapButton and "common.on" or "common.off")))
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
    elseif cmd == "bg" then
        local pct = tonumber(arg)
        local hex = string.match(arg or "", "^(%x%x)(%x%x)(%x%x)$")
        if hex then
            db.bgR = tonumber(string.sub(arg, 1, 2), 16) / 255
            db.bgG = tonumber(string.sub(arg, 3, 4), 16) / 255
            db.bgB = tonumber(string.sub(arg, 5, 6), 16) / 255
            PreviewBackground()
        elseif pct and pct >= 0 and pct <= 100 then
            db.bgAlpha = pct / 100
            PreviewBackground()
        else
            print(PREFIX .. T("messages.bgUsage"))
        end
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
        ApplyBackground()
        ApplyFont()
        print(PREFIX .. T("messages.reset"))
    else
        PrintHelp()
    end
end
