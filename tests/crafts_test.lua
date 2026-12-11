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
assert(list[1].item == 1001 or list[1].item == 100)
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

print("ALL OK")
