--------------------------------------------------------------------------
-- AmmoSmart: Ammo/Icons.lua
-- Icon paths and resolving an item's icon.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local SafeCall = ns.SafeCall

local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Ammo_Quiver_02"

-- Out-of-ammo replacement icons, keyed by equipped ranged weapon type.
-- These are hardcoded texture paths rather than resolved via
-- GetIconFromItemID, since these specific items are very unlikely to be
-- in a player's bags (unlike the Sharp Arrow default), and the item-info
-- API this client would otherwise need is unavailable (per /as debug).
local ICON_OUT_QUIVER = "Interface\\Icons\\INV_Misc_Quiver_10"       -- Medium Quiver (134410) - Bow/Crossbow
local ICON_OUT_POUCH  = "Interface\\Icons\\INV_Misc_Ammo_Bullet_01" -- Small Ammo Pouch (133581) - Gun
local ICON_NO_WEAPON  = "Interface\\Icons\\INV_Crate_07"            -- Waterlogged Toolbox (236994) - no ranged weapon equipped


-- ---------------------------------------------------------------------
-- Generic item -> icon resolution (shared by the custom-icon picker and
-- the fixed Sharp Arrow icon used for the minimap button / broker
-- object below). This client exposes none of the classic globals
-- (confirmed via /as debug), so the C_Item namespace equivalents are
-- tried first, then the old globals kept as harmless no-op fallbacks in
-- case a future patch restores them, then a bag scan as a last resort.
-- ---------------------------------------------------------------------

local function ExtractItemID(candidate)
    if type(candidate) == "number" then return candidate end
    if type(candidate) == "string" then
        local fromLink = candidate:match("item:(%d+)")
        if fromLink then return tonumber(fromLink) end
        return tonumber(candidate)
    end
    return nil
end

local function GetIconFromItemID(candidate)
    local id = ExtractItemID(candidate)
    if not id then return nil end

    if C_Item then
        if C_Item.GetItemIconByID then
            local icon = SafeCall(C_Item.GetItemIconByID, id)
            if icon then return icon end
        end
        if C_Item.GetItemInfoInstant then
            local _, _, _, _, icon = SafeCall(C_Item.GetItemInfoInstant, id)
            if icon then return icon end
        end
        if C_Item.GetItemInfo then
            local _, _, _, _, _, _, _, _, _, texture = SafeCall(C_Item.GetItemInfo, id)
            if texture then return texture end
        end
    end

    local icon = SafeCall(GetItemIcon, id)
    if icon then return icon end

    local _, _, _, _, instantIcon = SafeCall(GetItemInfoInstant, id)
    if instantIcon then return instantIcon end

    local _, _, _, _, _, _, _, _, _, texture = SafeCall(GetItemInfo, id)
    if texture then return texture end

    -- Last resort: scan your bags for a stack of this itemID and read
    -- the icon straight off that slot, sidestepping the item-info
    -- functions entirely.
    for bag = 0, 4 do
        local numSlots
        if C_Container and C_Container.GetContainerNumSlots then
            numSlots = SafeCall(C_Container.GetContainerNumSlots, bag)
        end
        if not numSlots then
            numSlots = SafeCall(GetContainerNumSlots, bag)
        end
        numSlots = numSlots or 0

        for slot = 1, numSlots do
            if C_Container and C_Container.GetContainerItemInfo then
                local info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
                if info and info.itemID == id and info.iconFileID then
                    return info.iconFileID
                end
            end
            local slotIcon, _, _, _, _, _, _, _, _, slotItemID = SafeCall(GetContainerItemInfo, bag, slot)
            if slotItemID == id and slotIcon then
                return slotIcon
            end
        end
    end

    return nil
end

-- Shared with later files.
ns.DEFAULT_ICON = DEFAULT_ICON
ns.ExtractItemID = ExtractItemID
ns.GetIconFromItemID = GetIconFromItemID
ns.ICON_NO_WEAPON = ICON_NO_WEAPON
ns.ICON_OUT_POUCH = ICON_OUT_POUCH
ns.ICON_OUT_QUIVER = ICON_OUT_QUIVER
