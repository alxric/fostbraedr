-- Fostbraedr: guild recruiting (the Recruit tab's data and actions).
--
-- Recruit list: "recruit" entries in the chronicle data, so they sync between
-- brothers like everything else (hidden from the timeline). Each entry is a
-- snapshot of one candidate: { who, status, note, class, level, zone, src }.
-- The newest entry per player wins; status "removed" takes them off the list.
--
-- Groupmates: the people you group with are remembered on this computer
-- (db.recruitRecent) so you can rate them afterwards ("played with them, liked
-- them"). Only people who aren't in a guild, or whose guild we couldn't see.
--
-- The game only lets addons /who, whisper strangers, post in channels and send
-- guild invites from a click, so everything here runs from a button.
local ADDON, ns = ...

local R = {}
ns.Recruit = R

R.STATUS = {
    new     = { label = "On the list",    color = "text" },
    asked   = { label = "Asked",          color = "accent" },
    later   = { label = "Maybe later",    color = "muted" },
    invited = { label = "Invited",        color = "accent" },
    joined  = { label = "Joined",         color = "good" },
    no      = { label = "Not interested", color = "bad" },
}
local STATUS_ORDER = { new = 1, asked = 2, invited = 3, later = 4, joined = 5, no = 6 }

local NOTE_MAX = 120
local RECENT_KEEP = 3 * 86400       -- forget groupmates after 3 days
local RECENT_MAX = 80
local MAX_LEVEL = 60                -- Find players only looks for max-level players
R.MAX_LEVEL = MAX_LEVEL
local POST_COOLDOWN = 5 * 60        -- per channel, so you don't spam it
R.NOTE_MAX, R.POST_COOLDOWN = NOTE_MAX, POST_COOLDOWN

local function Plain(v)
    if v == nil or ns.IsSecret(v) then return nil end
    return v
end

local function Key(name) return ns.NameKey(name) end

local function Settings() return ns.db.settings.recruit end

-------------------------------------------------------------------------------
-- Who counts
-------------------------------------------------------------------------------
local function MyGuild()
    if not (IsInGuild and IsInGuild()) then return nil end
    local g = Plain((GetGuildInfo("player")))
    if g == "" then return nil end
    return g
end
R.MyGuild = MyGuild

-- Us, our other characters and the family are never candidates.
local function IsUsOrKin(name)
    local k = Key(name)
    if not k then return true end
    if ns.me and Key(ns.me) == k then return true end
    for c in pairs(ns.db.myChars or {}) do
        if Key(c) == k then return true end
    end
    return ns.People.IsKin(name) and true or false
end
R.IsUsOrKin = IsUsOrKin

-------------------------------------------------------------------------------
-- The recruit list
-------------------------------------------------------------------------------
local function Newer(a, b)
    if (a.time or 0) ~= (b.time or 0) then return (a.time or 0) > (b.time or 0) end
    if a.author ~= b.author then return a.author > b.author end
    return (a.n or 0) > (b.n or 0)
end

-- [key] = candidate { name, status, note, class, level, zone, src, by, time, addedBy, added }
local function Build()
    local byKey = {}
    for _, e in pairs(ns.db.entries) do
        if e.kind == "recruit" and type(e.who) == "string" then
            local k = Key(e.who)
            if k then
                local c = byKey[k]
                if not c then
                    c = { entries = {} }
                    byKey[k] = c
                end
                c.entries[#c.entries + 1] = e
            end
        end
    end
    for k, c in pairs(byKey) do
        table.sort(c.entries, function(a, b) return Newer(b, a) end) -- oldest first
        local first, last = c.entries[1], c.entries[#c.entries]
        c.name = last.who
        c.status = R.STATUS[last.status] and last.status or (last.status == "removed" and "removed" or "new")
        c.note = type(last.note) == "string" and last.note or nil
        c.by, c.time = last.author, last.time or 0
        c.addedBy, c.added = first.author, first.time or 0
        for _, e in ipairs(c.entries) do  -- latest known details
            if type(e.class) == "string" then c.class = e.class end
            if type(e.level) == "number" then c.level = e.level end
            if type(e.zone) == "string" then c.zone = e.zone end
            if type(e.src) == "string" then c.src = c.src or e.src end
        end
        c.entries = nil
        if c.status == "removed" then byKey[k] = nil end
    end
    return byKey
end

function R.Get(name)
    local k = Key(name)
    return k and Build()[k] or nil
end

-- Candidates, open ones first (on the list, asked, invited, later), then joined
-- and not interested; newest change first within each.
function R.List()
    local list = {}
    for _, c in pairs(Build()) do list[#list + 1] = c end
    table.sort(list, function(a, b)
        local oa, ob = STATUS_ORDER[a.status] or 9, STATUS_ORDER[b.status] or 9
        if oa ~= ob then return oa < ob end
        if a.time ~= b.time then return a.time > b.time end
        return a.name < b.name
    end)
    return list
end

-- Add or update a candidate. fields: status, note, class, level, zone, src.
-- Returns the new entry (nil for us and the family).
function R.Set(name, fields)
    name = ns.NormalizeName(name)
    if not name or IsUsOrKin(name) then return nil end
    fields = fields or {}
    local cur = R.Get(name) or {}
    local note = fields.note
    if note == nil then note = cur.note end
    if type(note) == "string" then
        note = note:gsub("|", "/"):sub(1, NOTE_MAX)
        if note:match("^%s*$") then note = nil end
    end
    local e = ns.AddEntry("recruit", {
        who = name,
        status = fields.status or cur.status or "new",
        note = note or nil,
        class = fields.class or cur.class,
        level = fields.level or cur.level,
        zone = fields.zone or cur.zone,
        src = fields.src or cur.src,
    })
    ns.Fire("RECRUIT_CHANGED")
    return e
end

function R.Remove(name)
    local name2 = ns.NormalizeName(name)
    if not name2 or not R.Get(name2) then return end
    ns.AddEntry("recruit", { who = name2, status = "removed" })
    ns.Fire("RECRUIT_CHANGED")
end

ns.Listen("ENTRY_ADDED", function(e, fromPeer)
    if fromPeer and e.kind == "recruit" then ns.Fire("RECRUIT_CHANGED") end
end)

-------------------------------------------------------------------------------
-- Groupmates
-------------------------------------------------------------------------------
local function Recent() return ns.db.recruitRecent end

local function Prune()
    local now, list = GetServerTime(), {}
    for k, r in pairs(Recent()) do
        if type(r) ~= "table" or now - (r.seen or 0) > RECENT_KEEP then
            Recent()[k] = nil
        else
            list[#list + 1] = { k = k, seen = r.seen or 0 }
        end
    end
    if #list > RECENT_MAX then
        table.sort(list, function(a, b) return a.seen > b.seen end)
        for i = RECENT_MAX + 1, #list do Recent()[list[i].k] = nil end
    end
end

-- Remember everyone in our party/raid (except us and the family).
function R.ScanGroup()
    if not IsInGroup() then return 0 end
    local prefix, count = "party", GetNumSubgroupMembers()
    if IsInRaid() then prefix, count = "raid", GetNumGroupMembers() end
    local now, seen, zone = GetServerTime(), 0, ns.Zone()
    for i = 1, count do
        local unit = prefix .. i
        if not UnitIsUnit(unit, "player") then
            local name = ns.UnitFullCharName(unit)
            if name and not IsUsOrKin(name) then
                local k = Key(name)
                local r = Recent()[k] or { name = name, first = now }
                Recent()[k] = r
                r.name, r.seen = name, now
                local _, classFile = UnitClass(unit)
                r.class = Plain(classFile) or r.class
                local level = Plain(UnitLevel(unit))
                if type(level) == "number" and level > 0 then r.level = level end
                r.zone = zone or r.zone
                -- Guild info is only reliable for players near us.
                local visible = Plain(UnitIsVisible and UnitIsVisible(unit))
                if visible then
                    local g = GetGuildInfo(unit)
                    if not ns.IsSecret(g) then r.guild = (g and g ~= "") and g or false end
                end
                seen = seen + 1
            end
        end
    end
    Prune()
    return seen
end

-- Groupmates to rate: not in a guild (or unknown), not ours, not on the list, not skipped.
function R.Groupmates()
    Prune()
    local onList, list = Build(), {}
    for k, r in pairs(Recent()) do
        if not r.skipped and not onList[k] and (r.guild == false or r.guild == nil)
            and not IsUsOrKin(r.name) then
            list[#list + 1] = r
        end
    end
    table.sort(list, function(a, b) return (a.seen or 0) > (b.seen or 0) end)
    return list
end

function R.Skip(name)
    local r = Recent()[Key(name) or ""]
    if r then r.skipped = true end
    ns.Fire("RECRUIT_CHANGED")
end

function R.AddGroupmate(name, note)
    local r = Recent()[Key(name) or ""] or { name = name }
    return R.Set(r.name, { class = r.class, level = r.level, zone = r.zone, src = "group",
                           note = note or (r.zone and ("Grouped in " .. r.zone) or "Grouped with us") })
end

-- After a dungeon (or when the group breaks up): nudge to rate new groupmates.
local function NudgeAfterGroup()
    if not MyGuild() then return end
    R.ScanGroup()
    local fresh = 0
    for _, r in ipairs(R.Groupmates()) do
        if not r.nudged then
            r.nudged = true
            fresh = fresh + 1
        end
    end
    if fresh > 0 then
        ns.Notify(("%d %s you played with %s no guild"):format(fresh, fresh == 1 and "player" or "players",
            fresh == 1 and "has" or "have"), "info",
            { detail = "Open the Recruit tab to rate them", tab = "recruit" })
    end
end

local wasInInstance = false
local scanPending = false
local function ScanSoon()
    if scanPending then return end
    scanPending = true
    C_Timer.After(2, function()
        scanPending = false
        R.ScanGroup()
        ns.Fire("RECRUIT_CHANGED")
    end)
end
ns.On("GROUP_ROSTER_UPDATE", ScanSoon)
ns.On("PLAYER_ENTERING_WORLD", function()
    local inInstance = IsInInstance()
    local now = (ns.IsSecret(inInstance) or inInstance) and true or false
    if wasInInstance and not now then C_Timer.After(3, NudgeAfterGroup) end
    wasInInstance = now
    ScanSoon()
end)
ns.OnOptional("GROUP_LEFT", function() NudgeAfterGroup() end)
ns.On("PLAYER_LOGIN", function()
    -- guild info of people nearby arrives late: look again every 30 s while grouped
    C_Timer.NewTicker(30, function() if IsInGroup() then R.ScanGroup() end end)
end)

-------------------------------------------------------------------------------
-- /who search
-------------------------------------------------------------------------------
local whoPending, whoResults = nil, nil

local function WhoQuery(opts)
    local parts = {}
    local lo, hi = tonumber(opts.minLevel), tonumber(opts.maxLevel)
    if lo and hi then parts[#parts + 1] = ("%d-%d"):format(math.min(lo, hi), math.max(lo, hi))
    elseif lo then parts[#parts + 1] = ("%d-%d"):format(lo, lo) end
    if opts.zone and opts.zone ~= "" then parts[#parts + 1] = ('z-"%s"'):format(opts.zone:gsub('"', "")) end
    if opts.class and opts.class ~= "" then parts[#parts + 1] = ('c-"%s"'):format(opts.class:gsub('"', "")) end
    return table.concat(parts, " ")
end
R.WhoQuery = WhoQuery

-- Send a /who (must come from a click). The results arrive with WHO_LIST_UPDATE.
function R.Search(opts)
    local F = C_FriendList
    if not (F and F.SendWho) then return false, "this client has no /who for addons" end
    opts = opts or {}
    local query = WhoQuery({ minLevel = opts.minLevel or MAX_LEVEL, maxLevel = opts.maxLevel or MAX_LEVEL,
                             zone = opts.zone, class = opts.class })
    if F.SetWhoToUi then F.SetWhoToUi(true) end
    whoPending = { query = query, time = GetTime() }
    local ok, err = pcall(F.SendWho, query)
    if not ok then
        whoPending = nil
        if F.SetWhoToUi then F.SetWhoToUi(false) end
        return false, tostring(err)
    end
    -- no answer (searches are throttled): give /who back to the chat window
    local mine = whoPending
    C_Timer.After(10, function()
        if whoPending == mine then
            whoPending = nil
            if F.SetWhoToUi then F.SetWhoToUi(false) end
        end
    end)
    return true, query
end

local function ReadWho(i)
    local F = C_FriendList
    if F and F.GetWhoInfo then
        local info = F.GetWhoInfo(i)
        if type(info) == "table" then
            return info.fullName, info.fullGuildName, info.level, info.classStr, info.area, info.filename
        end
    end
    if GetWhoInfo then
        local name, guild, level, _, class, zone, classFile = GetWhoInfo(i)
        return name, guild, level, class, zone, classFile
    end
end

-- Last search: { query, total, players = { { name, level, class, classFile, zone, guild, candidate } } }
function R.WhoResults() return whoResults end

ns.OnOptional("WHO_LIST_UPDATE", function()
    if not whoPending then return end
    local F = C_FriendList
    if F.SetWhoToUi then F.SetWhoToUi(false) end
    local n = (F.GetNumWhoResults and F.GetNumWhoResults()) or 0
    local res = { query = whoPending.query, total = n, players = {}, guilded = 0 }
    whoPending = nil
    for i = 1, n do
        local name, guild, level, class, zone, classFile = ReadWho(i)
        name = Plain(name)
        if type(name) == "string" and not IsUsOrKin(name) then
            guild = Plain(guild)
            if guild and guild ~= "" then
                res.guilded = res.guilded + 1
            else
                res.players[#res.players + 1] = {
                    name = ns.NormalizeName(name) or name, level = Plain(level), class = Plain(class),
                    classFile = Plain(classFile), zone = Plain(zone), candidate = R.Get(name),
                }
            end
        end
    end
    table.sort(res.players, function(a, b) return (a.level or 0) > (b.level or 0) end)
    whoResults = res
    ns.Fire("RECRUIT_WHO")
end)

-------------------------------------------------------------------------------
-- Messages
-------------------------------------------------------------------------------
local function Squash(s) return (s:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""):gsub(" ([%.,!])", "%1")) end

local function GuildName()
    local s = Settings()
    if s.guild and s.guild ~= "" then return s.guild end
    return MyGuild() or "our guild"
end
R.GuildName = GuildName

local function Field(k)
    local v = Settings()[k]
    if type(v) ~= "string" then return nil end
    v = v:gsub("|", "/"):gsub("^%s+", ""):gsub("%s+$", "")
    return v ~= "" and v or nil
end

local function Cap(s) return s and (s:sub(1, 1):upper() .. s:sub(2)) end

-- Three ways to say it; empty fields drop out. Each fits one chat line (255).
function R.Messages()
    local g, focus, times, need, extra = GuildName(), Field("focus"), Field("times"), Field("need"), Field("extra")
    local list = {
        Squash(("<%s>%s is recruiting!%s%s%s /w me for info or an invite."):format(g,
            focus and (" (" .. focus .. ")") or "",
            need and (" Looking for " .. need .. ".") or "",
            times and (" We play " .. times .. ".") or "",
            extra and (" " .. extra) or "")),
        Squash(("Looking for a friendly guild? <%s> is a %s guild%s.%s%s Whisper me!"):format(g,
            focus or "small, relaxed",
            need and (" looking for " .. need) or "",
            times and (" Usually on " .. times .. ".") or "",
            extra and (" " .. extra) or "")),
        Squash(("<%s> wants you!%s%s%s%s Whisper for an invite."):format(g,
            focus and (" " .. Cap(focus) .. ".") or "",
            need and (" Need: " .. need .. ".") or "",
            times and (" " .. Cap(times) .. ".") or "",
            extra and (" " .. extra) or "")),
    }
    for i, m in ipairs(list) do list[i] = m:sub(1, 255) end
    return list
end

R.DEFAULT_WHISPER = "Hi {name}! I'm in <{guild}>, a {focus} guild. Would you like to join us? No pressure :)"

-- The whisper for one candidate, from the template.
function R.WhisperText(c)
    local tpl = Field("whisper") or R.DEFAULT_WHISPER
    local classText = c.class and (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c.class] or c.class) or "adventurer"
    local values = {
        name = ns.FirstName(c.name), guild = GuildName(), focus = Field("focus") or "friendly",
        times = Field("times") or "", level = c.level and tostring(c.level) or "", class = classText:lower(),
        zone = c.zone or "",
    }
    local text = tpl:gsub("{(%a+)}", function(k) return values[k:lower()] end)
    return Squash(text):sub(1, 255)
end

local function InInstance()
    local inInstance = IsInInstance()
    return ns.IsSecret(inInstance) or inInstance and true or false
end

-- Whisper a player (from a click) and mark them as asked.
function R.Whisper(name, text, details)
    if not text or text:match("^%s*$") then return false, "nothing to send" end
    if InInstance() then return false, "addons can't whisper from inside an instance" end
    local ok, err = pcall(SendChatMessage, text:sub(1, 255), "WHISPER", nil, name)
    if not ok then return false, tostring(err) end
    local cur = R.Get(name)
    local f = details and { class = details.classFile or details.class, level = details.level, zone = details.zone,
                            src = details.src } or {}
    if not cur or cur.status == "new" then f.status = "asked" end
    R.Set(name, f)
    return true
end

-- Guild invite (from a click).
function R.Invite(name)
    if not MyGuild() then return false, "you're not in a guild" end
    if CanGuildInvite and not CanGuildInvite() then return false, "your guild rank can't invite" end
    local fn = (C_GuildInfo and C_GuildInfo.Invite) or GuildInvite
    if not fn then return false, "this client has no guild invite for addons" end
    local ok, err = pcall(fn, name)
    if not ok then return false, tostring(err) end
    R.Set(name, { status = "invited" })
    return true
end

-- Joined channels: { { id, name } }.
function R.Channels()
    local list, vals = {}, { GetChannelList() }
    local i = 1
    while i <= #vals do
        local id, name = vals[i], vals[i + 1]
        if type(id) == "number" and type(name) == "string" then
            list[#list + 1] = { id = id, name = name }
            i = i + 2
            if type(vals[i]) == "boolean" then i = i + 1 end -- newer clients add "disabled"
        else
            i = i + 1
        end
    end
    return list
end

local function ChannelKey(name) return (name:match("^(%S+)") or name):lower() end

-- Seconds until we should post in this channel again (0 = go ahead).
function R.PostWait(channelName)
    local last = ns.db.recruitPosts[ChannelKey(channelName)]
    if type(last) ~= "number" then return 0 end
    return math.max(0, POST_COOLDOWN - (GetServerTime() - last))
end

function R.Post(channel, text)
    if not text or text:match("^%s*$") then return false, "nothing to post" end
    local wait = R.PostWait(channel.name)
    if wait > 0 then return false, ("you posted there %d min ago; wait %d more min"):format(
        math.floor((POST_COOLDOWN - wait) / 60), math.ceil(wait / 60)) end
    local ok, err = pcall(SendChatMessage, text:sub(1, 255), "CHANNEL", nil, channel.id)
    if not ok then return false, tostring(err) end
    ns.db.recruitPosts[ChannelKey(channel.name)] = GetServerTime()
    return true
end

-------------------------------------------------------------------------------
-- "X has joined the guild." / "X declines your guild invitation."
-------------------------------------------------------------------------------
local function FindCandidate(who)
    local c = R.Get(who)
    if c then return c end
    -- the message may hold only the first name
    local first = who:lower()
    for _, cand in ipairs(R.List()) do
        if ns.FirstName(cand.name):lower() == first then return cand end
    end
end

ns.On("CHAT_MSG_SYSTEM", function(text)
    if type(text) ~= "string" or ns.IsSecret(text) then return end
    for fmt, status in pairs({ ERR_GUILD_JOIN_S = "joined", ERR_GUILD_DECLINE_S = "no" }) do
        local args = ns.MatchFormat(text, _G[fmt])
        if args and args[1] then
            local c = FindCandidate(args[1])
            if c and c.status ~= status then R.Set(c.name, { status = status }) end
            return
        end
    end
end)
