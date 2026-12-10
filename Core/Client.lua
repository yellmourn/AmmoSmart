--------------------------------------------------------------------------
-- AmmoSmart: Core/Client.lua
-- Which game client this is (WoW: Forever, Classic Era or BC Classic),
-- and item-info lookups that work on all three.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local SafeCall = ns.SafeCall

-- ---------------------------------------------------------------------
-- Game client detection
-- The interface (TOC) number from GetBuildInfo() tells the clients apart:
--   11xxx  Classic Era (and Season of Discovery) - e.g. 11509 for 1.15.9
--   20xxx  Burning Crusade Classic / Anniversary - e.g. 20506 for 2.5.6
--   16xxx  WoW: Forever (1.60.x)
-- Retail-style numbers have six digits (e.g. 110002), so they can't be
-- confused with Classic Era's five-digit 11xxx. If the number can't be
-- read, WOW_PROJECT_ID is used as a fallback, and anything unrecognized
-- is treated like WoW: Forever, which is what the addon was built around.
--
-- The one gameplay difference that matters here: on the Classic clients
-- (Classic Era and Burning Crusade Classic) a Thrown weapon is a stackable
-- item whose stack count is its ammo (like arrows), while on WoW: Forever
-- Thrown weapons are not consumed and use durability instead.
-- ---------------------------------------------------------------------

local CLIENT_ERA, CLIENT_TBC, CLIENT_FOREVER = "ERA", "TBC", "FOREVER"

local function DetectClient()
    local toc = tonumber((select(4, SafeCall(GetBuildInfo))))
    if toc then
        if toc >= 11000 and toc < 12000 then return CLIENT_ERA, toc end
        if toc >= 20000 and toc < 21000 then return CLIENT_TBC, toc end
        if toc >= 16000 and toc < 17000 then return CLIENT_FOREVER, toc end
    end
    if WOW_PROJECT_ID and WOW_PROJECT_BURNING_CRUSADE_CLASSIC
        and WOW_PROJECT_ID == WOW_PROJECT_BURNING_CRUSADE_CLASSIC
        and not (toc and toc >= 21000) then
        return CLIENT_TBC, toc
    end
    if WOW_PROJECT_ID and WOW_PROJECT_CLASSIC and WOW_PROJECT_ID == WOW_PROJECT_CLASSIC
        and not (toc and toc >= 12000) then
        return CLIENT_ERA, toc
    end
    return CLIENT_FOREVER, toc
end

local CLIENT, CLIENT_TOC = DetectClient()
local THROWN_USES_STACK_COUNT = (CLIENT == CLIENT_ERA or CLIENT == CLIENT_TBC)

-- Item info lookups: the C_Item namespace where it exists, otherwise the
-- classic globals (Classic Era has the globals; some versions lack C_Item).
-- Return values are the same either way.
local function ItemInfoInstant(ref)
    if C_Item and C_Item.GetItemInfoInstant then
        return SafeCall(C_Item.GetItemInfoInstant, ref)
    elseif GetItemInfoInstant then
        return SafeCall(GetItemInfoInstant, ref)
    end
end

local function ItemInfoFull(ref)
    if C_Item and C_Item.GetItemInfo then
        return SafeCall(C_Item.GetItemInfo, ref)
    elseif GetItemInfo then
        return SafeCall(GetItemInfo, ref)
    end
end

-- Shared with later files.
ns.CLIENT = CLIENT
ns.CLIENT_ERA = CLIENT_ERA
ns.CLIENT_FOREVER = CLIENT_FOREVER
ns.CLIENT_TBC = CLIENT_TBC
ns.ItemInfoFull = ItemInfoFull
ns.ItemInfoInstant = ItemInfoInstant
ns.THROWN_USES_STACK_COUNT = THROWN_USES_STACK_COUNT
