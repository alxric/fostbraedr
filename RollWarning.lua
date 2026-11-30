-- Fostbraedr: "don't release" warning when you die with a loot roll open.
--
-- Forever bug: die in a dungeon while a loot roll is open, release, run back in,
-- and you can't loot the item any more. So when you're dead inside a dungeon or
-- raid and a roll is still running, a big warning covers the middle of the
-- screen until the roll ends (then it says it's safe), you release anyway, or
-- you're resurrected.
--
-- While it's up, an addon button covers the death popup's Release Spirit
-- button. Clicking it asks "release anyway?"; only after "Unlock Release" can
-- the real button be clicked (for this death). Blizzard's popup itself is not
-- touched, so no taint and no protected calls.
--
-- A roll counts as running from START_LOOT_ROLL until CANCEL_LOOT_ROLL or its
-- time is up, or while one of the game's roll windows is showing. Inside
-- instances the event arguments may be secret values; then we fall back to a
-- 60 second roll and to the roll windows.
local ADDON, ns = ...
local T = ns.Theme

local DEFAULT_ROLL_TIME = 60    -- seconds, when the game doesn't tell us
local GRACE = 2                 -- extra seconds after the roll time is up
local SAFE_HOLD = 6             -- how long "safe to release" stays up

local rolls = {}                -- { id = rollID or nil, ends = GetTime() at which it's over }
local dead = false
local frame, title, body, timer
local state                     -- nil (hidden), "warn", "safe", "test"
local safeUntil, testUntil
local shield, confirm           -- cover over the Release button, and its "release anyway?" box
local unlocked = false          -- "Unlock Release" was clicked for this death
local HideShield

local function Plain(v)
    if v == nil or ns.IsSecret(v) then return nil end
    return v
end

local function RollWindowShown()
    for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
        local f = _G["GroupLootFrame" .. i]
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

-- Seconds left on the longest known roll (nil if unknown), and whether any roll is running.
local function RollState()
    local now, left = GetTime(), nil
    for i = #rolls, 1, -1 do
        if rolls[i].ends <= now then table.remove(rolls, i) end
    end
    for _, r in ipairs(rolls) do
        left = math.max(left or 0, r.ends - GRACE - now)
    end
    return #rolls > 0 or RollWindowShown(), left
end

-- Inside a dungeon or raid? Secret values only show up inside instances, so a
-- secret counts as yes.
local function InDungeon()
    local inInstance, instanceType = IsInInstance()
    if ns.IsSecret(inInstance) or ns.IsSecret(instanceType) then return true end
    return inInstance and (instanceType == "party" or instanceType == "raid") or false
end

local function Build()
    frame = CreateFrame("Frame", "FostbraedrRollWarning", UIParent)
    frame:SetSize(620, 128)
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    frame:SetFrameStrata("FULLSCREEN_DIALOG")
    frame:EnableMouse(false)        -- never in the way of the release / rez buttons
    frame.bg = T.Fill(frame, { 0.35, 0.02, 0.02, 0.92 })
    T.Border(frame, { 1, 0.25, 0.25, 1 })
    title = T.Text(frame, 40, { 1, 0.9, 0.2, 1 }, "OUTLINE")
    title:SetPoint("TOP", frame, "TOP", 0, -14)
    title:SetJustifyH("CENTER")
    body = T.Text(frame, 15, { 1, 1, 1, 1 })
    body:SetPoint("TOP", title, "BOTTOM", 0, -8)
    body:SetWidth(580)
    body:SetJustifyH("CENTER")
    timer = T.Text(frame, 13, { 1, 0.8, 0.8, 1 })
    timer:SetPoint("BOTTOM", frame, "BOTTOM", 0, 10)
    timer:SetJustifyH("CENTER")
    local elapsed, pulse = 0, 0
    frame:SetScript("OnUpdate", function(_, dt)
        pulse = pulse + dt
        if state ~= "safe" then frame:SetAlpha(0.8 + 0.2 * math.abs(math.sin(pulse * 3))) end
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        ns.CheckRollWarning()
    end)
    frame:Hide()
end

local function Show(newState, left)
    if not frame then Build() end
    if newState == "safe" then
        frame.bg:SetColorTexture(0.03, 0.25, 0.06, 0.92)
        frame:SetBorderColor(0.35, 0.85, 0.45, 1)
        frame:SetAlpha(1)
        title:SetText("Loot rolls are done")
        body:SetText("Safe to release now.")
        timer:SetText("")
    else
        frame.bg:SetColorTexture(0.35, 0.02, 0.02, 0.92)
        frame:SetBorderColor(1, 0.25, 0.25, 1)
        title:SetText(newState == "test" and "DON'T RELEASE! (test)" or "DON'T RELEASE!")
        body:SetText("A loot roll is still open. If you release now you won't be able to loot the item"
            .. " when you come back in. Wait for the roll to finish (or for a rez).")
        timer:SetText(left and ("Roll ends in about %d s"):format(math.max(0, math.ceil(left))) or "")
    end
    if not frame:IsShown() or state ~= newState then
        if newState ~= "safe" and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING, "Master") end
    end
    state = newState
    frame:Show()
end

local function Hide()
    state, safeUntil = nil, nil
    if frame then frame:Hide() end
    HideShield()
end

-- The death popup's Release Spirit button, if it's showing.
local function ReleaseButton()
    if not StaticPopup_Visible then return nil end
    local name, popup = StaticPopup_Visible("DEATH")
    if not name then return nil end
    popup = popup or _G[name]
    local b = (popup and popup.button1) or _G[name .. "Button1"]
    if not b and popup and popup.ButtonContainer and popup.ButtonContainer.Buttons then
        b = popup.ButtonContainer.Buttons[1]
    end
    if b and b.IsShown and b:IsShown() then return b end
    return nil
end

function HideShield()
    if shield then shield:Hide() end
    if confirm then confirm:Hide() end
end

local function BuildShield()
    shield = CreateFrame("Button", "FostbraedrReleaseShield", UIParent)
    shield:SetFrameStrata("FULLSCREEN_DIALOG")
    shield:SetFrameLevel(50)
    T.Fill(shield, { 0.45, 0.03, 0.03, 1 })
    T.Border(shield, { 1, 0.35, 0.35, 1 })
    local label = T.Text(shield, 12, { 1, 0.9, 0.2, 1 })
    label:SetPoint("CENTER")
    label:SetJustifyH("CENTER")
    label:SetText("Release...?")
    shield:SetScript("OnClick", function() confirm:Show() end)

    confirm = CreateFrame("Frame", "FostbraedrReleaseConfirm", UIParent)
    confirm:SetSize(380, 96)
    confirm:SetPoint("TOP", frame, "BOTTOM", 0, -8)
    confirm:SetFrameStrata("FULLSCREEN_DIALOG")
    confirm:SetFrameLevel(60)
    confirm:EnableMouse(true)
    T.Panel(confirm, { 0.08, 0.02, 0.02, 0.97 }, { 1, 0.35, 0.35, 1 })
    local q = T.Text(confirm, 14, { 1, 1, 1, 1 })
    q:SetPoint("TOP", confirm, "TOP", 0, -14)
    q:SetWidth(350)
    q:SetJustifyH("CENTER")
    q:SetText("A loot roll is still open. Release anyway?")
    local wait = T.Button(confirm, "Keep waiting", 150, 26)
    wait:SetPoint("BOTTOMRIGHT", confirm, "BOTTOM", -6, 14)
    wait:SetScript("OnClick", function() confirm:Hide() end)
    local go = T.Button(confirm, "Unlock Release", 150, 26)
    go:SetPoint("BOTTOMLEFT", confirm, "BOTTOM", 6, 14)
    go:SetScript("OnClick", function()
        unlocked = true
        HideShield()
        ns.Print("Release unlocked. Click Release Spirit if you really want to release.")
    end)
    confirm:Hide()
    shield:Hide()
end

-- Cover the Release button while the warning is up (and not unlocked).
local function UpdateShield()
    local b = (state == "warn" or state == "test") and not unlocked and ReleaseButton()
    if not b then return HideShield() end
    if not shield then BuildShield() end
    shield:ClearAllPoints()
    shield:SetAllPoints(b)
    shield:Show()
end

function ns.CheckRollWarning()
    ns.CheckRollWarningState()
    UpdateShield()
end

function ns.CheckRollWarningState()
    local now = GetTime()
    if state == "test" then
        if now < testUntil then
            return Show("test", testUntil - now)
        end
        Hide()
    end
    if not dead then return Hide() end
    local running, left = RollState()
    if running and InDungeon() then return Show("warn", left) end
    if state == "warn" then
        safeUntil = now + SAFE_HOLD
        return Show("safe")
    end
    if state == "safe" and now >= (safeUntil or 0) then Hide() end
end

-- /fost rollwarntest: show the warning for 15 seconds.
function ns.RollWarningTest()
    testUntil = GetTime() + 15
    state, unlocked = nil, false
    Show("test", 15)
    UpdateShield()
end

ns.OnOptional("START_LOOT_ROLL", function(rollID, rollTime)
    local ms = Plain(rollTime)
    local secs = (type(ms) == "number" and ms > 0) and ms / 1000 or DEFAULT_ROLL_TIME
    rolls[#rolls + 1] = { id = Plain(rollID), ends = GetTime() + secs + GRACE }
    ns.CheckRollWarning()
end)

ns.OnOptional("CANCEL_LOOT_ROLL", function(rollID)
    local id = Plain(rollID)
    -- with a secret id we can't tell which roll ended: drop the oldest
    for i, r in ipairs(rolls) do
        if id == nil or r.id == id then table.remove(rolls, i) break end
    end
    ns.CheckRollWarning()
end)

ns.On("PLAYER_DEAD", function()
    dead, unlocked = true, false
    ns.CheckRollWarning()
end)

-- PLAYER_ALIVE fires on release and on accepting a rez before releasing.
local function Alive()
    dead = false
    ns.CheckRollWarning()
end
ns.On("PLAYER_ALIVE", Alive)
ns.On("PLAYER_UNGHOST", Alive)

-- After a /reload while dead.
ns.On("PLAYER_ENTERING_WORLD", function()
    local isDead = Plain(UnitIsDead and UnitIsDead("player"))
    local isGhost = Plain(UnitIsGhost and UnitIsGhost("player"))
    dead = isDead == true and isGhost ~= true
    ns.CheckRollWarning()
end)
