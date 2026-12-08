-- Recruit tab logic: groupmates to rate, the shared recruit list, /who results,
-- messages, whispers, invites and "joined the guild". Run: lua-5.1 tests/recruit_test.lua
package.path = "./tests/?.lua;" .. package.path
local sim = require("sim")
local A = sim.NewClient("Ragnar", "Stormfjord", function(f, l) return f .. " " .. l end)
local B = sim.NewClient("Thorgrim", "Stormfjord", function(f, l) return f .. " " .. l end)
A.env.SlashCmdList.FOSTBRAEDR("brother add Thorgrim Stormfjord")
B.env.SlashCmdList.FOSTBRAEDR("brother add Ragnar Stormfjord")
sim.Run(15)
local RA, RB = A.ns.Recruit, B.ns.Recruit
A.guildName, B.guildName = "Stormfjord Kin", "Stormfjord Kin"

-- 1. Group with a stranger who has no guild: he's offered for rating, once.
A.grouped, A.partyFirst, A.partyLast = true, "Brokk", "Ironside"
A.unitGuild = {}
A.fire("GROUP_ROSTER_UPDATE")
sim.Run(3)
local mates = RA.Groupmates()
assert(#mates == 1 and mates[1].name == "Brokk Ironside", "Brokk should be offered")
-- leaving the dungeon: one nudge
A.toasts = {}
A.env.IsInInstance = function() return true, "party" end
A.fire("PLAYER_ENTERING_WORLD")
A.env.IsInInstance = function() return false, "none" end
A.fire("PLAYER_ENTERING_WORLD")
sim.Run(4)
assert(#A.toasts == 1 and A.toasts[1]:find("1 player"), "nudge after the dungeon")
A.fire("GROUP_LEFT")
assert(#A.toasts == 1, "only one nudge per player")
-- someone in another guild isn't offered
A.partyFirst, A.partyLast = "Gunnar", "Guilded"
A.unitGuild = { party1 = "Other Guild" }
A.fire("GROUP_ROSTER_UPDATE"); sim.Run(3)
assert(#RA.Groupmates() == 1, "guilded players aren't offered")
-- a brother in the group isn't either
A.partyFirst, A.partyLast = "Thorgrim", "Stormfjord"
A.unitGuild = {}
A.fire("GROUP_ROSTER_UPDATE"); sim.Run(3)
assert(#RA.Groupmates() == 1)

-- 2. Add him: the list syncs to the brother.
A.grouped, A.partyFirst, A.partyLast = false, nil, nil
RA.AddGroupmate("Brokk Ironside")
assert(#RA.Groupmates() == 0, "added: no longer offered")
sim.Run(5)
local c = RB.Get("Brokk Ironside")
assert(c and c.status == "new" and c.addedBy == "Ragnar Stormfjord", "Thorgrim sees Brokk")
assert(RB.Set("Thorgrim Stormfjord", {}) == nil, "family can't be added")
-- Thorgrim notes something and whispers him
local sent = {}
B.env.SendChatMessage = function(msg, kind, _, target) sent[#sent + 1] = { msg = msg, kind = kind, target = target } end
B.env.IsInInstance = function() return false, "none" end
RB.Set("Brokk Ironside", { note = "Good healer, chatty" })
local text = RB.WhisperText(RB.Get("Brokk Ironside"))
print("whisper:", text)
assert(text:find("Hi Brokk!") and text:find("<Stormfjord Kin>"))
assert(RB.Whisper("Brokk Ironside", text))
assert(sent[1].kind == "WHISPER" and sent[1].target == "Brokk Ironside")
sim.Run(5)
c = RA.Get("Brokk Ironside")
assert(c.status == "asked" and c.note == "Good healer, chatty" and c.by == "Thorgrim Stormfjord", "Ragnar sees it")
-- no whispers from inside instances
B.env.IsInInstance = function() return true, "party" end
assert(not RB.Whisper("Brokk Ironside", "hi"))
B.env.IsInInstance = function() return false, "none" end

-- 3. Invite and join.
local invited
A.env.C_GuildInfo = { Invite = function(n) invited = n end }
A.env.CanGuildInvite = function() return true end
assert(RA.Invite("Brokk Ironside") and invited == "Brokk Ironside")
assert(RA.Get("Brokk Ironside").status == "invited")
A.env.ERR_GUILD_JOIN_S = "%s has joined the guild."
A.fire("CHAT_MSG_SYSTEM", "Brokk has joined the guild.")
assert(RA.Get("Brokk Ironside").status == "joined", "joined (first name only in the message)")
sim.Run(5)
assert(RB.Get("Brokk Ironside").status == "joined")

-- 4. /who: only players without a guild, not the family.
local query
local results = {
    { fullName = "Sigrid Axe", fullGuildName = "", level = 30, classStr = "Mage", area = "Duskwood", filename = "MAGE" },
    { fullName = "Olaf Shield", fullGuildName = "Big Guild", level = 31, classStr = "Warrior", area = "Duskwood", filename = "WARRIOR" },
    { fullName = "Thorgrim Stormfjord", fullGuildName = "", level = 29, classStr = "Warrior", area = "Duskwood", filename = "WARRIOR" },
    { fullName = "Brokk Ironside", fullGuildName = "", level = 33, classStr = "Priest", area = "Duskwood", filename = "PRIEST" },
}
local toUi
A.env.C_FriendList = {
    SendWho = function(q) query = q end, SetWhoToUi = function(v) toUi = v end,
    GetNumWhoResults = function() return #results end, GetWhoInfo = function(i) return results[i] end,
}
assert(RA.Search({ zone = "Duskwood" }))
assert(query == '60-60 z-"Duskwood"', query)
assert(RA.WhoQuery({ minLevel = "35", maxLevel = "25" }) == "25-35")
assert(toUi == true)
A.fire("WHO_LIST_UPDATE")
assert(toUi == false, "/who goes back to normal afterwards")
local res = RA.WhoResults()
assert(res.total == 4 and res.guilded == 1 and #res.players == 2)
assert(res.players[1].name == "Brokk Ironside" and res.players[1].candidate.status == "joined")
assert(res.players[2].name == "Sigrid Axe")
A.fire("WHO_LIST_UPDATE")    -- someone else's /who: ignored
assert(RA.WhoResults() == res)

-- 5. Channel messages.
local S = A.ns.db.settings.recruit
S.focus, S.times, S.need, S.extra = "relaxed levelling", "evenings (EU)", "healers", "We have a Discord."
for i, m in ipairs(RA.Messages()) do
    print("msg " .. i .. ": " .. m)
    assert(#m <= 255 and m:find("Stormfjord Kin") and m:find("healers"))
    assert(not m:find("  ") and not m:find(" %."), "tidy spacing")
end
S.focus, S.times, S.need, S.extra = nil, nil, nil, nil
for _, m in ipairs(RA.Messages()) do print("bare: " .. m) assert(not m:find("nil") and not m:find("  ")) end
S.extra = string.rep("x", 300)
for _, m in ipairs(RA.Messages()) do assert(#m <= 255) end
S.extra = nil
A.env.GetChannelList = function() return 1, "General - Duskwood", false, 2, "Trade - City", false, 4, "LookingForGroup", false end
local ch = RA.Channels()
assert(#ch == 3 and ch[2].name == "Trade - City" and ch[3].id == 4)
local posts = {}
A.env.SendChatMessage = function(msg, kind, _, target) posts[#posts + 1] = { kind = kind, target = target } end
assert(RA.Post(ch[1], "hello"))
assert(posts[1].kind == "CHANNEL" and posts[1].target == 1)
local ok, err = RA.Post({ id = 9, name = "General - Elwynn Forest" }, "again")
assert(not ok and err:find("wait"), "General counts as one channel across zones")
assert(RA.Post(ch[2], "trade"))
sim.Run(301)
assert(RA.Post(ch[1], "later"))

-- 6. Remove.
RA.Remove("Brokk Ironside")
assert(RA.Get("Brokk Ironside") == nil and #RA.List() == 0)
sim.Run(5)
assert(RB.Get("Brokk Ironside") == nil, "removed for Thorgrim too")
-- removed people don't come back as groupmates to rate (he was dismissed by adding)
print("recruit_test OK")
