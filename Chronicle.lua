-- Fostbraedr: chronicle data model and local event recording.
--
-- Entry (stored in FostbraedrDB.entries[id], synced later as-is):
--   id     = author .. "#" .. n      unique across the family
--   author = "First Last"            character that recorded it
--   n      = per-author counter      1, 2, 3, ...
--   time   = server epoch seconds
--   kind   = "level" | "death" | "boss" | "loot" | "manual" | "tally" | "roll" | "rollwin"
--   plus kind-specific fields (level, zone, name, link, text, with, ...)
--
-- "tally" entries carry aggregated stats (quests, gold, minutes played) and are
-- written every 15 minutes and at logout. "roll" (our own item roll: roll,
-- rollType, link, boss) and "rollwin" (item roll we won: link, boss) come from
-- the game's Loot History (see Rolls.lua) and feed the Rivalry tab.
-- None of these three show in the timeline.
local ADDON, ns = ...

local TALLY_INTERVAL = 15 * 60

-- Kinds shown in the timeline; the rest (tally, roll, rollwin) are hidden data
-- that sync silently.
ns.TIMELINE_KINDS = { level = true, death = true, boss = true, loot = true, manual = true }

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------
function ns.AddEntry(kind, fields)
    local me = ns.me or ns.PlayerFullName()
    if not me then return end
    local db = ns.db
    local n = (db.counters[me] or 0) + 1
    db.counters[me] = n
    local e = fields or {}
    e.id, e.author, e.n, e.time, e.kind = me .. "#" .. n, me, n, GetServerTime(), kind
    db.entries[e.id] = e
    ns.Fire("ENTRY_ADDED", e)
    return e
end

-- All entries sorted oldest first (callers reverse for display).
function ns.SortedEntries()
    local list = {}
    for _, e in pairs(ns.db.entries) do list[#list + 1] = e end
    table.sort(list, function(a, b)
        if a.time ~= b.time then return a.time < b.time end
        if a.author ~= b.author then return a.author < b.author end
        return a.n < b.n
    end)
    return list
end

function ns.FirstName(fullName)
    return fullName and fullName:match("^(%S+)") or "?"
end

-------------------------------------------------------------------------------
-- Group helpers
-------------------------------------------------------------------------------
-- Names of brothers currently in our party/raid.
function ns.BrothersInGroup()
    local found = {}
    if not IsInGroup() then return found end
    local prefix, count = "party", GetNumSubgroupMembers()
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
    for i = 1, count do
        local unit = prefix .. i
        if not UnitIsUnit(unit, "player") then
            local name = ns.UnitFullCharName(unit)
            if name and ns.People.IsKin(name) then found[#found + 1] = name end
        end
    end
    return found
end

local function Zone()
    local zone = GetRealZoneText()
    if not zone or ns.IsSecret(zone) or zone == "" then return nil end
    return zone
end
ns.Zone = Zone

-------------------------------------------------------------------------------
-- Recording
-------------------------------------------------------------------------------
ns.On("PLAYER_LEVEL_UP", function(level)
    if ns.IsSecret(level) then level = nil end
    ns.AddEntry("level", { level = level or (UnitLevel("player") + 1), zone = Zone() })
end)

-- Battlegrounds and arenas: deaths there don't go in the chronicle (you die all
-- the time in PvP). By zone name too, for entries recorded before 0.5.5 and by
-- brothers on older versions, and for when the instance type is a secret.
local PVP_ZONES = {
    ["Warsong Gulch"] = true, ["Arathi Basin"] = true, ["Alterac Valley"] = true,
    ["Eye of the Storm"] = true, ["Strand of the Ancients"] = true, ["Isle of Conquest"] = true,
    ["Nagrand Arena"] = true, ["Blade's Edge Arena"] = true, ["Ruins of Lordaeron"] = true,
    ["Dalaran Arena"] = true, ["The Ring of Valor"] = true,
}
function ns.IsPvPZone(zone)
    return type(zone) == "string" and PVP_ZONES[zone] == true
end

function ns.InBattleground()
    local _, instanceType = IsInInstance()
    if not ns.IsSecret(instanceType) and (instanceType == "pvp" or instanceType == "arena") then return true end
    if UnitInBattleground then
        local bg = UnitInBattleground("player")
        if bg ~= nil and not ns.IsSecret(bg) then return true end
    end
    if IsActiveBattlefieldArena then
        local arena = IsActiveBattlefieldArena()
        if not ns.IsSecret(arena) and arena then return true end
    end
    return ns.IsPvPZone(Zone())
end

-- Does this entry count as a death (chronicle, Rivalry, pop-ups)?
function ns.CountsAsDeath(e)
    return e.kind == "death" and not ns.IsPvPZone(e.zone)
end

ns.On("PLAYER_DEAD", function()
    if ns.InBattleground() then return end
    local with = ns.BrothersInGroup()
    ns.AddEntry("death", { level = UnitLevel("player"), zone = Zone(), with = #with > 0 and with or nil })
end)

ns.On("ENCOUNTER_END", function(encounterID, encounterName, difficultyID, groupSize, success)
    if ns.IsSecret(success) or success ~= 1 then return end
    if ns.IsSecret(encounterName) then encounterName = nil end
    if ns.IsSecret(encounterID) then encounterID = nil end
    local with = ns.BrothersInGroup()
    ns.AddEntry("boss", {
        name = encounterName or "a boss",
        encounter = encounterID,
        zone = Zone(),
        with = #with > 0 and with or nil,
    })
end)

-- Notable loot: parse our own loot chat lines into item links.
local SELF_LOOT = { "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF" }
local function ItemLink(text)
    return text and text:match("(|c[^|]*|Hitem:.-|h|r)")
end

local function IsMount(classID, subclassID)
    local misc = Enum.ItemClass and Enum.ItemClass.Miscellaneous or 15
    local mount = Enum.ItemMiscellaneousSubclass and Enum.ItemMiscellaneousSubclass.Mount or 5
    return classID == misc and subclassID == mount
end

local function IsNotable(quality, classID, subclassID)
    if IsMount(classID, subclassID) then return true end
    return quality and quality >= (ns.db.settings.lootQuality or 4)
end

-- What the Rivalry "Epics" column counts: epic or better, or a mount, no matter
-- what the recording threshold is set to.
function ns.IsEpicLoot(e)
    return e.kind == "loot" and ((tonumber(e.quality) or 0) >= 4 or e.mount == true)
end

ns.On("CHAT_MSG_LOOT", function(text)
    if type(text) ~= "string" or ns.IsSecret(text) then return end
    local matched
    for _, key in ipairs(SELF_LOOT) do
        if ns.MatchFormat(text, _G[key]) then matched = true break end
    end
    if not matched then return end
    local link = ItemLink(text)
    local itemID = text:match("|Hitem:(%d+)")
    if not (link and itemID) then return end
    local zone = Zone()
    local item = Item:CreateFromItemID(tonumber(itemID))
    item:ContinueOnItemLoad(function()
        local _, _, quality, _, _, _, _, _, _, _, _, classID, subclassID = C_Item.GetItemInfo(link)
        if IsNotable(quality, classID, subclassID) then
            local with = ns.BrothersInGroup()
            ns.AddEntry("loot", { link = link, quality = quality, mount = IsMount(classID, subclassID) or nil,
                                  zone = zone, with = #with > 0 and with or nil })
        end
    end)
end)

-- Stats that go into tally entries.
local function Pending()
    return ns.db.pending
end

local function Bump(key, amount)
    local p = Pending()
    p[key] = (p[key] or 0) + amount
end

ns.On("QUEST_TURNED_IN", function()
    Bump("quests", 1)
end)

-- Gold earned: positive money changes while no merchant/mail/trade/AH/bank window is
-- open (quest rewards and looted coin count; selling and mail don't).
local lastMoney
local openWindows = {}
local function ExcludedTypes()
    local T = Enum.PlayerInteractionType or {}
    local set = {}
    for _, k in ipairs({ "Merchant", "MailInfo", "TradePartner", "Auctioneer", "Banker", "GuildBanker", "BlackMarketAuctioneer" }) do
        if T[k] then set[T[k]] = true end
    end
    return set
end
local excluded
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(t)
    excluded = excluded or ExcludedTypes()
    if excluded[t] then openWindows[t] = true end
end)
ns.On("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", function(t)
    openWindows[t] = nil
end)
ns.On("PLAYER_MONEY", function()
    local money = GetMoney()
    if lastMoney and money > lastMoney and next(openWindows) == nil then
        Bump("gold", money - lastMoney) -- copper
    end
    lastMoney = money
end)

local function FlushTally()
    local p = Pending()
    if next(p) == nil then return end
    local fields = {}
    for k, v in pairs(p) do fields[k] = v end
    wipe(p)
    ns.AddEntry("tally", fields)
end
ns.FlushTally = FlushTally

-- Played / together time, counted per minute.
local function MinuteTick()
    Bump("minutes", 1)
    if #ns.BrothersInGroup() > 0 then Bump("together", 1) end
end

ns.On("PLAYER_LOGIN", function()
    lastMoney = GetMoney()
    C_Timer.NewTicker(60, MinuteTick)
    C_Timer.NewTicker(TALLY_INTERVAL, FlushTally)
end)

ns.On("PLAYER_LOGOUT", FlushTally)

-- Totals per author from tally entries (plus our not-yet-flushed stats).
function ns.StatTotals(since)
    local totals = {}
    local function add(author, src)
        local t = totals[author] or {}
        totals[author] = t
        for _, k in ipairs({ "quests", "gold", "minutes", "together" }) do
            t[k] = (t[k] or 0) + (src[k] or 0)
        end
    end
    for _, e in pairs(ns.db.entries) do
        if e.kind == "tally" and (not since or e.time >= since) then add(e.author, e) end
    end
    if ns.me then add(ns.me, ns.db.pending) end
    return totals
end
