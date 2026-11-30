-- Battleground deaths stay out of the chronicle, and the "don't release" warning
-- with its cover over the Release button. Run: lua-5.1 tests/rollwarning_test.lua
package.path = "./tests/?.lua;" .. package.path
local sim = require("sim")
local A = sim.NewClient("Ragnar", "Stormfjord", function(f, l) return f .. " " .. l end)
local env, ns = A.env, A.ns

-- frames that remember Show/Hide and scripts
local function Mock(name)
    local m = { shown = true, scripts = {} }
    m.Show = function(self) self.shown = true end
    m.Hide = function(self) self.shown = false end
    m.IsShown = function(self) return self.shown end
    m.SetScript = function(self, k, f) self.scripts[k] = f end
    m.HookScript = m.SetScript
    m.IsEnabled = function() return true end
    m.SetText = function(self, t) self.text = t end
    m.CreateTexture = function() return Mock() end
    m.CreateFontString = function() return Mock() end
    return setmetatable(m, { __index = function() return function() end end })
end
local frames = {}
env.CreateFrame = function(_, name) local f = Mock() frames[#frames + 1] = f if name then env[name] = f end return f end
local function ButtonLabelled(text)
    for _, f in ipairs(frames) do local l = rawget(f, "label") if type(l) == "table" and rawget(l, "text") == text then return f end end
end
env.UIParent = Mock()
env.STANDARD_TEXT_FONT = "x"
env.SOUNDKIT = { RAID_WARNING = 1 }
local sounds = 0
env.PlaySound = function() sounds = sounds + 1 end
env.PixelUtil = { SetHeight = function() end, SetWidth = function() end }
env.UnitIsDead = function() return false end
env.UnitIsGhost = function() return false end
local inst = "none"
env.IsInInstance = function() return inst ~= "none", inst end
local zone = "Elwynn Forest"
env.GetRealZoneText = function() return zone end
local popup = Mock(); popup.button1 = Mock()
local popupUp = false
env.StaticPopup_Visible = function(which) if which == "DEATH" and popupUp then return "StaticPopup1", popup end end
for _, f in ipairs({ "Theme.lua", "Toast.lua", "RollWarning.lua", "ChronicleUI.lua" }) do
    local ch = assert(loadfile("./" .. f)); setfenv(ch, env); ch("Fostbraedr", ns)
end
local function Deaths()
    local n = 0
    for _, e in pairs(ns.db.entries) do if e.kind == "death" then n = n + 1 end end
    return n
end

-- 1. Battlegrounds
inst = "pvp"
A.fire("PLAYER_DEAD"); A.fire("PLAYER_ALIVE")
assert(Deaths() == 0, "death in a battleground should not be recorded")
inst, zone = "none", "Warsong Gulch"     -- type unreadable, zone name gives it away
A.fire("PLAYER_DEAD"); A.fire("PLAYER_ALIVE")
assert(Deaths() == 0)
zone = "Westfall"
A.fire("PLAYER_DEAD"); A.fire("PLAYER_ALIVE")
assert(Deaths() == 1, "normal death should be recorded")
-- an old one from Arathi Basin (before this version) is hidden everywhere
ns.Sync.Accept({ author = "Ragnar Stormfjord", n = 99, time = env.GetServerTime(), kind = "death", zone = "Arathi Basin", level = 30 })
local rows = 0
for _, r in ipairs(ns.BuildChronicleRows()) do if r.entry.kind == "death" then rows = rows + 1 end end
assert(rows == 1, "battleground death should not get a chronicle row")
local riv = ns.ComputeRivalry()
local total = 0
for _, st in pairs(riv) do if type(st) == "table" and st.deaths then total = total + st.deaths end end
assert(total == 1, "battleground death should not count in Rivalry, got " .. total)

-- 2. Roll warning
local warn = env.FostbraedrRollWarning
inst = "party"
A.fire("START_LOOT_ROLL", 7, 60000)
assert(not warn or not warn:IsShown(), "no warning while alive")
A.fire("PLAYER_DEAD")
warn = env.FostbraedrRollWarning
assert(warn and warn:IsShown(), "warning when dead with a roll open")
assert(sounds == 1)
-- the death popup appears: the Release button gets covered
popupUp = true
ns.CheckRollWarning()
local shield, confirm = env.FostbraedrReleaseShield, env.FostbraedrReleaseConfirm
assert(shield and shield:IsShown(), "Release should be covered")
shield.scripts.OnClick()
assert(confirm:IsShown(), "clicking the cover asks first")
-- roll ends: safe, cover gone
A.fire("CANCEL_LOOT_ROLL", 7)
assert(warn:IsShown() and not shield:IsShown() and not confirm:IsShown(), "safe message, cover gone")
sim.Run(8)
ns.CheckRollWarning()      -- the sim doesn't drive OnUpdate
assert(not warn:IsShown(), "safe message goes away")
A.fire("PLAYER_ALIVE")

-- unlock: cover goes away for this death
A.fire("START_LOOT_ROLL", 8, 60000)
A.fire("PLAYER_DEAD")
assert(shield:IsShown())
shield.scripts.OnClick()
ButtonLabelled("Unlock Release").scripts.OnClick()
assert(not shield:IsShown() and not confirm:IsShown(), "unlocked: Release can be clicked")
ns.CheckRollWarning()
assert(warn:IsShown() and not shield:IsShown(), "warning stays, cover stays away")
A.fire("PLAYER_ALIVE")      -- released anyway
assert(not warn:IsShown() and not shield:IsShown(), "releasing hides everything")
-- roll times out (secret id case: unknown -> 60 s fallback)
A.fire("PLAYER_DEAD")
assert(warn:IsShown())
sim.Run(70)
-- OnUpdate isn't driven by the sim; check by hand
ns.CheckRollWarning()
assert(not shield:IsShown(), "cover gone when the roll's time is up")
-- outside instances: no warning
A.fire("PLAYER_ALIVE"); inst = "none"
A.fire("START_LOOT_ROLL", 9, 60000); A.fire("PLAYER_DEAD")
assert(not warn:IsShown(), "no warning outside dungeons")
print("rollwarning_test OK")
