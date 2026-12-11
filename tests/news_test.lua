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

-- The real notes: the current version has an entry, and the body reads as text.
local real = assert(loadfile("./News.lua"))
local env2 = setmetatable({ C_Timer = { After = function() end } }, { __index = A.env })
local ns2 = setmetatable({ On = function() end }, { __index = ns })
setfenv(real, env2); real("Fostbraedr", ns2)
local toc = io.open("Fostbraedr_Forever.toc"):read("*a")
local tocVersion = toc:match("## Version: (%S+)")
assert(ns2.News.ENTRIES[1].version == tocVersion, "News.lua's newest entry is for the .toc version " .. tocVersion)
ns.Theme = ns.Theme or { Accent = function(s) return s end, Muted = function(s) return s end, Hex = function(_, s) return s end }
local text = ns2.News.Text({ ns2.News.ENTRIES[1] })
assert(text:find("Auctionator") and text:find("How to use it") and not text:find("#"), "headings rendered")
assert(text:find("don't have Auctionator", 1, true), "warns when Auctionator is missing")
print("ALL OK")
