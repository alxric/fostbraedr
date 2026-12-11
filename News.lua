-- Fostbraedr: "What's new" window, shown once after updating to a version with
-- news, so brothers who update find out what changed and how to use it.
-- /fost news shows it again.
local ADDON, ns = ...

local News = {}
ns.News = News

local MAX_SHOWN = 3      -- versions per window (someone skipping many updates)
local LOGIN_DELAY = 5    -- seconds after login, once the screen has settled

-- Newest first. body: lines; "#" starts a heading. tab: what the button opens.
-- extra(): an optional line worked out when shown (nil = none).
News.ENTRIES = {
    {
        version = "0.7.0",
        title = "Crafts tab: what's worth crafting",
        tab = "crafts",
        body = {
            "The new Crafts tab lists everything you and your brothers can craft, sorted by how much "
                .. "profit it makes on the auction house.",
            "",
            "#How to use it",
            "1. Install Auctionator if you don't have it, and scan the auction house with it. "
                .. "The prices come from there.",
            "2. Open each of your profession windows once (and again after learning new recipes). "
                .. "Fostbraedr reads your recipes and shares them with your brothers.",
            "3. Open the Crafts tab (/fost crafts). Hover a row to see the materials and what each costs.",
            "",
            "#How profit is worked out",
            "What the item sells for on the auction house, after the 5% auction house cut, minus the "
                .. "materials. Each material is counted at the cheaper of its auction house and vendor price. "
                .. "A ? means a price is missing: scan again with Auctionator.",
            "",
            "Use the buttons to show one profession, or tick Only profitable. When a brother can craft "
                .. "something you can't, ask him!",
        },
        extra = function()
            if ns.Crafts and ns.Crafts.AuctionatorState() ~= "ok" then
                return "You don't have Auctionator turned on: install or enable it, or the Crafts tab can't show prices."
            end
        end,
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

-- At login: show what's new since the last version this account ran, once.
function News.Check()
    local st = ns.db.settings
    local current = ns.version
    if not Compare(current, current) then return end -- "dev": leave the record alone
    local pending = News.Pending(st.seenVersion, current)
    st.seenVersion = current
    if #pending > 0 then ns.ShowNews(pending) end
end

ns.On("PLAYER_LOGIN", function()
    C_Timer.After(LOGIN_DELAY, function()
        local ok, err = pcall(News.Check)
        if not ok then ns.Print("Couldn't show what's new: %s", tostring(err)) end
    end)
end)

-------------------------------------------------------------------------------
-- Window
-------------------------------------------------------------------------------
local W, H, PAD = 540, 440, 18
local window

-- Body text for the entries: headings in gold, versions as section titles.
function News.Text(entries)
    local T = ns.Theme
    local out = {}
    for i, e in ipairs(entries) do
        if i > 1 then out[#out + 1] = "\n" end
        if #entries > 1 then out[#out + 1] = T.Muted("Version " .. e.version) end
        out[#out + 1] = T.Accent(e.title)
        out[#out + 1] = ""
        for _, line in ipairs(e.body) do
            if line:sub(1, 1) == "#" then
                out[#out + 1] = T.Accent(line:sub(2))
            else
                out[#out + 1] = line
            end
        end
        local extra = e.extra and e.extra()
        if extra then
            out[#out + 1] = ""
            out[#out + 1] = T.Hex("ff6060", extra)
        end
    end
    return table.concat(out, "\n")
end

local function CreateWindow()
    local T = ns.Theme
    local f = CreateFrame("Frame", "FostbraedrNewsWindow", UIParent)
    f:SetSize(W, H)
    f:SetPoint("CENTER", 0, 40)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    T.Panel(f, T.colors.bg, { 0, 0, 0, 1 })
    table.insert(UISpecialFrames, "FostbraedrNewsWindow")

    local logo = f:CreateTexture(nil, "ARTWORK")
    logo:SetSize(10, 10)
    logo:SetPoint("TOPLEFT", PAD + 2, -PAD - 3)
    logo:SetColorTexture(unpack(T.colors.accent))
    logo:SetRotation(math.rad(45))
    f.heading = T.Text(f, 15, T.colors.text)
    f.heading:SetPoint("LEFT", logo, "RIGHT", 12, 0)
    local line = T.Divider(f)
    line:SetPoint("TOPLEFT", PAD, -PAD - 22)
    line:SetPoint("TOPRIGHT", -PAD, -PAD - 22)

    local ok = T.Button(f, "Got it", 110, 26)
    ok:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    ok:SetScript("OnClick", function() f:Hide() end)
    f.open = T.Button(f, "", 150, 26)
    f.open:SetPoint("RIGHT", ok, "LEFT", -8, 0)
    f.open:SetScript("OnClick", function(self)
        f:Hide()
        ns.ShowWindow(self.tab)
    end)

    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", PAD, -PAD - 34)
    scroll:SetPoint("BOTTOMRIGHT", -PAD, PAD + 36)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(W - 2 * PAD, 10)
    scroll:SetScrollChild(child)
    f.body = T.Text(child, 13, T.colors.text)
    f.body:SetPoint("TOPLEFT")
    f.body:SetWidth(W - 2 * PAD - 6)
    f.body:SetJustifyH("LEFT")
    f.body:SetSpacing(3)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local maxScroll = math.max(0, (f.body:GetStringHeight() or 0) - self:GetHeight())
        self:SetVerticalScroll(math.min(maxScroll, math.max(0, self:GetVerticalScroll() - delta * 40)))
    end)
    f.scroll, f.child = scroll, child
    return f
end

-- entries: from News.Pending (default: the newest few up to this version).
function ns.ShowNews(entries)
    entries = entries or News.Pending("0", ns.version)
    if #entries == 0 then entries = { News.ENTRIES[1] } end
    window = window or CreateWindow()
    window.heading:SetText(#entries == 1 and ("What's new in Fostbraedr " .. entries[1].version) or "What's new in Fostbraedr")
    window.body:SetText(News.Text(entries))
    window.child:SetHeight(math.max(10, (window.body:GetStringHeight() or 0) + 4))
    window.scroll:SetVerticalScroll(0)
    local tab = entries[1].tab
    window.open.tab = tab
    window.open:SetText(tab and ("Open " .. tab:sub(1, 1):upper() .. tab:sub(2) .. " tab") or "")
    window.open:SetShown(tab ~= nil)
    window:Show()
    PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
end
