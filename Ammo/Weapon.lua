--------------------------------------------------------------------------
-- AmmoSmart: Ammo/Weapon.lua
-- Ranged weapon detection: bow, crossbow, gun or Thrown weapon.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local SafeCall = ns.SafeCall
local ItemInfoFull = ns.ItemInfoFull
local ItemInfoInstant = ns.ItemInfoInstant

-- ---------------------------------------------------------------------
-- Ranged weapon type detection (for choosing the out-of-ammo icon)
-- Reads the weapon subtype of the item in the Ranged slot (18) from the
-- item-info API (confirmed via /as debugranged to report "Bows", "Guns",
-- "Crossbows"). C_Item.GetItemInfoInstant is tried first since
-- it works even when the item isn't cached yet, then C_Item.GetItemInfo
-- (7th return = subtype). The numeric weapon subclassID is checked before
-- the subtype text so it also works on non-English clients.
-- ---------------------------------------------------------------------

local scanTooltip = CreateFrame("GameTooltip", "AmmoSmartScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")

-- Crossbow is checked before Bow since "Crossbows" contains "bow" as a
-- substring.
local function ClassifyWeaponTypeFromText(text)
    if not text then return nil end
    local lower = tostring(text):lower()
    if lower:find("crossbow") then return "CROSSBOW" end
    if lower:find("bow") then return "BOW" end
    if lower:find("rifle") or lower:find("gun") or lower:find("pistol") or lower:find("blunderbuss") or lower:find("cannon") then return "GUN" end
    return nil
end

-- Weapon (classID 2) subclass IDs.
local WEAPON_CLASS_ID = 2
local THROWN_SUBCLASS_ID = 16
local WEAPON_SUBCLASS_TYPE = { [2] = "BOW", [3] = "GUN", [18] = "CROSSBOW" }

local function GetRangedWeaponType()
    local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
    if not rangedSlot then return nil end

    local link = SafeCall(GetInventoryItemLink, "player", rangedSlot)
    local itemRef = link or SafeCall(GetInventoryItemID, "player", rangedSlot)
    if not itemRef then return nil end

    do
        local _, _, subType, _, _, classID, subclassID = ItemInfoInstant(itemRef)
        if classID == WEAPON_CLASS_ID and WEAPON_SUBCLASS_TYPE[subclassID] then
            return WEAPON_SUBCLASS_TYPE[subclassID]
        end
        local fromSubType = ClassifyWeaponTypeFromText(subType)
        if fromSubType then return fromSubType end
    end

    do
        local _, _, _, _, _, _, subType, _, _, _, _, classID, subclassID = ItemInfoFull(itemRef)
        if classID == WEAPON_CLASS_ID and WEAPON_SUBCLASS_TYPE[subclassID] then
            return WEAPON_SUBCLASS_TYPE[subclassID]
        end
        local fromSubType = ClassifyWeaponTypeFromText(subType)
        if fromSubType then return fromSubType end
    end

    return nil
end

-- True if the item in the Ranged slot is a Thrown weapon. On WoW: Forever
-- Thrown weapons have no ammo count (they use durability), and on Classic
-- Era their stack count is the ammo. This is deliberately separate from
-- GetRangedWeaponType, which only identifies bow/crossbow/gun.
local function IsThrownWeaponEquipped()
    local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
    if not rangedSlot then return false end

    local link = SafeCall(GetInventoryItemLink, "player", rangedSlot)
    local itemRef = link or SafeCall(GetInventoryItemID, "player", rangedSlot)
    if not itemRef then return false end

    do
        local _, _, subType, _, _, classID, subclassID = ItemInfoInstant(itemRef)
        if classID == WEAPON_CLASS_ID and subclassID == THROWN_SUBCLASS_ID then return true end
        if subType and tostring(subType):lower():find("thrown") then return true end
    end
    do
        local _, _, _, _, _, _, subType, _, _, _, _, classID, subclassID = ItemInfoFull(itemRef)
        if classID == WEAPON_CLASS_ID and subclassID == THROWN_SUBCLASS_ID then return true end
        if subType and tostring(subType):lower():find("thrown") then return true end
    end
    return false
end

-- Shared with later files.
ns.ClassifyWeaponTypeFromText = ClassifyWeaponTypeFromText
ns.GetRangedWeaponType = GetRangedWeaponType
ns.IsThrownWeaponEquipped = IsThrownWeaponEquipped
ns.scanTooltip = scanTooltip
ns.THROWN_SUBCLASS_ID = THROWN_SUBCLASS_ID
ns.WEAPON_CLASS_ID = WEAPON_CLASS_ID
