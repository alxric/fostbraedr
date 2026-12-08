-- Fostbraedr: Recruit tab. Three views (Recruit list, Find players, Message) and,
-- under the first two, a bar for the selected player: note, whisper, invite, status.
-- Data and actions live in Recruit.lua.
local ADDON, ns = ...

local ROW_HEIGHT = 26
local DETAIL_H = 100

local function R() return ns.Recruit end

local function Colored(name, classFile)
    local r, g, b = ns.ClassColor(classFile)
    return ("|cff%02x%02x%02x%s|r"):format(r * 255, g * 255, b * 255, name)
end

-- "level 32 Priest"
local function LevelClass(level, classFile, classText)
    local cls = classText or ns.ClassName(classFile)
    if level and cls then return ("level %s %s"):format(level, cls) end
    if level then return "level " .. level end
    return cls or ""
end

local function StatusText(status)
    local st = R().STATUS[status]
    if not st then return "" end
    local c = ns.Theme.colors[st.color] or ns.Theme.colors.text
    return ("|cff%02x%02x%02x%s|r"):format(c[1] * 255, c[2] * 255, c[3] * 255, st.label)
end

local function Report(ok, err, what)
    if not ok then ns.Print("%s: %s.", what, tostring(err)) end
    return ok
end

-------------------------------------------------------------------------------
-- List rows (shared by the list and search views)
-------------------------------------------------------------------------------
local function PaintRow(row)
    local d = row.data
    local alpha = 0
    if d and not d.heading then
        if row.selected then alpha = 0.10 elseif row.hover then alpha = 0.06 elseif d.odd then alpha = 0.025 end
    end
    row.bg:SetColorTexture(1, 1, 1, alpha)
end

local function MakeRowInit(tab)
    return function(row, data)
        local T = ns.Theme
        if not row.name then
            row:EnableMouse(true)
            row.bg = T.Fill(row, { 0, 0, 0, 0 })
            row.name = T.Text(row, 12)
            row.name:SetPoint("LEFT", 6, 0)
            row.name:SetWidth(150)
            row.name:SetWordWrap(false)
            row.info = T.Text(row, 11, T.colors.muted)
            row.info:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
            row.info:SetPoint("RIGHT", -130, 0)
            row.info:SetWordWrap(false)
            row.right = T.Text(row, 11, T.colors.muted)
            row.right:SetPoint("RIGHT", -6, 0)
            row.right:SetJustifyH("RIGHT")
            row.right:SetWidth(122)
            row.right:SetWordWrap(false)
            row.heading = T.Text(row, 10, T.colors.accent)
            row.heading:SetPoint("BOTTOMLEFT", 2, 4)
            row.add = T.Button(row, "Add", 50, 20)
            row.add:SetPoint("RIGHT", -60, 0)
            row.skip = T.Button(row, "Skip", 50, 20)
            row.skip:SetPoint("RIGHT", -6, 0)
            row.add:SetScript("OnClick", function(self)
                local d = self:GetParent().data
                if d and d.mate then R().AddGroupmate(d.mate.name) end
            end)
            row.skip:SetScript("OnClick", function(self)
                local d = self:GetParent().data
                if d and d.mate then R().Skip(d.mate.name) end
            end)
            row:SetScript("OnEnter", function(self) self.hover = true PaintRow(self) end)
            row:SetScript("OnLeave", function(self) self.hover = nil PaintRow(self) end)
            row:SetScript("OnClick", function(self)
                local d = self.data
                if d and d.person then tab.Select(d.person) end
            end)
        end
        row.data = data
        local isHeading = data.heading and true or false
        row.heading:SetShown(isHeading)
        row.name:SetShown(not isHeading)
        row.info:SetShown(not isHeading)
        row.right:SetShown(not isHeading and not data.mate)
        row.add:SetShown(data.mate and true or false)
        row.skip:SetShown(data.mate and true or false)
        if isHeading then
            row.heading:SetText(data.heading:upper())
        else
            local p = data.person
            row.name:SetText(Colored(p.name, p.classFile))
            row.info:SetText(data.info or "")
            row.right:SetText(data.right or "")
        end
        row.selected = not isHeading and tab.selected and ns.NameKey(tab.selected.name) == ns.NameKey(data.person.name)
        PaintRow(row)
    end
end

local function MakeList(parent, tab)
    local scrollBox = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT")
    scrollBox:SetPoint("BOTTOMRIGHT", -14, 0)
    local scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", MakeRowInit(tab))
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
    local empty = ns.Theme.Text(parent, 12, ns.Theme.colors.muted)
    empty:SetPoint("CENTER", scrollBox, "CENTER")
    empty:SetWidth(420)
    empty:SetJustifyH("CENTER")
    return function(rows, emptyText)
        scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
        empty:SetText(#rows == 0 and emptyText or "")
        empty:SetShown(#rows == 0)
    end
end

-- Rows for the Recruit list view: groupmates to rate, then the list.
function ns.BuildRecruitRows()
    local rows, now = {}, GetServerTime()
    local mates = R().Groupmates()
    if #mates > 0 then
        rows[#rows + 1] = { heading = ("From your groups: no guild (%d)"):format(#mates) }
        for _, m in ipairs(mates) do
            local bits = { LevelClass(m.level, m.class) }
            if m.zone then bits[#bits + 1] = "in " .. m.zone end
            bits[#bits + 1] = ns.TimeAgo(now - (m.seen or now))
            if m.guild == nil then bits[#bits + 1] = "guild unknown" end
            rows[#rows + 1] = { mate = m, info = table.concat(bits, " \194\183 "),
                person = { name = m.name, classFile = m.class, level = m.level, zone = m.zone, src = "group" } }
        end
    end
    local list = R().List()
    rows[#rows + 1] = { heading = ("Recruit list (%d)"):format(#list) }
    for _, c in ipairs(list) do
        local info = LevelClass(c.level, c.class)
        info = (info ~= "" and (info .. "  ") or "") .. StatusText(c.status)
        if c.note then info = info .. "  " .. ns.Theme.Muted(c.note) end
        rows[#rows + 1] = { cand = c, info = info,
            right = ("%s, %s"):format(ns.People.DisplayName(c.by), ns.TimeAgo(now - c.time)),
            person = { name = c.name, classFile = c.class, level = c.level, zone = c.zone } }
    end
    for i, r in ipairs(rows) do r.odd = i % 2 == 1 end
    return rows
end

-------------------------------------------------------------------------------
-- Tab
-------------------------------------------------------------------------------
function ns.BuildRecruitTab(panel)
    local T = ns.Theme
    local tab = { selected = nil }
    local views, viewButtons = {}, {}
    local current = "list"

    -- View switch.
    local VIEWS = { { key = "list", title = "Recruit list" }, { key = "find", title = "Find players" }, { key = "message", title = "Message" } }
    for i, v in ipairs(VIEWS) do
        local b = T.Button(panel, v.title, 110, 24)
        b:SetPoint("TOPLEFT", (i - 1) * 116, 0)
        b:SetScript("OnClick", function() tab.Show(v.key) end)
        viewButtons[v.key] = b
    end
    local guildLine = T.Text(panel, 11, T.colors.muted)
    guildLine:SetPoint("TOPRIGHT", 0, -6)
    guildLine:SetJustifyH("RIGHT")

    local function View(key, withDetail)
        local f = CreateFrame("Frame", nil, panel)
        f:SetPoint("TOPLEFT", 0, -34)
        f:SetPoint("BOTTOMRIGHT", 0, withDetail and (DETAIL_H + 8) or 0)
        f:Hide()
        views[key] = f
        return f
    end

    ---------------------------------------------------------------------------
    -- Detail bar
    ---------------------------------------------------------------------------
    local detail = CreateFrame("Frame", nil, panel)
    detail:SetPoint("BOTTOMLEFT")
    detail:SetPoint("BOTTOMRIGHT")
    detail:SetHeight(DETAIL_H)
    T.Panel(detail)
    local dName = T.Text(detail, 14)
    dName:SetPoint("TOPLEFT", 10, -12)
    local dInfo = T.Text(detail, 11, T.colors.muted)
    dInfo:SetPoint("LEFT", dName, "RIGHT", 8, 0)
    dInfo:SetPoint("RIGHT", detail, "RIGHT", -250, 0)
    dInfo:SetWordWrap(false)
    local bRemove = T.Button(detail, "Remove", 58, 22)
    bRemove:SetPoint("TOPRIGHT", -8, -8)
    local bNo = T.Button(detail, "No", 50, 22)
    bNo:SetPoint("RIGHT", bRemove, "LEFT", -4, 0)
    local bLater = T.Button(detail, "Later", 54, 22)
    bLater:SetPoint("RIGHT", bNo, "LEFT", -4, 0)
    local bInvite = T.Button(detail, "Guild invite", 80, 22)
    bInvite:SetPoint("RIGHT", bLater, "LEFT", -4, 0)
    local note = T.Input(detail, "Note for your brothers (what they play, how it went...)")
    note:SetMaxLetters(R().NOTE_MAX)
    note:SetPoint("TOPLEFT", 10, -38)
    note:SetPoint("RIGHT", detail, "RIGHT", -100, 0)
    local bNote = T.Button(detail, "Save note", 84, 24)
    bNote:SetPoint("LEFT", note, "RIGHT", 6, 0)
    local whisper = T.Input(detail, "Whisper")
    whisper:SetMaxLetters(255)
    whisper:SetPoint("TOPLEFT", 10, -68)
    whisper:SetPoint("RIGHT", detail, "RIGHT", -100, 0)
    local bWhisper = T.Button(detail, "Whisper", 84, 24)
    bWhisper:SetPoint("LEFT", whisper, "RIGHT", 6, 0)
    local dEmpty = T.Text(detail, 12, T.colors.muted)
    dEmpty:SetPoint("CENTER")
    dEmpty:SetText("Click a player to whisper, invite or write a note.")
    local detailParts = { dName, dInfo, bRemove, bNo, bLater, bInvite, note, bNote, whisper, bWhisper }

    local function RefreshDetail()
        local p = tab.selected
        for _, w in ipairs(detailParts) do w:SetShown(p ~= nil) end
        dEmpty:SetShown(p == nil)
        if not p then return end
        local c = R().Get(p.name)
        if c then p.classFile, p.level, p.zone = c.class or p.classFile, c.level or p.level, c.zone or p.zone end
        dName:SetText(Colored(p.name, p.classFile))
        local info = LevelClass(p.level, p.classFile, p.classText)
        if c then
            info = info .. "  " .. StatusText(c.status) .. T.Muted((" (%s, %s)"):format(
                ns.People.DisplayName(c.by), ns.TimeAgo(GetServerTime() - c.time)))
        else
            info = info .. T.Muted("  not on the list")
        end
        dInfo:SetText(info)
        bRemove:SetShown(c ~= nil)
        bInvite:SetEnabled(R().MyGuild() ~= nil)
        bNote:SetText(c and "Save note" or "Add to list")
        if not note:HasFocus() then note:SetText(c and c.note or "") end
        local key = ns.NameKey(p.name)
        if tab.whisperFor ~= key and not whisper:HasFocus() then
            tab.whisperFor = key
            whisper:SetText(R().WhisperText({ name = p.name, class = p.classFile or p.classText, level = p.level, zone = p.zone }))
        end
    end
    tab.RefreshDetail = RefreshDetail

    function tab.Select(person)
        tab.selected = person
        note:ClearFocus()
        whisper:ClearFocus()
        tab.Refresh()
    end

    local function Details(p)
        return { class = p.classFile, level = p.level, zone = p.zone, src = p.src or (current == "find" and "who" or nil) }
    end
    local function SetStatus(status)
        local p = tab.selected
        if not p then return end
        local f = Details(p)
        f.status = status
        R().Set(p.name, f)
    end
    bLater:SetScript("OnClick", function() SetStatus("later") end)
    bNo:SetScript("OnClick", function() SetStatus("no") end)
    bRemove:SetScript("OnClick", function()
        if tab.selected then R().Remove(tab.selected.name) end
    end)
    bInvite:SetScript("OnClick", function()
        if not tab.selected then return end
        local ok, err = R().Invite(tab.selected.name)
        Report(ok, err, "Guild invite")
    end)
    local function SaveNote()
        local p = tab.selected
        if not p then return end
        local f = Details(p)
        f.note = note:GetText() or ""
        R().Set(p.name, f)
        note:ClearFocus()
    end
    bNote:SetScript("OnClick", SaveNote)
    note:SetScript("OnEnterPressed", SaveNote)
    local function SendWhisper()
        local p = tab.selected
        if not p then return end
        local ok, err = R().Whisper(p.name, whisper:GetText(), Details(p))
        Report(ok, err, "Whisper")
        whisper:ClearFocus()
    end
    bWhisper:SetScript("OnClick", SendWhisper)
    whisper:SetScript("OnEnterPressed", SendWhisper)

    ---------------------------------------------------------------------------
    -- Recruit list view
    ---------------------------------------------------------------------------
    local listView = View("list", true)
    local setListRows = MakeList(listView, tab)

    ---------------------------------------------------------------------------
    -- Find players view
    ---------------------------------------------------------------------------
    local findView = View("find", true)
    local lvlLabel = T.Text(findView, 12, T.colors.muted)
    lvlLabel:SetPoint("TOPLEFT", 0, -5)
    lvlLabel:SetText("Level")
    local minLvl = T.Input(findView, "")
    minLvl:SetSize(40, 24)
    minLvl:SetNumeric(true)
    minLvl:SetMaxLetters(2)
    minLvl:SetPoint("LEFT", lvlLabel, "RIGHT", 8, 0)
    local toLabel = T.Text(findView, 12, T.colors.muted)
    toLabel:SetPoint("LEFT", minLvl, "RIGHT", 6, 0)
    toLabel:SetText("to")
    local maxLvl = T.Input(findView, "")
    maxLvl:SetSize(40, 24)
    maxLvl:SetNumeric(true)
    maxLvl:SetMaxLetters(2)
    maxLvl:SetPoint("LEFT", toLabel, "RIGHT", 6, 0)
    local zone = T.Input(findView, "Zone (empty = anywhere)")
    zone:SetSize(190, 24)
    zone:SetPoint("LEFT", maxLvl, "RIGHT", 12, 0)
    local here = T.Button(findView, "Here", 50, 24)
    here:SetPoint("LEFT", zone, "RIGHT", 4, 0)
    here:SetScript("OnClick", function() zone:SetText(ns.Zone() or "") end)
    local search = T.Button(findView, "Search", 80, 24)
    search:SetPoint("TOPRIGHT", 0, 0)
    local findStatus = T.Text(findView, 11, T.colors.muted)
    findStatus:SetPoint("TOPLEFT", 0, -32)
    findStatus:SetPoint("RIGHT", findView, "RIGHT")
    findStatus:SetWordWrap(false)
    local findList = CreateFrame("Frame", nil, findView)
    findList:SetPoint("TOPLEFT", 0, -50)
    findList:SetPoint("BOTTOMRIGHT")
    local setFindRows = MakeList(findList, tab)

    local function DefaultLevels()
        if minLvl:GetText() == "" and maxLvl:GetText() == "" then
            local lvl = UnitLevel("player") or 1
            minLvl:SetText(tostring(math.max(1, lvl - 5)))
            maxLvl:SetText(tostring(lvl + 5))
        end
    end

    search:SetScript("OnClick", function()
        local ok, info = R().Search({ minLevel = minLvl:GetText(), maxLevel = maxLvl:GetText(), zone = zone:GetText() })
        if ok then
            findStatus:SetText(("Searching: /who %s ..."):format(info))
        else
            findStatus:SetText(T.Hex("ff6060", "Can't search: " .. tostring(info)))
        end
    end)

    local function RefreshFind()
        local res = R().WhoResults()
        local rows = {}
        if res then
            findStatus:SetText(("/who %s: %d found, %d without a guild%s"):format(res.query, res.total, #res.players,
                res.total >= 50 and T.Muted(" (the game shows at most 50: narrow the levels or pick a zone)") or ""))
            for i, p in ipairs(res.players) do
                local c = R().Get(p.name)
                local info = LevelClass(p.level, p.classFile, p.class)
                if p.zone then info = info .. " \194\183 " .. p.zone end
                rows[#rows + 1] = { odd = i % 2 == 1, info = info,
                    right = c and StatusText(c.status) or "",
                    person = { name = p.name, classFile = p.classFile, classText = p.class, level = p.level, zone = p.zone, src = "who" } }
            end
        end
        setFindRows(rows, res and "Nobody without a guild in that search." or
            "Search for players without a guild. Pick a level range and, if you like, a zone.")
    end

    ---------------------------------------------------------------------------
    -- Message view
    ---------------------------------------------------------------------------
    local msgView = View("message", false)
    local left = CreateFrame("Frame", nil, msgView)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMRIGHT", msgView, "BOTTOM", -10, 0)
    local right = CreateFrame("Frame", nil, msgView)
    right:SetPoint("TOPLEFT", msgView, "TOP", 10, 0)
    right:SetPoint("BOTTOMRIGHT")

    local fields = {}
    local FIELDS = {
        { key = "guild", label = "Guild name", ph = "empty = the guild you're in" },
        { key = "focus", label = "What kind of guild", ph = "e.g. relaxed levelling and dungeons" },
        { key = "times", label = "When you play", ph = "e.g. evenings and weekends (EU)" },
        { key = "need",  label = "Looking for", ph = "e.g. healers and tanks, any level" },
        { key = "extra", label = "Anything else", ph = "e.g. We have a Discord." },
    }
    local y = 0
    local function RefreshPreview() end -- set below
    for _, f in ipairs(FIELDS) do
        local label = T.Text(left, 11, T.colors.muted)
        label:SetPoint("TOPLEFT", 0, y)
        label:SetText(f.label)
        local box = T.Input(left, f.ph)
        box:SetMaxLetters(f.key == "extra" and 100 or 60)
        box:SetPoint("TOPLEFT", 0, y - 16)
        box:SetPoint("RIGHT", left, "RIGHT")
        box:HookScript("OnTextChanged", function(self, userInput)
            if userInput then
                ns.db.settings.recruit[f.key] = self:GetText()
                RefreshPreview()
            end
        end)
        fields[f.key] = box
        y = y - 46
    end
    local wLabel = T.Text(left, 11, T.colors.muted)
    wLabel:SetPoint("TOPLEFT", 0, y)
    wLabel:SetText("Whisper (fills in {name} {class} {level} {guild} {focus} {times})")
    local wBox = T.Input(left, "")
    wBox:SetMaxLetters(200)
    wBox:SetPoint("TOPLEFT", 0, y - 16)
    wBox:SetPoint("RIGHT", left, "RIGHT")
    wBox:HookScript("OnTextChanged", function(self, userInput)
        if userInput then ns.db.settings.recruit.whisper = self:GetText() end
    end)
    local wReset = T.Button(left, "Default whisper", 120, 22)
    wReset:SetPoint("TOPLEFT", 0, y - 46)
    wReset:SetScript("OnClick", function()
        ns.db.settings.recruit.whisper = nil
        wBox:SetText(R().DEFAULT_WHISPER)
    end)

    local variant = 1
    local variantButtons = {}
    local vLabel = T.Text(right, 11, T.colors.muted)
    vLabel:SetPoint("TOPLEFT", 0, -5)
    vLabel:SetText("Channel message")
    for i = 1, 3 do
        local b = T.Button(right, tostring(i), 28, 22)
        b:SetPoint("TOPLEFT", 110 + (i - 1) * 32, 0)
        b:SetScript("OnClick", function() variant = i RefreshPreview() end)
        variantButtons[i] = b
    end
    local previewBox = CreateFrame("Frame", nil, right)
    previewBox:SetPoint("TOPLEFT", 0, -30)
    previewBox:SetPoint("RIGHT", right, "RIGHT")
    previewBox:SetHeight(96)
    T.Panel(previewBox)
    local preview = T.Text(previewBox, 12)
    preview:SetPoint("TOPLEFT", 8, -8)
    preview:SetPoint("BOTTOMRIGHT", -8, 8)
    preview:SetJustifyV("TOP")
    local count = T.Text(right, 10, T.colors.muted)
    count:SetPoint("TOPRIGHT", previewBox, "BOTTOMRIGHT", 0, -4)
    count:SetJustifyH("RIGHT")
    local postLabel = T.Text(right, 11, T.colors.muted)
    postLabel:SetPoint("TOPLEFT", previewBox, "BOTTOMLEFT", 0, -22)
    postLabel:SetText("Post it (one channel at a time, every 5 minutes at most):")
    local channelButtons = {}
    local noChannels = T.Text(right, 11, T.colors.muted)
    noChannels:SetPoint("TOPLEFT", postLabel, "BOTTOMLEFT", 0, -10)
    noChannels:SetText("You haven't joined any chat channels here.")

    local function CurrentMessage() return R().Messages()[variant] end
    function RefreshPreview()
        for i, b in ipairs(variantButtons) do b:SetSelected(i == variant) end
        local m = CurrentMessage()
        preview:SetText(m)
        count:SetText(("%d / 255"):format(#m))
    end

    local function RefreshChannels()
        local list = R().Channels()
        for i, ch in ipairs(list) do
            local b = channelButtons[i]
            if not b then
                b = T.Button(right, "", 270, 24)
                b:SetPoint("TOPLEFT", postLabel, "BOTTOMLEFT", 0, -6 - (i - 1) * 28)
                b:SetPoint("RIGHT", right, "RIGHT")
                b:SetScript("OnClick", function(self)
                    local ok, err = R().Post(self.channel, CurrentMessage())
                    Report(ok, err, "Post")
                    RefreshChannels()
                end)
                channelButtons[i] = b
            end
            b.channel = ch
            local wait = R().PostWait(ch.name)
            b:SetText(wait > 0 and ("%d. %s  " .. T.Muted("(wait %d min)")):format(ch.id, ch.name, math.ceil(wait / 60))
                or ("%d. %s"):format(ch.id, ch.name))
            b:SetEnabled(wait == 0)
            b:Show()
        end
        for i = #list + 1, #channelButtons do channelButtons[i]:Hide() end
        noChannels:SetShown(#list == 0)
    end

    local function RefreshMessage()
        local s = ns.db.settings.recruit
        for _, f in ipairs(FIELDS) do
            if not fields[f.key]:HasFocus() then fields[f.key]:SetText(s[f.key] or "") end
        end
        if not wBox:HasFocus() then wBox:SetText(s.whisper or R().DEFAULT_WHISPER) end
        RefreshPreview()
        RefreshChannels()
    end
    -- the post cooldowns tick down while the view is open
    local elapsed = 0
    msgView:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed > 5 then elapsed = 0 RefreshChannels() end
    end)

    ---------------------------------------------------------------------------
    -- Switching and refreshing
    ---------------------------------------------------------------------------
    function tab.Refresh()
        local g = R().MyGuild()
        guildLine:SetText(g and T.Muted("<" .. g .. ">") or T.Hex("ff6060", "You're not in a guild"))
        if current == "list" then
            setListRows(ns.BuildRecruitRows(),
                "Nobody yet. Players without a guild that you group with show up here,\nor find some under Find players.")
        elseif current == "find" then
            DefaultLevels()
            RefreshFind()
        else
            RefreshMessage()
        end
        detail:SetShown(current ~= "message")
        if current ~= "message" then RefreshDetail() end
    end

    function tab.Show(key)
        current = key
        for k, f in pairs(views) do f:SetShown(k == key) end
        for k, b in pairs(viewButtons) do b:SetSelected(k == key) end
        tab.Refresh()
    end

    function panel:Refresh() tab.Show(current) end

    local function RefreshIfShown() if panel:IsVisible() then tab.Refresh() end end
    ns.Listen("RECRUIT_CHANGED", RefreshIfShown)
    ns.Listen("RECRUIT_WHO", function()
        if panel:IsVisible() and current == "find" then RefreshFind() end
    end)
    tab.Show("list")
    panel.recruit = tab -- for tests
end
