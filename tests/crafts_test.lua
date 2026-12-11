-- Crafts: reading recipes from the profession window, syncing them to a brother,
-- and the profit list from Auctionator prices. Run: lua-5.1 tests/crafts_test.lua
package.path = "./tests/?.lua;" .. package.path
local sim = require("sim")
local A = sim.NewClient("Ragnar", "Stormfjord", function(f, l) return f .. " " .. l end)
local B = sim.NewClient("Thorgrim", "Stormfjord", function(f, l) return f .. " " .. l end)
A.env.SlashCmdList.FOSTBRAEDR("brother add Thorgrim Stormfjord")
B.env.SlashCmdList.FOSTBRAEDR("brother add Ragnar Stormfjord")
sim.Run(15)

local function CraftEntries(c)
    local n = 0
    for _, e in pairs(c.ns.db.entries) do if e.kind == "craft" then n = n + 1 end end
    return n
end

-- A classic-style profession window: a header, then recipes.
-- recipe = { item, min, max, mats = { {id, count}, ... } }
local function OpenWindow(c, prof, recipes)
    local env = c.env
    local lines = { { header = true } }
    for _, r in ipairs(recipes) do lines[#lines + 1] = r end
    env.GetTradeSkillLine = function() return prof, 150, 300 end
    env.GetNumTradeSkills = function() return #lines end
    env.GetTradeSkillInfo = function(i) return "x", lines[i].header and "header" or "optimal" end
    env.GetTradeSkillItemLink = function(i) return lines[i].item and ("|cff|Hitem:%d::|h[x]|h|r"):format(lines[i].item) end
    env.GetTradeSkillNumMade = function(i) return lines[i].min, lines[i].max end
    env.GetTradeSkillNumReagents = function(i) return #(lines[i].mats or {}) end
    env.GetTradeSkillReagentInfo = function(i, j) return "mat", nil, lines[i].mats[j][2], 0 end
    env.GetTradeSkillReagentItemLink = function(i, j) return "item:" .. lines[i].mats[j][1] end
    c.fire("TRADE_SKILL_SHOW")
    sim.Run(3)
end

local LW = {
    { item = 100, min = 1, max = 1, mats = { { 1, 4 }, { 2, 1 } } },  -- 4 leather + 1 thread
    { item = 101, min = 1, max = 1, mats = { { 1, 10 } } },
    { item = 102, min = 2, max = 2, mats = { { 3, 1 } } },            -- makes 2
    { item = 103, min = 1, max = 1, mats = { { 4, 1 } } },            -- material nobody sells
}

-- 1. Opening Leatherworking records the recipes once, and they reach the brother.
OpenWindow(A, "Leatherworking", LW)
assert(CraftEntries(A) == 1, "one entry for four recipes")
local book = A.ns.Crafts.Books()["Ragnar Stormfjord"]["Leatherworking"]
assert(book[100] and book[100].mats[1].count == 4 and book[102].max == 2)
sim.Run(5)
local bbook = B.ns.Crafts.Books()["Ragnar Stormfjord"]
assert(bbook and bbook.Leatherworking[101], "brother has the recipes")

-- 2. Opening it again adds nothing; a new recipe adds one small entry.
OpenWindow(A, "Leatherworking", LW)
assert(CraftEntries(A) == 1, "nothing new, no entry")
local more = { LW[1], LW[2], LW[3], LW[4], { item = 104, min = 1, max = 1, mats = { { 1, 2 } } } }
OpenWindow(A, "Leatherworking", more)
assert(CraftEntries(A) == 2, "one entry for the new recipe")
local last
for _, e in pairs(A.ns.db.entries) do if e.kind == "craft" and (not last or e.n > last.n) then last = e end end
assert(last.add[104] and not last.add[100], "only the new recipe is sent")
-- a filtered list (fewer recipes) forgets nothing
OpenWindow(A, "Leatherworking", { LW[1] })
assert(A.ns.Crafts.Books()["Ragnar Stormfjord"].Leatherworking[103], "recipes are never dropped")

-- 3. Lots of recipes are split over several entries.
local big = {}
for i = 1, 70 do big[i] = { item = 1000 + i, min = 1, max = 1, mats = { { 5, 1 } } } end
OpenWindow(B, "Tailoring", big)
assert(CraftEntries(B) == 2 + 3, "70 recipes in 3 entries (plus A's 2 synced)")

-- 4. Someone else's profession window isn't recorded.
A.env.IsTradeSkillLinked = function() return true end
OpenWindow(A, "Leatherworking", { { item = 999, min = 1, max = 1, mats = { { 1, 1 } } } })
assert(not A.ns.Crafts.Books()["Ragnar Stormfjord"].Leatherworking[999], "linked window ignored")
A.env.IsTradeSkillLinked = nil

-- 5. Without Auctionator: no prices, and the state says so.
local C = A.ns.Crafts
assert(C.AuctionatorState() == "missing")
for _, r in ipairs(C.List()) do assert(r.profit == nil) end
A.env.Auctionator = {}
assert(C.AuctionatorState() == "old")

-- 6. With Auctionator: costs, vendor prices, the 5% cut, sorted by profit.
local ah = { [1] = 100, [2] = 500, [3] = 40, [100] = 2000, [101] = 900, [102] = 100, [104] = 50, [1001] = 9999 }
local vendor = { [2] = 50 }   -- thread is cheaper at the vendor
A.env.Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(caller, id) assert(caller == "Fostbraedr") return ah[id] end,
    GetVendorPriceByItemID = function(_, id) return vendor[id] end,
} } }
assert(C.AuctionatorState() == "ok")
local list = C.List()
local by = {}
for i, r in ipairs(list) do by[r.item] = r r.pos = i end
-- 100: 4*100 + 50 (vendor) = 450; sells 2000*0.95 = 1900; profit 1450
assert(by[100].cost == 450 and by[100].mats[2].src == "vendor", "vendor thread")
assert(by[100].income == 1900 and by[100].profit == 1450)
-- 101: 1000 cost, 855 income: a loss
assert(by[101].profit == 855 - 1000)
-- 102 makes 2: 2*100*0.95 = 190 - 40 = 150
assert(by[102].profit == 150)
-- 103: material has no price -> no profit, at the end
assert(by[103].missing == 1 and by[103].profit == nil)
-- brother's recipe 1001 shows too, with him as the crafter
assert(by[1001] and by[1001].crafters[1] == "Thorgrim Stormfjord")
assert(list[1].item == 100, "highest profit first")
assert(by[100].pos < by[102].pos and by[102].pos < by[101].pos and by[101].pos < by[103].pos, "sorted by profit")
for i = 2, #list do
    local a, b = list[i - 1], list[i]
    if a.profit == nil then assert(b.profit == nil, "unknown profit last") end
end
-- Auctionator erroring doesn't break the list
A.env.Auctionator.API.v1.GetAuctionPriceByItemID = function() error("boom") end
assert(#C.List() > 0)

-- 7. Junk from the wire is ignored.
assert(C.Decode("1-1;") == nil and C.Decode("x") == nil and C.Decode("0-1;1:1") == nil and C.Decode(5) == nil)
B.ns.Sync.Accept({ author = "Ragnar Stormfjord", n = 999, time = 1, kind = "craft", who = "Ragnar Stormfjord", prof = "Leatherworking", add = { [5] = "garbage", x = "1-1;1:1" } })
assert(B.ns.Crafts.Books()["Ragnar Stormfjord"].Leatherworking[5] == nil)

-- 8. Nobody writes someone else's recipe book: an entry from Thorgrim claiming
-- to be Ragnar's counts as Thorgrim's, and doesn't make Ragnar's scans re-add.
local before = CraftEntries(A)
A.ns.Sync.Accept({ author = "Thorgrim Stormfjord", n = 500, time = A.env.GetServerTime(), kind = "craft", who = "Ragnar Stormfjord",
    prof = "Leatherworking", add = { [100] = "1-1;9:9" } })
assert(A.ns.Crafts.Books()["Ragnar Stormfjord"].Leatherworking[100].mats[1].id == 1, "Ragnar's own recipe stays")
OpenWindow(A, "Leatherworking", more)
OpenWindow(A, "Leatherworking", more)
assert(CraftEntries(A) == before + 1, "rescans add nothing")

-- 8b. A forged entry as us, dated far in the future, can't make rescans add entries forever.
A.ns.Sync.Accept({ author = "Ragnar Stormfjord", n = 400, time = 9e15, kind = "craft", prof = "Leatherworking", add = { [100] = "1-1;666:999" } })
before = CraftEntries(A)
OpenWindow(A, "Leatherworking", more)
OpenWindow(A, "Leatherworking", more)
assert(CraftEntries(A) == before, "future-dated entry ignored")

-- 9. Junk keys and numbers from the wire never break the list.
A.ns.Sync.Accept({ author = "Thorgrim Stormfjord", n = 501, time = 5, kind = "craft", prof = "Leatherworking",
    add = { nan = "1-1;2:3", inf = "1-1;2:3", ["1.5"] = "1-1;2:3", ["-5"] = "1-1;2:3", [7] = "1-1;2:" .. ("9"):rep(390) } })
local tb = A.ns.Crafts.Books()["Thorgrim Stormfjord"].Leatherworking
local n = 0
for _ in pairs(tb) do n = n + 1 end
assert(n == 1 and tb[100], "only Thorgrim's sane recipe is kept")
assert(C.Decode("1-1;2:1001") == nil and C.Decode("1-1;4294967296:1") == nil and C.Decode("1-1;2:0") == nil)
A.ns.Sync.Accept({ author = "Thorgrim Stormfjord", n = 502, time = 6, kind = "craft", prof = "|TInterface\\x:200|t", add = { [300] = "1-1;2:1" } })
A.ns.Sync.Accept({ author = "Thorgrim Stormfjord", n = 503, time = 7, kind = "craft", prof = ("x"):rep(41), add = { [301] = "1-1;2:1" } })
for _, p in ipairs(C.Professions()) do assert(not p:find("|", 1, true) and #p <= 40, "profession names are plain and short") end
assert(#C.List() > 0)

-- 10. Read problems: two recipes for one item, a reagent not loaded yet, nothing made.
before = CraftEntries(A)
local twin = { { item = 50, min = 1, max = 1, mats = { { 1, 2 } } }, { item = 50, min = 1, max = 1, mats = { { 2, 3 } } } }
for _ = 1, 3 do OpenWindow(A, "Alchemy", twin) end
assert(CraftEntries(A) == before + 1, "two recipes for one item: one entry, not one per scan")
assert(C.Books()["Ragnar Stormfjord"].Alchemy[50].mats[1].id == 1, "the first one listed")
local env = A.env
OpenWindow(A, "Alchemy", { { item = 51, min = 1, max = 1, mats = { { 1, 2 }, { 2, 1 } } } })
local saved = env.GetTradeSkillReagentItemLink
assert(C.Books()["Ragnar Stormfjord"].Alchemy[51])
before = CraftEntries(A)
env.GetNumTradeSkills = function() return 2 end
env.GetTradeSkillReagentItemLink = function(i, j) if j == 2 then return nil end return "item:1" end
env.GetTradeSkillItemLink = function(i) return i == 2 and "item:52" or nil end
env.GetTradeSkillNumReagents = function() return 2 end
env.GetTradeSkillReagentInfo = function() return "mat", nil, 1, 0 end
A.fire("TRADE_SKILL_SHOW"); sim.Run(3)
assert(CraftEntries(A) == before and not C.Books()["Ragnar Stormfjord"].Alchemy[52], "half-read recipe skipped")
env.GetTradeSkillReagentItemLink = saved
OpenWindow(A, "Alchemy", { { item = 53, min = 0, max = 0, mats = { { 1, 1 } } } })
OpenWindow(A, "Alchemy", { { item = 53, min = 0, max = 0, mats = { { 1, 1 } } } })
assert(CraftEntries(A) == before, "a recipe we can't store is skipped, not re-added every scan")

-- 11. The modern profession API (C_TradeSkillUI).
local D = sim.NewClient("Brokk", "Stormfjord", function(f, l) return f .. " " .. l end)
D.env.C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Blacksmithing" } end,
    GetAllRecipeIDs = function() return { 1, 2, 3, 4 } end,
    GetRecipeInfo = function(id) return { learned = id ~= 3, isRecraft = id == 4 } end,
    GetRecipeSchematic = function(id)
        return { outputItemID = 700 + id, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            { required = true, reagentType = 1, quantityRequired = 3, reagents = { { itemID = 11 } } },
            { required = false, reagentType = 0, quantityRequired = 1, reagents = { { itemID = 12 } } },  -- optional
        } }
    end,
    IsNPCCrafting = function() return false end,
}
D.fire("TRADE_SKILL_SHOW"); sim.Run(3)
local bs = D.ns.Crafts.Books()["Brokk Stormfjord"].Blacksmithing
assert(bs[701] and bs[702] and not bs[703] and not bs[704], "learned, non-recraft recipes")
assert(#bs[701].mats == 1 and bs[701].mats[1].id == 11 and bs[701].mats[1].count == 3, "optional reagents left out")
D.env.C_TradeSkillUI.IsNPCCrafting = function() return true end
D.env.C_TradeSkillUI.GetAllRecipeIDs = function() return { 9 } end
D.fire("TRADE_SKILL_SHOW"); sim.Run(3)
assert(not D.ns.Crafts.Books()["Brokk Stormfjord"].Blacksmithing[709], "NPC crafting window ignored")
D.env.C_TradeSkillUI.IsNPCCrafting = function() return false end
-- a required reagent not loaded yet: the recipe is skipped
D.env.C_TradeSkillUI.GetAllRecipeIDs = function() return { 5 } end
D.env.C_TradeSkillUI.GetRecipeSchematic = function(id)
    return { outputItemID = 705, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
        { required = true, reagentType = 1, quantityRequired = 2, reagents = { { itemID = 11 } } },
        { required = true, reagentType = 1, quantityRequired = 1, reagents = {} } } }
end
D.fire("TRADE_SKILL_SHOW"); sim.Run(3)
assert(not D.ns.Crafts.Books()["Brokk Stormfjord"].Blacksmithing[705], "half-read modern recipe skipped")
-- the modern API lists nothing usable: fall back to the classic functions
D.env.C_TradeSkillUI.GetRecipeInfo = function() return { learned = false } end
OpenWindow(D, "Blacksmithing", { { item = 720, min = 1, max = 1, mats = { { 11, 1 } } } })
assert(D.ns.Crafts.Books()["Brokk Stormfjord"].Blacksmithing[720], "classic fallback")

-- 12. Your own recipe is the one shown when a brother knows the same item differently
-- (Aaron sorts before Ragnar, so this isn't just alphabetical).
A.ns.db.entries["Aaron Stormfjord#1"] = { id = "Aaron Stormfjord#1", author = "Aaron Stormfjord", n = 1, time = A.env.GetServerTime() + 60,
    kind = "craft", prof = "Leatherworking", add = { [100] = "1-1;9:9" } }
ah[5] = 1
local list2 = C.List()
for _, r in ipairs(list2) do
    if r.item == 100 then
        assert(r.crafters[1] == "Ragnar Stormfjord" and r.recipe.mats[1].id == 1, "own recipe wins")
    end
end

print("ALL OK")
