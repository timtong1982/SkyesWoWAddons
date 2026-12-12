local addonName, ns = ...

local PREFIX = "|cffd4a85a[" .. addonName .. "]|r "

local function IsSecret(value)
    if type(issecretvalue) == "function" then
        return issecretvalue(value)
    end
    return nil -- unknown: issecretvalue itself is missing
end

local function SecretText(value)
    local secret = IsSecret(value)
    if secret == nil then
        return "unknown (no issecretvalue)"
    elseif secret then
        return "SECRET"
    end
    return "plain"
end

local function Probe()
    print(PREFIX .. "probe:")

    if type(GetBuildInfo) == "function" then
        local version, build, buildDate, tocVersion = GetBuildInfo()
        print(PREFIX .. "version=" .. tostring(version)
            .. " build=" .. tostring(build)
            .. " date=" .. tostring(buildDate)
            .. " toc=" .. tostring(tocVersion))
    else
        print(PREFIX .. "GetBuildInfo missing")
    end

    print(PREFIX .. "locale=" .. tostring(GetLocale and GetLocale() or "n/a")
        .. " WOW_PROJECT_ID=" .. tostring(WOW_PROJECT_ID)
        .. " WOW_PROJECT_CAMELOT=" .. tostring(WOW_PROJECT_CAMELOT))

    -- Never print or compare the values themselves; only report secrecy.
    print(PREFIX .. "UnitHealth(player): " .. SecretText(UnitHealth("player")))
    print(PREFIX .. "UnitName(player): " .. SecretText(UnitName("player")))
    print(PREFIX .. "UnitExists(target): " .. SecretText(UnitExists("target")))

    local apis = {
        "C_Spell.GetSpellInfo",
        "C_Item.GetItemInfo",
        "C_AddOns.GetAddOnInfo",
        "C_UnitAuras.GetAuraDataByIndex",
        "GetSpellInfo (Classic global, expect missing)",
        "CombatLogGetCurrentEventInfo (expect missing/restricted)",
    }
    local globals = {
        C_Spell = C_Spell, C_Item = C_Item, C_AddOns = C_AddOns,
        C_UnitAuras = C_UnitAuras,
    }
    for _, label in ipairs(apis) do
        local nsName, fnName = label:match("^(C_%w+)%.(%w+)")
        local present
        if nsName then
            present = globals[nsName] ~= nil and type(globals[nsName][fnName]) == "function"
        else
            local globalName = label:match("^(%w+)")
            present = type(_G[globalName]) == "function"
        end
        print(PREFIX .. label .. ": " .. (present and "present" or "missing"))
    end
end

local frame = CreateFrame("Frame")

function frame:ADDON_LOADED(loaded)
    if loaded ~= addonName then return end
    SkyeWoWProbeDB = SkyeWoWProbeDB or {}
    ns.db = SkyeWoWProbeDB
    self:UnregisterEvent("ADDON_LOADED")
end

function frame.PLAYER_LOGIN()
    print(PREFIX .. "loaded. Type /skprobe for client diagnostics.")
end

frame:SetScript("OnEvent", function(self, event, ...)
    if self[event] then
        self[event](self, ...)
    end
end)

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")

SLASH_SKYEWOWPROBE1 = "/skprobe"
SlashCmdList["SKYEWOWPROBE"] = Probe
