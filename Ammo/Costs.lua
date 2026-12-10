--------------------------------------------------------------------------
-- AmmoSmart: Ammo/Costs.lua
-- Ammo cost tracking: learns ammo prices at vendors (or uses a price you
-- type in), counts the ammo you shoot, and reports the cost in chat after
-- boss fights and when you leave a dungeon or raid.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local L = ns.L
local Chat = ns.Chat
local SafeCall = ns.SafeCall
local ItemInfoFull = ns.ItemInfoFull
local Profiles = ns.Profiles
local GetPickerKind = ns.GetPickerKind
local GetItemDisplayName = ns.GetItemDisplayName
local FormatMoneyColored = ns.FormatMoneyColored

local Costs = {}

-- Bag updates for the last shots of a fight can arrive just after combat
-- ends; drops in the ammo count this soon after combat still count as used.
local AFTER_COMBAT_GRACE = 5

-- Manual prices are entered per 200, the size vendors sell arrows and
-- bullets in.
Costs.MANUAL_PRICE_PER = 200

-- ---------------------------------------------------------------------
-- Prices (account-wide: AmmoSmartDB.ammoPrices[itemID])
--   vendor  copper per single item, learned when a vendor sells it
--   manual  copper per MANUAL_PRICE_PER, typed in on the Boss Ammo tab
-- ---------------------------------------------------------------------
local function PriceStore()
    if not AmmoSmartDB then return {} end -- settings not loaded yet
    if type(AmmoSmartDB.ammoPrices) ~= "table" then AmmoSmartDB.ammoPrices = {} end
    return AmmoSmartDB.ammoPrices
end

-- Copper for one item, and where that price came from ("manual",
-- "vendor" or "estimate"); nil when no price is known. The estimate is
-- the vendor sell price x4, which is what vendors usually charge.
function Costs.GetUnitPrice(itemID)
    local p = itemID and PriceStore()[itemID]
    if p and tonumber(p.manual) then return p.manual / Costs.MANUAL_PRICE_PER, "manual" end
    if p and tonumber(p.vendor) then return p.vendor, "vendor" end
    local sell = itemID and tonumber((select(11, ItemInfoFull(itemID))))
    if sell and sell > 0 then return sell * 4, "estimate" end
    return nil
end

function Costs.GetVendorPrice(itemID)
    local p = itemID and PriceStore()[itemID]
    return p and tonumber(p.vendor) or nil
end

function Costs.GetManualPrice(itemID)
    local p = itemID and PriceStore()[itemID]
    return p and tonumber(p.manual) or nil
end

-- copper per MANUAL_PRICE_PER, or nil/0 to go back to the vendor price.
function Costs.SetManualPrice(itemID, copper)
    if not itemID then return end
    local store = PriceStore()
    store[itemID] = store[itemID] or {}
    copper = tonumber(copper)
    store[itemID].manual = (copper and copper > 0) and math.floor(copper) or nil
    if next(store[itemID]) == nil then store[itemID] = nil end
end

function Costs.GetPricedItemIDs()
    local ids = {}
    for itemID in pairs(PriceStore()) do ids[#ids + 1] = itemID end
    return ids
end

-- Records the price of every arrow, bullet and Thrown weapon this vendor
-- sells (reputation discounts included). Returns false while the vendor's
-- item list is still loading.
function Costs.LearnVendorPrices()
    local n = tonumber(SafeCall(GetMerchantNumItems)) or 0
    if n == 0 then return false end
    local store = PriceStore()
    for i = 1, n do
        local itemID = SafeCall(GetMerchantItemID, i)
        if itemID and GetPickerKind(itemID) then
            local _, _, price, quantity = SafeCall(GetMerchantItemInfo, i)
            price, quantity = tonumber(price), tonumber(quantity)
            if price and price > 0 and quantity and quantity > 0 then
                store[itemID] = store[itemID] or {}
                store[itemID].vendor = price / quantity
            end
        end
    end
    return true
end

-- Retries for a couple of seconds while the vendor's items load.
local learnFrame = CreateFrame("Frame")
learnFrame:Hide()
learnFrame:SetScript("OnUpdate", function(self, elapsed)
    self.t = self.t - elapsed
    if self.t > 0 then return end
    self.tries = self.tries + 1
    if not ns.merchantOpen or Costs.LearnVendorPrices() or self.tries >= 8 then
        self:Hide()
    else
        self.t = 0.25
    end
end)

function Costs.OnMerchantShow()
    learnFrame.t, learnFrame.tries = 0.2, 0
    learnFrame:Show()
end

-- ---------------------------------------------------------------------
-- Tallies: { used = { [itemID] = count }, cost = copper, unpriced = count }
-- The session tally (and the current instance's) is saved per character
-- in AmmoSmartDB.sessions, so a /reload doesn't lose it; a new login
-- starts a new session.
-- ---------------------------------------------------------------------
local function NewTally()
    return { used = {}, cost = 0, unpriced = 0 }
end

local function AddTo(tally, itemID, count, cost)
    tally.used[itemID] = (tally.used[itemID] or 0) + count
    if cost then
        tally.cost = tally.cost + cost
    else
        tally.unpriced = tally.unpriced + count
    end
end

local function Session()
    if type(AmmoSmartDB.sessions) ~= "table" then AmmoSmartDB.sessions = {} end
    local key = Profiles.characterKey or "?"
    local s = AmmoSmartDB.sessions[key]
    if type(s) ~= "table" or type(s.used) ~= "table" then
        s = NewTally()
        AmmoSmartDB.sessions[key] = s
    end
    return s
end
Costs.Session = Session

function Costs.ResetSession()
    if type(AmmoSmartDB.sessions) == "table" then
        AmmoSmartDB.sessions[Profiles.characterKey or "?"] = nil
    end
end

local function TotalCount(tally)
    local n = 0
    for _, count in pairs(tally.used) do n = n + count end
    return n
end
Costs.TotalCount = TotalCount

local function FormatCount(n)
    local s = tostring(math.floor(n))
    local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (formatted:gsub("^,", ""))
end
Costs.FormatCount = FormatCount

-- "9g 36s", "9g 36s + 40 with no known price", or "no known price".
local function DescribeMoney(tally)
    if tally.unpriced > 0 and tally.cost <= 0 then return L.COST_NO_PRICE end
    local money = FormatMoneyColored(tally.cost)
    if tally.unpriced > 0 then return string.format(L.COST_UNPRICED, money, FormatCount(tally.unpriced)) end
    return money
end

-- With names: "312 Jagged Arrow, 40 Razor Arrow (9g 36s)".
-- Without:    "2,140 ammo (64g 20s)".
function Costs.Describe(tally, withNames)
    local what
    if withNames then
        local parts = {}
        for itemID, count in pairs(tally.used) do
            parts[#parts + 1] = { count = count, text = FormatCount(count) .. " " .. GetItemDisplayName(itemID) }
        end
        table.sort(parts, function(a, b) return a.count > b.count end)
        local texts = {}
        for i, part in ipairs(parts) do texts[i] = part.text end
        what = table.concat(texts, ", ")
    else
        what = string.format(L.COST_AMMO_COUNT, FormatCount(TotalCount(tally)))
    end
    return what .. " (" .. DescribeMoney(tally) .. ")"
end

-- ---------------------------------------------------------------------
-- Where you are, and whether a unit is a boss
-- ---------------------------------------------------------------------
function Costs.InGroupInstance()
    local inInstance, kind = SafeCall(IsInInstance)
    return (inInstance and (kind == "party" or kind == "raid")) and true or false
end

local function CurrentInstanceName()
    if not Costs.InGroupInstance() then return nil end
    local name = SafeCall(GetInstanceInfo)
    return name or "?"
end

-- Bosses flagged as such (dungeon/raid bosses, and open-world bosses like
-- Azuregos or Kazzak) count anywhere. A skull-level ("??") enemy only
-- counts inside a dungeon or raid; in the open world that's just any mob
-- far above your level.
function Costs.IsBossUnit(unit)
    if not SafeCall(UnitExists, unit) or SafeCall(UnitIsPlayer, unit) then return false end
    if UnitIsBossMob and SafeCall(UnitIsBossMob, unit) then return true end
    if SafeCall(UnitClassification, unit) == "worldboss" then return true end
    return Costs.InGroupInstance() and SafeCall(UnitLevel, unit) == -1
end

-- ---------------------------------------------------------------------
-- Counting ammo used
-- UpdateAmmoDisplay (Display/Icon.lua) reports the equipped ammo and its
-- count on every refresh. A drop in that count during combat (or just
-- after) is ammo shot; drops at other times (selling, mailing, moving it
-- to the bank) are ignored.
-- ---------------------------------------------------------------------
local lastItemID, lastCount
local combatEndedAt = -1000
local fight -- tally for the fight in progress (plus .boss), or nil

local function InCombatOrJustAfter()
    if SafeCall(UnitAffectingCombat, "player") or SafeCall(InCombatLockdown) then return true end
    return (GetTime() - combatEndedAt) <= AFTER_COMBAT_GRACE
end

function Costs.AddUsed(itemID, count)
    if not (itemID and count and count > 0 and AmmoSmartDB) then return end
    local unit = Costs.GetUnitPrice(itemID)
    local cost = unit and count * unit or nil
    local s = Session()
    AddTo(s, itemID, count, cost)
    if fight then AddTo(fight, itemID, count, cost) end
    if Costs.InGroupInstance() then
        if type(s.instance) ~= "table" or type(s.instance.used) ~= "table" then s.instance = NewTally() end
        AddTo(s.instance, itemID, count, cost)
    end
end

function Costs.OnAmmoCount(itemID, count)
    if not AmmoSmartDB then return end
    count = tonumber(count) or 0
    if lastItemID and lastCount and not ns.merchantOpen and InCombatOrJustAfter() then
        if itemID == lastItemID and count < lastCount then
            Costs.AddUsed(itemID, lastCount - count)
        elseif itemID == nil and lastCount > 0 then
            -- Shot the last of it: the ammo slot empties.
            Costs.AddUsed(lastItemID, lastCount)
        end
    end
    lastItemID, lastCount = itemID, count
end

-- ---------------------------------------------------------------------
-- Fights and chat reports
-- ---------------------------------------------------------------------
local function ReportFight(finished)
    fight = nil
    local db = ns.profile
    if not (finished and finished.boss and db and db.costChat) then return end
    if TotalCount(finished) <= 0 then return end
    Chat(string.format(L.MSG_COST_FIGHT, Costs.Describe(finished, true), Costs.Describe(Session(), false)))
end

-- Reports the fight a few seconds after combat ends, once the last
-- shots have been counted.
local reportFrame = CreateFrame("Frame")
reportFrame:Hide()
reportFrame:SetScript("OnUpdate", function(self, elapsed)
    self.t = self.t - elapsed
    if self.t > 0 then return end
    self:Hide()
    ReportFight(self.fight)
    self.fight = nil
end)

local function FlushPendingReport()
    if reportFrame:IsShown() then
        reportFrame:Hide()
        ReportFight(reportFrame.fight)
        reportFrame.fight = nil
    end
end

function Costs.OnCombatStart()
    FlushPendingReport()
    fight = NewTally()
    fight.boss = Costs.IsBossUnit("target") or SafeCall(UnitExists, "boss1") or false
end

-- Boss seen during the fight (boss targeted, or an encounter started).
function Costs.MarkBossFight()
    if fight then fight.boss = true end
end

function Costs.OnTargetChanged()
    if fight and Costs.IsBossUnit("target") then fight.boss = true end
end

function Costs.OnCombatEnd()
    combatEndedAt = GetTime()
    if not fight then return end
    reportFrame.fight = fight
    reportFrame.t = AFTER_COMBAT_GRACE + 0.5
    reportFrame:Show()
end

-- Leaving a dungeon or raid (or zoning into a different one): report
-- what was used there.
function Costs.OnZoneChanged()
    if not AmmoSmartDB then return end
    local s = Session()
    local here = CurrentInstanceName()
    if s.instanceName and s.instanceName ~= here then
        local db = ns.profile
        local tally = s.instance
        if db and db.costChat and type(tally) == "table" and type(tally.used) == "table" and TotalCount(tally) > 0 then
            Chat(string.format(L.MSG_COST_INSTANCE, s.instanceName, Costs.Describe(tally, false), Costs.Describe(s, false)))
        end
        s.instance = nil
        s.instanceName = nil
    end
    if here and s.instanceName ~= here then
        s.instanceName = here
        s.instance = NewTally()
    end
end

-- A fresh login starts a new session; a /reload keeps the current one.
function Costs.OnEnteringWorld(isInitialLogin)
    if isInitialLogin then Costs.ResetSession() end
    Costs.OnZoneChanged()
end

-- Shared with later files.
ns.Costs = Costs
