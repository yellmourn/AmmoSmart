--------------------------------------------------------------------------
-- AmmoSmart: Vendor/ThrownRepair.lua
-- WoW: Forever: offer to repair the Thrown weapon at repair vendors, and
-- the vendor open/close handling shared with restocking.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local Chat = ns.Chat
local L = ns.L
local SafeCall = ns.SafeCall
local CLIENT = ns.CLIENT
local CLIENT_FOREVER = ns.CLIENT_FOREVER
local IsThrownWeaponEquipped = ns.IsThrownWeaponEquipped
local scanTooltip = ns.scanTooltip
local FinishRestock = ns.FinishRestock
local FormatMoneyColored = ns.FormatMoneyColored
local GetRangedSlotID = ns.GetRangedSlotID
local restockDelayFrame = ns.restockDelayFrame
local restockQueue = ns.restockQueue

-- ---------------------------------------------------------------------
-- Thrown weapon repair
-- With the option on, opening a vendor that can repair while the equipped
-- Thrown weapon is damaged asks once whether to repair just that weapon
-- (the Ranged slot). "No" (or Escape) leaves it alone, and the question
-- isn't asked again until the vendor window is closed and opened again.
-- WoW: Forever only: on the Classic clients Thrown weapons are stacks and
-- are restocked instead (see RunThrownRestock).
-- ---------------------------------------------------------------------

local REPAIR_POPUP = "AMMOSMART_REPAIR_THROWN"
local thrownRepairAsked = false -- already asked during this vendor visit

-- Returns current, maximum durability when a Thrown weapon is equipped and
-- damaged; nil otherwise.
local function GetDamagedThrownDurability()
    if not IsThrownWeaponEquipped() then return nil end
    local current, maximum = SafeCall(GetInventoryItemDurability, GetRangedSlotID())
    current, maximum = tonumber(current), tonumber(maximum)
    if not current or not maximum or maximum <= 0 or current >= maximum then return nil end
    return math.floor(current + 0.5), math.floor(maximum + 0.5)
end

-- Repair cost of one item (equipped slot, or bag + slot). Newer clients
-- give it in C_TooltipInfo data (repairCost); older ones return it from
-- the tooltip Set call. This can be the full price, before any reputation
-- discount, so it is only used to find the Thrown weapon's share.
-- Returns 0 when there is nothing to repair or the cost can't be read.
local function ItemRepairCost(bagOrUnit, slot)
    local isBag = type(bagOrUnit) == "number"
    if C_TooltipInfo then
        local getter = isBag and C_TooltipInfo.GetBagItem or C_TooltipInfo.GetInventoryItem
        local data = getter and SafeCall(getter, bagOrUnit, slot)
        if type(data) == "table" then
            local cost = tonumber(data.repairCost)
            if cost and cost > 0 then return cost end
        end
    end
    scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    local cost
    if isBag then
        local _, c = SafeCall(scanTooltip.SetBagItem, scanTooltip, bagOrUnit, slot)
        cost = c
    else
        local _, _, c = SafeCall(scanTooltip.SetInventoryItem, scanTooltip, bagOrUnit, slot)
        cost = c
    end
    scanTooltip:Hide()
    cost = tonumber(cost)
    if cost and cost > 0 then return cost end
    return 0
end

local function ContainerSlotCount(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        local n = SafeCall(C_Container.GetContainerNumSlots, bag)
        if n then return tonumber(n) or 0 end
    end
    if GetContainerNumSlots then return tonumber(SafeCall(GetContainerNumSlots, bag)) or 0 end
    return 0
end

local function IsDamaged(current, maximum)
    current, maximum = tonumber(current), tonumber(maximum)
    return current and maximum and maximum > 0 and current < maximum
end

-- True when nothing but the Thrown weapon needs repairing (equipped items
-- and bag items, the same items the vendor's Repair All covers).
local function ThrownIsOnlyDamagedItem()
    local rangedSlot = GetRangedSlotID()
    for slot = 1, 19 do
        if slot ~= rangedSlot and IsDamaged(SafeCall(GetInventoryItemDurability, slot)) then return false end
    end
    local bagDurability = (C_Container and C_Container.GetContainerItemDurability) or GetContainerItemDurability
    if not bagDurability then return false end
    for bag = 0, 4 do
        for slot = 1, ContainerSlotCount(bag) do
            if IsDamaged(SafeCall(bagDurability, bag, slot)) then return false end
        end
    end
    return true
end

-- What this vendor charges to repair the Thrown weapon, with its
-- reputation discount included. The vendor's Repair All total
-- (GetRepairAllCost) already has the discount, so:
--   * if the Thrown weapon is the only damaged item, that total is its
--     exact price;
--   * otherwise the total is split by each item's share of the item
--     repair prices (the discount is the same rate for every item).
-- nil if the cost can't be read. Until the vendor's total is available,
-- returns nil so the caller can try again; with lastTry it falls back to
-- the item's own repair price.
local function GetThrownRepairCost(lastTry)
    local vendorTotal = GetRepairAllCost and tonumber((SafeCall(GetRepairAllCost))) or 0
    if vendorTotal > 0 and ThrownIsOnlyDamagedItem() then return vendorTotal end

    local thrownBase = ItemRepairCost("player", GetRangedSlotID())
    if thrownBase <= 0 then return nil end
    if vendorTotal <= 0 then
        if lastTry or not GetRepairAllCost then return thrownBase end
        return nil
    end

    local baseTotal = 0
    for slot = 1, 19 do
        baseTotal = baseTotal + ItemRepairCost("player", slot)
    end
    for bag = 0, 4 do
        for slot = 1, ContainerSlotCount(bag) do
            baseTotal = baseTotal + ItemRepairCost(bag, slot)
        end
    end

    if baseTotal <= thrownBase then return vendorTotal end
    return math.max(1, math.floor(thrownBase * vendorTotal / baseTotal + 0.5))
end

local function RepairThrownWeapon()
    if not ns.merchantOpen or not SafeCall(CanMerchantRepair) then return end
    if not GetDamagedThrownDurability() then return end
    if not (ShowRepairCursor and PickupInventoryItem) then return end

    local cost = GetThrownRepairCost(true)
    if cost and cost > (tonumber(SafeCall(GetMoney)) or 0) then
        Chat(L.MSG_REPAIR_THROWN_CANT_AFFORD)
        return
    end

    -- Clicking an item while the repair cursor is active repairs only that
    -- item, the same as using the vendor's single-item repair button.
    local wasInRepairMode = InRepairMode and SafeCall(InRepairMode)
    if not wasInRepairMode then SafeCall(ShowRepairCursor) end
    if InRepairMode and not SafeCall(InRepairMode) then return end
    SafeCall(PickupInventoryItem, GetRangedSlotID())
    if not wasInRepairMode then SafeCall(HideRepairCursor) end
    -- Safety net: if the click picked the weapon up instead, put it back.
    if CursorHasItem and SafeCall(CursorHasItem) then
        SafeCall(ClearCursor)
        return
    end

    if cost then Chat(string.format(L.MSG_REPAIR_THROWN_DONE, FormatMoneyColored(cost))) end
end

local function EnsureRepairPopup()
    if not StaticPopupDialogs or StaticPopupDialogs[REPAIR_POPUP] then return end
    StaticPopupDialogs[REPAIR_POPUP] = {
        text = "%s",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() RepairThrownWeapon() end,
        timeout = 0,
        whileDead = false,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

local function HideRepairPopup()
    if StaticPopup_Hide then SafeCall(StaticPopup_Hide, REPAIR_POPUP) end
end

-- Returns false to retry when the repair cost isn't readable yet (the
-- vendor's repair data can still be loading as the window opens); with
-- lastTry it shows the question anyway.
local function MaybeAskThrownRepair(lastTry)
    local db = ns.profile
    if CLIENT ~= CLIENT_FOREVER then return end -- Thrown weapons only have durability there
    if not (db and db.thrownRepairEnabled) or thrownRepairAsked or not ns.merchantOpen then return end
    if not SafeCall(CanMerchantRepair) then return end
    local current, maximum = GetDamagedThrownDurability()
    if not current or not StaticPopup_Show then return end

    local cost = GetThrownRepairCost(lastTry)
    if not cost and not lastTry then return false end

    local text = L.REPAIR_THROWN_QUESTION .. "\n\n" .. string.format(L.REPAIR_THROWN_DURABILITY, current, maximum)
    if cost then
        text = text .. "\n" .. string.format(L.REPAIR_THROWN_COST, FormatMoneyColored(cost))
    end

    EnsureRepairPopup()
    thrownRepairAsked = true
    SafeCall(StaticPopup_Show, REPAIR_POPUP, text)
end

-- Asks shortly after the vendor opens, retrying a few times while the
-- repair cost isn't available yet.
local REPAIR_ASK_TRIES = 6
local repairAskFrame = CreateFrame("Frame")
repairAskFrame:Hide()
repairAskFrame:SetScript("OnUpdate", function(self, elapsed)
    self.t = self.t - elapsed
    if self.t > 0 then return end
    self.tries = self.tries + 1
    if MaybeAskThrownRepair(self.tries >= REPAIR_ASK_TRIES) == false then
        self.t = 0.25
    else
        self:Hide()
    end
end)

-- If the weapon gets repaired some other way (e.g. the vendor's Repair All)
-- while the question is up, close it.
local function OnDurabilityChangedForRepair()
    if ns.merchantOpen and not GetDamagedThrownDurability() then HideRepairPopup() end
end

local function OnMerchantShow()
    ns.merchantOpen = true
    thrownRepairAsked = false
    restockDelayFrame.t = 0.3
    restockDelayFrame.tries = 0
    restockDelayFrame:Show()
    repairAskFrame.t = 0.2
    repairAskFrame.tries = 0
    repairAskFrame:Show()
end

local function OnMerchantClosed()
    ns.merchantOpen = false
    thrownRepairAsked = false
    repairAskFrame:Hide()
    HideRepairPopup()
    restockDelayFrame:Hide()
    if restockQueue.remaining > 0 then FinishRestock() end
end

-- Shared with later files.
ns.OnDurabilityChangedForRepair = OnDurabilityChangedForRepair
ns.OnMerchantClosed = OnMerchantClosed
ns.OnMerchantShow = OnMerchantShow
