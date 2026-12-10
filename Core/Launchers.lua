--------------------------------------------------------------------------
-- AmmoSmart: Core/Launchers.lua
-- DataBroker object (Titan Panel, ChocolateBar, etc.) and the LibDBIcon
-- minimap button.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local ADDON_NAME = ns.ADDON_NAME
local ICON_ADDON = ns.ICON_ADDON
local L = ns.L
local DEFAULT_ICON = ns.DEFAULT_ICON
local GetIconFromItemID = ns.GetIconFromItemID

-- Sharp Arrow icon (item 2515): the fallback for the DataBroker icon when
-- it follows the on-screen icon and that has no texture yet. Resolved lazily and cached, since bag contents may not be
-- available at the very first call.
local SHARP_ARROW_ITEM_ID = 2515
local cachedBrokerMinimapIcon = nil

local function GetBrokerMinimapIcon()
    if cachedBrokerMinimapIcon then return cachedBrokerMinimapIcon end
    local icon = GetIconFromItemID(SHARP_ARROW_ITEM_ID)
    if icon then
        -- Only cache a real result; if the lookup failed (e.g. bags not
        -- readable yet), return the fallback but retry next time.
        cachedBrokerMinimapIcon = icon
        return icon
    end
    return DEFAULT_ICON
end

-- DataBroker icon, chosen on the Broker / Minimap tab: the same image as
-- the on-screen icon (equipped ammo, Thrown weapon, custom icon, or the
-- out-of-ammo icon), or the AmmoSmart logo. The minimap button always
-- shows the logo (see SetBrokerIcon).
local function GetBrokerIcon(onScreenTexture)
    local db = ns.profile
    if db and db.brokerIconSource == "LOGO" then return ICON_ADDON end
    return onScreenTexture or GetBrokerMinimapIcon()
end

-- ---------------------------------------------------------------------
-- DataBroker object (for Titan Panel / Bazooka / ChocolateBar / etc.)
-- ---------------------------------------------------------------------

local ldb = LibStub and LibStub:GetLibrary("LibDataBroker-1.1", true)
local dbicon = LibStub and LibStub:GetLibrary("LibDBIcon-1.0", true)
local brokerObj


if ldb then
    brokerObj = ldb:NewDataObject(ADDON_NAME, {
        type = "data source",
        text = "AmmoSmart",
        icon = GetBrokerMinimapIcon(),
        OnClick = function()
            ns.ToggleOptions()
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine("AmmoSmart")
            tooltip:AddLine(L.TOOLTIP_OPEN_OPTIONS)
        end,
    })
end

-- The minimap button (LibDBIcon) is built from the same DataBroker object,
-- so it would pick up every icon change. It always shows the AmmoSmart
-- logo instead: put the logo back right after each change.
local function ShowLogoOnMinimapButton()
    local button = dbicon and dbicon.GetMinimapButton and dbicon:GetMinimapButton(ADDON_NAME)
    if button and button.icon then button.icon:SetTexture(ICON_ADDON) end
end

local function SetBrokerIcon(texture)
    if not brokerObj then return end
    if brokerObj.icon ~= texture then brokerObj.icon = texture end
    ShowLogoOnMinimapButton()
end

-- ---------------------------------------------------------------------

-- ---------------------------------------------------------------------
-- Minimap button
-- ---------------------------------------------------------------------

-- The minimap button is created by LibDBIcon-1.0 from the DataBroker
-- object above. Using the standard library (instead of a hand-built
-- button) is what lets minimap-button manager addons such as Leatrix
-- Plus (Minimap Button Bag / "Combine addon buttons"), MinimapButtonButton
-- and similar detect, group, and reposition it correctly, including when
-- the minimap is made square or rescaled.
local function CreateMinimapButton()
    if not (dbicon and brokerObj) then return end
    if not dbicon:IsRegistered(ADDON_NAME) then
        dbicon:Register(ADDON_NAME, brokerObj, AmmoSmartDB.minimap)
    end
    ShowLogoOnMinimapButton()
end

-- Shared with later files.
ns.brokerObj = brokerObj
ns.CreateMinimapButton = CreateMinimapButton
ns.dbicon = dbicon
ns.GetBrokerIcon = GetBrokerIcon
ns.SetBrokerIcon = SetBrokerIcon
ns.ShowLogoOnMinimapButton = ShowLogoOnMinimapButton
