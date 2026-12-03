-- Major Mana Alert (WoW Forever)
-- Tells you when to use a mana potion, mana gem or Demonic/Dark Rune so
-- that it restores as much mana as possible without wasting any.
--
-- Potions, gems and runes each have their own cooldown, so each one is
-- tracked separately and can be configured on its own (/mma).

local ADDON_NAME = "MajorManaAlert"

local InnervateEstimate -- defined further down

------------------------------------------------------------------------
-- Item data. min/max = mana restored. Edit here if your server differs.
-- Items are listed best first; "Auto" picks the first one in your bags.
-- cooldown = seconds, used to track it ourselves if the game hides it.
------------------------------------------------------------------------

local CATEGORIES = {
    {
        key = "potion", label = "Mana Potions", color = { 0.3, 0.6, 1 }, cooldown = 120,
        items = {
            { id = 13444, name = "Major Mana Potion",    min = 1350, max = 2250 },
            { id = 13443, name = "Superior Mana Potion", min = 900,  max = 1500 },
            { id = 6149,  name = "Greater Mana Potion",  min = 700,  max = 900 },
            { id = 3827,  name = "Mana Potion",          min = 455,  max = 585 },
            { id = 3385,  name = "Lesser Mana Potion",   min = 280,  max = 360 },
            { id = 2455,  name = "Minor Mana Potion",    min = 140,  max = 180 },
        },
    },
    {
        key = "gem", label = "Mana Gems", color = { 0.4, 1, 0.6 }, class = "MAGE", cooldown = 120,
        items = {
            { id = 8008, name = "Mana Ruby",    min = 1000, max = 1200 },
            { id = 8007, name = "Mana Citrine", min = 775,  max = 925 },
            { id = 5513, name = "Mana Jade",    min = 550,  max = 650 },
            { id = 5514, name = "Mana Agate",   min = 375,  max = 425 },
        },
    },
    {
        key = "rune", label = "Demonic / Dark Runes", color = { 0.8, 0.5, 1 }, cooldown = 120,
        items = {
            { id = 12662, name = "Demonic Rune", min = 900, max = 1500, hpCost = 1000 },
            { id = 20520, name = "Dark Rune",    min = 900, max = 1500, hpCost = 1000 },
        },
    },

    -- Class cooldowns. ranks are listed best first; the highest rank you
    -- know is used. mana = mana restored, or amount(maxMana) computes it.
    {
        key = "evocation", label = "Evocation", color = { 0.55, 0.75, 1 }, class = "MAGE",
        cooldown = 480,
        ranks = { { id = 12051 } },
        amount = function(maxMana) return maxMana * 0.60 end, -- 15% every 2s for 8s
        info = "Alerts when you're missing 60% of your mana.",
    },
    {
        key = "innervate", label = "Innervate", color = { 0.4, 0.9, 0.9 }, class = "DRUID",
        cooldown = 360,
        ranks = { { id = 29166 } },
        amount = function() return InnervateEstimate() end,
        info = "Alerts when you're missing about 20s of boosted regen (estimate).",
    },
    {
        key = "manatide", label = "Mana Tide Totem", color = { 0.3, 0.8, 1 }, class = "SHAMAN",
        cooldown = 300,
        ranks = { -- 4 ticks over 12s
            { id = 17359, mana = 1160 }, { id = 17354, mana = 920 }, { id = 16190, mana = 680 },
        },
        info = "Alerts when you're missing all 4 ticks of the totem.",
    },
    {
        key = "lifetap", label = "Life Tap", color = { 0.9, 0.4, 0.9 }, class = "WARLOCK",
        cooldown = 0, hpMinPct = 0.5,
        ranks = {
            { id = 11689, mana = 424 }, { id = 11688, mana = 310 }, { id = 11687, mana = 220 },
            { id = 1456, mana = 140 }, { id = 1455, mana = 75 }, { id = 1454, mana = 30 },
        },
        info = "Alerts when one Life Tap fits in your missing mana.",
    },
}

local ITEM_BY_ID, CAT_BY_SPELL = {}, {}
for _, cat in ipairs(CATEGORIES) do
    for _, it in ipairs(cat.items or {}) do ITEM_BY_ID[it.id] = it end
    for _, r in ipairs(cat.ranks or {}) do CAT_BY_SPELL[r.id] = cat end
end

local MODES = {
    { value = "max", text = "Never waste (max roll)" },
    { value = "avg", text = "Average roll" },
    { value = "min", text = "Min roll (may waste)" },
}

local DEFAULTS = {
    enabled      = true,
    combatOnly   = true,
    sound        = true,
    showCooldown = true,
    flash        = "both",
}

local db

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff3399ffMajorManaAlert:|r " .. msg)
end

-- In combat the game hides exact mana/health from addons ("secret values").
-- Secret values can't be compared or used in math, but the game can turn
-- them into a frame's transparency through a "curve", which we use instead.
local IsSecret = issecretvalue or function() return false end
local CAN_CURVE = UnitPowerPercent and C_CurveUtil and C_CurveUtil.CreateCurve
    and Enum and Enum.LuaCurveType and true or false

-- Categories limited to one class (mana gems = mages only)
local playerClass
local function CatAvailable(cat)
    if not cat.class then return true end
    playerClass = playerClass or select(2, UnitClass("player"))
    return playerClass == cat.class
end

local function PlayerMana()
    if UnitPowerType("player") ~= 0 then return nil end -- druid forms etc.
    return UnitPower("player", 0), UnitPowerMax("player", 0)
end

local C = C_Container or {}
local NumSlots     = C.GetContainerNumSlots or GetContainerNumSlots
local SlotItemID   = C.GetContainerItemID or GetContainerItemID
local SlotCooldown = C.GetContainerItemCooldown or GetContainerItemCooldown

local function SlotCount(bag, slot)
    if C.GetContainerItemInfo then
        local info = C.GetContainerItemInfo(bag, slot)
        return info and info.stackCount or 0, info and info.iconFileID
    end
    local tex, count = GetContainerItemInfo(bag, slot)
    return count or 0, tex
end

local function ItemIcon(id, fallback)
    if C_Item and C_Item.GetItemIconByID then
        local icon = C_Item.GetItemIconByID(id)
        if icon then return icon end
    end
    if GetItemIcon then
        local icon = GetItemIcon(id)
        if icon then return icon end
    end
    return fallback or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function SpellIcon(id)
    local icon
    if C_Spell and C_Spell.GetSpellTexture then icon = C_Spell.GetSpellTexture(id) end
    if not icon and GetSpellTexture then icon = GetSpellTexture(id) end
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function KnowsSpell(id)
    if IsPlayerSpell then return IsPlayerSpell(id) end
    return IsSpellKnown and IsSpellKnown(id)
end

-- Highest rank of a class cooldown that you know, or nil
local function KnownRank(cat)
    for _, r in ipairs(cat.ranks) do
        if KnowsSpell(r.id) then return r end
    end
end

-- Innervate: +400% Spirit-based regen for 20s, so roughly 5x your normal
-- regen for 20 seconds. Regen is remembered from when it was readable.
local lastRegen
function InnervateEstimate() -- assigns the local declared at the top
    local base = GetManaRegen and GetManaRegen()
    if base and not IsSecret(base) and base > 0 then lastRegen = base end
    if not lastRegen then return nil end
    return lastRegen * 5 * 20
end

------------------------------------------------------------------------
-- Cooldowns. If the game hides a cooldown (secret value), fall back to
-- our own record of when you last used that type of item or spell.
------------------------------------------------------------------------

local usedAt = {} -- [category key] = GetTime() when last used

local function Readable(a, b)
    return a ~= nil and b ~= nil and not IsSecret(a) and not IsSecret(b)
end

local function TrackedLeft(cat)
    local t = usedAt[cat.key]
    if t and cat.cooldown and cat.cooldown > 0 then
        local left = t + cat.cooldown - GetTime()
        if left > 0 then return left end
    end
    return 0
end

-- Durations of 1.5s or less are the global cooldown, not a real one
local function LeftFrom(start, duration)
    if start > 0 and duration > 1.5 then
        local left = start + duration - GetTime()
        if left > 0 then return left end
    end
    return 0
end

local function SpellCooldownLeft(id, cat)
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local info = C_Spell.GetSpellCooldown(id)
        if info then start, duration = info.startTime, info.duration end
    elseif GetSpellCooldown then
        start, duration = GetSpellCooldown(id)
    end
    if not Readable(start, duration) then return TrackedLeft(cat) end
    return LeftFrom(start, duration)
end

local function FormatTime(sec)
    sec = math.ceil(sec)
    if sec >= 60 then return string.format("%dm %02ds", math.floor(sec / 60), sec % 60) end
    return sec .. "s"
end

------------------------------------------------------------------------
-- Bag scanning: bagItems[itemID] = { count, bag, slot, icon }
------------------------------------------------------------------------

local bagItems = {}
local bagsDirty = true
local catTotals = {} -- [category key] = items of that type in bags last scan

local function ScanBags()
    wipe(bagItems)
    for bag = 0, 5 do -- backpack, 4 bags, and the reagent bag if the client has one
        local slots = NumSlots(bag) or 0
        if IsSecret(slots) then slots = 0 end
        for slot = 1, slots do
            local id = SlotItemID(bag, slot)
            if id and not IsSecret(id) and ITEM_BY_ID[id] then
                local count, icon = SlotCount(bag, slot)
                if IsSecret(count) then count = 1 end
                local e = bagItems[id]
                if e then
                    e.count = e.count + count
                else
                    bagItems[id] = { count = count, bag = bag, slot = slot, icon = icon }
                end
            end
        end
    end
    bagsDirty = false

    -- One fewer potion/gem/rune than last time means you just used one
    for _, cat in ipairs(CATEGORIES) do
        if cat.items then
            local total = 0
            for _, it in ipairs(cat.items) do
                if bagItems[it.id] then total = total + bagItems[it.id].count end
            end
            if catTotals[cat.key] and total < catTotals[cat.key] then usedAt[cat.key] = GetTime() end
            catTotals[cat.key] = total
        end
    end
end

local function CooldownLeft(e, cat)
    local start, duration = SlotCooldown(e.bag, e.slot)
    if not Readable(start, duration) then return TrackedLeft(cat) end
    return LeftFrom(start, duration)
end

-- The item to use for a category, based on its settings and your bags.
-- If the chosen item has run out, fall back to the best one you still have.
local function PickItem(cat, cs)
    if cs.item ~= "auto" then
        local e = bagItems[cs.item]
        if e then return ITEM_BY_ID[cs.item], e end
    end
    for _, it in ipairs(cat.items) do
        if bagItems[it.id] then return it, bagItems[it.id] end
    end
end

local function Threshold(it, mode, maxMana)
    local t
    if mode == "min" then t = it.min
    elseif mode == "avg" then t = (it.min + it.max) / 2
    else t = it.max end
    -- Small mana pool: the item always fills you, so wait until nearly empty
    if maxMana < t then t = maxMana * 0.9 end
    return t
end

-- What to suggest for a category right now, or nil if nothing:
--   name, icon, threshold (mana that must be missing), cd (seconds left),
--   count (items only), hpMin / hpMinPct (health the player must stay above)
local function Candidate(cat, cs, maxMana)
    if cat.items then
        local it, e = PickItem(cat, cs)
        if not it then return nil end
        return {
            name = it.name, icon = ItemIcon(it.id, e.icon), verb = "Use",
            threshold = Threshold(it, cs.mode, maxMana),
            cd = CooldownLeft(e, cat), count = e.count, hpMin = it.hpCost,
        }
    end
    local rank = KnownRank(cat)
    if not rank then return nil end
    local amount = (cat.amount and cat.amount(maxMana)) or rank.mana
    if not amount or amount <= 0 then return nil end
    if amount > maxMana * 0.9 then amount = maxMana * 0.9 end
    return {
        name = cat.label, icon = SpellIcon(rank.id), verb = "Cast",
        threshold = amount, cd = SpellCooldownLeft(rank.id, cat), hpMinPct = cat.hpMinPct,
    }
end

-- Health check for runes (absolute) and Life Tap (percentage)
local function HealthOk(c, cs, hp, hmax)
    if not cs.hpCheck or IsSecret(hp) or IsSecret(hmax) then return true end
    if c.hpMin and hp <= c.hpMin then return false end
    if c.hpMinPct and hmax > 0 and hp <= c.hpMinPct * hmax then return false end
    return true
end

-- Same check as a fraction of max health, for when health is hidden
local function HealthCutoff(c, cs)
    if not cs.hpCheck then return nil end
    if c.hpMin then
        local hmax = UnitHealthMax("player")
        if IsSecret(hmax) or hmax <= 0 then return nil end
        return c.hpMin / hmax
    end
    return c.hpMinPct
end

------------------------------------------------------------------------
-- Alert frame: one row per category
------------------------------------------------------------------------

local ROW_H = 50

local alert = CreateFrame("Frame", "MajorManaAlertFrame", UIParent)
alert:SetSize(420, ROW_H * #CATEGORIES)
alert:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
alert:SetMovable(true)
alert:SetClampedToScreen(true)
alert:EnableMouse(false)
alert:RegisterForDrag("LeftButton")

local bg = alert:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(alert)
bg:SetColorTexture(0, 0, 0, 0.5)
bg:Hide()

local rows = {}
for i = 1, #CATEGORIES do
    local r = CreateFrame("Frame", nil, alert)
    r:SetSize(420, ROW_H - 4)
    r:SetPoint("TOPLEFT", alert, "TOPLEFT", 0, -(i - 1) * ROW_H)

    -- The row's transparency follows mana, the inner "gate" follows health
    -- (used for the rune health check while values are hidden).
    r.gate = CreateFrame("Frame", nil, r)
    r.gate:SetAllPoints(r)

    -- Glow border: a frame outline plus a faint fill, pulsing in and out
    r.glow = CreateFrame("Frame", nil, r.gate)
    r.glow:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.glow:SetHeight(ROW_H - 2)
    r.glow.fill = r.glow:CreateTexture(nil, "BACKGROUND")
    r.glow.fill:SetAllPoints(r.glow)
    r.glow.edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local t = r.glow:CreateTexture(nil, "BORDER")
        if side == "TOP" or side == "BOTTOM" then
            t:SetPoint(side .. "LEFT", r.glow, side .. "LEFT")
            t:SetPoint(side .. "RIGHT", r.glow, side .. "RIGHT")
            t:SetHeight(2)
        else
            t:SetPoint("TOP" .. side, r.glow, "TOP" .. side)
            t:SetPoint("BOTTOM" .. side, r.glow, "BOTTOM" .. side)
            t:SetWidth(2)
        end
        table.insert(r.glow.edges, t)
    end
    r.glowAnim = r.glow:CreateAnimationGroup()
    r.glowAnim:SetLooping("BOUNCE")
    local ga = r.glowAnim:CreateAnimation("Alpha")
    ga:SetFromAlpha(0.15)
    ga:SetToAlpha(1)
    ga:SetDuration(0.5)
    ga:SetSmoothing("IN_OUT")
    r.glow:Hide()

    -- Pulse: icon and text fade in and out (own layer, so it doesn't
    -- interfere with the game-controlled transparency of the row)
    r.fx = CreateFrame("Frame", nil, r.gate)
    r.fx:SetAllPoints(r)
    r.fx:SetFrameLevel(r.glow:GetFrameLevel() + 1)
    r.pulseAnim = r.fx:CreateAnimationGroup()
    r.pulseAnim:SetLooping("BOUNCE")
    local pa = r.pulseAnim:CreateAnimation("Alpha")
    pa:SetFromAlpha(1)
    pa:SetToAlpha(0.25)
    pa:SetDuration(0.5)
    pa:SetSmoothing("IN_OUT")

    r.icon = r.fx:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(40, 40)
    r.icon:SetPoint("LEFT", r, "LEFT", 8, 0)

    r.title = r.fx:CreateFontString(nil, "OVERLAY")
    r.title:SetFont("Fonts\\FRIZQT__.TTF", 22, "OUTLINE")
    r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, -2)

    r.sub = r.fx:CreateFontString(nil, "OVERLAY")
    r.sub:SetFont("Fonts\\FRIZQT__.TTF", 13, "OUTLINE")
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, 2)
    r.sub:SetTextColor(0.85, 0.85, 0.85)

    r:Hide()
    rows[i] = r
end

local FLASH_STYLES = {
    { value = "both",  text = "Pulse + glow border" },
    { value = "pulse", text = "Pulse" },
    { value = "glow",  text = "Glow border" },
    { value = "none",  text = "None" },
}

local function ApplyFlash(r, flash, color)
    local style = db and db.flash or "both"
    local pulse = flash and (style == "pulse" or style == "both")
    local glow = flash and (style == "glow" or style == "both")

    if pulse then
        if not r.pulseAnim:IsPlaying() then r.pulseAnim:Play() end
    elseif r.pulseAnim:IsPlaying() then
        r.pulseAnim:Stop()
        r.fx:SetAlpha(1)
    end

    if glow then
        local width = 8 + 40 + 10 + math.max(r.title:GetStringWidth(), r.sub:GetStringWidth()) + 14
        r.glow:SetWidth(width)
        r.glow.fill:SetColorTexture(color[1], color[2], color[3], 0.2)
        for _, t in ipairs(r.glow.edges) do t:SetColorTexture(color[1], color[2], color[3], 1) end
        r.glow:Show()
        if not r.glowAnim:IsPlaying() then r.glowAnim:Play() end
    else
        r.glowAnim:Stop()
        r.glow:Hide()
    end
end

-- flash = true for "use it now" alerts; grey/info rows stay still
local function SetRow(i, icon, titleText, color, subText, flash)
    local r = rows[i]
    r:SetAlpha(1)
    r.gate:SetAlpha(1)
    r.icon:SetTexture(icon)
    r.title:SetText(titleText)
    r.title:SetTextColor(color[1], color[2], color[3])
    r.sub:SetText(subText or "")
    ApplyFlash(r, flash, color)
    r:Show()
end

local function HideRowsFrom(n)
    for i = n, #rows do rows[i]:Hide() end
end

alert:SetScript("OnDragStart", function(self) self:StartMoving() end)
alert:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    db.pos = { point = point, relPoint = relPoint, x = x, y = y }
end)

local function RestorePosition()
    if db.pos then
        alert:ClearAllPoints()
        alert:SetPoint(db.pos.point, UIParent, db.pos.relPoint, db.pos.x, db.pos.y)
    end
end

local function PlayAlertSound()
    PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
end

------------------------------------------------------------------------
-- Main logic
------------------------------------------------------------------------

local unlocked = false
local testUntil = 0
local wasReady = {}

local function UseText(c) return c.verb .. " " .. c.name .. "!" end
local function ReadyText(c) return c.name .. " ready in " .. FormatTime(c.cd) end

local function ShowTest()
    if bagsDirty then ScanBags() end
    local max = UnitPowerMax("player", 0)
    if IsSecret(max) or not max or max <= 0 then max = 1000 end
    local n = 0
    for _, cat in ipairs(CATEGORIES) do
        local cs = db.cats[cat.key]
        if cs.enabled and CatAvailable(cat) then
            local c = Candidate(cat, cs, max)
            if c then
                n = n + 1
                SetRow(n, c.icon, UseText(c), cat.color,
                    c.count and ("Test alert - " .. c.count .. " in bags") or "Test alert", true)
            end
        end
    end
    if n == 0 then
        n = 1
        SetRow(1, ItemIcon(13444), "Nothing to track", { 0.6, 0.6, 0.6 },
            "Test alert - no mana items in bags or mana cooldowns known")
    end
    HideRowsFrom(n + 1)
end

------------------------------------------------------------------------
-- Diagnostics: saved in the settings file (written on logout or /reload)
-- so problems can be checked from outside the game. /mma status prints them.
------------------------------------------------------------------------

local diag -- db.diag, set in LoadSettings

local function Diag(key, value)
    if diag then diag[key] = value end
end

local function DiagError(msg)
    if not diag then return end
    diag.errors = diag.errors or {}
    if #diag.errors < 10 then table.insert(diag.errors, date("%H:%M:%S") .. " " .. tostring(msg)) end
end

------------------------------------------------------------------------
-- Step curves: map your mana percentage to transparency 1 (show) or 0 (hide).
-- Depending on the client the curve is fed 0-1 or 0-100, so that is measured
-- once out of combat, when mana is readable and the answer can be checked.
------------------------------------------------------------------------

local curveScale -- 1 or 100 once measured
local lastMax    -- max mana from when it was last readable

local function MeasureCurveScale(cur, max)
    if curveScale or not CAN_CURVE or max <= 0 then return end
    local frac = cur / max
    if frac < 0.02 then return end -- at 0% both answers look the same
    local okC, curve = pcall(C_CurveUtil.CreateCurve)
    if not okC or not curve then Diag("selfTest", "CreateCurve failed") return end
    curve:SetType(Enum.LuaCurveType.Linear)
    curve:AddPoint(0, 0)
    curve:AddPoint(100, 100)
    local ok, v = pcall(UnitPowerPercent, "player", 0, false, curve)
    if not ok then Diag("selfTest", "UnitPowerPercent failed: " .. tostring(v)) return end
    if IsSecret(v) or type(v) ~= "number" then Diag("selfTest", "curve result hidden out of combat") return end
    if math.abs(v - frac) < 0.02 then
        curveScale = 1
    elseif math.abs(v - frac * 100) < 2 then
        curveScale = 100
    else
        Diag("selfTest", string.format("unexpected: curve gave %.3f at %.1f%% mana", v, frac * 100))
        return
    end
    Diag("curveScale", curveScale)
    Diag("selfTest", "ok")
end

local manaCurves, hpCurves = {}, {}

local function CachedCurve(cache, key, cutoff, showBelow)
    local scale = curveScale or 1
    local c = cache[key]
    if c and c.cutoff == cutoff and c.scale == scale then return c.curve end
    local curve = C_CurveUtil.CreateCurve()
    curve:SetType(Enum.LuaCurveType.Step)
    local x = math.min(cutoff + 0.0001, 1) * scale
    if showBelow then
        curve:AddPoint(0, 1)
        curve:AddPoint(x, 0)
    else
        curve:AddPoint(0, 0)
        curve:AddPoint(x, 1)
    end
    cache[key] = { cutoff = cutoff, scale = scale, curve = curve }
    return curve
end

local hiddenWarned = false
local function WarnHidden(reason)
    Diag("hiddenProblem", reason)
    if hiddenWarned then return end
    hiddenWarned = true
    Print("alerts are paused while the game hides your mana (" .. reason .. "). Type /mma status for details.")
end

-- Used while mana is hidden (combat). Each row is shown, and the game makes
-- it visible or invisible depending on your real mana and health.
local function UpdateHidden(max)
    if IsSecret(max) then max = lastMax end -- max mana rarely changes mid-fight
    if not CAN_CURVE then WarnHidden("this client has no curve API") return 0 end
    if not max or max <= 0 then WarnHidden("max mana unknown, open the game out of combat first") return 0 end
    local n = 0
    for _, cat in ipairs(CATEGORIES) do
        local cs = db.cats[cat.key]
        if cs.enabled and CatAvailable(cat) then
            local c = Candidate(cat, cs, max)
            if c and (c.cd <= 0 or db.showCooldown) then
                local cutoff = (max - c.threshold) / max
                local ok, manaAlpha = pcall(UnitPowerPercent, "player", 0, false,
                    CachedCurve(manaCurves, cat.key, cutoff, true))
                if not ok then WarnHidden("UnitPowerPercent failed: " .. tostring(manaAlpha)) return n end

                local hpAlpha = 1
                local hpCut = HealthCutoff(c, cs)
                if hpCut and UnitHealthPercent then
                    local ok2, a = pcall(UnitHealthPercent, "player", false,
                        CachedCurve(hpCurves, cat.key, hpCut, false))
                    if ok2 then hpAlpha = a end
                end

                n = n + 1
                if c.cd <= 0 then
                    SetRow(n, c.icon, UseText(c), cat.color,
                        c.count and string.format("%d left", c.count), true)
                else
                    SetRow(n, c.icon, ReadyText(c), { 0.6, 0.6, 0.6 })
                end
                rows[n]:SetAlpha(manaAlpha)
                rows[n].gate:SetAlpha(hpAlpha)
            end
        end
    end
    Diag("lastHidden", string.format("%s: %d row(s) prepared, max mana %d, curve scale %s",
        date("%H:%M:%S"), n, max, tostring(curveScale or "1 (not measured)")))
    return n
end

local function Update()
    if unlocked then return end
    if GetTime() < testUntil then ShowTest() return end

    local n = 0
    local cur, max = PlayerMana()

    -- While mana is readable, remember max mana and check how curves behave
    if cur and max and not IsSecret(cur) and not IsSecret(max) and max > 0 then
        lastMax = max
        MeasureCurveScale(cur, max)
    end
    if UnitAffectingCombat("player") then
        Diag("lastCombat", string.format("%s: mana %s", date("%H:%M:%S"),
            (cur == nil and "not in use (form)") or (IsSecret(cur) and "hidden") or "readable"))
    end

    if db.enabled and cur and max
        and not UnitIsDeadOrGhost("player")
        and (not db.combatOnly or UnitAffectingCombat("player")) then

        if bagsDirty then ScanBags() end

        if IsSecret(cur) or IsSecret(max) then
            n = UpdateHidden(max)
            wipe(wasReady) -- can't tell when it becomes ready, so no sound here
            HideRowsFrom(n + 1)
            return
        end
        if max <= 0 then HideRowsFrom(1) return end

        local hp, hmax = UnitHealth("player"), UnitHealthMax("player")
        local missing = max - cur

        for _, cat in ipairs(CATEGORIES) do
            local cs = db.cats[cat.key]
            local ready = false
            if cs.enabled and CatAvailable(cat) then
                local c = Candidate(cat, cs, max)
                if c and missing >= c.threshold and HealthOk(c, cs, hp, hmax) then
                    if c.cd <= 0 then
                        ready = true
                        n = n + 1
                        local sub = c.count
                            and string.format("Missing %d mana - %d left", missing, c.count)
                            or string.format("Missing %d mana", missing)
                        SetRow(n, c.icon, UseText(c), cat.color, sub, true)
                    elseif db.showCooldown then
                        n = n + 1
                        SetRow(n, c.icon, ReadyText(c), { 0.6, 0.6, 0.6 },
                            string.format("Missing %d mana", missing))
                    end
                end
            end
            if ready and not wasReady[cat.key] and db.sound then PlayAlertSound() end
            wasReady[cat.key] = ready
        end
    else
        wipe(wasReady)
    end

    HideRowsFrom(n + 1)
end

local function StartTest()
    testUntil = GetTime() + 4
    if db.sound then PlayAlertSound() end
end

-- /mma status: everything the addon currently sees, in chat
local function ShowStatus()
    if bagsDirty then ScanBags() end
    local cur, max = PlayerMana()
    local combat = UnitAffectingCombat("player")
    local manaText
    if cur == nil then manaText = "not in use (shapeshift form)"
    elseif IsSecret(cur) or IsSecret(max) then manaText = "hidden by the game"
    else manaText = string.format("%d / %d (missing %d)", cur, max, max - cur) end

    Print(string.format("version %s - enabled %s - only in combat %s - in combat now %s",
        diag and diag.version or "?", tostring(db.enabled), tostring(db.combatOnly), tostring(combat)))
    Print("mana: " .. manaText .. " - max remembered: " .. tostring(lastMax or "not yet"))
    Print(string.format("curve support %s - curve scale %s - self-test %s",
        tostring(CAN_CURVE), tostring(curveScale or "not measured yet"), diag and diag.selfTest or "not run yet"))

    local maxForCheck = (max and not IsSecret(max) and max > 0 and max) or lastMax or 1000
    for _, cat in ipairs(CATEGORIES) do
        local cs = db.cats[cat.key]
        if CatAvailable(cat) then
            local line
            if not cs.enabled then
                line = "turned off"
            else
                local c = Candidate(cat, cs, maxForCheck)
                if not c then
                    line = cat.items and "nothing in your bags" or "spell not learned"
                else
                    line = string.format("%s - alerts at %d missing - %s%s", c.name, c.threshold,
                        c.cd > 0 and ("cooldown " .. FormatTime(c.cd)) or "ready",
                        c.count and (" - " .. c.count .. " in bags") or "")
                end
            end
            Print("  " .. cat.label .. ": " .. line)
        end
    end
    if diag and diag.lastCombat then Print("last combat check: " .. diag.lastCombat) end
    if diag and diag.lastHidden then Print("last hidden-mana update: " .. diag.lastHidden) end
    if diag and diag.hiddenProblem then Print("problem: " .. diag.hiddenProblem) end
    if diag and diag.errors then Print(#diag.errors .. " error(s) this session, first: " .. diag.errors[1]) end
end

------------------------------------------------------------------------
-- Minimap button (left-click settings, right-click test, drag to move)
------------------------------------------------------------------------

local ToggleConfig -- defined further down

local mm = CreateFrame("Button", "MajorManaAlertMinimapButton", Minimap)
mm:SetSize(31, 31)
mm:SetFrameStrata("MEDIUM")
mm:SetFrameLevel(8)
mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
mm:RegisterForDrag("LeftButton")
mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local mmBg = mm:CreateTexture(nil, "BACKGROUND")
mmBg:SetSize(20, 20)
mmBg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
mmBg:SetPoint("TOPLEFT", mm, "TOPLEFT", 7, -5)

local mmIcon = mm:CreateTexture(nil, "ARTWORK")
mmIcon:SetSize(17, 17)
mmIcon:SetPoint("TOPLEFT", mm, "TOPLEFT", 7, -6)
mmIcon:SetTexture(ItemIcon(13444))
mmIcon:SetTexCoord(0.05, 0.95, 0.05, 0.95)

local mmBorder = mm:CreateTexture(nil, "OVERLAY")
mmBorder:SetSize(53, 53)
mmBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
mmBorder:SetPoint("TOPLEFT", mm, "TOPLEFT", 0, 0)

local function PositionMinimapButton()
    local angle = math.rad(db.minimap.angle)
    local radius = (Minimap:GetWidth() / 2) + 5
    mm:ClearAllPoints()
    mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function UpdateMinimapButton()
    if db.minimap.hide then mm:Hide() else mm:Show() PositionMinimapButton() end
end

local function DragMinimapButton()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    px, py = px / scale, py / scale
    db.minimap.angle = math.deg(math.atan2(py - my, px - mx))
    PositionMinimapButton()
end

mm:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", DragMinimapButton)
    GameTooltip:Hide()
end)
mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
mm:SetScript("OnClick", function(self, button)
    if button == "RightButton" then StartTest() else ToggleConfig() end
end)
mm:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Major Mana Alert")
    GameTooltip:AddLine("|cffffffffLeft-click:|r settings", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffffffRight-click:|r test alert", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("|cffffffffDrag:|r move this button", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end)
mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
mm:Hide()

------------------------------------------------------------------------
-- Config window (/mma)
------------------------------------------------------------------------

local config
local refreshers = {}

local function RefreshConfig()
    if bagsDirty then ScanBags() end
    for _, w in ipairs(refreshers) do w:Refresh() end
end

local function SetUnlocked(v)
    unlocked = v
    alert:EnableMouse(v)
    if v then
        bg:Show()
        SetRow(1, ItemIcon(13444), "Drag me", { 1, 1, 1 }, "Lock it again with /mma lock or the config window")
        HideRowsFrom(2)
    else
        bg:Hide()
        HideRowsFrom(1)
    end
    if config then RefreshConfig() end
end

local function AddCheck(parent, x, y, label, get, set)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local t = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    t:SetText(label)
    cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
    cb.Refresh = function(self) self:SetChecked(get()) end
    table.insert(refreshers, cb)
    return cb
end

-- A button that cycles through options (left-click next, right-click previous)
local function AddCycle(parent, x, y, label, getOptions, get, set)
    local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 5)
    t:SetText(label)

    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(250, 22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 80, y)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, button)
        local opts, cur, idx = getOptions(), get(), 1
        for i, o in ipairs(opts) do if o.value == cur then idx = i end end
        idx = idx + (button == "RightButton" and -1 or 1)
        if idx > #opts then idx = 1 elseif idx < 1 then idx = #opts end
        set(opts[idx].value)
        RefreshConfig()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Left-click: next option\nRight-click: previous option")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.Refresh = function(self)
        local cur = get()
        for _, o in ipairs(getOptions()) do
            if o.value == cur then self:SetText(o.text) end
        end
    end
    table.insert(refreshers, b)
    return b
end

local function ItemOptions(cat)
    local opts = { { value = "auto", text = "Auto (best in bags)" } }
    for _, it in ipairs(cat.items) do
        local e = bagItems[it.id]
        table.insert(opts, {
            value = it.id,
            text = string.format("%s (%s)", it.name, e and ("x" .. e.count) or "none"),
        })
    end
    return opts
end

local function BuildConfig()
    local f = CreateFrame("Frame", "MajorManaAlertConfig", UIParent, "BasicFrameTemplateWithInset")
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetFrameStrata("DIALOG")

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", f, "TOP", 0, -6)
    title:SetText("Major Mana Alert")

    local y = -34
    AddCheck(f, 16, y, "Enabled", function() return db.enabled end, function(v) db.enabled = v end)
    AddCheck(f, 200, y, "Only in combat", function() return db.combatOnly end, function(v) db.combatOnly = v end)
    y = y - 26
    AddCheck(f, 16, y, "Play sound", function() return db.sound end, function(v) db.sound = v end)
    AddCheck(f, 200, y, "Show cooldown timer", function() return db.showCooldown end, function(v) db.showCooldown = v end)
    y = y - 26
    AddCheck(f, 16, y, "Show minimap button", function() return not db.minimap.hide end,
        function(v) db.minimap.hide = not v; UpdateMinimapButton() end)
    y = y - 30
    AddCycle(f, 20, y, "Flash:", function() return FLASH_STYLES end,
        function() return db.flash end, function(v) db.flash = v end)
    y = y - 38

    -- Only the types this character can use (e.g. Evocation for mages)
    for _, cat in ipairs(CATEGORIES) do
        if CatAvailable(cat) then
            local cs = db.cats[cat.key]
            local label = "|cffffd100" .. cat.label .. "|r"
            if cat.ranks and not KnownRank(cat) then
                label = label .. " |cff888888(not learned yet)|r"
            end
            AddCheck(f, 16, y, label,
                function() return cs.enabled end, function(v) cs.enabled = v end)
            y = y - 28
            if cat.items then
                AddCycle(f, 40, y, "Item:", function() return ItemOptions(cat) end,
                    function() return cs.item end, function(v) cs.item = v end)
                y = y - 26
                AddCycle(f, 40, y, "Alert at:", function() return MODES end,
                    function() return cs.mode end, function(v) cs.mode = v end)
                y = y - 26
            else
                local info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                info:SetPoint("TOPLEFT", f, "TOPLEFT", 42, y - 2)
                info:SetWidth(320)
                info:SetJustifyH("LEFT")
                info:SetText(cat.info)
                y = y - 22
            end
            if cat.key == "rune" then
                AddCheck(f, 36, y, "Only when health is above 1000 (max cost)",
                    function() return cs.hpCheck end, function(v) cs.hpCheck = v end)
                y = y - 26
            elseif cat.hpMinPct then
                AddCheck(f, 36, y, string.format("Only when health is above %d%%", cat.hpMinPct * 100),
                    function() return cs.hpCheck end, function(v) cs.hpCheck = v end)
                y = y - 26
            end
            y = y - 12
        end
    end

    local test = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    test:SetSize(110, 24)
    test:SetPoint("TOPLEFT", f, "TOPLEFT", 16, y)
    test:SetText("Test alert")
    test:SetScript("OnClick", function()
        if unlocked then SetUnlocked(false) end
        StartTest()
    end)

    local move = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    move:SetSize(130, 24)
    move:SetPoint("LEFT", test, "RIGHT", 8, 0)
    move:SetScript("OnClick", function() SetUnlocked(not unlocked) end)
    move.Refresh = function(self) self:SetText(unlocked and "Lock position" or "Move alert") end
    table.insert(refreshers, move)

    f:SetSize(400, -y + 40)
    f:SetScript("OnShow", RefreshConfig)
    f:Hide()
    return f
end

function ToggleConfig() -- assigns the local declared above the minimap button
    config = config or BuildConfig()
    if config:IsShown() then config:Hide() else config:Show() end
end

------------------------------------------------------------------------
-- Saved settings
------------------------------------------------------------------------

local function LoadSettings()
    MajorManaAlertDB = MajorManaAlertDB or {}
    db = MajorManaAlertDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end
    db.minimap = db.minimap or {}
    if db.minimap.angle == nil then db.minimap.angle = 225 end
    db.cats = db.cats or {}
    for _, cat in ipairs(CATEGORIES) do
        local cs = db.cats[cat.key] or {}
        if cs.enabled == nil then cs.enabled = true end
        if cs.item == nil then cs.item = "auto" end
        -- version 1.0 had a single "mode" setting for Major Mana Potions
        if cs.mode == nil then cs.mode = (cat.key == "potion" and db.mode) or "max" end
        if cs.hpCheck == nil then cs.hpCheck = true end
        db.cats[cat.key] = cs
    end
    db.mode = nil

    -- Fresh diagnostics each session; saved to disk on logout or /reload
    local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    db.diag = {
        version = meta and meta(ADDON_NAME, "Version") or "?",
        started = date("%Y-%m-%d %H:%M:%S"),
        curveApi = CAN_CURVE,
    }
    diag = db.diag
end

------------------------------------------------------------------------
-- Events and timer
------------------------------------------------------------------------

local driver = CreateFrame("Frame")
driver:RegisterEvent("ADDON_LOADED")
driver:RegisterEvent("BAG_UPDATE")
driver:RegisterEvent("PLAYER_ENTERING_WORLD")
if driver.RegisterUnitEvent then
    driver:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
else
    driver:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
end

driver:SetScript("OnEvent", function(self, event, arg1, arg2, arg3)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            LoadSettings()
            RestorePosition()
            UpdateMinimapButton()
        end
        return
    end
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        -- Remember when you cast a mana cooldown, in case its cooldown is hidden
        local spellID = arg3
        if arg1 == "player" and spellID and not IsSecret(spellID) and CAT_BY_SPELL[spellID] then
            usedAt[CAT_BY_SPELL[spellID].key] = GetTime()
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" and db then UpdateMinimapButton() end
    bagsDirty = true
    if config and config:IsShown() then RefreshConfig() end
end)

local acc = 0
local errorShown = false
driver:SetScript("OnUpdate", function(self, elapsed)
    if not db then return end
    acc = acc + elapsed
    if acc < 0.1 then return end
    acc = 0
    local ok, err = pcall(Update)
    if not ok then
        DiagError(err)
        if not errorShown then
            errorShown = true
            Print("|cffff4444error (shown once):|r " .. tostring(err))
        end
    end
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------

SLASH_MAJORMANAALERT1 = "/mma"
SLASH_MAJORMANAALERT2 = "/majormana"
SlashCmdList["MAJORMANAALERT"] = function(msg)
    if not db then return end
    local cmd = strlower(strtrim(msg or ""))
    if cmd == "" or cmd == "config" then
        ToggleConfig()
    elseif cmd == "on" then
        db.enabled = true
        Print("enabled")
    elseif cmd == "off" then
        db.enabled = false
        Print("disabled")
    elseif cmd == "unlock" then
        SetUnlocked(true)
    elseif cmd == "lock" then
        SetUnlocked(false)
    elseif cmd == "test" then
        StartTest()
    elseif cmd == "status" then
        ShowStatus()
    elseif cmd == "minimap" then
        db.minimap.hide = not db.minimap.hide
        UpdateMinimapButton()
        if config and config:IsShown() then RefreshConfig() end
        Print("minimap button " .. (db.minimap.hide and "hidden" or "shown"))
    else
        Print("/mma - open settings")
        Print("/mma on | off | test | unlock | lock | minimap | status")
    end
end
