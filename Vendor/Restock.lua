--------------------------------------------------------------------------
-- AmmoSmart: Vendor/Restock.lua
-- Auto-restock of arrows, bullets and (Classic clients) Thrown weapons
-- at vendors.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local Chat = ns.Chat
local L = ns.L
local SafeCall = ns.SafeCall
local ItemInfoFull = ns.ItemInfoFull
local ItemInfoInstant = ns.ItemInfoInstant
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local GetRangedWeaponType = ns.GetRangedWeaponType
local IsThrownWeaponEquipped = ns.IsThrownWeaponEquipped
local ExtractItemID = ns.ExtractItemID
local GetAmmoSlot = ns.GetAmmoSlot
local GetItemDisplayName = ns.GetItemDisplayName
local GetPickerKind = ns.GetPickerKind

-- ---------------------------------------------------------------------
-- Auto-restock
-- When a vendor window opens and auto-restock is on, buy Arrows (Bow,
-- Crossbow) or Bullets (Gun) for the equipped ranged weapon. On the
-- Classic clients, Thrown weapons have their own restock option (a number
-- of stacks); on WoW: Forever they are never bought.
--   * "Fill empty slots" on:  one vendor stack per stack that fits in the
--     empty slots of your Quiver (arrows) or Ammo Pouch (bullets).
--   * "Fill empty slots" off: the amount typed in the options (a multiple
--     of 200, the vendor stack size).
-- Purchases never go over the spending limit (0 = no limit) or the
-- money you have. With ammo equipped, only that same ammo is bought; with
-- none equipped, the highest-level ammo of the right type you can use.
-- ---------------------------------------------------------------------

local RESTOCK_STACK = 200          -- vendor stack size for arrows/bullets
local RESTOCK_MAX_AMOUNT = 10000
local BAG_FAMILY_QUIVER = 1        -- container family bit for quivers (arrows)
local BAG_FAMILY_AMMO_POUCH = 2    -- container family bit for ammo pouches (bullets)
local BUY_INTERVAL = 0.25          -- seconds between purchases, so none are dropped

local function RoundRestockAmount(value)
    value = tonumber(value) or 0
    local amount = math.floor((value + RESTOCK_STACK / 2) / RESTOCK_STACK) * RESTOCK_STACK
    if amount < RESTOCK_STACK then amount = RESTOCK_STACK end
    if amount > RESTOCK_MAX_AMOUNT then amount = RESTOCK_MAX_AMOUNT end
    return amount
end

-- Money as text with the g, s and c letters in gold, silver and copper
-- colors (the game's own coin colors), so 2c and 2g are easy to tell apart.
-- Used for the repair popup and the chat messages.
local GOLD_LETTER = "|cffffd700g|r"
local SILVER_LETTER = "|cffc7c7cfs|r"
local COPPER_LETTER = "|cffeda55fc|r"

local function FormatMoneyColored(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then return g .. GOLD_LETTER .. " " .. s .. SILVER_LETTER .. " " .. c .. COPPER_LETTER end
    if s > 0 then return s .. SILVER_LETTER .. " " .. c .. COPPER_LETTER end
    return c .. COPPER_LETTER
end

local QUIVER_CLASS_ID = 11
local QUIVER_FAMILY_BY_SUBCLASS = { [2] = BAG_FAMILY_QUIVER, [3] = BAG_FAMILY_AMMO_POUCH }

local function HasFamilyBit(family, familyBit)
    family = tonumber(family) or 0
    if bit and bit.band then return bit.band(family, familyBit) ~= 0 end
    return family % (familyBit * 2) >= familyBit
end

-- Some clients report a quiver/ammo pouch as an ordinary bag (family 0),
-- so also look at the bag item itself: item class 11 (Quiver) with
-- subclass 2 (Quiver) or 3 (Ammo Pouch).
local function GetBagItemFamily(bag)
    local invID
    if C_Container and C_Container.ContainerIDToInventoryID then
        invID = SafeCall(C_Container.ContainerIDToInventoryID, bag)
    end
    if not invID and ContainerIDToInventoryID then
        invID = SafeCall(ContainerIDToInventoryID, bag)
    end
    if not invID then return 0 end
    local bagItemID = SafeCall(GetInventoryItemID, "player", invID)
    if not bagItemID then return 0 end
    local _, _, _, _, _, classID, subclassID = ItemInfoInstant(bagItemID)
    if classID == QUIVER_CLASS_ID and QUIVER_FAMILY_BY_SUBCLASS[subclassID] then
        return QUIVER_FAMILY_BY_SUBCLASS[subclassID]
    end
    if GetItemFamily then
        return tonumber(SafeCall(GetItemFamily, bagItemID)) or 0
    end
    return 0
end

-- Free slots in bags 0-4: those in quivers/ammo pouches of the given
-- family, and those in ordinary bags.
local function CountFreeBagSlots(familyBit)
    local inFamily, general = 0, 0
    for bag = 0, 4 do
        local free, family
        if C_Container and C_Container.GetContainerNumFreeSlots then
            free, family = SafeCall(C_Container.GetContainerNumFreeSlots, bag)
        end
        if free == nil and GetContainerNumFreeSlots then
            free, family = SafeCall(GetContainerNumFreeSlots, bag)
        end
        free = tonumber(free) or 0
        family = tonumber(family) or 0
        if family == 0 and bag > 0 then family = GetBagItemFamily(bag) end
        if family == 0 then
            general = general + free
        elseif HasFamilyBit(family, familyBit) then
            inFamily = inFamily + free
        end
    end
    return inFamily, general
end

-- Vendor item info. Newer clients replaced GetMerchantItemInfo with
-- C_MerchantFrame.GetItemInfo (returns a table), so try both.
-- Returns name, price, stack size, number available (-1 = unlimited).
local function MerchantItemInfo(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = SafeCall(C_MerchantFrame.GetItemInfo, i)
        if type(info) == "table" then
            return info.name, info.price, info.stackCount, info.numAvailable
        end
    end
    if GetMerchantItemInfo then
        local name, _, price, quantity, numAvailable = SafeCall(GetMerchantItemInfo, i)
        return name, price, quantity, numAvailable
    end
end

local function MerchantItemID(i)
    if GetMerchantItemID then
        local id = SafeCall(GetMerchantItemID, i)
        if id then return id, nil end
    end
    local link = GetMerchantItemLink and SafeCall(GetMerchantItemLink, i)
    return ExtractItemID(link), link
end

-- Required level of an item (nil if the client hasn't loaded it yet).
local function ItemRequiredLevel(itemID)
    local minLevel = select(5, ItemInfoFull(itemID))
    return tonumber(minLevel)
end

-- Finds the vendor item to buy (kind "ARROW", "BULLET" or "THROWN"):
--   * the item you have equipped (equippedID), if this vendor sells it;
--   * with nothing equipped, the highest-level item of that kind that
--     you are high enough level to use.
-- Returns the entry, or nil plus a reason ("NOT_SOLD", "NONE", "LOADING").
local function FindRestockItem(kind, equippedID)
    local numItems = tonumber(SafeCall(GetMerchantNumItems)) or 0
    if numItems == 0 then return nil, "LOADING" end

    if equippedID and GetPickerKind(equippedID) ~= kind then equippedID = nil end -- wrong kind for this weapon

    local playerLevel = tonumber(SafeCall(UnitLevel, "player")) or 0
    local best, bestLevel, bestPrice
    local missingInfo = false
    for i = 1, numItems do
        local itemID, link = MerchantItemID(i)
        if not itemID then
            missingInfo = true
        elseif GetPickerKind(itemID) == kind then
            local name, price, quantity, numAvailable = MerchantItemInfo(i)
            price = tonumber(price)
            numAvailable = tonumber(numAvailable) or -1
            if not price then
                missingInfo = true
            elseif numAvailable ~= 0 then
                local entry = {
                    index = i, itemID = itemID, price = price,
                    name = name or GetItemDisplayName(itemID, link),
                    batch = tonumber(quantity) or RESTOCK_STACK,
                    available = numAvailable,
                }
                if equippedID then
                    if itemID == equippedID then return entry end
                else
                    local reqLevel = ItemRequiredLevel(itemID)
                    if reqLevel == nil then missingInfo = true end
                    local level = reqLevel or 0
                    if level <= playerLevel then
                        if not bestLevel or level > bestLevel
                            or (level == bestLevel and price > bestPrice) then
                            best, bestLevel, bestPrice = entry, level, price
                        end
                    end
                end
            end
        end
    end
    if missingInfo then return nil, "LOADING" end
    if equippedID then return nil, "NOT_SOLD", equippedID end
    if best then return best end
    return nil, "NONE"
end

local function GetRangedSlotID()
    return SafeCall(GetInventorySlotInfo, "RangedSlot") or 18
end

-- Purchases run one at a time (BUY_INTERVAL apart) from this queue. It
-- counts single items, so it handles both vendor bundles (arrows/bullets
-- come 200 per purchase) and items sold one each but bought several at a
-- time (Thrown weapons, bought a stack per purchase).
--   remaining   items still to buy
--   perBuy      items per purchase
--   useQuantity pass the count to BuyMerchantItem (items sold one each)
--   price/batch vendor price and how many items that price buys
local restockQueue = { remaining = 0 }
ns.merchantOpen = false
local restockFrame = CreateFrame("Frame")
restockFrame:Hide()

local function FinishRestock()
    restockFrame:Hide()
    local q = restockQueue
    if q.bought and q.bought > 0 then
        Chat(string.format(L.MSG_RESTOCK_BOUGHT, q.bought, q.name, FormatMoneyColored(q.spent)))
        if q.limited then Chat(L.MSG_RESTOCK_LIMIT) end
    end
    q.remaining = 0
end

local function PurchaseCost(q, count)
    if q.useQuantity then return math.ceil(count * q.price / q.batch - 0.0001) end
    return q.price
end

restockFrame:SetScript("OnUpdate", function(self, elapsed)
    local q = restockQueue
    q.wait = (q.wait or 0) - elapsed
    if q.wait > 0 then return end
    q.wait = BUY_INTERVAL
    if not ns.merchantOpen or q.remaining <= 0 then
        FinishRestock()
        return
    end
    local count = math.min(q.perBuy, q.remaining)
    local cost = PurchaseCost(q, count)
    if (tonumber(SafeCall(GetMoney)) or 0) < cost then
        FinishRestock()
        return
    end
    if q.useQuantity then
        SafeCall(BuyMerchantItem, q.index, count)
    else
        SafeCall(BuyMerchantItem, q.index)
    end
    q.remaining = q.remaining - count
    q.bought = q.bought + count
    q.spent = q.spent + cost
end)

local function StartRestockQueue(item, count, perBuy, useQuantity, batch, limited)
    restockQueue.index = item.index
    restockQueue.name = item.name
    restockQueue.price = item.price
    restockQueue.batch = batch
    restockQueue.perBuy = perBuy
    restockQueue.useQuantity = useQuantity
    restockQueue.remaining = count
    restockQueue.bought = 0
    restockQueue.spent = 0
    restockQueue.limited = limited
    restockQueue.wait = 0
    restockFrame:Show()
end

-- Money available for this visit: what you have, capped by the spending
-- limit (0 = no limit). Second return is true when the limit is the cap.
local function RestockBudget()
    local db = ns.profile
    local budget = tonumber(SafeCall(GetMoney)) or 0
    local limit = tonumber(db.restockLimit) or 0
    if limit > 0 and limit < budget then return limit, true end
    return budget, false
end

-- Shared "couldn't find it" handling. Returns true when finished, false
-- to retry because the vendor's items are still loading.
local function HandleRestockItemMissing(reason, equippedID, slotID, lastTry)
    if reason == "LOADING" and not lastTry then return false end
    if reason == "NOT_SOLD" then
        local link = slotID and SafeCall(GetInventoryItemLink, "player", slotID)
        Chat(string.format(L.MSG_RESTOCK_NOT_SOLD, GetItemDisplayName(equippedID, link)))
    end
    return true -- vendor doesn't sell it (e.g. not an ammo vendor)
end

-- Arrows (Bow, Crossbow) or Bullets (Gun).
local function RunAmmoRestock(kind, familyBit, lastTry)
    local db = ns.profile
    local ammoSlot = GetAmmoSlot()
    local equippedID = ammoSlot and SafeCall(GetInventoryItemID, "player", ammoSlot)

    local item, reason, notSoldID = FindRestockItem(kind, equippedID)
    if not item then return HandleRestockItemMissing(reason, notSoldID, ammoSlot, lastTry) end

    local batch = item.batch > 0 and item.batch or RESTOCK_STACK
    local slotCapacity = tonumber((select(8, ItemInfoFull(item.itemID)))) or batch
    local stacksPerSlot = math.max(1, math.floor(slotCapacity / batch))
    local freeAmmoBag, freeGeneral = CountFreeBagSlots(familyBit)

    local wanted
    if db.restockFillEmpty then
        wanted = freeAmmoBag * stacksPerSlot
        if wanted <= 0 then
            Chat(L.MSG_RESTOCK_NO_EMPTY)
            return true
        end
    else
        wanted = math.floor(RoundRestockAmount(db.restockAmount) / batch)
        local room = (freeAmmoBag + freeGeneral) * stacksPerSlot
        if wanted > room then wanted = room end
    end
    if item.available > 0 and wanted > item.available then wanted = item.available end
    if wanted <= 0 then return true end

    local budget, limited = RestockBudget()
    local affordable = item.price > 0 and math.floor(budget / item.price) or wanted
    local count = wanted
    if affordable < count then
        count = affordable
    else
        limited = false -- the limit didn't actually stop anything
    end
    if count <= 0 then
        Chat(string.format(L.MSG_RESTOCK_CANT_AFFORD, item.name))
        return true
    end

    StartRestockQueue(item, count * batch, batch, false, batch, limited)
    return true
end

-- Thrown weapons (Classic clients, where they are stacks): the chosen
-- number of stacks of the equipped Thrown weapon. With the Ranged slot
-- empty (e.g. the last stack ran out), the highest-level Thrown weapon you
-- can use. Nothing is bought while a bow, crossbow or gun is equipped.
local RESTOCK_THROWN_MAX_STACKS = 10

local function RunThrownRestock(lastTry)
    local db = ns.profile
    local rangedSlot = GetRangedSlotID()
    local equippedID = SafeCall(GetInventoryItemID, "player", rangedSlot)
    if equippedID and not IsThrownWeaponEquipped() then return true end

    local item, reason, notSoldID = FindRestockItem("THROWN", equippedID)
    if not item then return HandleRestockItemMissing(reason, notSoldID, rangedSlot, lastTry) end

    local stackSize = tonumber((select(8, ItemInfoFull(item.itemID))))
    if not stackSize then
        if not lastTry then return false end -- item details still loading
        return true
    end
    if stackSize < 1 then stackSize = 1 end

    local stacks = math.floor(tonumber(db.restockThrownStacks) or 1)
    if stacks < 1 then stacks = 1 end
    if stacks > RESTOCK_THROWN_MAX_STACKS then stacks = RESTOCK_THROWN_MAX_STACKS end

    local _, freeGeneral = CountFreeBagSlots(BAG_FAMILY_QUIVER)
    if freeGeneral <= 0 then
        Chat(string.format(L.MSG_RESTOCK_NO_ROOM, item.name))
        return true
    end
    if stacks > freeGeneral then stacks = freeGeneral end
    local wanted = stacks * stackSize

    local batch = item.batch > 0 and item.batch or 1
    local budget, limited = RestockBudget()
    local count, perBuy, useQuantity
    if batch > 1 then
        -- Sold in bundles: whole bundles only, like arrows/bullets.
        local purchases = math.max(1, math.floor(wanted / batch))
        if item.available > 0 and purchases > item.available then purchases = item.available end
        local affordable = item.price > 0 and math.floor(budget / item.price) or purchases
        if affordable < purchases then purchases = affordable else limited = false end
        count, perBuy, useQuantity = purchases * batch, batch, false
    else
        -- Sold one each: buy up to a stack per purchase.
        count = wanted
        if item.available > 0 and count > item.available then count = item.available end
        local affordable = item.price > 0 and math.floor(budget / item.price) or count
        if affordable < count then count = affordable else limited = false end
        perBuy = tonumber(SafeCall(GetMerchantItemMaxStack, item.index)) or stackSize
        if perBuy < 1 then perBuy = 1 end
        if perBuy > stackSize then perBuy = stackSize end
        useQuantity = true
    end
    if count <= 0 then
        Chat(string.format(L.MSG_RESTOCK_CANT_AFFORD, item.name))
        return true
    end

    StartRestockQueue(item, count, perBuy, useQuantity, batch, limited)
    return true
end

-- Returns true when finished (bought, or nothing to do), false to retry
-- because the vendor's item data hasn't loaded yet.
local function RunAutoRestock(lastTry)
    local db = ns.profile
    if not db or not ns.merchantOpen then return true end
    if restockQueue.remaining > 0 then return true end

    local weaponType = GetRangedWeaponType()
    if weaponType == "BOW" or weaponType == "CROSSBOW" then
        if not db.restockEnabled then return true end
        return RunAmmoRestock("ARROW", BAG_FAMILY_QUIVER, lastTry)
    elseif weaponType == "GUN" then
        if not db.restockEnabled then return true end
        return RunAmmoRestock("BULLET", BAG_FAMILY_AMMO_POUCH, lastTry)
    end

    if THROWN_USES_STACK_COUNT and db.restockThrownEnabled then
        return RunThrownRestock(lastTry)
    end
    return true
end

-- The vendor's item list (and item details) can still be loading when the
-- window opens, so check a moment later and retry for a few seconds.
local RESTOCK_RETRY_DELAY = 0.5
local RESTOCK_MAX_TRIES = 8
local restockDelayFrame = CreateFrame("Frame")
restockDelayFrame:Hide()
restockDelayFrame:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) - elapsed
    if self.t > 0 then return end
    self.tries = (self.tries or 0) + 1
    local done = RunAutoRestock(self.tries >= RESTOCK_MAX_TRIES)
    if done then
        self:Hide()
    else
        self.t = RESTOCK_RETRY_DELAY
    end
end)

-- Shared with later files.
ns.FinishRestock = FinishRestock
ns.FormatMoneyColored = FormatMoneyColored
ns.GetRangedSlotID = GetRangedSlotID
ns.RESTOCK_THROWN_MAX_STACKS = RESTOCK_THROWN_MAX_STACKS
ns.restockDelayFrame = restockDelayFrame
ns.restockQueue = restockQueue
ns.RoundRestockAmount = RoundRestockAmount
