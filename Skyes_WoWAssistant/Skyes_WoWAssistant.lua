local addonName, ns = ...

-- Skye's WoW Assistant (core)
-- Owns the shared shell for Skye's module addons
-- (Skyes_RangeFacingAlert, Skyes_TankAggroDisplay): one mascot minimap
-- button, one tabbed settings window (General + one tab per
-- registered module), the shared language setting, and /skye.
-- Modules declare ## Dependencies: Skyes_WoWAssistant, keep their own
-- SavedVariables and slash commands, and register a settings tab via
-- Skyes_WoWAssistant:RegisterModule{...}. No combat-log parsing, no
-- protected calls; display/remind only.
-- English, Simplified Chinese (zhCN) and Traditional Chinese
-- (zhTW, Taiwan) are bundled; UI follows the client locale.
-- See docs/localization.md in the repository.

local PREFIX = "|cffd4a85a[Skye]|r "

-- Core version, kept in sync with the .toc Version. Modules may
-- declare minCoreVersion in RegisterModule; the core warns at login
-- when a module needs a newer core than the one installed.
local CORE_VERSION = "1.4.0"

local function VersionLess(a, b)
    local function parts(v)
        local x, y, z = tostring(v):match("^(%d+)%.(%d+)%.(%d+)")
        return tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0
    end
    local ax, ay, az = parts(a)
    local bx, by, bz = parts(b)
    if ax ~= bx then return ax < bx end
    if ay ~= by then return ay < by end
    return az < bz
end

local DEFAULTS = {
    language = "auto", -- auto | en | zhCN | zhTW (drives all modules)
    showMinimapButton = true,
    minimapAngle = 200,
    modules = {}, -- module id -> enabled (nil = enabled)
}

local db
local modules = {} -- ordered list of module definitions
local modulesById = {}
local refreshers = {} -- settings widget refresh functions
local settingsFrame
local tabButtons = {}
local tabContents = {}
local activeTab = "general"
local UpdateMinimapButton -- forward declaration
local RegisterNativeSettings -- forward declaration

-- Localization ---------------------------------------------------------------
-- Core strings live in this addon's locales/*.json (generated Lua in
-- Locales/). The core language setting drives every module: modules
-- call Skyes_WoWAssistant.Translate(moduleNs, key).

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

local function Translate(ownerNs, key)
    local locales = ownerNs and ownerNs.Locales or {}
    local strings = locales[ResolveLocale()]
    return (strings and strings[key])
        or (ownerNs and ownerNs.EnStrings and ownerNs.EnStrings[key])
        or key
end

local function T(key)
    return Translate(ns, key)
end

-- Slash-command input is lowercased before it reaches us; normalize
-- back to the canonical saved values. Legacy "zh" means zhCN.
local function NormalizeLanguage(arg)
    if arg == "auto" or arg == "en" then return arg end
    if arg == "zh" or arg == "zhcn" then return "zhCN" end
    if arg == "zhtw" then return "zhTW" end
    return nil
end

local function RefreshSettings()
    for _, refresh in ipairs(refreshers) do
        refresh()
    end
end

local function SetLanguage(lang)
    if not db then return end
    db.language = lang
    RefreshSettings()
end

-- Module registry --------------------------------------------------------------

local function IsModuleEnabled(id)
    if not db or not db.modules then return true end
    return db.modules[id] ~= false
end

local function SetModuleEnabled(id, enabled)
    if not db then return end
    db.modules = db.modules or {}
    db.modules[id] = enabled and true or false
    local def = modulesById[id]
    if def and def.setEnabled then
        def.setEnabled(enabled)
    end
    RefreshSettings()
end

-- def = {
--   id = "rfa",                    -- stable id, also /skye <id>
--   title = function() ... end,    -- localized tab title
--   buildTab = function(parent, helpers) ... end,
--   setEnabled = function(on) ... end,   -- optional
--   isEnabled = function() ... end,      -- optional, own master switch
--   statusText = function() ... end,     -- optional, minimap tooltip
--   minCoreVersion = "1.1.0",            -- optional, oldest core OK
-- }
local function RegisterModule(def)
    if not def or not def.id or modulesById[def.id] then return end
    if def.minCoreVersion
        and VersionLess(CORE_VERSION, def.minCoreVersion) then
        def.incompatible = true
    end
    modules[#modules + 1] = def
    modulesById[def.id] = def
end

-- Settings widgets -------------------------------------------------------------
-- Custom widgets (no FrameXML templates): template availability on
-- Forever is unverified, plain frames/textures/fontstrings are not.
-- Helpers lay controls out top-down inside a tab's scroll child and
-- register a refresher so labels/values track language + slash edits.

local function SetFont(fontString, size)
    local fontPath = GameFontNormal and GameFontNormal:GetFont()
    if fontPath then
        fontString:SetFont(fontPath, size or 13, "")
    else
        fontString:SetFontObject(GameFontNormal)
    end
end

local function AddTooltip(frame, textFn)
    frame:SetScript("OnEnter", function(self)
        local text = textFn and textFn()
        if not text or text == "" then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
end

local function MakeHelpers(parent, ownerNs)
    local helpers = {}
    local y = -8
    local width = 540

    local function advance(height)
        local top = y
        y = y - height
        parent:SetHeight(-y + 12)
        return top
    end

    -- Section header. opts: key (locale key) or textFn.
    function helpers.Header(opts)
        local label = parent:CreateFontString(nil, "OVERLAY")
        label:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, advance(30) - 8)
        label:SetJustifyH("LEFT")
        SetFont(label, 15)
        label:SetTextColor(1, 0.82, 0.35)
        local function refresh()
            label:SetText(opts.textFn and opts.textFn()
                or Translate(ownerNs, opts.key))
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    -- Wrapped note line; hidden (empty) when textFn returns ""/nil,
    -- e.g. the RFA background gameplay-impact warning.
    function helpers.Note(opts)
        local label = parent:CreateFontString(nil, "OVERLAY")
        label:SetPoint("TOPLEFT", parent, "TOPLEFT", 4, advance(34))
        label:SetWidth(width - 8)
        label:SetJustifyH("LEFT")
        SetFont(label, 12)
        label:SetTextColor(1, 0.85, 0.2)
        local function refresh()
            local text = opts.textFn and opts.textFn()
                or Translate(ownerNs, opts.key)
            label:SetText(text or "")
            if text and text ~= "" then
                label:Show()
            else
                label:Hide()
            end
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
    end

    -- opts: key, tooltipKey, get(), set(value)
    function helpers.Checkbox(opts)
        local row = CreateFrame("Button", nil, parent)
        row:SetSize(width, 26)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, advance(28))
        local box = row:CreateTexture(nil, "ARTWORK")
        box:SetSize(18, 18)
        box:SetPoint("LEFT", row, "LEFT", 4, 0)
        box:SetColorTexture(0.12, 0.12, 0.12, 0.9)
        local check = row:CreateTexture(nil, "OVERLAY")
        check:SetSize(16, 16)
        check:SetPoint("CENTER", box, "CENTER", 0, 0)
        check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        local label = row:CreateFontString(nil, "OVERLAY")
        label:SetPoint("LEFT", box, "RIGHT", 8, 0)
        label:SetWidth(width - 40)
        label:SetJustifyH("LEFT")
        SetFont(label, 13)
        local function refresh()
            label:SetText(opts.textFn and opts.textFn()
                or Translate(ownerNs, opts.key))
            if opts.get() then
                check:Show()
            else
                check:Hide()
            end
        end
        row:SetScript("OnClick", function()
            opts.set(not opts.get())
            refresh()
        end)
        if opts.tooltipKey then
            AddTooltip(row, function()
                return Translate(ownerNs, opts.tooltipKey)
            end)
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
        return row
    end

    -- opts: key, tooltipKey, min, max, step, format, get(), set(value)
    function helpers.Slider(opts)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(width, 42)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, advance(44))
        local label = row:CreateFontString(nil, "OVERLAY")
        label:SetPoint("TOPLEFT", row, "TOPLEFT", 4, 0)
        label:SetJustifyH("LEFT")
        SetFont(label, 13)
        local valueText = row:CreateFontString(nil, "OVERLAY")
        valueText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, 0)
        valueText:SetJustifyH("RIGHT")
        SetFont(valueText, 13)
        valueText:SetTextColor(1, 0.82, 0.35)

        local track = CreateFrame("Button", nil, row)
        track:SetSize(width - 16, 14)
        track:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 8, 2)
        local trackBg = track:CreateTexture(nil, "BACKGROUND")
        trackBg:SetAllPoints(track)
        trackBg:SetColorTexture(0.12, 0.12, 0.12, 0.9)
        local thumb = track:CreateTexture(nil, "OVERLAY")
        thumb:SetSize(14, 14)
        thumb:SetColorTexture(0.85, 0.65, 0.3, 1)

        local function formatValue(value)
            if opts.format == "%.0f%%" then
                return string.format(opts.format, value * 100)
            end
            return string.format(opts.format or "%s", value)
        end

        local function refresh()
            label:SetText(Translate(ownerNs, opts.key))
            local value = opts.get()
            valueText:SetText(formatValue(value))
            local frac = (value - opts.min) / (opts.max - opts.min)
            if frac < 0 then frac = 0 end
            if frac > 1 then frac = 1 end
            thumb:ClearAllPoints()
            thumb:SetPoint("CENTER", track, "LEFT",
                frac * track:GetWidth(), 0)
        end

        local dragging = false
        local function setFromCursor()
            local scale = UIParent:GetEffectiveScale()
            local cursorX = GetCursorPosition() / scale
            local left = track:GetLeft()
            if not left then return end
            local frac = (cursorX - left) / track:GetWidth()
            if frac < 0 then frac = 0 end
            if frac > 1 then frac = 1 end
            local value = opts.min + frac * (opts.max - opts.min)
            if opts.step and opts.step > 0 then
                value = math.floor(value / opts.step + 0.5) * opts.step
            end
            if value < opts.min then value = opts.min end
            if value > opts.max then value = opts.max end
            opts.set(value)
            refresh()
        end
        track:SetScript("OnMouseDown", function()
            dragging = true
            setFromCursor()
        end)
        track:SetScript("OnMouseUp", function()
            dragging = false
        end)
        track:SetScript("OnUpdate", function()
            if not dragging then return end
            if IsMouseButtonDown
                and not IsMouseButtonDown("LeftButton") then
                dragging = false
                return
            end
            setFromCursor()
        end)
        if opts.tooltipKey then
            AddTooltip(row, function()
                return Translate(ownerNs, opts.tooltipKey)
            end)
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
        return row
    end

    -- opts: key (label), buttonKey (button text) or buttonTextFn,
    -- tooltipKey, onClick(), primary (accent gold, stands out)
    function helpers.Button(opts)
        local row = CreateFrame("Frame", nil, parent)
        row:SetSize(width, 30)
        row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, advance(34))
        local label = row:CreateFontString(nil, "OVERLAY")
        label:SetPoint("LEFT", row, "LEFT", 4, 0)
        label:SetWidth(300)
        label:SetJustifyH("LEFT")
        SetFont(label, 13)
        local button = CreateFrame("Button", nil, row)
        button:SetSize(opts.primary and 230 or 190,
            opts.primary and 28 or 24)
        button:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        local bgTex = button:CreateTexture(nil, "BACKGROUND")
        bgTex:SetAllPoints(button)
        if opts.primary then
            bgTex:SetColorTexture(0.72, 0.53, 0.10, 1)
        else
            bgTex:SetColorTexture(0.2, 0.16, 0.1, 0.95)
        end
        local buttonText = button:CreateFontString(nil, "OVERLAY")
        buttonText:SetPoint("CENTER", button, "CENTER", 0, 0)
        SetFont(buttonText, opts.primary and 14 or 13)
        if opts.primary then
            buttonText:SetTextColor(0.08, 0.06, 0.02)
        end
        local function refresh()
            label:SetText(Translate(ownerNs, opts.key))
            buttonText:SetText(opts.buttonTextFn and opts.buttonTextFn()
                or Translate(ownerNs, opts.buttonKey))
        end
        button:SetScript("OnClick", function()
            opts.onClick()
            RefreshSettings()
        end)
        if opts.tooltipKey then
            AddTooltip(button, function()
                return Translate(ownerNs, opts.tooltipKey)
            end)
        end
        refreshers[#refreshers + 1] = refresh
        refresh()
        return row
    end

    return helpers
end

-- Tabbed settings window ---------------------------------------------------------

-- Known modules, so a core-only install can still tell the user
-- what exists and where to get it. Addons cannot open links, so
-- the download button shows copyable text instead.
local KNOWN_MODULES = {
    { id = "rfa", nameKey = "settings.knownRfa",
        folder = "Skyes_RangeFacingAlert" },
    { id = "tad", nameKey = "settings.knownTad",
        folder = "Skyes_TankAggroDisplay" },
    { id = "deathlog", nameKey = "settings.knownDeathlog",
        folder = "Skyes_DeathLog" },
    { id = "cityplates", nameKey = "settings.knownCityplates",
        folder = "Skyes_CityPlates" },
}

local function MissingModules()
    local missing = {}
    for _, known in ipairs(KNOWN_MODULES) do
        if not modulesById[known.id] then
            missing[#missing + 1] = known
        end
    end
    return missing
end

local linksFrame
local function ShowLinks(kind)
    if not linksFrame then
        linksFrame = CreateFrame("Frame", "Skyes_WoWAssistantLinksFrame",
            UIParent)
        linksFrame:SetSize(600, 170)
        linksFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        -- Same strata as the settings window is not enough: a
        -- fresh frame's level sits under the settings window's
        -- children (scroll frame, tab contents), so its backdrop
        -- and title rendered behind the panel and only the
        -- EditBox text showed through. Pin a level well above
        -- the settings window and everything inside it.
        linksFrame:SetFrameStrata("DIALOG")
        linksFrame:SetFrameLevel(200)
        linksFrame:SetClampedToScreen(true)
        linksFrame:SetMovable(true)
        linksFrame:EnableMouse(true)
        linksFrame:RegisterForDrag("LeftButton")
        linksFrame:SetScript("OnDragStart", function(self)
            self:StartMoving()
        end)
        linksFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
        end)
        if UISpecialFrames then
            UISpecialFrames[#UISpecialFrames + 1] = linksFrame:GetName()
        end
        -- Solid backdrop + gold edge, same look as the settings
        -- window, fully opaque so nothing shows through.
        local bg = linksFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(linksFrame)
        bg:SetColorTexture(0.07, 0.06, 0.05, 1)
        local function edge(p1, p2, w, h)
            local tex = linksFrame:CreateTexture(nil, "BORDER")
            tex:SetPoint(p1, linksFrame, p1, 0, 0)
            tex:SetPoint(p2, linksFrame, p2, 0, 0)
            tex:SetSize(w, h)
            tex:SetColorTexture(0.72, 0.53, 0.10, 0.9)
        end
        edge("TOPLEFT", "TOPRIGHT", 0, 1)
        edge("BOTTOMLEFT", "BOTTOMRIGHT", 0, 1)
        edge("TOPLEFT", "BOTTOMLEFT", 1, 0)
        edge("TOPRIGHT", "BOTTOMRIGHT", 1, 0)
        linksFrame.title = linksFrame:CreateFontString(nil, "OVERLAY")
        linksFrame.title:SetPoint("TOPLEFT", linksFrame, "TOPLEFT",
            16, -14)
        linksFrame.title:SetWidth(568)
        linksFrame.title:SetJustifyH("LEFT")
        SetFont(linksFrame.title, 15)
        linksFrame.title:SetTextColor(1, 0.82, 0.35)
        -- Inset box behind the EditBox so the copyable text
        -- reads as one block.
        local editBg = linksFrame:CreateTexture(nil, "ARTWORK")
        editBg:SetPoint("TOPLEFT", linksFrame, "TOPLEFT", 14, -42)
        editBg:SetPoint("BOTTOMRIGHT", linksFrame, "BOTTOMRIGHT",
            -14, 50)
        editBg:SetColorTexture(0.12, 0.12, 0.12, 1)
        local edit = CreateFrame("EditBox", nil, linksFrame)
        edit:SetPoint("TOPLEFT", linksFrame, "TOPLEFT", 20, -48)
        edit:SetPoint("BOTTOMRIGHT", linksFrame, "BOTTOMRIGHT",
            -20, 56)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetMaxLetters(0)
        SetFont(edit, 12)
        edit:SetTextColor(0.92, 0.9, 0.86)
        edit:SetJustifyH("LEFT")
        edit:SetJustifyV("TOP")
        linksFrame.edit = edit
        local close = CreateFrame("Button", nil, linksFrame)
        close:SetSize(96, 28)
        close:SetPoint("BOTTOMRIGHT", linksFrame, "BOTTOMRIGHT",
            -16, 12)
        local closeBg = close:CreateTexture(nil, "BACKGROUND")
        closeBg:SetAllPoints(close)
        closeBg:SetColorTexture(0.2, 0.16, 0.1, 0.95)
        close.text = close:CreateFontString(nil, "OVERLAY")
        close.text:SetPoint("CENTER", close, "CENTER", 0, 0)
        SetFont(close.text, 13)
        close:SetScript("OnClick", function() linksFrame:Hide() end)
        linksFrame.closeButton = close
    end
    -- Plain informational project links only: no ads, no
    -- donation solicitation. Addons cannot open URLs, so each
    -- link is shown as copyable text, one button per site so
    -- the copied text is a single clean URL.
    local lines
    if kind == "github" then
        lines = {
            "https://github.com/timtong1982/SkyesWoWAddons",
        }
    else
        lines = {
            "https://www.curseforge.com/wow/addons/"
                .. "skyes-wow-assistant",
        }
    end
    local missing = MissingModules()
    if #missing > 0 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = T("settings.getModulesHeader") .. ":"
        for _, known in ipairs(missing) do
            lines[#lines + 1] = T(known.nameKey) .. " ("
                .. known.folder .. ")"
        end
        if kind == "github" then
            lines[#lines + 1] = "GitHub releases: "
                .. "https://github.com/timtong1982/"
                .. "SkyesWoWAddons/releases"
        else
            lines[#lines + 1] =
                "CurseForge: search the module name above"
        end
    end
    linksFrame.title:SetText(T(kind == "github"
        and "settings.githubLink.title"
        or "settings.curseforgeLink.title"))
    linksFrame.closeButton.text:SetText(T("settings.close"))
    linksFrame.edit:SetText(table.concat(lines, "\n"))
    -- Height fits the content: title (42) + one 16px row per
    -- line (the long URL line may wrap once, allow 2 extra
    -- rows) + Close row (50). 1 URL line = 156px minimum;
    -- all 4 modules missing (8 lines) = 252px.
    local height = 42 + (#lines + 2) * 16 + 50
    if height < 156 then height = 156 end
    if height > 340 then height = 340 end
    linksFrame:SetSize(600, height)
    -- Always recenter on the settings window (it may have been
    -- dragged, and this frame may have been dragged too).
    linksFrame:ClearAllPoints()
    if settingsFrame then
        linksFrame:SetPoint("CENTER", settingsFrame, "CENTER", 0, 0)
    else
        linksFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    linksFrame:SetFrameLevel(200)
    linksFrame:Show()
    linksFrame:Raise()
    linksFrame.edit:SetFocus()
    linksFrame.edit:HighlightText()
end

local function BuildGeneralTab(parent)
    local helpers = MakeHelpers(parent, ns)
    local languages = { "auto", "en", "zhCN", "zhTW" }
    helpers.Button({
        key = "settings.language.label",
        tooltipKey = "settings.language.tooltip",
        buttonTextFn = function()
            return T("settings.language." .. (db and db.language or "auto"))
        end,
        onClick = function()
            local current = db and db.language or "auto"
            local index = 1
            for i, lang in ipairs(languages) do
                if lang == current then index = i end
            end
            SetLanguage(languages[index % #languages + 1])
        end,
    })
    helpers.Checkbox({
        key = "settings.showMinimapButton.label",
        tooltipKey = "settings.showMinimapButton.tooltip",
        get = function()
            return not db or db.showMinimapButton ~= false
        end,
        set = function(value)
            if db then db.showMinimapButton = value end
            UpdateMinimapButton()
        end,
    })
    helpers.Header({ key = "settings.modulesHeader" })
    if #modules == 0 then
        helpers.Note({ key = "settings.noModules" })
    end
    for _, def in ipairs(modules) do
        local moduleDef = def
        helpers.Checkbox({
            textFn = function() return moduleDef.title() end,
            tooltipKey = "settings.moduleEnabled.tooltip",
            get = function() return IsModuleEnabled(moduleDef.id) end,
            set = function(value)
                SetModuleEnabled(moduleDef.id, value)
            end,
        })
    end
    local missing = MissingModules()
    if #missing > 0 then
        helpers.Header({ key = "settings.getModulesHeader" })
        for _, known in ipairs(missing) do
            local knownModule = known
            helpers.Note({
                textFn = function()
                    return string.format(
                        T("settings.moduleNotInstalled"),
                        T(knownModule.nameKey) .. " ("
                            .. knownModule.folder .. ")")
                end,
            })
        end
        helpers.Note({ key = "settings.getModulesNote" })
    end
    helpers.Header({ key = "settings.linksHeader" })
    helpers.Note({ key = "settings.linksNote" })
    helpers.Button({
        key = "settings.curseforgeLink.label",
        buttonKey = "settings.curseforgeLink.button",
        tooltipKey = "settings.curseforgeLink.tooltip",
        onClick = function() ShowLinks("curseforge") end,
    })
    helpers.Button({
        key = "settings.githubLink.label",
        buttonKey = "settings.githubLink.button",
        tooltipKey = "settings.githubLink.tooltip",
        onClick = function() ShowLinks("github") end,
    })
end

local function SelectTab(id)
    activeTab = id
    for tabId, content in pairs(tabContents) do
        if tabId == id then
            content:Show()
        else
            content:Hide()
        end
    end
    for tabId, button in pairs(tabButtons) do
        if button.bgTex then
            if tabId == id then
                button.bgTex:SetColorTexture(0.35, 0.26, 0.12, 1)
            else
                button.bgTex:SetColorTexture(0.14, 0.12, 0.1, 0.95)
            end
        end
    end
end

local function BuildSettingsFrame()
    local frame = CreateFrame("Frame", "Skyes_WoWAssistantSettingsFrame",
        UIParent)
    frame:SetSize(600, 560)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
    end)
    if UISpecialFrames then
        UISpecialFrames[#UISpecialFrames + 1] = frame:GetName()
    end

    local bgTex = frame:CreateTexture(nil, "BACKGROUND")
    bgTex:SetAllPoints(frame)
    bgTex:SetColorTexture(0.05, 0.045, 0.04, 0.96)
    local border = frame:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    border:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -1, 1)
    border:SetColorTexture(0.55, 0.42, 0.2, 0.35)

    local mascot = frame:CreateTexture(nil, "ARTWORK")
    mascot:SetSize(40, 40)
    mascot:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -10)
    mascot:SetTexture("Interface\\AddOns\\Skyes_WoWAssistant\\icon")

    local title = frame:CreateFontString(nil, "OVERLAY")
    title:SetPoint("LEFT", mascot, "RIGHT", 10, 0)
    title:SetJustifyH("LEFT")
    SetFont(title, 18)
    title:SetTextColor(1, 0.82, 0.35)
    refreshers[#refreshers + 1] = function()
        title:SetText(T("settings.title"))
    end
    title:SetText(T("settings.title"))

    local close = CreateFrame("Button", nil, frame)
    close:SetSize(28, 28)
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -10)
    local closeText = close:CreateFontString(nil, "OVERLAY")
    closeText:SetPoint("CENTER", close, "CENTER", 0, 0)
    SetFont(closeText, 16)
    closeText:SetText("X")
    close:SetScript("OnClick", function()
        frame:Hide()
    end)

    -- Tabs: General first, then one per registered module.
    local tabs = { { id = "general", titleFn = function()
        return T("settings.general")
    end } }
    for _, def in ipairs(modules) do
        tabs[#tabs + 1] = { id = def.id, titleFn = def.title, def = def }
    end
    local tabWidth = (600 - 28) / #tabs
    for i, tab in ipairs(tabs) do
        local button = CreateFrame("Button", nil, frame)
        button:SetSize(tabWidth - 4, 30)
        button:SetPoint("TOPLEFT", frame, "TOPLEFT",
            14 + (i - 1) * tabWidth, -58)
        local tabBg = button:CreateTexture(nil, "BACKGROUND")
        tabBg:SetAllPoints(button)
        tabBg:SetColorTexture(0.14, 0.12, 0.1, 0.95)
        button.bgTex = tabBg
        local tabText = button:CreateFontString(nil, "OVERLAY")
        tabText:SetPoint("CENTER", button, "CENTER", 0, 0)
        tabText:SetWidth(tabWidth - 12)
        SetFont(tabText, 13)
        local tabId = tab.id
        button:SetScript("OnClick", function()
            SelectTab(tabId)
        end)
        tabButtons[tab.id] = button
        local titleFn = tab.titleFn
        refreshers[#refreshers + 1] = function()
            tabText:SetText(titleFn())
        end
        tabText:SetText(titleFn())

        local scroll = CreateFrame("ScrollFrame", nil, frame)
        scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -96)
        scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 14)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local maxScroll = self:GetVerticalScrollRange() or 0
            local value = (self:GetVerticalScroll() or 0) - delta * 36
            if value < 0 then value = 0 end
            if value > maxScroll then value = maxScroll end
            self:SetVerticalScroll(value)
        end)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetSize(560, 420)
        scroll:SetScrollChild(child)
        tabContents[tab.id] = scroll

        if tab.def and tab.def.buildTab then
            local ok, err = pcall(tab.def.buildTab, child,
                MakeHelpers(child, tab.def.ns or ns))
            if not ok and db then
                print(PREFIX .. string.format(
                    T("messages.settingsFailed"), tostring(err)))
            end
        elseif tab.id == "general" then
            BuildGeneralTab(child)
        end
    end

    frame:Hide()
    return frame
end

local function OpenSettings(tabId)
    if not settingsFrame then
        settingsFrame = BuildSettingsFrame()
    end
    if tabId and tabContents[tabId] then
        SelectTab(tabId)
    else
        SelectTab(activeTab)
    end
    RefreshSettings()
    settingsFrame:Show()
end

local function CloseSettings()
    if settingsFrame then
        settingsFrame:Hide()
    end
end

-- Minimap button ---------------------------------------------------------------
-- One named mascot button for core + all modules. Named frame:
-- minimap-button collectors (Pig, MBB, ...) find buttons by name.
-- No LibDBIcon registration: collectors already collect the named
-- button; registering would create a duplicate in their panel.
local minimapButton
local minimapDragging = false
local minimapDragMoved = false

local function PositionMinimapButton()
    if not minimapButton or not Minimap then return end
    local angle = math.rad(db and db.minimapAngle or 200)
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
        local button = CreateFrame("Button",
            "Skyes_WoWAssistantMinimapButton", Minimap)
        button:SetSize(31, 31)
        button:SetFrameStrata("MEDIUM")
        button:SetFrameLevel(8)
        button:RegisterForClicks("LeftButtonUp")
        button:RegisterForDrag("LeftButton")

        local icon = button:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 2, -2)
        icon:SetPoint("BOTTOMRIGHT", -2, 2)
        icon:SetTexture("Interface\\AddOns\\Skyes_WoWAssistant\\icon")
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
            for _, def in ipairs(modules) do
                local status = def.statusText and def.statusText()
                if status then
                    GameTooltip:AddLine(status, 0.85, 0.85, 0.85, true)
                end
            end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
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
    end
    PositionMinimapButton()
    minimapButton:Show()
end

local function SetMinimapShown(shown)
    if not db then return end
    db.showMinimapButton = shown and true or false
    UpdateMinimapButton()
    RefreshSettings()
end

-- Native Settings category (Esc > Options > AddOns): one entry whose
-- button opens the tabbed window, when the client provides the
-- button initializer. Guarded; /skye and the minimap button are the
-- always-available paths.
RegisterNativeSettings = function()
    if not Settings or not Settings.RegisterVerticalLayoutCategory
        or not Settings.RegisterAddOnSetting then
        return
    end
    local ok, err = pcall(function()
        local category, layout = Settings.RegisterVerticalLayoutCategory(
            T("settings.title"))
        local setting = Settings.RegisterAddOnSetting(category,
            "Skyes_WoWAssistant_showMinimapButton", "showMinimapButton",
            db, Settings.VarType.Boolean,
            T("settings.showMinimapButton.label"),
            DEFAULTS.showMinimapButton)
        Settings.CreateCheckbox(category, setting,
            T("settings.showMinimapButton.tooltip"))
        if setting.SetValueChangedCallback then
            setting:SetValueChangedCallback(function()
                UpdateMinimapButton()
                RefreshSettings()
            end)
        end
        if layout and layout.AddInitializer
            and type(CreateSettingsButtonInitializer) == "function" then
            local initOk, initializer = pcall(
                CreateSettingsButtonInitializer,
                T("settings.openButton.label"),
                T("settings.openButton.button"),
                function() OpenSettings() end,
                T("settings.openButton.tooltip"), false)
            if initOk and initializer then
                pcall(layout.AddInitializer, layout, initializer)
            end
        end
        Settings.RegisterAddOnCategory(category)
    end)
    if not ok and db then
        print(PREFIX .. string.format(
            T("messages.settingsFailed"), tostring(err)))
    end
end

-- Addon Compartment entry; names must be global and match the TOC.
function Skyes_WoWAssistant_OnAddonCompartmentClick()
    OpenSettings()
end

function Skyes_WoWAssistant_OnAddonCompartmentEnter(_name, menuButtonFrame)
    GameTooltip:SetOwner(menuButtonFrame or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText(T("settings.title"))
    GameTooltip:AddLine(T("compartment.tooltip"), 1, 1, 1, true)
    GameTooltip:Show()
end

function Skyes_WoWAssistant_OnAddonCompartmentLeave()
    GameTooltip:Hide()
end

-- Public API for modules ---------------------------------------------------------

Skyes_WoWAssistant = {
    version = CORE_VERSION,
    RegisterModule = function(_, def) RegisterModule(def) end,
    OpenSettings = function(_, tabId) OpenSettings(tabId) end,
    CloseSettings = function() CloseSettings() end,
    Translate = function(_, ownerNs, key)
        return Translate(ownerNs, key)
    end,
    NormalizeLanguage = function(_, arg)
        return NormalizeLanguage(arg)
    end,
    SetLanguage = function(_, lang) SetLanguage(lang) end,
    GetLanguage = function()
        return db and db.language or "auto"
    end,
    IsModuleEnabled = function(_, id) return IsModuleEnabled(id) end,
    SetModuleEnabled = function(_, id, enabled)
        SetModuleEnabled(id, enabled)
    end,
    SetMinimapShown = function(_, shown) SetMinimapShown(shown) end,
    IsMinimapShown = function()
        return not db or db.showMinimapButton ~= false
    end,
    RefreshSettings = function() RefreshSettings() end,
}

-- Events -------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        Skyes_WoWAssistantDB = Skyes_WoWAssistantDB or {}
        db = Skyes_WoWAssistantDB
        for key, value in pairs(DEFAULTS) do
            if db[key] == nil then db[key] = value end
        end
        if db.language == "zh" then db.language = "zhCN" end
        db.modules = db.modules or {}
        ns.db = db
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        RegisterNativeSettings()
        UpdateMinimapButton()
        print(PREFIX .. T("messages.loaded"))
        for _, def in ipairs(modules) do
            if def.incompatible then
                print(PREFIX .. string.format(
                    T("messages.moduleNeedsCore"),
                    def.title and def.title() or def.id,
                    def.minCoreVersion, CORE_VERSION))
            end
        end
    end
end)

-- Slash commands -------------------------------------------------------------------

local function PrintHelp()
    print(PREFIX .. T("commands.title"))
    print("  /skye                    - " .. T("commands.openSettings"))
    for _, def in ipairs(modules) do
        print("  /skye " .. def.id .. "                - "
            .. T("commands.module") .. " (" .. def.title() .. ")")
    end
    print("  /skye lang auto|en|zhCN|zhTW - " .. T("commands.lang"))
    print("  /skye minimap            - " .. string.format(
        T("commands.minimap"),
        T(db and db.showMinimapButton ~= false
            and "common.on" or "common.off")))
    print("  /skye help               - " .. T("commands.help"))
end

SLASH_SKYEWOWASSISTANT1 = "/skye"
SlashCmdList["SKYEWOWASSISTANT"] = function(input)
    local cmd, arg = string.match(
        string.lower(input or ""), "^%s*(%S*)%s*(%S*)")
    if cmd == "" or cmd == "config" or cmd == "settings"
        or cmd == "options" or cmd == "general" then
        OpenSettings("general")
    elseif modulesById[cmd] then
        OpenSettings(cmd)
    elseif cmd == "help" then
        PrintHelp()
    elseif cmd == "lang" then
        local lang = NormalizeLanguage(arg)
        if lang then
            SetLanguage(lang)
            print(PREFIX .. string.format(T("messages.language"), lang))
        else
            print(PREFIX .. T("messages.langUsage"))
        end
    elseif cmd == "minimap" then
        SetMinimapShown(not (db and db.showMinimapButton ~= false))
        print(PREFIX .. string.format(T("messages.minimap"),
            T(db.showMinimapButton and "common.on" or "common.off")))
    else
        print(PREFIX .. string.format(T("messages.unknownModule"), cmd))
        PrintHelp()
    end
end
