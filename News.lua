-- Fostbraedr: "What's new" window, shown once after updating to a version with
-- news, so brothers who update find out what changed and how to use it.
-- /fost news shows it again.
local ADDON, ns = ...

local News = {}
ns.News = News

local MAX_SHOWN = 3      -- versions per window (someone skipping many updates)
local LOGIN_DELAY = 5    -- seconds after login, once the screen has settled

-- Newest first. Only versions worth telling about need an entry.
--   title, icon: the feature; tab: what the main button opens
--   body: lines: "#Heading", "1. step", "" (a gap) or a paragraph
--   extra(): an optional warning worked out when shown (nil = none)
News.ENTRIES = {
    {
        version = "0.7.0",
        title = "Crafts tab: what's worth crafting",
        icon = "Interface\\Icons\\Trade_LeatherWorking",
        tab = "crafts",
        body = {
            "The new Crafts tab lists everything you and your brothers can craft, sorted by how much "
                .. "profit it makes on the auction house.",
            "#How to use it",
            "1. Install Auctionator if you don't have it, and scan the auction house with it. "
                .. "The prices come from there.",
            "2. Open each of your profession windows once (and again after learning new recipes). "
                .. "Fostbraedr reads your recipes and shares them with your brothers.",
            "3. Open the Crafts tab (/fost crafts). Hover a row to see the materials and what each costs.",
            "#How profit is worked out",
            "What the item sells for on the auction house, after the 5% auction house cut, minus the "
                .. "materials. Each material is counted at the cheaper of its auction house and vendor price. "
                .. "A ? means a price is missing: nobody is selling it, or Auctionator hasn't seen it yet.",
            "",
            "Use the buttons to show one profession, or tick Only profitable. When a brother can craft "
                .. "something you can't, ask him!",
        },
        extra = function() return ns.Crafts and ns.Crafts.AuctionatorProblem() end,
    },
}

-------------------------------------------------------------------------------
-- What to show
-------------------------------------------------------------------------------
local function Compare(a, b) return ns.Sync.CompareVersions(a, b) end

-- News for someone going from version `seen` to `current`, newest first.
-- seen = nil: never recorded (a fresh install, or updating from a version before
-- this window existed): just the newest news. Development copies ("dev") get none.
function News.Pending(seen, current)
    local list = {}
    if not Compare(current, current) then return list end
    for _, e in ipairs(News.ENTRIES) do
        local upToCurrent = (Compare(e.version, current) or 1) <= 0
        local unseen = seen == nil or (Compare(e.version, seen) or -1) > 0
        if upToCurrent and unseen then
            list[#list + 1] = e
            if seen == nil or #list >= MAX_SHOWN then break end
        end
    end
    return list
end

-- At login: show what's new since the newest version this account has run, once.
function News.Check()
    local st = ns.db.settings
    local current = ns.version
    if not Compare(current, current) then return end -- "dev": leave the record alone
    local pending = News.Pending(st.seenVersion, current)
    -- a downgrade keeps the newer record, so going back up doesn't repeat the news
    if not st.seenVersion or (Compare(current, st.seenVersion) or 1) > 0 then st.seenVersion = current end
    if #pending > 0 then ns.ShowNews(pending) end
end

ns.On("PLAYER_LOGIN", function()
    C_Timer.After(LOGIN_DELAY, function()
        local ok, err = pcall(News.Check)
        if not ok then ns.Print("Couldn't show what's new (/fost news tries again): %s", tostring(err)) end
    end)
end)

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local W = 560
local PAD = 22
local HEADER_H, FOOTER_H = 40, 58
local MAX_H = 660              -- taller content scrolls
local TEXT_W = W - 2 * PAD
local STEP_INDENT = 26

local window

-- The window's blocks for these entries, as plain data (also what the tests check):
-- { kind = "hero"|"version"|"heading"|"step"|"text"|"gap"|"warning", text, n, icon }
function News.Blocks(entries)
    local blocks = {}
    local function Add(b) blocks[#blocks + 1] = b end
    for i, e in ipairs(entries) do
        if i > 1 then Add({ kind = "gap" }) Add({ kind = "gap" }) end
        Add({ kind = "hero", text = e.title, icon = e.icon, version = e.version })
        for _, line in ipairs(e.body) do
            local n, rest = line:match("^(%d+)%.%s+(.*)$")
            if line == "" then
                Add({ kind = "gap" })
            elseif line:sub(1, 1) == "#" then
                Add({ kind = "heading", text = line:sub(2) })
            elseif n then
                Add({ kind = "step", n = n, text = rest })
            else
                Add({ kind = "text", text = line })
            end
        end
        local extra = e.extra and e.extra()
        if extra then Add({ kind = "warning", text = extra }) end
    end
    return blocks
end

-- Widgets are made once per slot and reused when the window is shown again.
local function Pool(parent, make)
    local list, used = {}, 0
    return {
        Get = function()
            used = used + 1
            if not list[used] then list[used] = make(parent) end
            return list[used]
        end,
        Reset = function()
            for _, w in ipairs(list) do w:Hide() end
            used = 0
        end,
    }
end

local function CreateWindow()
    local T = ns.Theme
    local f = T.Dialog("FostbraedrNewsWindow", W, 400)

    -- Header band, like the main window's sidebar: diamond, name, "What's new".
    local header = CreateFrame("Frame", nil, f)
    header:SetPoint("TOPLEFT", 1, -1)
    header:SetPoint("TOPRIGHT", -1, -1)
    header:SetHeight(HEADER_H)
    T.Fill(header, T.colors.sidebar)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() f:StartMoving() end)
    header:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetSize(10, 10)
    logo:SetPoint("LEFT", PAD, 0)
    logo:SetColorTexture(unpack(T.colors.accent))
    logo:SetRotation(math.rad(45))
    local brand = T.Text(header, 13, T.colors.accent)
    brand:SetPoint("LEFT", logo, "RIGHT", 10, 0)
    brand:SetText("FOSTBRAEDR")
    f.kicker = T.Text(header, 12, T.colors.muted)
    f.kicker:SetPoint("LEFT", brand, "RIGHT", 10, 0)
    local line = T.Divider(header)
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    local close = CreateFrame("Button", nil, header)
    close:SetSize(HEADER_H, HEADER_H - 1)
    close:SetPoint("TOPRIGHT")
    local closeBg = T.Fill(close, { 0, 0, 0, 0 })
    local x = T.Text(close, 14, T.colors.muted)
    x:SetPoint("CENTER")
    x:SetJustifyH("CENTER")
    x:SetText("X")
    close:SetScript("OnEnter", function()
        closeBg:SetColorTexture(T.colors.bad[1], T.colors.bad[2], T.colors.bad[3], 0.3)
        x:SetTextColor(unpack(T.colors.text))
    end)
    close:SetScript("OnLeave", function()
        closeBg:SetColorTexture(0, 0, 0, 0)
        x:SetTextColor(unpack(T.colors.muted))
    end)
    close:SetScript("OnClick", function() f:Hide() end)

    -- Footer: divider, "scroll for more", the buttons.
    local footLine = T.Divider(f)
    footLine:SetPoint("BOTTOMLEFT", 1, FOOTER_H)
    footLine:SetPoint("BOTTOMRIGHT", -1, FOOTER_H)
    local ok = T.Button(f, "Got it", 100, 28)
    ok:SetPoint("BOTTOMRIGHT", -PAD, 15)
    ok:SetScript("OnClick", function() f:Hide() end)
    f.open = T.Button(f, "", 160, 28)
    f.open:SetPoint("RIGHT", ok, "LEFT", -8, 0)
    f.open:SetSelected(true)   -- gold: the main thing to do
    f.open:SetScript("OnClick", function(self)
        f:Hide()
        ns.ShowWindow(self.tab)
    end)
    f.more = T.Text(f, 11, T.colors.muted)
    f.more:SetPoint("BOTTOMLEFT", PAD, 23)
    f.more:SetText("Scroll for more")

    -- Content.
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", PAD, -(HEADER_H + PAD))
    scroll:SetPoint("BOTTOMRIGHT", -PAD, FOOTER_H + 12)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(TEXT_W, 10)
    scroll:SetScrollChild(child)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, child:GetHeight() - self:GetHeight())
        local v = math.min(maxScroll, math.max(0, self:GetVerticalScroll() - delta * 40))
        self:SetVerticalScroll(v)
        f.more:SetShown(v < maxScroll - 1)
    end)
    f.scroll, f.child = scroll, child

    f.texts = Pool(child, function(p)
        local fs = T.Text(p, 13, T.colors.text)
        fs:SetJustifyH("LEFT")
        fs:SetSpacing(3)
        return fs
    end)
    f.lines = Pool(child, function(p) return T.Divider(p) end)
    f.icons = Pool(child, function(p)
        local holder = CreateFrame("Frame", nil, p)
        holder:SetSize(40, 40)
        T.Panel(holder, { 0, 0, 0, 0.4 }, { T.colors.accent[1], T.colors.accent[2], T.colors.accent[3], 0.6 })
        holder.tex = holder:CreateTexture(nil, "ARTWORK")
        holder.tex:SetPoint("TOPLEFT", 2, -2)
        holder.tex:SetPoint("BOTTOMRIGHT", -2, 2)
        holder.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        return holder
    end)
    f.boxes = Pool(child, function(p)
        local box = CreateFrame("Frame", nil, p)
        local bad = T.colors.bad
        T.Panel(box, { bad[1], bad[2], bad[3], 0.10 }, { bad[1], bad[2], bad[3], 0.5 })
        -- the text belongs to the box, so the tint is drawn behind it, not over it
        box.text = T.Text(box, 12, T.colors.text)
        box.text:SetPoint("TOPLEFT", 12, -10)
        box.text:SetWidth(TEXT_W - 24)
        box.text:SetJustifyH("LEFT")
        box.text:SetSpacing(3)
        return box
    end)
    return f
end

-- Lay the blocks out top to bottom in the content frame; returns the height used.
local function Layout(f, blocks)
    local T = ns.Theme
    f.texts.Reset() f.lines.Reset() f.icons.Reset() f.boxes.Reset()
    local y = 0
    local function Text(size, color, x, width)
        local fs = f.texts.Get()
        fs:SetFont(STANDARD_TEXT_FONT, size, "")
        fs:SetTextColor(unpack(color))
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", x, -y)
        fs:SetWidth(width)
        fs:Show()
        return fs
    end
    local prev
    for _, b in ipairs(blocks) do
        if b.kind == "hero" then
            local icon = f.icons.Get()
            icon:ClearAllPoints()
            icon:SetPoint("TOPLEFT", 0, -y)
            icon.tex:SetTexture(b.icon or ns.ICON)
            icon:Show()
            local title = Text(17, T.colors.accent, 54, TEXT_W - 54)
            title:SetPoint("TOPLEFT", 54, -(y + 2))
            title:SetText(b.text)
            local sub = Text(11, T.colors.muted, 54, TEXT_W - 54)
            sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -5)
            sub:SetText("New in version " .. b.version)
            -- a long title wraps: the block grows with it
            local textH = (title:GetStringHeight() or 20) + 5 + (sub:GetStringHeight() or 12) + 2
            y = y + math.max(40, textH) + 16
        elseif b.kind == "heading" then
            y = y + (prev == "gap" and 2 or 12)
            local fs = Text(10, T.colors.accent, 0, TEXT_W)
            fs:SetText(b.text:upper())
            local rule = f.lines.Get()
            rule:ClearAllPoints()
            rule:SetPoint("TOPLEFT", 0, -(y + 15))
            rule:SetPoint("TOPRIGHT", 0, -(y + 15))
            rule:Show()
            y = y + 15 + 10
        elseif b.kind == "step" then
            local num = Text(13, T.colors.accent, 4, STEP_INDENT - 4)
            num:SetText(b.n .. ".")
            local fs = Text(13, T.colors.text, STEP_INDENT, TEXT_W - STEP_INDENT)
            fs:SetText(b.text)
            y = y + (fs:GetStringHeight() or 16) + 8
        elseif b.kind == "text" then
            local fs = Text(13, T.colors.text, 0, TEXT_W)
            fs:SetText(b.text)
            y = y + (fs:GetStringHeight() or 16) + 8
        elseif b.kind == "warning" then
            y = y + 6
            local box = f.boxes.Get()
            box.text:SetText(b.text)
            local h = (box.text:GetStringHeight() or 16) + 20
            box:ClearAllPoints()
            box:SetPoint("TOPLEFT", 0, -y)
            box:SetSize(TEXT_W, h)
            box:Show()
            y = y + h + 8
        elseif b.kind == "gap" then
            y = y + 8
        end
        prev = b.kind
    end
    return y
end

-- entries: from News.Pending (default: the newest few up to this version).
function ns.ShowNews(entries)
    entries = entries or News.Pending("0", ns.version)
    if #entries == 0 and News.ENTRIES[1] then entries = { News.ENTRIES[1] } end
    if #entries == 0 then return ns.Print("No news in this version.") end
    window = window or CreateWindow()
    local f = window
    f.kicker:SetText("What's new")
    f.blocks = News.Blocks(entries)
    local contentH = Layout(f, f.blocks)
    f.child:SetHeight(math.max(10, contentH))
    local chrome = HEADER_H + 2 * PAD + FOOTER_H - 10
    f:SetHeight(math.min(MAX_H, contentH + chrome))
    f.scroll:SetVerticalScroll(0)
    f.more:SetShown(contentH + chrome > MAX_H)
    local tab = entries[1].tab
    f.open.tab = tab
    f.open:SetText(tab and ("Open " .. tab:sub(1, 1):upper() .. tab:sub(2) .. " tab") or "")
    f.open:SetShown(tab ~= nil)
    f:Show()
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
end
