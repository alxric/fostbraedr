-- "What's new" window: shown once per update, never for development copies.
-- Run: lua-5.1 tests/news_test.lua
package.path = "./tests/?.lua;" .. package.path
local sim = require("sim")
local A = sim.NewClient("Ragnar", "Stormfjord", function(f, l) return f .. " " .. l end)
local ns = A.ns
local N = ns.News
local shown = {}
ns.ShowNews = function(entries) shown[#shown + 1] = entries end

N.ENTRIES = {
    { version = "0.9.0", title = "future", body = {} },
    { version = "0.8.0", title = "c", body = {} },
    { version = "0.7.1", title = "b", body = {} },
    { version = "0.7.0", title = "a", body = {} },
    { version = "0.6.0", title = "old", body = {} },
}
local function Titles(list)
    local t = {}
    for i, e in ipairs(list) do t[i] = e.title end
    return table.concat(t, ",")
end

-- Pending: every combination of "seen" (none / older / same / newer / junk) and current (numeric / dev).
assert(Titles(N.Pending(nil, "0.8.0")) == "c", "never recorded: just the newest up to this version")
assert(Titles(N.Pending("0.6.1", "0.8.0")) == "c,b,a", "everything since, newest first")
assert(Titles(N.Pending("0.7.0", "0.8.0")) == "c,b")
assert(Titles(N.Pending("0.8.0", "0.8.0")) == "", "nothing new")
assert(Titles(N.Pending("0.9.5", "0.8.0")) == "", "downgrade: nothing")
assert(Titles(N.Pending("dev", "0.8.0")) == "", "junk seen version: nothing")
assert(Titles(N.Pending("0.1.0", "0.9.0")) == "future,c,b", "at most three")
assert(Titles(N.Pending(nil, "dev")) == "" and Titles(N.Pending("0.6.0", "dev")) == "", "development copy: none")
assert(Titles(N.Pending(nil, "0.5.0")) == "", "older than all news")

-- Check: shows once, records the version, and leaves the record alone for "dev".
local st = ns.db.settings
ns.version = "dev"
N.Check()
assert(#shown == 0 and st.seenVersion == nil, "dev: no window, nothing recorded")
ns.version = "0.7.0"
N.Check()
assert(#shown == 1 and Titles(shown[1]) == "a" and st.seenVersion == "0.7.0", "first run of 0.7.0")
N.Check()
assert(#shown == 1, "only once")
ns.version = "0.8.0"
N.Check()
assert(#shown == 2 and Titles(shown[2]) == "c,b" and st.seenVersion == "0.8.0", "after updating")
ns.version = "0.8.1"
N.Check()
assert(#shown == 2 and st.seenVersion == "0.8.1", "an update with no news: no window, but recorded")

-- The real notes: the newest entry isn't for a version after the .toc's (a bugfix
-- release needs no news), entries are newest first, and every block reads as text.
local real = assert(loadfile("./News.lua"))
local env2 = setmetatable({ C_Timer = { After = function() end } }, { __index = A.env })
local ns2 = setmetatable({ On = function() end }, { __index = ns })
setfenv(real, env2); real("Fostbraedr", ns2)
local RN = ns2.News
local tocVersion = io.open("Fostbraedr_Forever.toc"):read("*a"):match("## Version: (%S+)")
assert(ns.Sync.CompareVersions(RN.ENTRIES[1].version, tocVersion) <= 0, "no news for a version newer than the .toc")
for i = 2, #RN.ENTRIES do
    assert(ns.Sync.CompareVersions(RN.ENTRIES[i - 1].version, RN.ENTRIES[i].version) > 0, "entries newest first")
end
local function Kinds(blocks)
    local t = {}
    for i, b in ipairs(blocks) do t[i] = b.kind end
    return table.concat(t, ",")
end
-- Auctionator: missing / too old / fine
A.env.Auctionator = nil
local blocks = RN.Blocks({ RN.ENTRIES[1] })
assert(blocks[1].kind == "hero" and blocks[1].version == RN.ENTRIES[1].version)
assert(Kinds(blocks):find("heading,step,step,step,heading"), "steps under a heading: " .. Kinds(blocks))
assert(blocks[#blocks].kind == "warning" and blocks[#blocks].text:find("isn't installed"), "missing Auctionator")
for _, b in ipairs(blocks) do assert(not (b.text or ""):find("^#"), "no raw markup") end
A.env.Auctionator = {}
blocks = RN.Blocks({ RN.ENTRIES[1] })
assert(blocks[#blocks].kind == "warning" and blocks[#blocks].text:find("Update Auctionator"), "old Auctionator")
A.env.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() end } } }
blocks = RN.Blocks({ RN.ENTRIES[1] })
assert(blocks[#blocks].kind ~= "warning", "no warning when Auctionator works")
-- two versions in one window: a hero each, with a gap between
local two = RN.Blocks({ { version = "0.8.0", title = "B", body = { "x" } }, { version = "0.7.0", title = "A", body = { "y" } } })
assert(Kinds(two) == "hero,text,gap,gap,hero,text", Kinds(two))

-- Downgrades keep the newer record, so going back up doesn't repeat the news.
N.ENTRIES = { { version = "0.8.0", title = "c", body = {} } }
st.seenVersion = "0.8.0"
shown = {}
ns.version = "0.7.0"
N.Check()
assert(st.seenVersion == "0.8.0", "downgrade keeps the record")
ns.version = "0.8.0"
N.Check()
assert(#shown == 0, "no repeat after going back up")

-- The login hook runs Check a few seconds after login.
st.seenVersion = "0.7.0"
ns.version = "0.8.0"
A.fire("PLAYER_LOGIN")
assert(#shown == 0, "not straight away")
sim.Run(6)
assert(#shown == 1 and st.seenVersion == "0.8.0", "shown after the delay")
print("ALL OK")
