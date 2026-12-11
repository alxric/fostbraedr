-- Fostbraedr: Crafts tab. Everything you and your brothers can craft, with the
-- cost of the materials and the auction house price of the result (both from
-- Auctionator), sorted by profit.
local ADDON, ns = ...

local ROW_HEIGHT = 26
-- The list is about 587px wide (panel minus the scrollbar); keep the last column well inside it.
local COL = { name = 0, crafters = 220, cost = 318, sell = 400, profit = 482 }
local MONEY_W = 82                  -- right edge of Profit: 482 + 82 = 564

local filter = { prof = nil, profitable = false }
local MAX_PROF_BUTTONS = 7          -- "All" plus this many fit the 600px row

-- "12g 34s", "34s 56c", "56c"; negative amounts get a minus sign.
-- (Not ns.ShortMoney: that's Rivalry's whole-coin format.)
local function Money(copper)
    if not copper then return "-" end
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local G, S, Cc = "|cffffd700g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
    if g > 0 then return ("%s%d%s %d%s"):format(sign, g, G, s, S) end
    if s > 0 then return ("%s%d%s %d%s"):format(sign, s, S, c, Cc) end
    return ("%s%d%s"):format(sign, c, Cc)
end
ns.CraftMoney = Money

local function ItemName(id)
    local name, link
    if C_Item and C_Item.GetItemInfo then name, link = C_Item.GetItemInfo(id) end
    if not name and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return link or name or ("item " .. id), name
end

local function ItemIcon(id)
    return C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function CrafterText(row)
    local names = {}
    for i, c in ipairs(row.crafters) do
        names[i] = c == ns.me and "You" or (ns.People.DisplayName(c):gsub("|", ""))
    end
    return table.concat(names, ", ")
end

-- Rows for the list, after the filter.
-- f: { prof, profitable } (default: the tab's filter)
function ns.BuildCraftRows(all, f)
    f = f or filter
    local rows = {}
    for _, r in ipairs(all or ns.Crafts.List()) do
        local keep = (not f.prof or r.prof == f.prof) and (not f.profitable or (r.profit and r.profit > 0))
        if keep then rows[#rows + 1] = { craft = r, odd = #rows % 2 == 1 } end
    end
    return rows
end

local function Row_OnEnter(row)
    local r = row.data and row.data.craft
    if not r then return end
    local T = ns.Theme
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(r.item) else GameTooltip:SetHyperlink("item:" .. r.item) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Fostbraedr: %s, crafted by %s"):format(r.prof, CrafterText(r)), T.colors.accent[1], T.colors.accent[2], T.colors.accent[3], true)
    for _, m in ipairs(r.mats) do
        local left = ("%dx %s"):format(m.count, ItemName(m.id))
        local right
        if m.price then
            right = Money(m.price * m.count) .. (m.src == "vendor" and " (vendor)" or "")
        else
            right = "|cffff6060no price|r"
        end
        GameTooltip:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddDoubleLine("Materials", Money(r.cost) .. (r.missing > 0 and " + ?" or ""), 0.6, 0.6, 0.6, 1, 1, 1)
    local made = r.recipe.min == r.recipe.max and tostring(r.recipe.min) or (r.recipe.min .. "-" .. r.recipe.max)
    if r.sell then
        GameTooltip:AddDoubleLine("Auction house price", Money(r.sell) .. " each", 0.6, 0.6, 0.6, 1, 1, 1)
        GameTooltip:AddDoubleLine(("After the 5%% cut (%s made)"):format(made), Money(r.income), 0.6, 0.6, 0.6, 1, 1, 1)
        if r.age then
            GameTooltip:AddLine(r.age == 0 and "Price seen in today's scan." or ("Price last seen %d day(s) ago."):format(r.age), 0.6, 0.6, 0.6)
        end
    else
        GameTooltip:AddLine("None seen on the auction house in Auctionator's scans.", 0.6, 0.6, 0.6, true)
    end
    if r.missing > 0 then
        GameTooltip:AddLine("Some materials have no price, so the profit can't be worked out.", 1, 0.38, 0.38, true)
    end
    GameTooltip:Show()
end

local function PaintRow(row)
    row.bg:SetColorTexture(1, 1, 1, row.hover and 0.07 or (row.data and row.data.odd and 0.025 or 0))
end

local function MoneyText(parent, x)
    local fs = ns.Theme.Text(parent, 11, ns.Theme.colors.text)
    fs:SetPoint("LEFT", x, 0)
    fs:SetWidth(MONEY_W)
    fs:SetJustifyH("RIGHT")
    fs:SetWordWrap(false)
    return fs
end

local function InitRow(row, data)
    local T = ns.Theme
    if not row.name then
        row:EnableMouse(true)
        row.bg = T.Fill(row, { 0, 0, 0, 0 })
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT", 4, 0)
        row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        row.name = T.Text(row, 12, T.colors.text)
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
        row.name:SetWidth(COL.crafters - 34)
        row.name:SetWordWrap(false)
        row.crafters = T.Text(row, 11, T.colors.muted)
        row.crafters:SetPoint("LEFT", COL.crafters, 0)
        row.crafters:SetWidth(COL.cost - COL.crafters - 4)
        row.crafters:SetWordWrap(false)
        row.cost = MoneyText(row, COL.cost)
        row.sell = MoneyText(row, COL.sell)
        row.profit = MoneyText(row, COL.profit)
        row:SetScript("OnEnter", function(self) self.hover = true PaintRow(self) Row_OnEnter(self) end)
        row:SetScript("OnLeave", function(self) self.hover = nil PaintRow(self) GameTooltip:Hide() end)
    end
    row.data = data
    local r = data.craft
    row.icon:SetTexture(ItemIcon(r.item))
    local rc = r.recipe
    local made = rc.max > 1 and T.Muted(" x" .. (rc.min == rc.max and rc.min or (rc.min .. "-" .. rc.max))) or ""
    row.name:SetText(ItemName(r.item) .. made)
    row.crafters:SetText(CrafterText(r))
    row.cost:SetText(Money(r.cost) .. (r.missing > 0 and "|cffff6060+?|r" or ""))
    row.sell:SetText(r.sell and Money(r.income) or T.Muted("none"))
    if r.profit then
        local c = r.profit > 0 and "5ad973" or "ff6060"
        row.profit:SetText(T.Hex(c, Money(r.profit)))
    else
        row.profit:SetText(T.Muted("?"))
    end
    PaintRow(row)
end

function ns.BuildCraftsTab(panel)
    local T = ns.Theme

    local summary = T.Text(panel, 13, T.colors.text)
    summary:SetPoint("TOPLEFT", 0, -2)
    summary:SetPoint("RIGHT", panel, "RIGHT", -150, 0)
    summary:SetWordWrap(false)

    local profitable = T.Toggle(panel, "Only profitable", function(v)
        filter.profitable = v
        panel:Refresh()
    end)
    profitable:SetPoint("TOPRIGHT", 0, 2)

    local notice = T.Text(panel, 11, T.colors.muted)
    notice:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 0, -4)
    notice:SetPoint("RIGHT", panel, "RIGHT")
    notice:SetJustifyH("LEFT")

    -- profession filter buttons, made as professions show up
    local profBar = CreateFrame("Frame", nil, panel)
    profBar:SetPoint("TOPLEFT", 0, -50)
    profBar:SetPoint("RIGHT", panel, "RIGHT")
    profBar:SetHeight(22)
    local profButtons = {}

    local header = CreateFrame("Frame", nil, panel)
    header:SetPoint("TOPLEFT", 0, -80)
    header:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    header:SetHeight(16)
    local function Head(text, x, w, right)
        local fs = T.Text(header, 10, T.colors.muted)
        fs:SetPoint("LEFT", x, 0)
        if w then fs:SetWidth(w) end
        if right then fs:SetJustifyH("RIGHT") end
        fs:SetText(text:upper())
    end
    Head("Item", 30)
    Head("Crafted by", COL.crafters)
    Head("Materials", COL.cost, MONEY_W, true)
    Head("After AH cut", COL.sell, MONEY_W, true)
    Head("Profit", COL.profit, MONEY_W, true)

    local scrollBox = CreateFrame("Frame", nil, panel, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 0, -98)
    scrollBox:SetPoint("BOTTOMRIGHT", -14, 0)
    local scrollBar = CreateFrame("EventFrame", nil, panel, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", InitRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    local empty = T.Text(panel, 12, T.colors.muted)
    empty:SetPoint("CENTER", scrollBox, "CENTER")
    empty:SetWidth(440)
    empty:SetJustifyH("CENTER")

    local function UpdateProfButtons()
        local profs = ns.Crafts.Professions()
        if filter.prof then
            local still = false
            for _, p in ipairs(profs) do if p == filter.prof then still = true end end
            if not still then filter.prof = nil end
        end
        local labels = { "All" }
        for i, p in ipairs(profs) do
            if i <= MAX_PROF_BUTTONS then labels[#labels + 1] = p end
        end
        local step = math.floor(math.min(100, 600 / #labels))
        for i, label in ipairs(labels) do
            local b = profButtons[i]
            if not b then
                b = T.Button(profBar, "", 96, 22)
                b:SetScript("OnClick", function(self)
                    filter.prof = self.prof
                    panel:Refresh()
                end)
                profButtons[i] = b
            end
            b:SetWidth(step - 4)
            b:ClearAllPoints()
            b:SetPoint("LEFT", (i - 1) * step, 0)
            b.prof = i > 1 and label or nil
            b:SetText(label)
            b:SetSelected(b.prof == filter.prof)
            b:Show()
        end
        for i = #labels + 1, #profButtons do profButtons[i]:Hide() end
    end

    function panel:Refresh()
        UpdateProfButtons()
        profitable:SetChecked(filter.profitable)
        local all = ns.Crafts.List()
        local rows = ns.BuildCraftRows(all)
        scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)

        local priced, gain = 0, 0
        for _, r in ipairs(all) do
            if r.profit then priced = priced + 1 end
            if r.profit and r.profit > 0 then gain = gain + 1 end
        end
        local state = ns.Crafts.AuctionatorState()
        if #all == 0 then
            summary:SetText("No recipes yet.")
        elseif state ~= "ok" then
            summary:SetText(("%d recipes, no prices."):format(#all))
        else
            summary:SetText(("%d recipes: %s, %d can't be worked out"):format(#all,
                T.Hex("5ad973", gain .. " make a profit"), #all - priced))
        end

        if state == "missing" then
            notice:SetText(T.Hex("ff6060", "Auctionator isn't installed or is turned off. This tab takes its prices from Auctionator, so without it costs and profit can't be worked out."))
        elseif state == "old" then
            notice:SetText(T.Hex("ff6060", "This version of Auctionator doesn't share its prices with other addons. Update Auctionator to see costs and profit."))
        elseif #all > 0 and priced == 0 then
            notice:SetText(T.Accent("Auctionator has no prices for these yet: scan the auction house with Auctionator, then come back."))
        else
            notice:SetText("Prices from your Auctionator scans. Hover a row for the materials and prices.")
        end

        if #all == 0 then
            empty:SetText("Open a profession window (Leatherworking, for example) and Fostbraedr reads your recipes. Your brothers' recipes show up here once they've done the same.")
        elseif #rows == 0 then
            empty:SetText("Nothing matches the filter.")
        else
            empty:SetText("")
        end
        empty:SetShown(#rows == 0)
    end

    -- Item names load in the background, and new recipes and prices come in; refresh at most once a second.
    local pending = false
    local function RefreshSoon()
        if pending or not panel:IsVisible() then return end
        pending = true
        C_Timer.After(1, function()
            pending = false
            if panel:IsVisible() then panel:Refresh() end
        end)
    end
    ns.OnOptional("GET_ITEM_INFO_RECEIVED", RefreshSoon)
    ns.Listen("CRAFTS_CHANGED", RefreshSoon)
    ns.Listen("PEOPLE_CHANGED", RefreshSoon)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.RegisterForDBUpdate then pcall(api.RegisterForDBUpdate, "Fostbraedr", RefreshSoon) end
end
