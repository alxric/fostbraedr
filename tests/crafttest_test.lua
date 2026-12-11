-- /fost crafttest with the modern profession API and items Auctionator has no
-- price for (it used to stop with "bad argument #1 to 'tostring'").
-- Run: lua-5.1 tests/crafttest_test.lua
package.path = "./tests/?.lua;" .. package.path
local sim = require("sim")
local A = sim.NewClient("Ragnar", "Stormfjord", function(f, l) return f .. " " .. l end)
local env, ns = A.env, A.ns
local ch = assert(loadfile("./Diagnostics.lua")); setfenv(ch, env); ch("Fostbraedr", ns)
local shown
ns.ShowTextWindow = function(title, text) shown = text print("[" .. title .. "]\n" .. text) end
env.C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Leatherworking" } end,
    GetAllRecipeIDs = function() return { 1, 2 } end,
    GetRecipeInfo = function() return { learned = true } end,
    GetRecipeSchematic = function(id)
        return { outputItemID = 800 + id, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
            { required = true, reagentType = 1, quantityRequired = 2, reagents = { { itemID = 2318 } } } } }
    end,
    IsTradeSkillLinked = function() return false end,
    IsNPCCrafting = function() return false end,
}
-- Auctionator returns nothing at all for items it has no price for
env.Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(_, id) if id == 2318 then return 25 end end,
    GetVendorPriceByItemID = function() end,
    GetAuctionAgeByItemID = function() end,
    RegisterForDBUpdate = function() end,
} } }
env.SlashCmdList.FOSTBRAEDR("crafttest")
assert(shown and not shown:find("Error"), "crafttest finished without an error")
assert(shown:find("Open profession: Leatherworking, 2 recipes read", 1, true))
assert(shown:find("item 801 x1%-1, AH nil, age nil: 2x 2318 %(AH 25, vendor nil%)"))
print("ALL OK")
