-- DeathLog (module of Skyes_WoWAssistant core)
-- Settings tab, minimap button and language live in the core;
-- this module keeps its SavedVariables, /deathlog and death logic.
--
-- Two ledgers:
--   1. Field PvP deaths: who killed you, when, where, player info.
--   2. Group runs (5-man/raid): every run is recorded, even clean
--      ones. When you are not the healer and die, the death is
--      logged with the healer on duty and tagged countable/excused
--      as healer evidence. Any party member's death snapshots the
--      whole team (class/race/level/role/hp/mana, event-driven, no
--      polling) with healer/tank/DPS analysis hints. Per-healer
--      stats suggest Caution; Avoid
--      is only ever the player's manual mark. A private heads-up
--      toast warns when a flagged healer joins the group.
--
-- Forever constraints (see design doc): addons cannot read the
-- combat log and many combat values are secret. The killer comes
-- from Blizzard's own Death Recap (C_DeathRecap) read after death;
-- context (place, roster, roles, healer state, boss) is snapshotted
-- at PLAYER_DEAD. Every API read is secret-guarded and degrades to
-- "unknown" -- never compare/print a secret, never circumvent one
-- (no chat hooks, no side channels). Display/record only: this
-- module never casts, targets, kicks, declines or leaves for you,
-- announces nothing to other players, and sends no addon messages.
-- Records are private, in SavedVariables, flushed by the client on
-- /reload, logout or exit (Sync button forces that out of combat).
-- English, Simplified Chinese (zhCN) and Traditional Chinese
-- (zhTW, Taiwan) are bundled; UI follows the shared core language.

local addonName, ns = ...

local PREFIX = "|cff66ccffDeathLog|r: "
local MODULE_ID = "deathlog"

local defaults = {
    enabled = true,
    pvpEnabled = true,          -- log field PvP deaths
    groupEnabled = true,        -- log 5-man/raid runs + deaths
    partySnapshots = true,      -- snapshot team on any party death
    chatLine = true,            -- private chat line on death/warning
    toast = true,               -- heads-up toast for flagged healers
    recordBattlegrounds = false, -- BG/arena PvP deaths (off = field)
    recordWhenHealer = false,   -- log runs where I am the healer
    ratingPrompt = true,        -- rate-the-healer prompt after a run
    maxRecords = 500,           -- per ledger, oldest pruned
    lastTab = "healers",
}

local db
local coreEnabled = true -- core General-tab module toggle
local debugOn = false    -- session only, /deathlog debug

-- Session state (never saved directly; run records live in db.runs).
local hostileCache = {}  -- guid -> player info seen before death
local cacheByName = {}   -- lower(name) -> guid
local currentRun = nil   -- run record table inside db.runs
local currentBoss = nil  -- encounter name while a boss fight runs
local manualHealer = nil -- { guid, name } for role-NONE groups
local deadState = {}     -- party/raid token -> was dead (transitions)
local vitalsCache = {}   -- token -> last readable { hpPct, manaPct }
local encounterStartedEpoch = nil
local warnedHealers = {} -- healer key -> tier warned this session
local lastRecapSignature = nil
local deathSeq = 0
local lastHeadsUpCheck = 0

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
    if arg == "auto" or arg == "en" then return arg end
    if arg == "zh" or arg == "zhcn" then return "zhCN" end
    if arg == "zhtw" then return "zhTW" end
    return nil
end

local function Enabled()
    return db and db.enabled and coreEnabled
end

local function Print(msg)
    print(PREFIX .. msg)
end

local function ChatLine(msg)
    if db and db.chatLine then
        Print(msg)
    end
end

-- Secret-value safety --------------------------------------------------------
-- Readable check: never compare, concatenate, print or use as a
-- table key anything that fails this. Same pattern as the other
-- modules.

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

-- Call fn(...) in pcall; return first result if readable, else nil.
local function Safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if not ok or not Readable(a) then return nil end
    return a
end

local function SafeString(v)
    if Readable(v) and type(v) == "string" and v ~= "" then
        return v
    end
    return nil
end

local function SafeNumber(v)
    if Readable(v) and type(v) == "number" then
        return v
    end
    return nil
end

-- true / false / nil(unknown) for API answers that may be secret.
local function SafeBool(v)
    if not Readable(v) then return nil end
    return v and true or false
end

local function NowEpoch()
    local t = Safe(GetServerTime)
    if t then return math.floor(t) end
    return 0
end

local function FormatDate(epoch)
    if not epoch or epoch <= 0 then return T("common.unknown") end
    local ok, text = pcall(date, "%Y-%m-%d %H:%M", epoch)
    if ok and type(text) == "string" then return text end
    return tostring(epoch)
end

local function FormatDuration(seconds)
    seconds = math.floor(seconds or 0)
    if seconds < 60 then
        return string.format(T("ui.seconds"), seconds)
    end
    return string.format(T("ui.minutes"), math.floor(seconds / 60))
end

local function CharacterKey()
    local name = SafeString(Safe(UnitName, "player"))
    local realm = SafeString(Safe(GetRealmName))
    if name and realm then return name .. "-" .. realm end
    return name or T("common.unknown")
end

-- Unit info ------------------------------------------------------------------
-- One guarded snapshot of a unit token. Any field may be nil when
-- the client hides it; callers must not assume presence.

local function UnitInfo(unit)
    if not unit then return nil end
    local exists = SafeBool(Safe(UnitExists, unit))
    if exists ~= true then return nil end
    local info = { token = unit }
    info.name = SafeString(Safe(UnitName, unit))
    info.guid = SafeString(Safe(UnitGUID, unit))
    info.isPlayer = SafeBool(Safe(UnitIsPlayer, unit))
    info.canAttack = SafeBool(Safe(UnitCanAttack, "player", unit))
    info.faction = SafeString(Safe(UnitFactionGroup, unit))
    local level = SafeNumber(Safe(UnitLevel, unit))
    if level and level > 0 then info.level = level end
    if type(UnitClass) == "function" then
        local ok, className, classFile = pcall(UnitClass, unit)
        if ok then
            info.class = SafeString(className)
            info.classFile = SafeString(classFile)
        end
    end
    if type(UnitRace) == "function" then
        local ok, raceName = pcall(UnitRace, unit)
        if ok then info.race = SafeString(raceName) end
    end
    if type(GetGuildInfo) == "function" then
        local ok, guildName = pcall(GetGuildInfo, unit)
        if ok then info.guild = SafeString(guildName) end
    end
    if type(UnitGroupRolesAssigned) == "function" then
        local role = SafeString(Safe(UnitGroupRolesAssigned, unit))
        if role then info.role = role end
    end
    return info
end

-- Player's own guild right now, guarded; nil when guildless/hidden.
local function MyGuild()
    if type(GetGuildInfo) ~= "function" then return nil end
    local ok, guildName = pcall(GetGuildInfo, "player")
    if not ok then return nil end
    return SafeString(guildName)
end

-- True only for another member sharing the player's guild at
-- snapshot time; self and unknown guilds never get the mark.
local function SameGuild(guild, isSelf, myGuild)
    if isSelf or not guild then return nil end
    myGuild = myGuild or MyGuild()
    if myGuild and guild == myGuild then return true end
    return nil
end

-- Stable identity key for a player: GUID when known, else name.
local function PlayerKey(guid, name)
    if guid then return guid end
    if name then return "name:" .. name:lower() end
    return nil
end

local function InfoKey(info)
    if not info then return nil end
    return PlayerKey(info.guid, info.name)
end

-- Hostile-player cache: recap only gives killer name/GUID, so class/
-- race/level/guild/faction are captured from nameplate/target/focus/
-- mouseover units while they are visible, before any death.
local function CacheHostile(unit)
    if not Enabled() or not db.pvpEnabled then return end
    local info = UnitInfo(unit)
    if not info or not info.name then return end
    if info.isPlayer ~= true or info.canAttack ~= true then return end
    info.lastSeen = NowEpoch()
    info.token = nil
    local key = InfoKey(info)
    if not key then return end
    hostileCache[key] = info
    cacheByName[info.name:lower()] = key
    -- Bound the cache; drop the stalest entries past ~300 players.
    local count = 0
    for _ in pairs(hostileCache) do count = count + 1 end
    if count > 300 then
        local oldestKey, oldestSeen = nil, nil
        for k, v in pairs(hostileCache) do
            if not oldestSeen or (v.lastSeen or 0) < oldestSeen then
                oldestKey, oldestSeen = k, v.lastSeen or 0
            end
        end
        if oldestKey then hostileCache[oldestKey] = nil end
    end
end

local function CachedPlayer(guid, name)
    if guid and hostileCache[guid] then
        return hostileCache[guid]
    end
    if name then
        local key = cacheByName[name:lower()]
        if key then return hostileCache[key] end
    end
    return nil
end

-- Group roster ---------------------------------------------------------------

local function GroupTokens()
    local tokens = { "player" }
    local inRaid = SafeBool(Safe(IsInRaid))
    local count = SafeNumber(Safe(GetNumGroupMembers)) or 0
    if inRaid then
        for i = 1, math.min(count, 40) do
            tokens[#tokens + 1] = "raid" .. i
        end
    elseif count > 1 then
        for i = 1, math.min(count - 1, 4) do
            tokens[#tokens + 1] = "party" .. i
        end
    end
    return tokens
end

local function IsSelfToken(token)
    return token == "player"
        or SafeBool(Safe(UnitIsUnit, token, "player")) == true
end

local function RosterSnapshot()
    local roster = {}
    local myGuild = MyGuild()
    for _, token in ipairs(GroupTokens()) do
        local info = nil
        if token == "player" or not IsSelfToken(token) then
            info = UnitInfo(token)
        end
        if info and info.name then
            local isSelf = token == "player"
            roster[#roster + 1] = {
                name = info.name,
                guid = info.guid,
                class = info.class,
                classFile = info.classFile,
                race = info.race,
                level = info.level,
                role = info.role or "NONE",
                guild = info.guild,
                sameGuild = SameGuild(info.guild, isSelf, myGuild),
            }
        end
    end
    return roster
end

local function MyRole()
    local role = SafeString(Safe(UnitGroupRolesAssigned, "player"))
    return role or "NONE"
end

-- Find the healer: manual mark first (role-NONE groups), then the
-- assigned HEALER role. Returns info table or nil.
local function FindHealer()
    local tokens = GroupTokens()
    if manualHealer then
        for _, token in ipairs(tokens) do
            local info = UnitInfo(token)
            if info and info.name
                and ((manualHealer.guid and info.guid == manualHealer.guid)
                    or (not manualHealer.guid
                        and info.name == manualHealer.name)) then
                return info
            end
        end
    end
    for _, token in ipairs(tokens) do
        if not IsSelfToken(token) then
            local role = SafeString(Safe(UnitGroupRolesAssigned, token))
            if role == "HEALER" then
                local info = UnitInfo(token)
                if info and info.name then return info end
            end
        end
    end
    return nil
end

-- Healer state at this moment (for a death snapshot). Mana/range
-- may be secret in combat/instances; nil means unknown, never
-- guessed. Mana power type is 0 (Enum.PowerType.Mana).
local function HealerSnapshot()
    local info = FindHealer()
    if not info then return nil end
    local snap = {
        name = info.name,
        guid = info.guid,
        class = info.class,
        classFile = info.classFile,
        level = info.level,
        key = InfoKey(info),
        guild = info.guild,
        sameGuild = SameGuild(info.guild, false),
    }
    local dead = SafeBool(Safe(UnitIsDeadOrGhost, info.token))
    if dead ~= nil then snap.alive = not dead end
    local mana = SafeNumber(Safe(UnitPower, info.token, 0))
    local manaMax = SafeNumber(Safe(UnitPowerMax, info.token, 0))
    if mana and manaMax and manaMax > 0 then
        snap.manaPct = math.floor(mana / manaMax * 100 + 0.5)
    end
    if type(UnitInRange) == "function" then
        local ok, inRange, checked = pcall(UnitInRange, info.token)
        if ok and SafeBool(checked) == true then
            snap.inRange = SafeBool(inRange)
        end
    end
    return snap
end

-- Place / instance context ---------------------------------------------------

local function PlaceSnapshot()
    local place = {}
    place.zone = SafeString(Safe(GetZoneText))
    place.subzone = SafeString(Safe(GetSubZoneText))
    if C_Map and C_Map.GetBestMapForUnit then
        local mapID = SafeNumber(Safe(C_Map.GetBestMapForUnit, "player"))
        if mapID and C_Map.GetPlayerMapPosition then
            place.mapID = mapID
            local ok, pos = pcall(C_Map.GetPlayerMapPosition,
                mapID, "player")
            if ok and pos and Readable(pos) then
                local x, y
                if type(pos.GetXY) == "function" then
                    local okXY, px, py = pcall(pos.GetXY, pos)
                    if okXY then x, y = px, py end
                end
                x = SafeNumber(x) or SafeNumber(pos.x)
                y = SafeNumber(y) or SafeNumber(pos.y)
                if x and y and (x ~= 0 or y ~= 0) then
                    place.x = math.floor(x * 1000 + 0.5) / 10
                    place.y = math.floor(y * 1000 + 0.5) / 10
                end
            end
        end
    end
    return place
end

local function PlaceText(place)
    if not place then return T("common.unknown") end
    local text = place.zone or T("common.unknown")
    if place.subzone and place.subzone ~= ""
        and place.subzone ~= place.zone then
        text = text .. ", " .. place.subzone
    end
    if place.x and place.y then
        text = text .. string.format(" (%.1f, %.1f)", place.x, place.y)
    end
    return text
end

-- { inInstance, instanceType, name, difficultyID, difficultyName,
--   instanceID } -- any field may be nil when unreadable.
local function InstanceContext()
    local ctx = {}
    if type(IsInInstance) == "function" then
        local ok, inInstance, instanceType = pcall(IsInInstance)
        if ok then
            ctx.inInstance = SafeBool(inInstance)
            ctx.instanceType = SafeString(instanceType)
        end
    end
    if ctx.inInstance and type(GetInstanceInfo) == "function" then
        local ok, name, _, difficultyID, difficultyName, _, _, _,
            instanceID = pcall(GetInstanceInfo)
        if ok then
            ctx.name = SafeString(name)
            ctx.difficultyID = SafeNumber(difficultyID)
            ctx.difficultyName = SafeString(difficultyName)
            ctx.instanceID = SafeNumber(instanceID)
        end
    end
    return ctx
end

local function IsGroupInstance(ctx)
    return ctx and ctx.inInstance == true
        and (ctx.instanceType == "party" or ctx.instanceType == "raid")
end

-- Forward declarations for UI defined further down.
local ShowToast
local RefreshLogWindow
local ShowRatingPrompt

-- Retention ------------------------------------------------------------------

local function Prune(list)
    local cap = db and db.maxRecords or defaults.maxRecords
    while #list > cap do
        table.remove(list, 1)
    end
end

local function NextId()
    db.nextId = (db.nextId or 1) + 1
    return db.nextId
end

-- Healer reputation ----------------------------------------------------------
-- Stats are computed from run records (clean runs included, so there
-- is a denominator). Caution may be suggested by stats; Avoid only
-- ever comes from a manual mark. Manual mark overrides stats.

local function ComputeHealerStats()
    local stats = {}
    local function entry(key, name, class, classFile, level)
        local s = stats[key]
        if not s then
            s = {
                key = key, name = name, class = class,
                classFile = classFile, level = level,
                runs = 0, deaths = 0, countable = 0, cleanRuns = 0,
                lastEpoch = 0, lastInstance = nil, worstRunCountable = 0,
            }
            stats[key] = s
        end
        if name then s.name = name end
        if class then s.class = class end
        if classFile then s.classFile = classFile end
        if level then s.level = level end
        return s
    end
    for _, run in ipairs(db.runs) do
        local healer = run.healer
        if healer and healer.key then
            local s = entry(healer.key, healer.name, healer.class,
                healer.classFile, healer.level)
            if healer.guild then
                s.guild = healer.guild
                s.sameGuild = healer.sameGuild
            end
            s.runs = s.runs + 1
            local runCountable = 0
            for _, death in ipairs(run.deaths or {}) do
                s.deaths = s.deaths + 1
                if death.countable == true then
                    s.countable = s.countable + 1
                    runCountable = runCountable + 1
                end
            end
            if #(run.deaths or {}) == 0 then
                s.cleanRuns = s.cleanRuns + 1
            end
            if runCountable > s.worstRunCountable then
                s.worstRunCountable = runCountable
            end
            local when = run.startedEpoch or 0
            if when >= s.lastEpoch then
                s.lastEpoch = when
                s.lastInstance = run.instanceName
            end
        end
    end
    -- Manual marks with no runs yet still get a row.
    for key, mark in pairs(db.marks) do
        local s = entry(key, mark.name, mark.class, mark.classFile,
            mark.level)
        s.mark = mark.mark
        s.note = mark.note
        s.markEpoch = mark.epoch
    end
    for _, s in pairs(stats) do
        if s.mark then
            s.tier = s.mark -- avoid | caution | good (manual)
            s.tierSource = "manual"
        elseif s.runs >= 2 and s.countable / s.runs >= 2
            or s.worstRunCountable >= 4 then
            s.tier = "caution"
            s.tierSource = "stats"
        elseif s.runs >= 3 and s.deaths / s.runs <= 0.5 then
            s.tier = "good"
            s.tierSource = "stats"
        elseif s.runs >= 1 then
            s.tier = "seen"
            s.tierSource = "stats"
        else
            s.tier = "unknown"
            s.tierSource = "stats"
        end
    end
    return stats
end

local TIER_ORDER = { avoid = 1, caution = 2, seen = 3, unknown = 4,
    good = 5 }

local function SortedHealers()
    local list = {}
    for _, s in pairs(ComputeHealerStats()) do
        list[#list + 1] = s
    end
    table.sort(list, function(a, b)
        local oa = TIER_ORDER[a.tier] or 9
        local ob = TIER_ORDER[b.tier] or 9
        if oa ~= ob then return oa < ob end
        local ra = a.runs > 0 and a.countable / a.runs or 0
        local rb = b.runs > 0 and b.countable / b.runs or 0
        if ra ~= rb then return ra > rb end
        return (a.name or "") < (b.name or "")
    end)
    return list
end

local function SetMark(key, name, class, classFile, level, mark)
    if not key then return end
    if mark == "clear" then
        db.marks[key] = nil
        warnedHealers[key] = nil
        Print(string.format(T("messages.markCleared"),
            name or T("common.unknown")))
    else
        db.marks[key] = {
            mark = mark, name = name, class = class,
            classFile = classFile, level = level,
            note = db.marks[key] and db.marks[key].note or nil,
            epoch = NowEpoch(),
        }
        warnedHealers[key] = nil -- re-warn under the new mark
        Print(string.format(T("messages.marked"),
            name or T("common.unknown"), T("common." .. mark)))
    end
    if RefreshLogWindow then RefreshLogWindow() end
end

-- Heads-up warning -------------------------------------------------------------
-- Private toast + chat line, once per session per healer+tier, when
-- a marked or stats-caution healer is in the group. Display only:
-- never auto-kick/decline/leave, never announced to others.

local function CheckHeadsUp()
    if not Enabled() then return end
    local now = SafeNumber(Safe(GetTime)) or 0
    if now - lastHeadsUpCheck < 2 then return end
    lastHeadsUpCheck = now
    local stats = ComputeHealerStats()
    for _, token in ipairs(GroupTokens()) do
        if not IsSelfToken(token) then
            local info = UnitInfo(token)
            local key = InfoKey(info)
            local s = key and stats[key]
            if s and (s.tier == "avoid" or s.tier == "caution")
                and warnedHealers[key] ~= s.tier then
                warnedHealers[key] = s.tier
                local line = string.format(T("messages.headsUp"),
                    s.name or T("common.unknown"),
                    T("common." .. s.tier), s.runs, s.deaths,
                    s.countable, s.lastInstance or T("common.unknown"))
                ChatLine(line)
                if db.toast and ShowToast then
                    ShowToast(T("ui.headsUpTitle"), line)
                end
            end
        end
    end
end

-- Group runs -------------------------------------------------------------------
-- A run record is created on entering a party/raid instance (even
-- if you never die) and finalized on leaving. A healer change
-- finalizes the segment and starts a new one in the same instance.

local function NewRun(ctx, healer)
    local run = {
        id = NextId(),
        kind = "group",
        character = CharacterKey(),
        startedEpoch = NowEpoch(),
        finished = false,
        instanceName = ctx.name,
        instanceType = ctx.instanceType,
        difficultyID = ctx.difficultyID,
        difficultyName = ctx.difficultyName,
        instanceID = ctx.instanceID,
        healer = healer and {
            key = InfoKey(healer), name = healer.name,
            guid = healer.guid, class = healer.class,
            classFile = healer.classFile, level = healer.level,
            guild = healer.guild,
            sameGuild = SameGuild(healer.guild, false),
        } or nil,
        deaths = {},
        deathEvents = {},
        partyDeaths = 0,
        healerDeaths = 0,
        bossKills = 0,
        roster = RosterSnapshot(),
    }
    db.runs[#db.runs + 1] = run
    Prune(db.runs)
    return run
end

local function FinalizeRun(run, promptRating)
    if not run or run.finished then return end
    run.finished = true
    run.endedEpoch = NowEpoch()
    run.durationSec = math.max(0,
        run.endedEpoch - (run.startedEpoch or run.endedEpoch))
    if currentRun == run then currentRun = nil end
    deadState = {}
    vitalsCache = {}
    if RefreshLogWindow then RefreshLogWindow() end
    if promptRating and db.ratingPrompt and not run.rated
        and #(run.deaths or {}) >= 1 then
        if run.healer and run.healer.key and ShowRatingPrompt then
            ShowRatingPrompt(run)
        elseif not run.healer then
            -- No healer identified (role-NONE group): teach the
            -- manual mark instead of prompting to rate nobody.
            ChatLine(T("messages.healerUnknownHint"))
        end
    end
end

local function SameInstance(run, ctx)
    if run.instanceID and ctx.instanceID then
        return run.instanceID == ctx.instanceID
    end
    return run.instanceName ~= nil and run.instanceName == ctx.name
end

-- Reconcile currentRun with where the player actually is. Called on
-- entering world / zone change / roster update / login.
local function CheckInstanceContext()
    if not Enabled() or not db.groupEnabled then return end
    local ctx = InstanceContext()
    if IsGroupInstance(ctx) then
        if MyRole() == "HEALER" and not db.recordWhenHealer then
            if currentRun then FinalizeRun(currentRun, false) end
            return
        end
        local healer = FindHealer()
        local healerKey = InfoKey(healer)
        if currentRun and SameInstance(currentRun, ctx) then
            local runKey = currentRun.healer and currentRun.healer.key
            if runKey and healerKey and runKey ~= healerKey then
                -- Healer changed mid-run: new segment.
                FinalizeRun(currentRun, false)
                currentRun = NewRun(ctx, healer)
            elseif not runKey and healer then
                currentRun.healer = {
                    key = healerKey, name = healer.name,
                    guid = healer.guid, class = healer.class,
                    classFile = healer.classFile, level = healer.level,
                    guild = healer.guild,
                    sameGuild = SameGuild(healer.guild, false),
                }
            end
            return
        end
        if currentRun then FinalizeRun(currentRun, false) end
        -- Adopt an unfinished run from before a /reload in here.
        local last = db.runs[#db.runs]
        if last and not last.finished and SameInstance(last, ctx)
            and (not last.healer or not last.healer.key
                or not healerKey or last.healer.key == healerKey) then
            currentRun = last
            if healer and not last.healer then
                last.healer = {
                    key = healerKey, name = healer.name,
                    guid = healer.guid, class = healer.class,
                    classFile = healer.classFile, level = healer.level,
                    guild = healer.guild,
                    sameGuild = SameGuild(healer.guild, false),
                }
            end
        else
            if last and not last.finished then
                FinalizeRun(last, false)
            end
            currentRun = NewRun(ctx, healer)
        end
        CheckHeadsUp()
    else
        if currentRun then
            FinalizeRun(currentRun, true)
        else
            -- Stale unfinished run from a previous session.
            local last = db.runs[#db.runs]
            if last and not last.finished then
                FinalizeRun(last, false)
            end
        end
    end
end

-- Party death snapshots + role analysis -------------------------------------
-- Event-driven ONLY (owner rule: no active polling, no OnUpdate, no
-- repeating timers). UNIT_HEALTH / UNIT_POWER_UPDATE for group
-- tokens refresh a last-readable vitals cache; a dead transition on
-- UNIT_HEALTH snapshots the whole team and stores simple analysis
-- hint codes. Hints are evidence, never certain blame: hp/mana may
-- be secret in instances, and unknown stays unknown.

local HEALER_OOM_PCT = 10       -- below this the healer is OOM
local HEALER_LOW_MANA_PCT = 30  -- below this mana is "low"
local HEALER_MISS_MANA_PCT = 30 -- at/above this a miss is possible
local PARTY_HEALTHY_PCT = 70    -- avg alive hp = party mostly fine
local TANK_LOW_HP_PCT = 30
local DPS_HEALTHY_PCT = 70
local LONG_FIGHT_SEC = 120      -- shorter fights excuse low DPS
local MAX_DEATH_EVENTS_PER_RUN = 200

local function PctOf(current, maximum)
    if current and maximum and maximum > 0 then
        return math.floor(current / maximum * 100 + 0.5)
    end
    return nil
end

local function ReadVitals(token)
    local hpPct = PctOf(SafeNumber(Safe(UnitHealth, token)),
        SafeNumber(Safe(UnitHealthMax, token)))
    local manaPct = PctOf(SafeNumber(Safe(UnitPower, token, 0)),
        SafeNumber(Safe(UnitPowerMax, token, 0)))
    return hpPct, manaPct
end

-- Cache last readable vitals. hp 0 is not cached, so the value
-- from just before death survives the death event itself.
local function UpdateVitalsCache(token)
    if not currentRun or not db.partySnapshots then return end
    local hpPct, manaPct = ReadVitals(token)
    if hpPct == nil and manaPct == nil then return end
    local cache = vitalsCache[token] or {}
    if hpPct and hpPct > 0 then cache.hpPct = hpPct end
    if manaPct then cache.manaPct = manaPct end
    vitalsCache[token] = cache
end

local function MemberSnapshot(token)
    local info = UnitInfo(token)
    if not info or not info.name then return nil end
    local dead = SafeBool(Safe(UnitIsDeadOrGhost, token))
    local hpPct, manaPct = ReadVitals(token)
    local cache = vitalsCache[token] or {}
    if dead == true or hpPct == nil or hpPct == 0 then
        hpPct = cache.hpPct
    end
    if manaPct == nil then manaPct = cache.manaPct end
    local inRange = nil
    if token == "player" then
        inRange = true
    elseif type(UnitInRange) == "function" then
        local ok, range, checked = pcall(UnitInRange, token)
        if ok and SafeBool(checked) == true then
            inRange = SafeBool(range)
        end
    end
    local isSelf = IsSelfToken(token)
    return {
        name = info.name, guid = info.guid, key = InfoKey(info),
        class = info.class, classFile = info.classFile,
        race = info.race, level = info.level,
        role = info.role or "NONE", isSelf = isSelf,
        guild = info.guild,
        sameGuild = SameGuild(info.guild, isSelf),
        alive = dead ~= nil and (not dead) or nil,
        hpPct = hpPct, manaPct = manaPct, inRange = inRange,
    }
end

local function TeamSnapshot()
    local team = {}
    for _, token in ipairs(GroupTokens()) do
        if token == "player" or not IsSelfToken(token) then
            local member = MemberSnapshot(token)
            if member then team[#team + 1] = member end
        end
    end
    return team
end

local function FindByRole(team, role, run)
    if role == "HEALER" and run and run.healer and run.healer.key then
        for _, m in ipairs(team) do
            if m.key == run.healer.key then return m end
        end
    end
    for _, m in ipairs(team) do
        if m.role == role then return m end
    end
    return nil
end

-- Simple hint rules; thresholds are the named constants above.
local function AnalyzeDeath(dead, team, order, encounterSec, run)
    local healer = FindByRole(team, "HEALER", run)
    local tank = FindByRole(team, "TANK", run)
    local dps = {}
    for _, m in ipairs(team) do
        if m.role == "DAMAGER"
            or (m.role == "NONE" and m ~= healer and m ~= tank) then
            dps[#dps + 1] = m
        end
    end
    local analysis = {}

    if not healer then
        analysis.healer = "unknown"
    elseif healer.alive == false then
        analysis.healer = "dead"
    elseif healer.manaPct and healer.manaPct < HEALER_OOM_PCT then
        analysis.healer = "oom"
    elseif healer.inRange == false and dead ~= healer then
        analysis.healer = "outOfRange"
    elseif healer.manaPct
        and healer.manaPct < HEALER_LOW_MANA_PCT then
        analysis.healer = "lowMana"
    elseif healer.manaPct
        and healer.manaPct >= HEALER_MISS_MANA_PCT
        and healer.alive == true
        and (dead == tank or dead.isSelf) then
        analysis.healer = "possibleMiss"
    elseif healer.manaPct then
        analysis.healer = "ok"
    else
        analysis.healer = "unknown"
    end

    if not tank then
        analysis.tank = "unknown"
    elseif dead == tank then
        if order == 1 then
            analysis.tank = "diedFirst"
        else
            local sum, n = 0, 0
            for _, m in ipairs(team) do
                if m.alive == true and m.hpPct then
                    sum, n = sum + m.hpPct, n + 1
                end
            end
            if n > 0 and sum / n >= PARTY_HEALTHY_PCT then
                analysis.tank = "spike"
            else
                analysis.tank = "died"
            end
        end
    elseif tank.alive == true
        and (dead.role == "DAMAGER" or dead.role == "NONE")
        and dead ~= healer then
        analysis.tank = "possibleAggroLoss"
    elseif tank.hpPct and tank.hpPct < TANK_LOW_HP_PCT then
        analysis.tank = "lowHp"
    elseif tank.hpPct then
        analysis.tank = "ok"
    else
        analysis.tank = "unknown"
    end

    if #dps == 0 then
        analysis.dps = "unknown"
    elseif order == 1 and (dead.role == "DAMAGER"
        or (dead.role == "NONE" and dead ~= healer
            and dead ~= tank)) then
        analysis.dps = "diedFirst"
    elseif dead == tank and analysis.healer == "oom"
        and (not encounterSec or encounterSec >= LONG_FIGHT_SEC) then
        local allHealthy = true
        for _, m in ipairs(dps) do
            if m.alive ~= true or not m.hpPct
                or m.hpPct < DPS_HEALTHY_PCT then
                allHealthy = false
            end
        end
        analysis.dps = allHealthy and "possibleLow" or "ok"
    else
        analysis.dps = "ok"
    end
    return analysis
end

local function RecordPartyDeath(token)
    if not currentRun or not db.partySnapshots then return nil end
    currentRun.deathEvents = currentRun.deathEvents or {}
    local isSelf = IsSelfToken(token)
    if isSelf then
        -- PLAYER_DEAD and UNIT_HEALTH can both fire for my death;
        -- reuse a just-created self event instead of duplicating.
        local last = currentRun.deathEvents[#currentRun.deathEvents]
        if last and last.dead and last.dead.isSelf
            and NowEpoch() - (last.epoch or 0) <= 3 then
            return last
        end
    end
    local team = TeamSnapshot()
    local dead = nil
    for _, m in ipairs(team) do
        if (isSelf and m.isSelf)
            or (not isSelf and m.key
                and m.key == InfoKey(UnitInfo(token))) then
            dead = m
        end
    end
    if not dead then dead = MemberSnapshot(token) end
    if not dead then return nil end
    dead.alive = false
    local allDead = #team > 1
    for _, m in ipairs(team) do
        if m.alive ~= false then allDead = false end
    end
    local order = #currentRun.deathEvents + 1
    local encounterSec = encounterStartedEpoch
        and math.max(0, NowEpoch() - encounterStartedEpoch) or nil
    local event = {
        epoch = NowEpoch(), order = order, boss = currentBoss,
        encounterSec = encounterSec, wipe = allDead or nil,
        dead = dead, team = team,
        analysis = AnalyzeDeath(dead, team, order, encounterSec,
            currentRun),
    }
    currentRun.deathEvents[#currentRun.deathEvents + 1] = event
    while #currentRun.deathEvents > MAX_DEATH_EVENTS_PER_RUN do
        table.remove(currentRun.deathEvents, 1)
    end
    return event
end

-- Party/healer death transitions via unit tokens. Health itself may
-- be secret; UnitIsDeadOrGhost is guarded and unknown = no count.
local function CheckPartyDeaths()
    if not currentRun then return end
    local healerKey = currentRun.healer and currentRun.healer.key
    for _, token in ipairs(GroupTokens()) do
        if token == "player" or not IsSelfToken(token) then
            local dead = SafeBool(Safe(UnitIsDeadOrGhost, token))
            if dead ~= nil then
                if dead and not deadState[token] then
                    if token ~= "player" then
                        currentRun.partyDeaths =
                            (currentRun.partyDeaths or 0) + 1
                        local info = UnitInfo(token)
                        if healerKey
                            and InfoKey(info) == healerKey then
                            currentRun.healerDeaths =
                                (currentRun.healerDeaths or 0) + 1
                        end
                    end
                    RecordPartyDeath(token)
                end
                deadState[token] = dead
            end
        end
    end
end

local function PartyDeadCount()
    local count = 0
    for _, token in ipairs(GroupTokens()) do
        if not IsSelfToken(token)
            and SafeBool(Safe(UnitIsDeadOrGhost, token)) == true then
            count = count + 1
        end
    end
    return count
end

-- Death capture ----------------------------------------------------------------
-- PLAYER_DEAD snapshots context; the Death Recap is then polled a
-- few times (it can lag the death) with a stale-recap guard: a
-- recap identical to the previously accepted one is treated as the
-- old death's recap still showing, and discarded after retries.

local function RecapField(event, names)
    for _, name in ipairs(names) do
        local v = event[name]
        if Readable(v) then return v end
    end
    return nil
end

local function SpellNameFromId(spellId)
    if not spellId or not C_Spell then return nil end
    if C_Spell.GetSpellName then
        return SafeString(Safe(C_Spell.GetSpellName, spellId))
    end
    if C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellId)
        if ok and type(info) == "table" and Readable(info) then
            return SafeString(info.name)
        end
    end
    return nil
end

-- Normalize one recap event; field names vary by client build, so
-- probe the known variants defensively, all secret-guarded.
local function NormalizeRecapEvent(event)
    if type(event) ~= "table" or not Readable(event) then
        return nil
    end
    local out = {}
    out.sourceName = SafeString(RecapField(event,
        { "sourceName", "source", "name" }))
    out.sourceGUID = SafeString(RecapField(event,
        { "sourceGUID", "sourceGuid", "guid" }))
    out.spellName = SafeString(RecapField(event,
        { "spellName", "spell", "abilityName" }))
    out.spellId = SafeNumber(RecapField(event,
        { "spellId", "spellID", "spellid" }))
    if not out.spellName and out.spellId then
        out.spellName = SpellNameFromId(out.spellId)
    end
    out.amount = SafeNumber(RecapField(event, { "amount", "damage" }))
    out.overkill = SafeNumber(RecapField(event, { "overkill" }))
    out.timestamp = SafeNumber(RecapField(event, { "timestamp", "time" }))
    out.environmentalType = SafeString(RecapField(event,
        { "environmentalType", "environmental" }))
    return out
end

local function ReadRecap()
    if not C_DeathRecap or not C_DeathRecap.GetRecapEvents then
        return nil
    end
    if C_DeathRecap.HasRecapEvents then
        local has = SafeBool(Safe(C_DeathRecap.HasRecapEvents))
        if has == false then return nil end
    end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents)
    if not ok or type(events) ~= "table" or not Readable(events) then
        return nil
    end
    local normalized = {}
    for i = 1, math.min(#events, 30) do
        local e = NormalizeRecapEvent(events[i])
        if e then normalized[#normalized + 1] = e end
    end
    if #normalized == 0 then return nil end
    return normalized
end

local function RecapSignature(events)
    local fatal = events and events[1]
    if not fatal then return nil end
    return table.concat({
        tostring(fatal.timestamp), tostring(fatal.sourceGUID),
        tostring(fatal.sourceName), tostring(fatal.spellId),
        tostring(fatal.amount), tostring(#events),
    }, "|")
end

local function RecapMaxHealth()
    if C_DeathRecap and C_DeathRecap.GetRecapMaxHealth then
        return SafeNumber(Safe(C_DeathRecap.GetRecapMaxHealth))
    end
    return nil
end

local function IsPlayerGuid(guid)
    return guid ~= nil and guid:sub(1, 7) == "Player-"
end

local function IsPetGuid(guid)
    return guid ~= nil
        and (guid:sub(1, 4) == "Pet-" or guid:sub(1, 8) == "Vehicle-")
end

local function KillingBlowText(blow)
    if not blow then return T("common.unknown") end
    local text = blow.spellName or blow.sourceName
        or T("common.unknown")
    if blow.amount then
        text = text .. " " .. blow.amount
        if blow.overkill and blow.overkill > 0 then
            text = text .. " (+" .. blow.overkill .. ")"
        end
    end
    return text
end

local function RecordPvpDeath(snap, events)
    local fatal = events[1]
    if not fatal or not fatal.sourceName then return end
    local cached = CachedPlayer(fatal.sourceGUID, fatal.sourceName)
    local killer = {
        name = fatal.sourceName,
        guid = fatal.sourceGUID,
        isPet = IsPetGuid(fatal.sourceGUID) or nil,
    }
    if cached then
        killer.class = cached.class
        killer.classFile = cached.classFile
        killer.race = cached.race
        killer.level = cached.level
        killer.guild = cached.guild
        killer.faction = cached.faction
        if not killer.guid then killer.guid = cached.guid end
    end
    -- Helpers: other player sources in the recap, damage summed.
    local helperMap, helpers = {}, {}
    for i = 2, #events do
        local e = events[i]
        if e.sourceName and e.sourceName ~= fatal.sourceName
            and (IsPlayerGuid(e.sourceGUID) or IsPetGuid(e.sourceGUID)
                or CachedPlayer(e.sourceGUID, e.sourceName)) then
            local h = helperMap[e.sourceName]
            if not h then
                local hc = CachedPlayer(e.sourceGUID, e.sourceName)
                h = {
                    name = e.sourceName, guid = e.sourceGUID,
                    class = hc and hc.class or nil,
                    classFile = hc and hc.classFile or nil,
                    damage = 0,
                }
                helperMap[e.sourceName] = h
                helpers[#helpers + 1] = h
            end
            h.damage = h.damage + (e.amount or 0)
        end
    end
    local recap = {}
    for i = 1, math.min(#events, 15) do
        recap[i] = events[i]
    end
    local record = {
        id = NextId(), kind = "pvp",
        character = snap.character, epoch = snap.epoch,
        zone = snap.place.zone, subzone = snap.place.subzone,
        mapID = snap.place.mapID, x = snap.place.x, y = snap.place.y,
        context = snap.context,
        killer = killer,
        killingBlow = fatal,
        helpers = helpers,
        recap = recap,
    }
    db.pvp[#db.pvp + 1] = record
    Prune(db.pvp)
    local times = 0
    for _, r in ipairs(db.pvp) do
        if r.killer and r.killer.name == killer.name then
            times = times + 1
        end
    end
    record.timesKilledBy = times
    ChatLine(string.format(T("messages.killedBy"), killer.name,
        PlaceText(snap.place), KillingBlowText(fatal))
        .. " (" .. string.format(T("ui.timesKilled"), times) .. ")")
    if RefreshLogWindow then RefreshLogWindow() end
end

-- Countable vs excused: evidence tagging, not a verdict. Unknown
-- healer -> countable nil. Excused when the healer was dead, OOM,
-- out of range, the blow was a one-shot (>80% of max health), or
-- a wipe was already in progress (>=2 party members dead first).
local function TagDeath(snap, fatal)
    local healer = snap.healer
    if not healer or not healer.key then
        return nil, "unknownHealer"
    end
    if healer.alive == false then return false, "healerDead" end
    if healer.manaPct and healer.manaPct < 10 then
        return false, "healerOom"
    end
    if healer.inRange == false then return false, "outOfRange" end
    if snap.partyDead and snap.partyDead >= 2 then
        return false, "wipe"
    end
    local maxHealth = snap.maxHealth
    if fatal and fatal.amount and maxHealth and maxHealth > 0
        and fatal.amount > maxHealth * 0.8 then
        return false, "oneShot"
    end
    if fatal and fatal.environmentalType then
        return false, "environmental"
    end
    return true, nil
end

local ANALYSIS_KEYS = {
    healer = {
        dead = "ui.healerDead", oom = "ui.healerOom",
        lowMana = "ui.healerLowMana",
        outOfRange = "ui.healerOutOfRange",
        possibleMiss = "ui.healerPossibleMiss", ok = "ui.healerOk",
        unknown = "ui.analysisUnknown",
    },
    tank = {
        diedFirst = "ui.tankDiedFirst", spike = "ui.tankSpike",
        died = "ui.tankDied",
        possibleAggroLoss = "ui.tankPossibleAggroLoss",
        lowHp = "ui.tankLowHp", ok = "ui.tankOk",
        unknown = "ui.analysisUnknown",
    },
    dps = {
        diedFirst = "ui.dpsDiedFirst",
        possibleLow = "ui.dpsPossibleLow", ok = "ui.dpsOk",
        unknown = "ui.analysisUnknown",
    },
}

local function AnalysisText(analysis)
    if not analysis then return nil end
    local function verdict(role)
        local key = ANALYSIS_KEYS[role][analysis[role] or "unknown"]
            or "ui.analysisUnknown"
        return T(key)
    end
    return T("ui.analysisHealer") .. ": " .. verdict("healer")
        .. " | " .. T("ui.analysisTank") .. ": " .. verdict("tank")
        .. " | " .. T("ui.analysisDps") .. ": " .. verdict("dps")
end

local function RecordGroupDeath(snap, events)
    local run = snap.run or currentRun
    if not run then
        CheckInstanceContext()
        run = currentRun
    end
    if not run then return end
    local fatal = events and events[1] or nil
    local countable, reason = TagDeath(snap, fatal)
    local death = {
        epoch = snap.epoch,
        boss = snap.boss,
        myRole = snap.myRole,
        zone = snap.place.zone, subzone = snap.place.subzone,
        sourceName = fatal and fatal.sourceName or nil,
        spellName = fatal and fatal.spellName or nil,
        amount = fatal and fatal.amount or nil,
        overkill = fatal and fatal.overkill or nil,
        healer = snap.healer,
        countable = countable,
        excusedReason = reason,
        secondsIntoRun = math.max(0,
            snap.epoch - (run.startedEpoch or snap.epoch)),
    }
    if snap.deathEvent then
        death.snapshot = snap.deathEvent.team
        death.analysis = snap.deathEvent.analysis
        death.deathOrder = snap.deathEvent.order
    end
    run.deaths[#run.deaths + 1] = death
    local healerName = snap.healer and snap.healer.name
        or T("common.unknown")
    local line = string.format(T("messages.groupDeath"), #run.deaths,
        run.instanceName or PlaceText(snap.place), healerName,
        KillingBlowText(fatal))
    local hint = AnalysisText(death.analysis)
    if hint then line = line .. " | " .. hint end
    ChatLine(line)
    if RefreshLogWindow then RefreshLogWindow() end
end

local function ClassifyDeath(snap, events)
    if snap.inGroupInstance then
        if db.groupEnabled then
            RecordGroupDeath(snap, events)
        end
        return
    end
    if not db.pvpEnabled or not events then return end
    local fatal = events[1]
    if not fatal then return end
    local isPlayerKill = IsPlayerGuid(fatal.sourceGUID)
        or IsPetGuid(fatal.sourceGUID)
        or CachedPlayer(fatal.sourceGUID, fatal.sourceName) ~= nil
    if not isPlayerKill then return end
    if snap.context == "battleground" or snap.context == "arena" then
        if not db.recordBattlegrounds then return end
    elseif snap.inInstance then
        return -- solo instance death, not field PvP
    end
    RecordPvpDeath(snap, events)
end

local function CaptureDeath()
    if not Enabled() then return end
    deathSeq = deathSeq + 1
    local seq = deathSeq
    local ctx = InstanceContext()
    local snap = {
        epoch = NowEpoch(),
        character = CharacterKey(),
        place = PlaceSnapshot(),
        inInstance = ctx.inInstance == true,
        inGroupInstance = IsGroupInstance(ctx),
        context = "field",
        myRole = MyRole(),
        boss = currentBoss,
        run = currentRun,
        healer = HealerSnapshot(),
        partyDead = PartyDeadCount(),
        maxHealth = RecapMaxHealth(),
    }
    if ctx.instanceType == "pvp" then
        snap.context = "battleground"
    elseif ctx.instanceType == "arena" then
        snap.context = "arena"
    elseif snap.inGroupInstance then
        snap.context = ctx.instanceType
    end
    if snap.inGroupInstance and snap.myRole == "HEALER"
        and not db.recordWhenHealer then
        return
    end
    if snap.inGroupInstance and currentRun then
        snap.deathEvent = RecordPartyDeath("player")
    end
    -- Poll the recap: it can lag the death by a moment. A recap
    -- whose signature matches the last accepted one is stale.
    local delays = { 0.2, 0.7, 1.5, 3.0 }
    local function attempt(index)
        if seq ~= deathSeq then return end -- superseded
        local events = ReadRecap()
        local signature = RecapSignature(events)
        if events and signature ~= lastRecapSignature then
            lastRecapSignature = signature
            if not snap.maxHealth then
                snap.maxHealth = RecapMaxHealth()
            end
            ClassifyDeath(snap, events)
            return
        end
        if index < #delays and C_Timer and C_Timer.After then
            C_Timer.After(delays[index + 1] - delays[index],
                function() attempt(index + 1) end)
        elseif snap.inGroupInstance then
            -- Group deaths count even without a usable recap.
            ClassifyDeath(snap, nil)
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(delays[1], function() attempt(1) end)
    else
        attempt(#delays)
    end
end

-- Log window -------------------------------------------------------------------
-- Plain frames/textures/fontstrings only (no FrameXML templates,
-- same custom-widget style as the core). Dense rows up front,
-- details behind a click-to-expand.

local CLASS_COLORS = {
    WARRIOR = { 0.78, 0.61, 0.43 }, PALADIN = { 0.96, 0.55, 0.73 },
    HUNTER = { 0.67, 0.83, 0.45 }, ROGUE = { 1.00, 0.96, 0.41 },
    PRIEST = { 0.85, 0.85, 0.85 }, DEATHKNIGHT = { 0.77, 0.12, 0.23 },
    SHAMAN = { 0.00, 0.44, 0.87 }, MAGE = { 0.41, 0.80, 0.94 },
    WARLOCK = { 0.58, 0.51, 0.79 }, DRUID = { 1.00, 0.49, 0.04 },
}
local BADGE_COLORS = {
    avoid = { 0.75, 0.16, 0.13 }, caution = { 0.85, 0.54, 0.09 },
    good = { 0.18, 0.55, 0.34 }, seen = { 0.45, 0.45, 0.45 },
    nemesis = { 0.42, 0.20, 0.51 }, clean = { 0.18, 0.55, 0.34 },
    deaths = { 0.75, 0.16, 0.13 },
}

local function SetFont(fontString, size)
    local fontPath = GameFontNormal and GameFontNormal:GetFont()
    if fontPath then
        fontString:SetFont(fontPath, size or 13, "")
    else
        fontString:SetFontObject(GameFontNormal)
    end
end

local function MakeButton(parent, width, height, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, height)
    local bg = button:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(button)
    bg:SetColorTexture(0.2, 0.16, 0.1, 0.95)
    button.bgTex = bg
    local text = button:CreateFontString(nil, "OVERLAY")
    text:SetPoint("CENTER", button, "CENTER", 0, 0)
    text:SetWidth(width - 8)
    SetFont(text, 13)
    button.text = text
    if onClick then button:SetScript("OnClick", onClick) end
    return button
end

local function MakeLabel(parent, size, r, g, b)
    local label = parent:CreateFontString(nil, "OVERLAY")
    label:SetJustifyH("LEFT")
    SetFont(label, size or 13)
    if r then label:SetTextColor(r, g, b) end
    return label
end

local function NameColor(classFile)
    local c = classFile and CLASS_COLORS[classFile]
    if c then return c[1], c[2], c[3] end
    return 1, 1, 1
end

local function LevelClassText(level, class)
    if level and class then
        return string.format(T("ui.levelClass"), level, class)
    end
    return class or T("common.unknown")
end

local logFrame, logScrollChild, logSummary, logTabs = nil, nil, nil, {}
local rowPool = {}
local activeTab = "healers"
local expandedRow = 1

local function PvpRows()
    local rows, counts, topName, topCount = {}, {}, nil, 0
    for _, r in ipairs(db.pvp) do
        local name = r.killer and r.killer.name
        if name then
            counts[name] = (counts[name] or 0) + 1
            if counts[name] > topCount then
                topName, topCount = name, counts[name]
            end
        end
    end
    for i = #db.pvp, 1, -1 do
        local r = db.pvp[i]
        local killer = r.killer or {}
        local times = counts[killer.name] or 1
        local meta = LevelClassText(killer.level, killer.class)
        if killer.race then meta = meta .. " " .. killer.race end
        if killer.guild then meta = meta .. " <" .. killer.guild .. ">" end
        local detail = T("ui.where") .. ": " .. PlaceText({
            zone = r.zone, subzone = r.subzone, x = r.x, y = r.y })
            .. "\n" .. T("ui.killingBlow") .. ": "
            .. KillingBlowText(r.killingBlow)
        if r.helpers and #r.helpers > 0 then
            local names = {}
            for _, h in ipairs(r.helpers) do
                names[#names + 1] = h.name .. " (" .. (h.damage or 0) .. ")"
            end
            detail = detail .. "\n" .. T("ui.helpers") .. ": "
                .. table.concat(names, ", ")
        end
        detail = detail .. "\n" .. T("ui.history") .. ": "
            .. string.format(T("ui.timesKilled"), times)
        local helpers, maxDamage = {}, 1
        for _, h in ipairs(r.helpers or {}) do
            if (h.damage or 0) > maxDamage then
                maxDamage = h.damage
            end
        end
        for _, h in ipairs(r.helpers or {}) do
            helpers[#helpers + 1] = {
                name = h.name, classFile = h.classFile,
                damage = h.damage or 0,
                pct = math.floor((h.damage or 0) / maxDamage * 100),
            }
        end
        rows[#rows + 1] = {
            badge = times >= 3 and T("common.nemesis") or ("x" .. times),
            badgeKind = times >= 3 and "nemesis" or "seen",
            name = killer.name or T("common.unknown"),
            classFile = killer.classFile,
            meta = meta,
            right = FormatDate(r.epoch),
            detail = detail,
            visual = {
                kind = "pvp",
                headline = T("ui.killingBlow") .. ": "
                    .. KillingBlowText(r.killingBlow),
                lines = { T("ui.where") .. ": " .. PlaceText({
                    zone = r.zone, subzone = r.subzone,
                    x = r.x, y = r.y }) },
                helpers = helpers,
                bars = { {
                    label = T("ui.history"),
                    pct = math.min(100, times * 20),
                    value = string.format(T("ui.timesKilled"), times),
                    color = { 0.55, 0.25, 0.65 },
                } },
            },
        }
    end
    local summary = string.format(T("ui.summaryPvp"), #db.pvp,
        topName or T("common.none"), topCount)
    return rows, summary, T("ui.emptyPvp")
end

local function DeathTagText(death)
    if death.countable == true then
        return "[" .. T("ui.countable") .. "]"
    elseif death.countable == false then
        return "[" .. T("ui.excused") .. "]"
    end
    return "[" .. T("ui.unknownTag") .. "]"
end

local function RoleText(role)
    if role == "TANK" then return T("ui.roleTank") end
    if role == "HEALER" then return T("ui.roleHealer") end
    if role == "DAMAGER" then return T("ui.roleDps") end
    return T("ui.roleNone")
end

local function PctText(pct)
    if pct then return pct .. "%" end
    return T("common.unknown")
end

-- " <Guild>" plus same-guild marker, for detail/export text.
local function GuildText(member)
    if not member or not member.guild then return "" end
    local text = " <" .. member.guild .. ">"
    if member.sameGuild then
        text = text .. " [" .. T("ui.sameGuild") .. "]"
    end
    return text
end

local function SnapshotLine(member)
    return string.format(T("ui.snapshotLine"),
        member.name or T("common.unknown"),
        LevelClassText(member.level, member.class),
        RoleText(member.role), PctText(member.hpPct),
        PctText(member.manaPct),
        member.alive == false and T("ui.dead")
            or member.alive == true and T("ui.alive")
            or T("common.unknown")) .. GuildText(member)
end

local function RunRows()
    local rows, totalDeaths, cleanRuns = {}, 0, 0
    for i = #db.runs, 1, -1 do
        local run = db.runs[i]
        local deaths = run.deaths or {}
        totalDeaths = totalDeaths + #deaths
        if #deaths == 0 then cleanRuns = cleanRuns + 1 end
        local healer = run.healer or {}
        local badge, badgeKind
        if #deaths == 0 then
            badge, badgeKind = T("common.clean"), "clean"
        elseif #deaths == 1 then
            badge, badgeKind = T("ui.deathOne"), "caution"
        else
            badge = string.format(T("ui.deaths"), #deaths)
            badgeKind = #deaths >= 3 and "deaths" or "caution"
        end
        local meta = T("ui.healer") .. ": "
            .. (healer.name or T("common.unknown"))
        if healer.class then
            meta = meta .. " (" .. LevelClassText(healer.level,
                healer.class) .. ")"
        end
        meta = meta .. GuildText(healer)
        local lines = {}
        for j, death in ipairs(deaths) do
            local line = "#" .. j .. " " .. FormatDate(death.epoch)
                .. " " .. (death.boss or T("common.trash"))
                .. " - " .. KillingBlowText({
                    spellName = death.spellName,
                    sourceName = death.sourceName,
                    amount = death.amount, overkill = death.overkill })
                .. " " .. DeathTagText(death)
            if death.healer then
                line = line .. " | " .. T("ui.healer") .. ": "
                    .. (death.healer.alive == false and T("ui.dead")
                        or T("ui.alive"))
                if death.healer.manaPct then
                    line = line .. ", " .. death.healer.manaPct .. "%"
                end
                if death.healer.inRange == false then
                    line = line .. ", " .. T("ui.healerOutOfRange")
                end
            end
            lines[#lines + 1] = line
        end
        local deathEvents = run.deathEvents or {}
        if #deathEvents > 0 then
            lines[#lines + 1] = T("ui.deathTimeline") .. ":"
            for _, event in ipairs(deathEvents) do
                local dead = event.dead or {}
                local line = "#" .. (event.order or "?") .. " "
                    .. FormatDate(event.epoch) .. " "
                    .. (dead.name or T("common.unknown")) .. " ("
                    .. RoleText(dead.role) .. ", "
                    .. LevelClassText(dead.level, dead.class)
                    .. (dead.race and (", " .. dead.race) or "")
                    .. ")" .. GuildText(dead)
                    .. " " .. (event.boss or T("common.trash"))
                if event.wipe then
                    line = line .. " [" .. T("ui.wipe") .. "]"
                end
                local hint = AnalysisText(event.analysis)
                if hint then line = line .. " - " .. hint end
                lines[#lines + 1] = line
                for _, member in ipairs(event.team or {}) do
                    lines[#lines + 1] = "  " .. SnapshotLine(member)
                end
            end
        end
        lines[#lines + 1] = T("ui.partyDeaths") .. ": "
            .. (run.partyDeaths or 0) .. " | " .. T("ui.healerDeaths")
            .. ": " .. (run.healerDeaths or 0) .. " | "
            .. T("ui.bossKills") .. ": " .. (run.bossKills or 0)
            .. " | " .. T("ui.duration") .. ": "
            .. FormatDuration(run.durationSec
                or (NowEpoch() - (run.startedEpoch or NowEpoch())))
        local yourDeaths = {}
        for j, death in ipairs(deaths) do
            yourDeaths[#yourDeaths + 1] = {
                n = j,
                boss = death.boss or T("common.trash"),
                blow = KillingBlowText({
                    spellName = death.spellName,
                    sourceName = death.sourceName,
                    amount = death.amount,
                    overkill = death.overkill }),
                tag = death.countable == true and "countable"
                    or death.countable == false and "excused"
                    or "unknownTag",
                healerMana = death.healer
                    and death.healer.manaPct or nil,
                healerAlive = death.healer
                    and death.healer.alive or nil,
            }
        end
        local events = {}
        for ei, event in ipairs(deathEvents) do
            if ei > 12 then break end
            local dead = event.dead or {}
            local members = {}
            for _, m in ipairs(event.team or {}) do
                local classRace = LevelClassText(m.level, m.class)
                if m.race then
                    classRace = classRace .. " " .. m.race
                end
                members[#members + 1] = {
                    name = m.name or T("common.unknown"),
                    classFile = m.classFile, classRace = classRace,
                    guild = m.guild, sameGuild = m.sameGuild,
                    role = m.role, alive = m.alive,
                    hpPct = m.hpPct, manaPct = m.manaPct,
                    isDeadPlayer = dead.key ~= nil
                        and m.key == dead.key
                        or (m.isSelf and dead.isSelf) or false,
                }
            end
            events[#events + 1] = {
                order = event.order or ei,
                boss = event.boss or T("common.trash"),
                time = FormatDate(event.epoch),
                wipe = event.wipe,
                analysis = event.analysis,
                dead = {
                    name = dead.name or T("common.unknown"),
                    classFile = dead.classFile, role = dead.role,
                    guild = dead.guild, sameGuild = dead.sameGuild,
                },
                members = members,
            }
        end
        rows[#rows + 1] = {
            badge = badge, badgeKind = badgeKind,
            name = run.instanceName or T("common.unknown"),
            meta = meta,
            right = FormatDate(run.startedEpoch),
            detail = table.concat(lines, "\n"),
            visual = {
                kind = "run",
                yourDeaths = yourDeaths,
                events = events,
                moreEvents = math.max(0, #deathEvents - #events),
                footer = lines[#lines],
            },
        }
    end
    local summary = string.format(T("ui.summaryRuns"), #db.runs,
        totalDeaths, cleanRuns)
    return rows, summary, T("ui.emptyRuns")
end

local function HealerRows()
    local healers = SortedHealers()
    local rows, avoid, caution, good = {}, 0, 0, 0
    for _, s in ipairs(healers) do
        if s.tier == "avoid" then avoid = avoid + 1 end
        if s.tier == "caution" then caution = caution + 1 end
        if s.tier == "good" then good = good + 1 end
        local perRun = s.runs > 0
            and string.format("%.2f", s.deaths / s.runs) or "0.00"
        local meta = LevelClassText(s.level, s.class)
            .. GuildText(s) .. " | "
            .. string.format(T("ui.runsTogether"), s.runs) .. " | "
            .. string.format(T("ui.deaths"), s.deaths) .. " ("
            .. s.countable .. " " .. T("ui.countable") .. ")"
        local detail = T("ui.lastRun") .. ": "
            .. (s.lastInstance or T("common.unknown")) .. ", "
            .. FormatDate(s.lastEpoch)
            .. "\n" .. T("ui.cleanRuns") .. ": " .. s.cleanRuns
            .. "/" .. s.runs .. " | "
            .. (s.tierSource == "manual" and T("ui.sourceManual")
                or T("ui.sourceStats"))
        if s.note and s.note ~= "" then
            detail = detail .. "\n" .. T("ui.note") .. ": " .. s.note
        end
        local perRunNum = s.runs > 0 and s.deaths / s.runs or 0
        rows[#rows + 1] = {
            badge = T("common." .. s.tier), badgeKind = s.tier,
            name = s.name or T("common.unknown"),
            classFile = s.classFile,
            meta = meta,
            right = string.format(T("ui.perRun"), perRun),
            detail = detail,
            visual = {
                kind = "healer",
                lines = {
                    T("ui.lastRun") .. ": "
                        .. (s.lastInstance or T("common.unknown"))
                        .. ", " .. FormatDate(s.lastEpoch)
                        .. " | " .. (s.tierSource == "manual"
                            and T("ui.sourceManual")
                            or T("ui.sourceStats")),
                },
                bars = {
                    { label = T("ui.tabRuns"),
                        pct = math.min(100, s.runs * 10),
                        value = tostring(s.runs),
                        color = { 0.35, 0.45, 0.7 } },
                    { label = string.format(T("ui.perRun"), ""),
                        pct = math.min(100,
                            math.floor(perRunNum / 3 * 100)),
                        value = perRun,
                        color = perRunNum >= 2
                            and { 0.75, 0.2, 0.15 }
                            or perRunNum >= 1
                            and { 0.85, 0.6, 0.15 }
                            or { 0.25, 0.65, 0.35 } },
                    { label = T("ui.countable"),
                        pct = s.deaths > 0 and math.floor(
                            s.countable / s.deaths * 100) or 0,
                        value = s.countable .. "/" .. s.deaths,
                        color = { 0.75, 0.35, 0.2 } },
                    { label = T("ui.cleanRuns"),
                        pct = s.runs > 0 and math.floor(
                            s.cleanRuns / s.runs * 100) or 0,
                        value = s.cleanRuns .. "/" .. s.runs,
                        color = { 0.25, 0.65, 0.35 } },
                },
                note = s.note and s.note ~= ""
                    and (T("ui.note") .. ": " .. s.note) or nil,
            },
            healerKey = s.key, healerName = s.name,
            healerClass = s.class, healerClassFile = s.classFile,
            healerLevel = s.level,
        }
    end
    local summary = string.format(T("ui.summaryHealers"), #healers,
        avoid, caution, good)
    return rows, summary, T("ui.emptyHealers")
end

-- Visual detail rendering -----------------------------------------------------
-- Expanded rows render cards/chips/bars from data.visual instead of
-- the text detail (which stays for export). Pooled textures/labels
-- per row, positioned from the detail top; returns height consumed.
-- No OnUpdate, no polling: layout happens in RefreshLogWindow.

local VIS_X, VIS_W = 12, 588
local MAX_MEMBER_ROWS = 12
local VERDICT_COLORS = {
    ok = { 0.16, 0.45, 0.28 }, caution = { 0.62, 0.42, 0.08 },
    bad = { 0.62, 0.15, 0.12 }, unknown = { 0.32, 0.32, 0.32 },
}
local VERDICT_KIND = {
    ok = "ok", lowMana = "caution", possibleAggroLoss = "caution",
    diedFirst = "caution", lowHp = "caution", dead = "bad",
    oom = "bad", outOfRange = "bad", possibleMiss = "bad",
    spike = "bad", died = "bad", possibleLow = "bad",
    unknown = "unknown",
}
local ROLE_BADGE = {
    TANK = { "T", 0.25, 0.4, 0.75 },
    HEALER = { "H", 0.18, 0.55, 0.34 },
    DAMAGER = { "D", 0.7, 0.3, 0.2 },
}

local function VTex(row, pool, layer, sub, x, y, w, h, r, g, b, a)
    row.vCount[pool] = row.vCount[pool] + 1
    local tex = row[pool][row.vCount[pool]]
    if not tex then
        tex = row:CreateTexture(nil, layer, nil, sub)
        row[pool][row.vCount[pool]] = tex
    end
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", row, "TOPLEFT", x, y)
    tex:SetSize(w, h)
    tex:SetColorTexture(r, g, b, a or 1)
    tex:Show()
    return tex
end

local function VLabel(row, x, y, w, size, r, g, b, justify, text)
    row.vCount.vLab = row.vCount.vLab + 1
    local label = row.vLab[row.vCount.vLab]
    if not label then
        label = MakeLabel(row, size, r, g, b)
        row.vLab[row.vCount.vLab] = label
    end
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", row, "TOPLEFT", x, y)
    label:SetWidth(w)
    label:SetHeight(size + 4)
    label:SetJustifyH(justify or "LEFT")
    label:SetTextColor(r, g, b)
    SetFont(label, size)
    label:SetText(text or "")
    label:Show()
    return label
end

-- Horizontal bar with % (or custom) text inside, right-aligned.
local function VBar(row, x, y, w, h, pct, r, g, b, text)
    VTex(row, "vBarBg", "ARTWORK", 0, x, y, w, h, 0.16, 0.15, 0.14, 1)
    if pct then
        local fill = math.max(0, math.min(100, pct)) / 100
        if fill > 0 then
            VTex(row, "vBarFill", "ARTWORK", 1, x, y,
                math.max(2, w * fill), h, r, g, b, 1)
        end
    end
    VLabel(row, x + 2, y - 1, w - 4, 10, 1, 1, 1, "RIGHT",
        text or (pct and (pct .. "%") or "?"))
end

local function VChip(row, x, y, w, h, color, text, size)
    VTex(row, "vChip", "ARTWORK", 2, x, y, w, h,
        color[1], color[2], color[3], 1)
    VLabel(row, x + 4, y - 2, w - 8, size or 11, 1, 1, 1,
        "CENTER", text)
end

local SAME_GUILD_COLOR = { 0.72, 0.53, 0.1 }

-- Guild column: gold same-guild chip + guild name, or plain gray
-- guild name. Width w total; text truncates to fit.
local function VGuild(row, x, y, w, guild, sameGuild, chipW)
    if sameGuild then
        VChip(row, x, y, chipW, 15, SAME_GUILD_COLOR,
            T("ui.sameGuild"), 10)
        if guild then
            VLabel(row, x + chipW + 3, y - 1, w - chipW - 3, 11,
                0.85, 0.72, 0.4, "LEFT", "<" .. guild .. ">")
        end
    elseif guild then
        VLabel(row, x, y - 1, w, 11, 0.62, 0.6, 0.56, "LEFT",
            "<" .. guild .. ">")
    end
end

local function HpColor(pct)
    if not pct then return 0.4, 0.4, 0.4 end
    if pct >= 60 then return 0.2, 0.65, 0.3 end
    if pct >= 30 then return 0.85, 0.65, 0.15 end
    return 0.8, 0.2, 0.15
end

local function VerdictChip(row, x, y, w, role, analysis)
    local code = analysis and analysis[role] or "unknown"
    local kind = VERDICT_KIND[code] or "unknown"
    local key = ANALYSIS_KEYS[role][code] or "ui.analysisUnknown"
    local label = T("ui.analysis" .. role:sub(1, 1):upper()
        .. role:sub(2)) .. ": " .. T(key)
    VChip(row, x, y, w, 18, VERDICT_COLORS[kind], label, 11)
end

local function RenderRunVisual(row, visual, top)
    local y = top
    if #visual.yourDeaths > 0 then
        VLabel(row, VIS_X, y, VIS_W, 12, 1, 0.82, 0.35, "LEFT",
            T("ui.yourDeaths"))
        y = y - 18
        for _, d in ipairs(visual.yourDeaths) do
            local color = d.tag == "countable"
                and VERDICT_COLORS.bad
                or d.tag == "excused" and VERDICT_COLORS.ok
                or VERDICT_COLORS.unknown
            VChip(row, VIS_X, y, 92, 17, color,
                "#" .. d.n .. " " .. T("ui." .. d.tag), 11)
            VLabel(row, VIS_X + 98, y - 2, 318, 12,
                0.92, 0.9, 0.86, "LEFT",
                d.boss .. " - " .. d.blow)
            if d.healerAlive == false then
                VChip(row, VIS_X + 424, y, 164, 17,
                    VERDICT_COLORS.bad,
                    T("ui.healer") .. ": " .. T("ui.dead"), 11)
            elseif d.healerMana then
                VLabel(row, VIS_X + 424, y - 2, 52, 11,
                    0.75, 0.72, 0.68, "LEFT", T("ui.mana"))
                VBar(row, VIS_X + 478, y - 3, 110, 11,
                    d.healerMana, 0.25, 0.45, 0.9)
            end
            y = y - 21
        end
        y = y - 4
    end
    if #visual.events > 0 then
        VLabel(row, VIS_X, y, VIS_W, 12, 1, 0.82, 0.35, "LEFT",
            T("ui.deathTimeline"))
        y = y - 18
        for _, event in ipairs(visual.events) do
            local members = event.members
            local shown = math.min(#members, MAX_MEMBER_ROWS)
            local cardH = 24 + 22 + shown * 18
                + (#members > shown and 16 or 0) + 6
            VTex(row, "vCard", "ARTWORK", -2, VIS_X, y,
                VIS_W, cardH, 0.14, 0.12, 0.1, 1)
            local dead = event.dead
            VChip(row, VIS_X + 6, y - 4, 36, 17,
                VERDICT_COLORS.bad, "#" .. event.order, 11)
            local nr, ng, nb = NameColor(dead.classFile)
            VLabel(row, VIS_X + 46, y - 5, 116, 13, nr, ng, nb,
                "LEFT", dead.name)
            local badge = ROLE_BADGE[dead.role]
            if badge then
                VChip(row, VIS_X + 166, y - 4, 60, 17,
                    { badge[2], badge[3], badge[4] },
                    RoleText(dead.role), 11)
            end
            VGuild(row, VIS_X + 230, y - 5, 124, dead.guild,
                dead.sameGuild, 64)
            if event.wipe then
                VChip(row, VIS_X + 358, y - 4, 50, 17,
                    VERDICT_COLORS.bad, T("ui.wipe"), 11)
            end
            VLabel(row, VIS_X + 412, y - 5, VIS_W - 418, 11,
                0.75, 0.72, 0.68, "RIGHT",
                event.boss .. "  " .. event.time)
            local chipY = y - 26
            local chipW = (VIS_W - 12 - 12) / 3
            VerdictChip(row, VIS_X + 6, chipY, chipW,
                "healer", event.analysis)
            VerdictChip(row, VIS_X + 12 + chipW, chipY, chipW,
                "tank", event.analysis)
            VerdictChip(row, VIS_X + 18 + chipW * 2, chipY, chipW,
                "dps", event.analysis)
            local my = chipY - 22
            for i = 1, shown do
                local m = members[i]
                local dim = m.alive == false
                if m.isDeadPlayer then
                    VTex(row, "vCard", "ARTWORK", -1, VIS_X + 3, my + 1,
                        VIS_W - 6, 17, 0.3, 0.12, 0.1, 0.85)
                end
                local rb = ROLE_BADGE[m.role]
                if rb then
                    VChip(row, VIS_X + 6, my, 18, 15,
                        { rb[2], rb[3], rb[4] }, rb[1], 10)
                else
                    VChip(row, VIS_X + 6, my, 18, 15,
                        VERDICT_COLORS.unknown, "-", 10)
                end
                local mr, mg, mb = NameColor(m.classFile)
                if dim then mr, mg, mb = mr * 0.55, mg * 0.55, mb * 0.55 end
                VLabel(row, VIS_X + 28, my - 1, 100, 12,
                    mr, mg, mb, "LEFT", m.name)
                VLabel(row, VIS_X + 130, my - 1, 78, 11,
                    0.62, 0.6, 0.56, "LEFT", m.classRace)
                VGuild(row, VIS_X + 210, my, 120, m.guild,
                    m.sameGuild, 62)
                local hr, hg, hb = HpColor(m.hpPct)
                VBar(row, VIS_X + 334, my - 2, 92, 11,
                    m.hpPct, hr, hg, hb)
                VBar(row, VIS_X + 430, my - 2, 62, 11,
                    m.manaPct, 0.25, 0.45, 0.9)
                if m.alive == false then
                    VChip(row, VIS_X + 496, my, 86, 15,
                        VERDICT_COLORS.bad, T("ui.dead"), 10)
                elseif m.alive == true then
                    VTex(row, "vChip", "ARTWORK", 2, VIS_X + 500,
                        my - 3, 9, 9, 0.25, 0.8, 0.35, 1)
                    VLabel(row, VIS_X + 513, my - 1, 69, 11,
                        0.7, 0.85, 0.7, "LEFT", T("ui.alive"))
                else
                    VLabel(row, VIS_X + 496, my - 1, 86, 11,
                        0.6, 0.6, 0.6, "CENTER",
                        T("common.unknown"))
                end
                my = my - 18
            end
            if #members > shown then
                VLabel(row, VIS_X + 30, my, VIS_W - 36, 11,
                    0.75, 0.72, 0.68, "LEFT",
                    string.format(T("ui.moreEvents"),
                        #members - shown))
            end
            y = y - cardH - 6
        end
        if visual.moreEvents > 0 then
            VLabel(row, VIS_X, y, VIS_W, 11, 0.75, 0.72, 0.68,
                "LEFT", string.format(T("ui.moreEvents"),
                    visual.moreEvents))
            y = y - 16
        end
    end
    VLabel(row, VIS_X, y, VIS_W, 11, 0.75, 0.72, 0.68, "LEFT",
        visual.footer)
    y = y - 16
    return top - y
end

local function RenderBarsVisual(row, visual, top)
    local y = top
    if visual.headline then
        VLabel(row, VIS_X, y, VIS_W, 14, 1, 0.82, 0.35, "LEFT",
            visual.headline)
        y = y - 20
    end
    for _, line in ipairs(visual.lines or {}) do
        VLabel(row, VIS_X, y, VIS_W, 12, 0.9, 0.88, 0.84,
            "LEFT", line)
        y = y - 17
    end
    for _, bar in ipairs(visual.bars or {}) do
        VLabel(row, VIS_X, y - 1, 150, 12, 0.9, 0.88, 0.84,
            "LEFT", bar.label)
        VBar(row, VIS_X + 156, y - 2, 300, 13, bar.pct,
            bar.color[1], bar.color[2], bar.color[3], bar.value)
        y = y - 20
    end
    for _, helper in ipairs(visual.helpers or {}) do
        local hr, hg, hb = NameColor(helper.classFile)
        VLabel(row, VIS_X + 6, y - 1, 200, 12, hr, hg, hb,
            "LEFT", helper.name)
        VBar(row, VIS_X + 212, y - 2, 244, 12, helper.pct,
            0.7, 0.35, 0.2, tostring(helper.damage))
        y = y - 19
    end
    if visual.note then
        VLabel(row, VIS_X, y, VIS_W, 12, 0.85, 0.8, 0.7,
            "LEFT", visual.note)
        y = y - 17
    end
    return top - y + 4
end

local function RenderVisual(row, visual, top)
    row.vCount = { vCard = 0, vBarBg = 0, vBarFill = 0,
        vChip = 0, vLab = 0 }
    local height
    if visual.kind == "run" then
        height = RenderRunVisual(row, visual, top)
    else
        height = RenderBarsVisual(row, visual, top)
    end
    for pool, count in pairs(row.vCount) do
        for i = count + 1, #row[pool] do row[pool][i]:Hide() end
    end
    return height
end

local function HideVisual(row)
    if not row.vCount then return end
    for pool in pairs(row.vCount) do
        for _, item in ipairs(row[pool]) do item:Hide() end
    end
end

local TAB_BUILDERS = { pvp = PvpRows, runs = RunRows, healers = HealerRows }

local function DetailHeight(text, hasMarks)
    local lines = 1
    for _ in text:gmatch("\n") do lines = lines + 1 end
    lines = lines + math.floor(#text / 95)
    return lines * 15 + 10 + (hasMarks and 34 or 0)
end

local function GetRow(index)
    local row = rowPool[index]
    if row then return row end
    row = CreateFrame("Button", nil, logScrollChild)
    row:SetWidth(612)
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    bg:SetColorTexture(0.1, 0.09, 0.08, 0.9)
    row.badgeBg = row:CreateTexture(nil, "ARTWORK")
    row.badgeBg:SetSize(76, 18)
    row.badgeBg:SetPoint("TOPLEFT", row, "TOPLEFT", 6, -8)
    row.badge = MakeLabel(row, 11, 1, 1, 1)
    row.badge:SetPoint("CENTER", row.badgeBg, "CENTER", 0, 0)
    row.badge:SetJustifyH("CENTER")
    row.name = MakeLabel(row, 14)
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 90, -7)
    row.meta = MakeLabel(row, 12, 0.75, 0.72, 0.68)
    row.meta:SetPoint("TOPLEFT", row, "TOPLEFT", 90, -25)
    row.meta:SetWidth(400)
    row.right = MakeLabel(row, 12, 0.75, 0.72, 0.68)
    row.right:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -8)
    row.right:SetJustifyH("RIGHT")
    row.detail = MakeLabel(row, 12, 0.9, 0.88, 0.84)
    row.detail:SetPoint("TOPLEFT", row, "TOPLEFT", 12, -46)
    row.detail:SetWidth(588)
    row.vCard, row.vBarBg, row.vBarFill = {}, {}, {}
    row.vChip, row.vLab = {}, {}
    row.markButtons = {}
    local marks = { "avoid", "caution", "good", "clear" }
    for i, mark in ipairs(marks) do
        local button = MakeButton(row, 130, 24)
        button:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT",
            12 + (i - 1) * 140, 6)
        button.mark = mark
        row.markButtons[i] = button
    end
    rowPool[index] = row
    return row
end

RefreshLogWindow = function()
    if not logFrame or not logFrame:IsShown() or not db then return end
    for tabId, button in pairs(logTabs) do
        button.text:SetText(T(tabId == "pvp" and "ui.tabPvp"
            or tabId == "runs" and "ui.tabRuns" or "ui.tabHealers"))
        if tabId == activeTab then
            button.bgTex:SetColorTexture(0.35, 0.26, 0.12, 1)
        else
            button.bgTex:SetColorTexture(0.14, 0.12, 0.1, 0.95)
        end
    end
    local rows, summary, emptyText = TAB_BUILDERS[activeTab]()
    logSummary:SetText(summary)
    local y = -4
    if #rows == 0 then
        local row = GetRow(1)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", logScrollChild, "TOPLEFT", 4, y)
        row:SetHeight(44)
        row.badgeBg:Hide()
        row.badge:SetText("")
        row.name:SetText(emptyText)
        row.name:SetTextColor(0.8, 0.78, 0.74)
        row.meta:SetText("")
        row.right:SetText("")
        row.detail:SetText("")
        HideVisual(row)
        for _, b in ipairs(row.markButtons) do b:Hide() end
        row:SetScript("OnClick", nil)
        row:Show()
        y = y - 50
    end
    for i, data in ipairs(rows) do
        local row = GetRow(i)
        local expanded = expandedRow == i
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", logScrollChild, "TOPLEFT", 4, y)
        local height = 44
        if expanded and data.visual then
            height = height + RenderVisual(row, data.visual, -48)
                + (data.healerKey and 36 or 6)
        elseif expanded then
            HideVisual(row)
            height = height + DetailHeight(data.detail,
                data.healerKey ~= nil)
        else
            HideVisual(row)
        end
        row:SetHeight(height)
        local bc = BADGE_COLORS[data.badgeKind] or BADGE_COLORS.seen
        row.badgeBg:Show()
        row.badgeBg:SetColorTexture(bc[1], bc[2], bc[3], 1)
        row.badge:SetText(data.badge)
        row.name:SetText(data.name)
        row.name:SetTextColor(NameColor(data.classFile))
        row.meta:SetText(data.meta)
        row.right:SetText(data.right)
        row.detail:SetText(expanded and not data.visual
            and data.detail or "")
        local index = i
        row:SetScript("OnClick", function()
            expandedRow = expandedRow == index and -1 or index
            RefreshLogWindow()
        end)
        for _, button in ipairs(row.markButtons) do
            if expanded and data.healerKey then
                local labelKey = button.mark == "clear" and "ui.markClear"
                    or "ui.mark" .. button.mark:sub(1, 1):upper()
                        .. button.mark:sub(2)
                button.text:SetText(T(labelKey))
                local mark = button.mark
                button:SetScript("OnClick", function()
                    SetMark(data.healerKey, data.healerName,
                        data.healerClass, data.healerClassFile,
                        data.healerLevel, mark)
                end)
                button:Show()
            else
                button:Hide()
            end
        end
        row:Show()
        y = y - height - 6
    end
    for i = #rows + 1, #rowPool do
        if i > 1 or #rows > 0 then rowPool[i]:Hide() end
    end
    logScrollChild:SetHeight(math.max(360, -y + 8))
end

local function BuildExportText()
    local lines = { "Skyes_DeathLog export " .. FormatDate(NowEpoch()) }
    local pvpRows = PvpRows()
    lines[#lines + 1] = "== PvP deaths =="
    for _, r in ipairs(pvpRows) do
        lines[#lines + 1] = r.right .. " " .. r.name .. " | "
            .. r.meta .. " | " .. r.detail:gsub("\n", " | ")
    end
    local runRows = RunRows()
    lines[#lines + 1] = "== Group runs =="
    for _, r in ipairs(runRows) do
        lines[#lines + 1] = r.right .. " " .. r.name .. " | "
            .. r.meta .. " | " .. r.detail:gsub("\n", " | ")
    end
    local healerRows = HealerRows()
    lines[#lines + 1] = "== Healers =="
    for _, r in ipairs(healerRows) do
        lines[#lines + 1] = "[" .. r.badge .. "] " .. r.name .. " | "
            .. r.meta .. " | " .. r.right .. " | "
            .. r.detail:gsub("\n", " | ")
    end
    return table.concat(lines, "\n")
end

local exportFrame
local function ShowExport()
    if not exportFrame then
        exportFrame = CreateFrame("Frame", "Skyes_DeathLogExportFrame",
            UIParent)
        exportFrame:SetSize(620, 440)
        exportFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        exportFrame:SetFrameStrata("DIALOG")
        exportFrame:SetClampedToScreen(true)
        exportFrame:SetMovable(true)
        exportFrame:EnableMouse(true)
        exportFrame:RegisterForDrag("LeftButton")
        exportFrame:SetScript("OnDragStart", function(self)
            self:StartMoving()
        end)
        exportFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
        end)
        if UISpecialFrames then
            UISpecialFrames[#UISpecialFrames + 1] = exportFrame:GetName()
        end
        local bg = exportFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(exportFrame)
        bg:SetColorTexture(0.05, 0.045, 0.04, 0.97)
        exportFrame.title = MakeLabel(exportFrame, 15, 1, 0.82, 0.35)
        exportFrame.title:SetPoint("TOPLEFT", exportFrame, "TOPLEFT",
            14, -12)
        local close = MakeButton(exportFrame, 80, 24, function()
            exportFrame:Hide()
        end)
        close:SetPoint("BOTTOMRIGHT", exportFrame, "BOTTOMRIGHT",
            -14, 12)
        exportFrame.closeButton = close
        local scroll = CreateFrame("ScrollFrame", nil, exportFrame)
        scroll:SetPoint("TOPLEFT", exportFrame, "TOPLEFT", 14, -44)
        scroll:SetPoint("BOTTOMRIGHT", exportFrame, "BOTTOMRIGHT",
            -14, 48)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local maxScroll = self:GetVerticalScrollRange() or 0
            local value = (self:GetVerticalScroll() or 0) - delta * 36
            if value < 0 then value = 0 end
            if value > maxScroll then value = maxScroll end
            self:SetVerticalScroll(value)
        end)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetSize(580, 1200)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        SetFont(edit, 12)
        edit:SetTextColor(0.92, 0.9, 0.86)
        scroll:SetScrollChild(edit)
        exportFrame.edit = edit
    end
    exportFrame.title:SetText(T("ui.exportTitle"))
    exportFrame.closeButton.text:SetText(T("ui.close"))
    local exportText = BuildExportText()
    local lineCount = 1
    for _ in exportText:gmatch("\n") do lineCount = lineCount + 1 end
    exportFrame.edit:SetHeight(math.max(360, lineCount * 15 + 40))
    exportFrame.edit:SetText(exportText)
    exportFrame:Show()
    exportFrame.edit:SetFocus()
    exportFrame.edit:HighlightText()
end

local function SyncNow()
    if SafeBool(Safe(InCombatLockdown)) == true then
        Print(T("messages.syncCombat"))
        return
    end
    if ReloadUI then ReloadUI() end
end

local function OpenLogWindow(tab)
    if not db then return end
    -- Both windows are centred; opening the log from the settings
    -- tab would overlap the settings window, so close it first.
    if Skyes_WoWAssistant and Skyes_WoWAssistant.CloseSettings then
        Skyes_WoWAssistant:CloseSettings()
    end
    -- Every close affordance on the log panel goes back to the main
    -- (core settings) panel instead of just hiding.
    local function BackToPanel()
        if logFrame then logFrame:Hide() end
        if Skyes_WoWAssistant then
            Skyes_WoWAssistant:OpenSettings(MODULE_ID)
        end
    end
    if tab and TAB_BUILDERS[tab] then
        activeTab = tab
        expandedRow = 1
    end
    if not logFrame then
        logFrame = CreateFrame("Frame", "Skyes_DeathLogFrame", UIParent)
        logFrame:SetSize(660, 540)
        logFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        logFrame:SetFrameStrata("DIALOG")
        logFrame:SetClampedToScreen(true)
        logFrame:SetMovable(true)
        logFrame:EnableMouse(true)
        logFrame:RegisterForDrag("LeftButton")
        logFrame:SetScript("OnDragStart", function(self)
            self:StartMoving()
        end)
        logFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
        end)
        if UISpecialFrames then
            UISpecialFrames[#UISpecialFrames + 1] = logFrame:GetName()
        end
        local bg = logFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(logFrame)
        bg:SetColorTexture(0.05, 0.045, 0.04, 0.97)
        local border = logFrame:CreateTexture(nil, "BORDER")
        border:SetPoint("TOPLEFT", logFrame, "TOPLEFT", 1, -1)
        border:SetPoint("BOTTOMRIGHT", logFrame, "BOTTOMRIGHT", -1, 1)
        border:SetColorTexture(0.55, 0.42, 0.2, 0.35)
        local icon = logFrame:CreateTexture(nil, "ARTWORK")
        icon:SetSize(36, 36)
        icon:SetPoint("TOPLEFT", logFrame, "TOPLEFT", 12, -8)
        icon:SetTexture("Interface\\AddOns\\Skyes_DeathLog\\icon")
        logFrame.title = MakeLabel(logFrame, 17, 1, 0.82, 0.35)
        logFrame.title:SetPoint("LEFT", icon, "RIGHT", 10, 0)
        local close = MakeButton(logFrame, 28, 28, BackToPanel)
        close:SetPoint("TOPRIGHT", logFrame, "TOPRIGHT", -10, -10)
        close.text:SetText("←")
        local tabIds = { "pvp", "runs", "healers" }
        for i, tabId in ipairs(tabIds) do
            local button = MakeButton(logFrame, 206, 30, function()
                activeTab = tabId
                expandedRow = 1
                db.lastTab = tabId
                RefreshLogWindow()
            end)
            button:SetPoint("TOPLEFT", logFrame, "TOPLEFT",
                14 + (i - 1) * 212, -52)
            logTabs[tabId] = button
        end
        logSummary = MakeLabel(logFrame, 12, 0.8, 0.78, 0.74)
        logSummary:SetPoint("TOPLEFT", logFrame, "TOPLEFT", 16, -90)
        local scroll = CreateFrame("ScrollFrame", nil, logFrame)
        scroll:SetPoint("TOPLEFT", logFrame, "TOPLEFT", 14, -112)
        scroll:SetPoint("BOTTOMRIGHT", logFrame, "BOTTOMRIGHT",
            -14, 52)
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
            local maxScroll = self:GetVerticalScrollRange() or 0
            local value = (self:GetVerticalScroll() or 0) - delta * 42
            if value < 0 then value = 0 end
            if value > maxScroll then value = maxScroll end
            self:SetVerticalScroll(value)
        end)
        logScrollChild = CreateFrame("Frame", nil, scroll)
        logScrollChild:SetSize(620, 380)
        scroll:SetScrollChild(logScrollChild)
        local footer = {
            { key = "ui.export", fn = ShowExport },
            { key = "ui.sync", fn = SyncNow, accent = true },
            { key = "ui.back", fn = BackToPanel },
        }
        logFrame.footerButtons = {}
        for i, item in ipairs(footer) do
            local button = MakeButton(logFrame, 206, 28, item.fn)
            button:SetPoint("BOTTOMLEFT", logFrame, "BOTTOMLEFT",
                14 + (i - 1) * 212, 12)
            button.localeKey = item.key
            if item.accent then
                button.bgTex:SetColorTexture(0.45, 0.30, 0.08, 1)
                button.text:SetTextColor(1, 0.9, 0.6)
            end
            logFrame.footerButtons[i] = button
        end
    end
    logFrame.title:SetText(T("ui.windowTitle"))
    for _, button in ipairs(logFrame.footerButtons) do
        button.text:SetText(T(button.localeKey))
    end
    logFrame:Show()
    RefreshLogWindow()
end

-- Heads-up toast + rating prompt ----------------------------------------------

local toastFrame, toastSeq = nil, 0
ShowToast = function(title, body)
    if not toastFrame then
        toastFrame = CreateFrame("Button", nil, UIParent)
        toastFrame:SetSize(540, 68)
        toastFrame:SetPoint("TOP", UIParent, "TOP", 0, -90)
        toastFrame:SetFrameStrata("DIALOG")
        local bg = toastFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(toastFrame)
        bg:SetColorTexture(0.16, 0.05, 0.04, 0.95)
        local edge = toastFrame:CreateTexture(nil, "BORDER")
        edge:SetPoint("TOPLEFT", toastFrame, "TOPLEFT", 1, -1)
        edge:SetPoint("BOTTOMRIGHT", toastFrame, "BOTTOMRIGHT", -1, 1)
        edge:SetColorTexture(0.75, 0.16, 0.13, 0.6)
        toastFrame.title = MakeLabel(toastFrame, 14, 1, 0.45, 0.4)
        toastFrame.title:SetPoint("TOPLEFT", toastFrame, "TOPLEFT",
            12, -8)
        toastFrame.body = MakeLabel(toastFrame, 12, 0.94, 0.92, 0.88)
        toastFrame.body:SetPoint("TOPLEFT", toastFrame, "TOPLEFT",
            12, -30)
        toastFrame.body:SetWidth(516)
        toastFrame:SetScript("OnClick", function()
            toastFrame:Hide()
            OpenLogWindow("healers")
        end)
    end
    toastFrame.title:SetText(title)
    toastFrame.body:SetText(body)
    toastFrame:Show()
    toastSeq = toastSeq + 1
    local seq = toastSeq
    if C_Timer and C_Timer.After then
        C_Timer.After(8, function()
            if seq == toastSeq and toastFrame then
                toastFrame:Hide()
            end
        end)
    end
end

local ratingFrame
ShowRatingPrompt = function(run)
    if not run or not run.healer then return end
    if not ratingFrame then
        ratingFrame = CreateFrame("Frame", nil, UIParent)
        ratingFrame:SetSize(540, 118)
        ratingFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
        ratingFrame:SetFrameStrata("DIALOG")
        ratingFrame:SetClampedToScreen(true)
        local bg = ratingFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(ratingFrame)
        bg:SetColorTexture(0.05, 0.045, 0.04, 0.97)
        local edge = ratingFrame:CreateTexture(nil, "BORDER")
        edge:SetPoint("TOPLEFT", ratingFrame, "TOPLEFT", 1, -1)
        edge:SetPoint("BOTTOMRIGHT", ratingFrame, "BOTTOMRIGHT", -1, 1)
        edge:SetColorTexture(0.55, 0.42, 0.2, 0.5)
        ratingFrame.title = MakeLabel(ratingFrame, 15, 1, 0.82, 0.35)
        ratingFrame.title:SetPoint("TOPLEFT", ratingFrame, "TOPLEFT",
            14, -10)
        ratingFrame.body = MakeLabel(ratingFrame, 13, 0.92, 0.9, 0.86)
        ratingFrame.body:SetPoint("TOPLEFT", ratingFrame, "TOPLEFT",
            14, -36)
        ratingFrame.body:SetWidth(512)
        ratingFrame.buttons = {}
        local choices = { "avoid", "caution", "ok", "good", "skip" }
        for i, choice in ipairs(choices) do
            local button = MakeButton(ratingFrame, 96, 28)
            button:SetPoint("BOTTOMLEFT", ratingFrame, "BOTTOMLEFT",
                14 + (i - 1) * 104, 12)
            button.choice = choice
            ratingFrame.buttons[i] = button
        end
    end
    local healer = run.healer
    local countable = 0
    for _, death in ipairs(run.deaths or {}) do
        if death.countable == true then countable = countable + 1 end
    end
    ratingFrame.title:SetText(T("ui.ratingTitle"))
    ratingFrame.body:SetText(string.format(T("ui.ratingBody"),
        healer.name or T("common.unknown"),
        run.instanceName or T("common.unknown"),
        #(run.deaths or {}), countable))
    for _, button in ipairs(ratingFrame.buttons) do
        local choice = button.choice
        if choice == "ok" then
            button.text:SetText(T("ui.ratingOk"))
        elseif choice == "skip" then
            button.text:SetText(T("ui.ratingSkip"))
        else
            button.text:SetText(T("common." .. choice))
        end
        button:SetScript("OnClick", function()
            run.rated = true
            ratingFrame:Hide()
            if choice == "avoid" or choice == "caution"
                or choice == "good" then
                SetMark(healer.key, healer.name, healer.class,
                    healer.classFile, healer.level, choice)
            elseif choice == "ok" and healer.key then
                db.marks[healer.key] = nil
                Print(string.format(T("messages.ratingSaved"),
                    healer.name or T("common.unknown")))
                if RefreshLogWindow then RefreshLogWindow() end
            end
        end)
    end
    ratingFrame:Show()
end

-- Settings tab (built by the core tabbed window) -------------------------------

local clearArmed = false

local function BuildSettingsTab(_parent, helpers)
    local function Checkbox(key)
        helpers.Checkbox({
            key = "settings." .. key .. ".label",
            tooltipKey = "settings." .. key .. ".tooltip",
            get = function() return db and db[key] end,
            set = function(value)
                db[key] = value
                if key == "enabled" and not value then
                    if logFrame then logFrame:Hide() end
                    if toastFrame then toastFrame:Hide() end
                end
                if key == "groupEnabled" and value then
                    CheckInstanceContext()
                end
            end,
        })
    end
    Checkbox("enabled")
    Checkbox("pvpEnabled")
    Checkbox("groupEnabled")
    Checkbox("partySnapshots")
    Checkbox("chatLine")
    Checkbox("toast")
    Checkbox("recordBattlegrounds")
    Checkbox("recordWhenHealer")
    Checkbox("ratingPrompt")
    helpers.Slider({
        key = "settings.maxRecords.label",
        tooltipKey = "settings.maxRecords.tooltip",
        min = 100, max = 2000, step = 50, format = "%d",
        get = function()
            return db and db.maxRecords or defaults.maxRecords
        end,
        set = function(value)
            db.maxRecords = math.floor(value)
            Prune(db.pvp)
            Prune(db.runs)
        end,
    })
    helpers.Button({
        key = "settings.openLog.label",
        buttonKey = "settings.openLog.button",
        tooltipKey = "settings.openLog.tooltip",
        primary = true,
        onClick = function() OpenLogWindow() end,
    })
    helpers.Button({
        key = "settings.clearData.label",
        tooltipKey = "settings.clearData.tooltip",
        buttonTextFn = function()
            return clearArmed and T("settings.clearData.confirm")
                or T("settings.clearData.button")
        end,
        onClick = function()
            if not clearArmed then
                clearArmed = true
                if C_Timer and C_Timer.After then
                    C_Timer.After(5, function() clearArmed = false end)
                end
                return
            end
            clearArmed = false
            db.pvp, db.runs, db.marks = {}, {}, {}
            currentRun = nil
            warnedHealers = {}
            Print(T("messages.cleared"))
            RefreshLogWindow()
        end,
    })
    helpers.Note({ key = "settings.note" })
end

local function StatusText()
    local base = T("settings.title") .. ": "
        .. T(Enabled() and "common.on" or "common.off")
    if currentRun and #(currentRun.deaths or {}) > 0 then
        return base .. " | " .. (currentRun.instanceName or "?")
            .. " " .. string.format(T("ui.deaths"),
                #currentRun.deaths)
    end
    local last = db and db.pvp[#db.pvp]
    if last and last.killer and last.killer.name then
        return base .. " | " .. last.killer.name
    end
    return base
end

if Skyes_WoWAssistant then
    Skyes_WoWAssistant:RegisterModule({
        id = MODULE_ID,
        ns = ns,
        minCoreVersion = "1.1.0", -- CloseSettings API
        title = function() return T("settings.title") end,
        buildTab = BuildSettingsTab,
        setEnabled = function(enabled)
            coreEnabled = enabled
            if not enabled then
                if logFrame then logFrame:Hide() end
                if toastFrame then toastFrame:Hide() end
            else
                CheckInstanceContext()
            end
        end,
        isEnabled = function()
            return coreEnabled and db and db.enabled
        end,
        statusText = StatusText,
    })
end

-- Debug / probe ------------------------------------------------------------------
-- Prints gates and whether recap/role/healer fields are readable or
-- secret on this client. Never prints a secret value. This doubles
-- as the in-game probe for the unverified Forever API surface.

local function Describe(v)
    if v == nil then return "nil" end
    if not Readable(v) then return "SECRET" end
    return tostring(v)
end

local function PrintDebug()
    debugOn = not debugOn
    local ctx = InstanceContext()
    local healer = FindHealer()
    local cacheCount = 0
    for _ in pairs(hostileCache) do cacheCount = cacheCount + 1 end
    Print("debug " .. (debugOn and "on" or "off")
        .. ": enabled=" .. Describe(Enabled())
        .. " core=" .. Describe(coreEnabled)
        .. " pvp=" .. Describe(db.pvpEnabled)
        .. " group=" .. Describe(db.groupEnabled))
    Print("instance: in=" .. Describe(ctx.inInstance)
        .. " type=" .. Describe(ctx.instanceType)
        .. " name=" .. Describe(ctx.name)
        .. " id=" .. Describe(ctx.instanceID)
        .. " myRole=" .. Describe(MyRole())
        .. " boss=" .. Describe(currentBoss))
    Print("run: " .. (currentRun
        and ("#" .. tostring(currentRun.id) .. " deaths="
            .. #(currentRun.deaths or {})) or "none")
        .. " healer=" .. (healer and Describe(healer.name) or "none")
        .. " manualHealer=" .. (manualHealer
            and Describe(manualHealer.name) or "none"))
    local snap = HealerSnapshot()
    if snap then
        Print("healerState: alive=" .. Describe(snap.alive)
            .. " manaPct=" .. Describe(snap.manaPct)
            .. " inRange=" .. Describe(snap.inRange))
    end
    local hasRecap = nil
    if C_DeathRecap and C_DeathRecap.HasRecapEvents then
        hasRecap = Safe(C_DeathRecap.HasRecapEvents)
    end
    local events = ReadRecap()
    Print("recap: has=" .. Describe(hasRecap)
        .. " events=" .. (events and #events or 0)
        .. " maxHealth=" .. Describe(RecapMaxHealth()))
    if events and events[1] then
        local f = events[1]
        Print("recap[1]: source=" .. Describe(f.sourceName)
            .. " guid=" .. Describe(f.sourceGUID)
            .. " spell=" .. Describe(f.spellName)
            .. " spellId=" .. Describe(f.spellId)
            .. " amount=" .. Describe(f.amount)
            .. " overkill=" .. Describe(f.overkill)
            .. " ts=" .. Describe(f.timestamp))
    end
    for _, token in ipairs(GroupTokens()) do
        if token == "player" or not IsSelfToken(token) then
            local info = UnitInfo(token)
            Print("vitals " .. token .. " "
                .. Describe(info and info.name)
                .. ": hp=" .. Describe(Safe(UnitHealth, token))
                .. " hpMax=" .. Describe(Safe(UnitHealthMax, token))
                .. " mana=" .. Describe(Safe(UnitPower, token, 0))
                .. " manaMax="
                .. Describe(Safe(UnitPowerMax, token, 0))
                .. " role=" .. Describe(info and info.role)
                .. " race=" .. Describe(info and info.race))
        end
    end
    Print("records: pvp=" .. #db.pvp .. " runs=" .. #db.runs
        .. " marks=" .. (function()
            local n = 0
            for _ in pairs(db.marks) do n = n + 1 end
            return n
        end)() .. " hostileCache=" .. cacheCount)
    if UnitExists and SafeBool(Safe(UnitExists, "target")) then
        local info = UnitInfo("target")
        Print("target: name=" .. Describe(info and info.name)
            .. " player=" .. Describe(info and info.isPlayer)
            .. " canAttack=" .. Describe(info and info.canAttack)
            .. " class=" .. Describe(info and info.class)
            .. " guild=" .. Describe(info and info.guild)
            .. " role=" .. Describe(info and info.role))
    end
end

-- Slash command ------------------------------------------------------------------

local function PrintHelp()
    Print(T("commands.title"))
    print("  /deathlog                 - " .. T("commands.open"))
    print("  /deathlog pvp|runs|healers - " .. T("commands.tabs"))
    print("  /deathlog mark avoid|caution|good|clear [name]")
    print("                            - " .. T("commands.mark"))
    print("  /deathlog healer          - " .. T("commands.healer"))
    print("  /deathlog sync            - " .. T("commands.sync"))
    print("  /deathlog export          - " .. T("commands.export"))
    print("  /deathlog debug           - " .. T("commands.debug"))
    print("  /deathlog on|off          - " .. T("commands.onOff"))
    print("  /deathlog lang auto|en|zhCN|zhTW")
end

local function SlashMark(rest)
    local mark, name = rest:match("^(%S+)%s*(.-)$")
    mark = mark and mark:lower() or ""
    if mark ~= "avoid" and mark ~= "caution" and mark ~= "good"
        and mark ~= "clear" then
        PrintHelp()
        return
    end
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if name ~= "" then
        local cached = CachedPlayer(nil, name)
        local key = PlayerKey(cached and cached.guid, name)
        SetMark(key, name, cached and cached.class,
            cached and cached.classFile, cached and cached.level, mark)
        return
    end
    local info = UnitInfo("target")
    if not info or not info.name or info.isPlayer ~= true then
        Print(T("messages.markNoTarget"))
        return
    end
    SetMark(InfoKey(info), info.name, info.class, info.classFile,
        info.level, mark)
end

SLASH_DEATHLOG1 = "/deathlog"
SLASH_DEATHLOG2 = "/dl"
SlashCmdList["DEATHLOG"] = function(msg)
    if not db then return end
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = cmd and cmd:lower() or ""
    rest = rest or ""
    if cmd == "" then
        OpenLogWindow(db.lastTab)
    elseif cmd == "pvp" or cmd == "runs" or cmd == "healers" then
        db.lastTab = cmd
        OpenLogWindow(cmd)
    elseif cmd == "help" then
        PrintHelp()
    elseif cmd == "on" then
        db.enabled = true
        CheckInstanceContext()
        Print(T("messages.enabled"))
    elseif cmd == "off" then
        db.enabled = false
        if logFrame then logFrame:Hide() end
        if toastFrame then toastFrame:Hide() end
        Print(T("messages.disabled"))
    elseif cmd == "mark" then
        SlashMark(rest)
    elseif cmd == "healer" then
        local info = UnitInfo("target")
        if not info or not info.name or info.isPlayer ~= true then
            Print(T("messages.healerNoTarget"))
        else
            manualHealer = { guid = info.guid, name = info.name }
            Print(string.format(T("messages.healerMarked"), info.name))
            CheckInstanceContext()
            CheckHeadsUp()
        end
    elseif cmd == "sync" then
        SyncNow()
    elseif cmd == "export" then
        ShowExport()
    elseif cmd == "debug" then
        PrintDebug()
    elseif cmd == "lang" then
        local lang = NormalizeLanguage(rest:lower())
        if lang and Skyes_WoWAssistant then
            Skyes_WoWAssistant:SetLanguage(lang)
            Print(string.format(T("messages.language"), lang))
            RefreshLogWindow()
        else
            Print(T("messages.langUsage"))
        end
    elseif cmd == "settings" or cmd == "config" then
        if Skyes_WoWAssistant then
            Skyes_WoWAssistant:OpenSettings(MODULE_ID)
        else
            Print(T("messages.settingsUnavailable"))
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
driver:RegisterEvent("GROUP_ROSTER_UPDATE")
driver:RegisterEvent("PLAYER_DEAD")
driver:RegisterEvent("ENCOUNTER_START")
driver:RegisterEvent("ENCOUNTER_END")
driver:RegisterEvent("NAME_PLATE_UNIT_ADDED")
driver:RegisterEvent("PLAYER_TARGET_CHANGED")
driver:RegisterEvent("PLAYER_FOCUS_CHANGED")
driver:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
driver:RegisterEvent("UNIT_HEALTH")
driver:RegisterEvent("UNIT_POWER_UPDATE")

driver:SetScript("OnEvent", function(_, event, ...)
    local arg1, arg2 = ...
    local arg5 = select(5, ...)
    if event == "ADDON_LOADED" then
        if arg1 ~= addonName then return end
        DeathLogDB = DeathLogDB or {}
        db = DeathLogDB
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = v end
        end
        db.pvp = db.pvp or {}
        db.runs = db.runs or {}
        db.marks = db.marks or {}
        db.nextId = db.nextId or 1
        activeTab = TAB_BUILDERS[db.lastTab] and db.lastTab or "healers"
    elseif not db then
        return
    elseif event == "PLAYER_LOGIN" then
        if Skyes_WoWAssistant then
            coreEnabled = Skyes_WoWAssistant:IsModuleEnabled(MODULE_ID)
        end
        CheckInstanceContext()
        CheckHeadsUp()
    elseif event == "PLAYER_ENTERING_WORLD"
        or event == "ZONE_CHANGED_NEW_AREA" then
        CheckInstanceContext()
        CheckHeadsUp()
    elseif event == "GROUP_ROSTER_UPDATE" then
        deadState = {}
        CheckInstanceContext()
        CheckHeadsUp()
    elseif event == "PLAYER_DEAD" then
        CaptureDeath()
    elseif event == "ENCOUNTER_START" then
        currentBoss = SafeString(arg2)
        encounterStartedEpoch = NowEpoch()
    elseif event == "ENCOUNTER_END" then
        encounterStartedEpoch = nil
        if currentRun and SafeNumber(arg5) == 1 then
            currentRun.bossKills = (currentRun.bossKills or 0) + 1
        end
        currentBoss = nil
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        CacheHostile(arg1)
    elseif event == "PLAYER_TARGET_CHANGED" then
        CacheHostile("target")
    elseif event == "PLAYER_FOCUS_CHANGED" then
        CacheHostile("focus")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        CacheHostile("mouseover")
    elseif event == "UNIT_HEALTH"
        or event == "UNIT_POWER_UPDATE" then
        if type(arg1) == "string"
            and (arg1 == "player" or arg1:sub(1, 5) == "party"
                or arg1:sub(1, 4) == "raid") then
            UpdateVitalsCache(arg1)
            if event == "UNIT_HEALTH" then
                CheckPartyDeaths()
            end
        end
    end
end)
