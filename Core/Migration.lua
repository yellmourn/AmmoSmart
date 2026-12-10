--------------------------------------------------------------------------
-- AmmoSmart: Core/Migration.lua
-- Upgrading from SimpleAmmoCount (this addon's previous name): importing
-- its settings on first load and turning it off.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local L = ns.L

-- ---------------------------------------------------------------------
-- Settings from SimpleAmmoCount (this addon's previous name)
-- WoW only loads an addon's saved settings while that addon is installed
-- and enabled. The .toc lists SimpleAmmoCount as an optional dependency,
-- so when it is still installed it loads first and its settings
-- (SimpleAmmoCountDB) are readable here. On AmmoSmart's first load (no
-- AmmoSmart settings yet) they are copied into the new AmmoSmart profile.
-- Whenever SimpleAmmoCount is found running alongside AmmoSmart it is
-- turned off for later sessions on this realm, since running both would
-- show two icons and buy ammo twice at vendors.
-- ---------------------------------------------------------------------
local OldAddon = { NAME = "SimpleAmmoCount", POPUP = "AMMOSMART_OLD_ADDON_RELOAD" }


function OldAddon.IsLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded(OldAddon.NAME) and true or false
    end
    return IsAddOnLoaded and IsAddOnLoaded(OldAddon.NAME) and true or false
end

-- Turns SimpleAmmoCount off for all characters on this realm (takes
-- effect after /reload or the next login).
function OldAddon.Disable()
    if C_AddOns and C_AddOns.DisableAddOn then
        pcall(C_AddOns.DisableAddOn, OldAddon.NAME)
    elseif DisableAddOn then
        pcall(DisableAddOn, OldAddon.NAME, true)
    end
end

-- Popup shown after login when SimpleAmmoCount was found and turned off:
-- says the addon is now AmmoSmart (and that settings were imported, if
-- they were) and asks to reload the UI. Reload is the only button, and
-- Escape doesn't close it.
function OldAddon.ShowPopup(imported)
    if not (StaticPopupDialogs and StaticPopup_Show) then return end
    if not StaticPopupDialogs[OldAddon.POPUP] then
        StaticPopupDialogs[OldAddon.POPUP] = {
            text = "%s",
            button1 = L.BUTTON_RELOAD,
            OnAccept = function() ReloadUI() end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = false,
            preferredIndex = 3,
        }
    end
    local text = L.POPUP_OLD_ADDON_CHANGED
    if imported then text = text .. " " .. L.POPUP_OLD_ADDON_IMPORTED end
    text = text .. "\n\n" .. L.POPUP_OLD_ADDON_RELOAD
    StaticPopup_Show(OldAddon.POPUP, text)
end

-- Shared with later files.
ns.OldAddon = OldAddon
