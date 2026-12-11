-- Fostbraedr: crafting profit (the Crafts tab's data).
--
-- Recipes: read whenever you open a profession window (the game only lists
-- recipes while it's open). Stored as hidden "craft" entries in the chronicle
-- data so brothers' recipes sync like everything else. An entry only carries
-- the recipes that are new or changed since the last one:
--   { prof = "Leatherworking", add = { [itemID] = "min-max;reagentID:count,..." } }
-- A character's recipe book is the union of the entries authored as him (newest
-- wins per item). Sync relays entries between brothers and trusts the family not
-- to forge authors; entries dated in the future are ignored so a bad clock (or a
-- forged entry) can't outrank your own rescans forever.
-- Recipes are only ever added, so a partly filtered recipe list does no harm.
--
-- Prices: from Auctionator's saved scan data (Auctionator.API.v1). Without
-- Auctionator there are no prices, and the tab says so.
local ADDON, ns = ...

local C = {}
ns.Crafts = C

local CALLER = "Fostbraedr"         -- Auctionator wants a caller id on every API call
local AH_CUT = 0.05                 -- the auction house keeps 5% of the sale
local PER_ENTRY = 30                -- recipes per entry, to keep sync messages small
local MAX_REAGENTS = 12
local MAX_ID = 2^31 - 1             -- item IDs are 32-bit; anything bigger is junk
local MAX_COUNT = 1000              -- reagents per craft / items made per craft
local PROF_MAX = 40
C.AH_CUT = AH_CUT

local function ItemIDFromLink(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function Plain(v)
    if v == nil or ns.IsSecret(v) then return nil end
    return v
end

-- A whole, positive item ID (rejects NaN, inf, fractions and junk keys from the wire).
function C.ValidID(id)
    return type(id) == "number" and id >= 1 and id <= MAX_ID and id == math.floor(id)
end

-- Profession names come from brothers' clients: plain text, short.
local function CleanProf(p)
    if type(p) ~= "string" then return nil end
    p = p:gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if p == "" or #p > PROF_MAX then return nil end
    return p
end

-------------------------------------------------------------------------------
-- Recipe encoding: "min-max;id:count,id:count"
-------------------------------------------------------------------------------
function C.Encode(r)
    local parts = {}
    for i, m in ipairs(r.mats) do parts[i] = m.id .. ":" .. m.count end
    return ("%d-%d;%s"):format(r.min, r.max, table.concat(parts, ","))
end

-- Returns { min, max, mats = { {id, count}, ... } } or nil for anything malformed.
function C.Decode(s)
    if type(s) ~= "string" or #s > 400 then return nil end
    local lo, hi, rest = s:match("^(%d+)%-(%d+);(.*)$")
    lo, hi = tonumber(lo), tonumber(hi)
    if not lo or lo < 1 or hi < lo or hi > 100 then return nil end
    local mats = {}
    for id, count in rest:gmatch("(%d+):(%d+)") do
        id, count = tonumber(id), tonumber(count)
        if not C.ValidID(id) or count < 1 or count > MAX_COUNT then return nil end
        mats[#mats + 1] = { id = id, count = count }
    end
    if #mats == 0 or #mats > MAX_REAGENTS then return nil end
    return { min = lo, max = hi, mats = mats }
end

-------------------------------------------------------------------------------
-- Reading the open profession window
-------------------------------------------------------------------------------
-- Is the open window someone else's (a linked/guild profession, or an NPC's)?
local function ViewingOthers()
    local T = C_TradeSkillUI
    for _, f in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
        if T and T[f] then
            local ok, v = pcall(T[f])
            if ok and Plain(v) then return true end
        end
    end
    if IsTradeSkillLinked then
        local ok, v = pcall(IsTradeSkillLinked)
        if ok and Plain(v) then return true end
    end
    return false
end

local function ProfessionName()
    local T = C_TradeSkillUI
    if T and T.GetBaseProfessionInfo then
        local ok, info = pcall(T.GetBaseProfessionInfo)
        if ok and type(info) == "table" and Plain(info.professionName) and info.professionName ~= "" then
            return info.professionName
        end
    end
    if T and T.GetTradeSkillLine then
        local ok, _, name = pcall(T.GetTradeSkillLine)
        if ok and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then return name end
    end
    if GetTradeSkillLine then
        local ok, name = pcall(GetTradeSkillLine)
        if ok and type(name) == "string" and name ~= "" and name ~= "UNKNOWN" then return name end
    end
end

-- Modern client: C_TradeSkillUI with recipe IDs.
local function ReadModern(out)
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return false end
    local ok, ids = pcall(T.GetAllRecipeIDs)
    if not ok or type(ids) ~= "table" or #ids == 0 then return false end
    for _, id in ipairs(ids) do
        local ok2, info = pcall(T.GetRecipeInfo, id)
        if ok2 and type(info) == "table" and info.learned and not info.isRecraft then
            local r
            if T.GetRecipeSchematic then
                local ok3, s = pcall(T.GetRecipeSchematic, id, false)
                if ok3 and type(s) == "table" and s.outputItemID then
                    r = { item = s.outputItemID, min = s.quantityMin or 1, max = s.quantityMax or s.quantityMin or 1, mats = {} }
                    for _, slot in ipairs(s.reagentSlotSchematics or {}) do
                        -- basic (required) reagents only; optional/finishing ones don't count
                        if slot.required or slot.reagentType == 1 then
                            local first = slot.reagents and slot.reagents[1]
                            if first and first.itemID and (slot.quantityRequired or 0) > 0 then
                                r.mats[#r.mats + 1] = { id = first.itemID, count = slot.quantityRequired }
                            else
                                r.incomplete = true
                            end
                        end
                    end
                end
            end
            if not r and T.GetRecipeItemLink and T.GetRecipeNumReagents and T.GetRecipeReagentInfo then
                local item = ItemIDFromLink(T.GetRecipeItemLink(id))
                if item then
                    local lo, hi = 1, 1
                    if T.GetRecipeNumItemsProduced then lo, hi = T.GetRecipeNumItemsProduced(id) end
                    r = { item = item, min = lo or 1, max = hi or lo or 1, mats = {} }
                    for i = 1, T.GetRecipeNumReagents(id) or 0 do
                        local _, _, count = T.GetRecipeReagentInfo(id, i)
                        local mat = T.GetRecipeReagentItemLink and ItemIDFromLink(T.GetRecipeReagentItemLink(id, i))
                        if mat and count then r.mats[#r.mats + 1] = { id = mat, count = count } else r.incomplete = true end
                    end
                end
            end
            if r and #r.mats > 0 then out[#out + 1] = r end
        end
    end
    return true
end

-- Classic-style client: GetTradeSkillInfo by list index.
local function ReadClassic(out)
    if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillItemLink and GetTradeSkillNumReagents) then return false end
    local n = GetNumTradeSkills() or 0
    for i = 1, n do
        local _, kind = GetTradeSkillInfo(i)
        if kind ~= "header" and kind ~= "subheader" then
            local item = ItemIDFromLink(GetTradeSkillItemLink(i))
            if item then
                local lo, hi = 1, 1
                if GetTradeSkillNumMade then lo, hi = GetTradeSkillNumMade(i) end
                local r = { item = item, min = lo or 1, max = hi or lo or 1, mats = {} }
                for j = 1, GetTradeSkillNumReagents(i) or 0 do
                    local _, _, count = GetTradeSkillReagentInfo(i, j)
                    local mat = ItemIDFromLink(GetTradeSkillReagentItemLink(i, j))
                    if mat and count then r.mats[#r.mats + 1] = { id = mat, count = count } else r.incomplete = true end
                end
                if #r.mats > 0 then out[#out + 1] = r end
            end
        end
    end
    return n > 0
end

-- Recipes in the open window: profession name, list of { item, min, max, mats }.
-- Returns nil and a reason when there's nothing we can use.
function C.ReadOpenWindow()
    if ViewingOthers() then return nil, "someone else's profession" end
    local prof = ProfessionName()
    if not prof then return nil, "no profession name" end
    local raw = {}
    if not ReadModern(raw) or #raw == 0 then
        raw = {}
        ReadClassic(raw)
    end
    -- Keep recipes we read completely (a reagent not loaded yet would understate the
    -- cost) and that survive a round trip; one recipe per item, the first one listed.
    local list, seen = {}, {}
    for _, r in ipairs(raw) do
        if not r.incomplete and not seen[r.item] and C.ValidID(r.item) and C.Decode(C.Encode(r)) then
            seen[r.item] = true
            r.incomplete = nil
            list[#list + 1] = r
        end
    end
    return prof, list
end

-------------------------------------------------------------------------------
-- Recipe books (from entries)
-------------------------------------------------------------------------------
-- [char] = { [prof] = { [itemID] = recipe } }
function C.Books()
    local entries, latest = {}, GetServerTime() + 86400
    for _, e in pairs(ns.db.entries) do
        if e.kind == "craft" and type(e.author) == "string" and CleanProf(e.prof) and type(e.add) == "table"
            and type(e.time) == "number" and e.time <= latest then
            entries[#entries + 1] = e
        end
    end
    table.sort(entries, function(a, b)
        if (a.time or 0) ~= (b.time or 0) then return (a.time or 0) < (b.time or 0) end
        if a.author ~= b.author then return a.author < b.author end
        return (a.n or 0) < (b.n or 0)
    end)
    local books = {}
    for _, e in ipairs(entries) do
        -- the author's own recipes only: nobody writes another character's book
        local who, prof = e.author, CleanProf(e.prof)
        books[who] = books[who] or {}
        local book = books[who][prof] or {}
        books[who][prof] = book
        for key, s in pairs(e.add) do
            local item = tonumber(key)
            local r = C.ValidID(item) and C.Decode(s)
            if r then book[item] = r end
        end
    end
    return books
end

-- Save what the open window shows: one or more entries with the new/changed recipes.
-- Returns the number of recipes added or changed.
function C.Record(prof, list)
    local me = ns.me
    if not me or not prof or #list == 0 then return 0 end
    local known = (C.Books()[me] or {})[prof] or {}
    local add, count = {}, 0
    for _, r in ipairs(list) do
        local s = C.Encode(r)
        local cur = known[r.item]
        if not cur or C.Encode(cur) ~= s then
            add[r.item] = s
            count = count + 1
            if count % PER_ENTRY == 0 then
                ns.AddEntry("craft", { prof = prof, add = add })
                add = {}
            end
        end
    end
    if next(add) then ns.AddEntry("craft", { prof = prof, add = add }) end
    if count > 0 then ns.Fire("CRAFTS_CHANGED") end
    return count
end

function C.ScanOpenWindow()
    local prof, list = C.ReadOpenWindow()
    if not prof then return 0 end
    return C.Record(prof, list)
end

-- The window fills in a moment after it opens, and again when filters change.
local scanPending = false
local function ScanSoon()
    if scanPending then return end
    scanPending = true
    C_Timer.After(1, function()
        scanPending = false
        local ok, err = pcall(C.ScanOpenWindow)
        if not ok then ns.Print("Couldn't read the profession window: %s", tostring(err)) end
    end)
end
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    ns.OnOptional(event, ScanSoon)
end

ns.Listen("ENTRY_ADDED", function(e, fromPeer)
    if fromPeer and e.kind == "craft" then ns.Fire("CRAFTS_CHANGED") end
end)

-------------------------------------------------------------------------------
-- Prices (Auctionator)
-------------------------------------------------------------------------------
local function API()
    local a = Auctionator
    return type(a) == "table" and type(a.API) == "table" and type(a.API.v1) == "table" and a.API.v1 or nil
end

-- "ok", "missing" (not installed / not loaded) or "old" (installed, no price API)
function C.AuctionatorState()
    local api = API()
    if api and api.GetAuctionPriceByItemID then return "ok" end
    if Auctionator ~= nil then return "old" end
    return "missing"
end

-- What's wrong with Auctionator, as a sentence for the player (nil when it's fine).
function C.AuctionatorProblem()
    local state = C.AuctionatorState()
    if state == "missing" then
        return "Auctionator isn't installed or is turned off. The Crafts tab takes its prices from Auctionator, "
            .. "so without it costs and profit can't be worked out."
    elseif state == "old" then
        return "This version of Auctionator doesn't share its prices with other addons. "
            .. "Update Auctionator to see costs and profit."
    end
end

local function Call(fn, ...)
    local api = API()
    if not (api and api[fn]) then return nil end
    local ok, v = pcall(api[fn], CALLER, ...)
    if ok and type(v) == "number" then return v end
    return nil  -- always one value, so callers can pass it straight to tostring()
end

function C.AuctionPrice(itemID) return Call("GetAuctionPriceByItemID", itemID) end
function C.VendorPrice(itemID) return Call("GetVendorPriceByItemID", itemID) end
function C.PriceAge(itemID) return Call("GetAuctionAgeByItemID", itemID) end

-- Cheapest way to get one: vendor or auction house. Returns price, "vendor"/"ah".
function C.MaterialPrice(itemID)
    local ah, vendor = C.AuctionPrice(itemID), C.VendorPrice(itemID)
    if vendor and vendor > 0 and (not ah or vendor <= ah) then return vendor, "vendor" end
    if ah and ah > 0 then return ah, "ah" end
end

-------------------------------------------------------------------------------
-- The profit list
-------------------------------------------------------------------------------
-- One row per crafted item:
-- { item, prof, crafters = { char, ... }, recipe, cost, mats = { {id, count, price, src} },
--   missing = n mats without a price, sell = AH price each, made = average made,
--   income = after the AH cut, profit, age }
function C.List()
    local byItem = {}
    for who, profs in pairs(C.Books()) do
        for prof, book in pairs(profs) do
            for item, r in pairs(book) do
                local row = byItem[item]
                if not row then
                    row = { item = item, crafters = {}, recipes = {} }
                    byItem[item] = row
                end
                row.crafters[#row.crafters + 1] = who
                row.recipes[who] = { recipe = r, prof = prof }
            end
        end
    end
    local list = {}
    for _, row in pairs(byItem) do
        table.sort(row.crafters, function(a, b)
            local am, bm = a == ns.me, b == ns.me
            if am ~= bm then return am end
            return a < b
        end)
        -- your own recipe if you know it, else the first crafter's
        local pick = row.recipes[row.crafters[1]]
        row.recipe, row.prof, row.recipes = pick.recipe, pick.prof, nil
        local r = row.recipe
        row.cost, row.missing, row.mats = 0, 0, {}
        for _, m in ipairs(r.mats) do
            local price, src = C.MaterialPrice(m.id)
            row.mats[#row.mats + 1] = { id = m.id, count = m.count, price = price, src = src }
            if price then row.cost = row.cost + price * m.count else row.missing = row.missing + 1 end
        end
        row.made = (r.min + r.max) / 2
        row.sell = C.AuctionPrice(row.item)
        row.age = C.PriceAge(row.item)
        if row.sell then
            row.income = math.floor(row.sell * row.made * (1 - AH_CUT))
            if row.missing == 0 then row.profit = row.income - row.cost end
        end
        list[#list + 1] = row
    end
    -- known profit first (highest first), then those we can't work out
    table.sort(list, function(a, b)
        if (a.profit ~= nil) ~= (b.profit ~= nil) then return a.profit ~= nil end
        if a.profit and a.profit ~= b.profit then return a.profit > b.profit end
        if a.prof ~= b.prof then return a.prof < b.prof end
        return a.item < b.item
    end)
    return list
end

-- Professions in the recipe books, sorted.
function C.Professions()
    local seen, list = {}, {}
    for _, profs in pairs(C.Books()) do
        for prof in pairs(profs) do
            if not seen[prof] then seen[prof] = true list[#list + 1] = prof end
        end
    end
    table.sort(list)
    return list
end
