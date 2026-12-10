--------------------------------------------------------------------------
-- AmmoSmart: Core/Events.lua
-- Slash commands, game events and the on-screen icon's mouse handling.
-- Loads last.
-- Slash commands:
--   /as         toggle the options window
--   /as lock    lock the icon in place
--   /as unlock  unlock the icon so it can be dragged
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local ADDON_NAME = ns.ADDON_NAME
local Chat = ns.Chat
local DeepCopy = ns.DeepCopy
local L = ns.L
local OldAddon = ns.OldAddon
local Profiles = ns.Profiles
local CreateMinimapButton = ns.CreateMinimapButton
local ApplyIconSize = ns.ApplyIconSize
local ApplyLockState = ns.ApplyLockState
local ApplyOnScreenIconVisibility = ns.ApplyOnScreenIconVisibility
local ApplyPosition = ns.ApplyPosition
local frame = ns.frame
local SetLocked = ns.SetLocked
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay
local RefreshAmmoMenuIfShown = ns.RefreshAmmoMenuIfShown
local ToggleAmmoMenu = ns.ToggleAmmoMenu
local OnDurabilityChangedForRepair = ns.OnDurabilityChangedForRepair
local OnMerchantClosed = ns.OnMerchantClosed
local OnMerchantShow = ns.OnMerchantShow
local BuildTabButtons = ns.BuildTabButtons
local SelectTab = ns.SelectTab
local SkinOptionsPanelAsWindow = ns.SkinOptionsPanelAsWindow
local BuildGeneralTab = ns.BuildGeneralTab
local BuildAppearanceTab = ns.BuildAppearanceTab
local BuildBrokerTab = ns.BuildBrokerTab
local BuildRestockTab = ns.BuildRestockTab

-- ---------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------

SLASH_AMMOSMART1 = "/as"
SlashCmdList["AMMOSMART"] = function(msg)
    msg = msg or ""
    local lower = string.lower(msg)
    if lower == "lock" then
        SetLocked(true)
        Chat(L.MSG_LOCKED)
    elseif lower == "unlock" then
        SetLocked(false)
        Chat(L.MSG_UNLOCKED)
    else
        ns.ToggleOptions()
    end
end

-- ---------------------------------------------------------------------
-- Event handling / init
-- ---------------------------------------------------------------------

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("UNIT_INVENTORY_CHANGED")
frame:RegisterEvent("BAG_UPDATE")
-- PLAYER_EQUIPMENT_CHANGED is the modern (Mainline) event for any
-- equipment slot changing, including the Ranged and Ammo slots. On this
-- hybrid client, equipping a weapon (Ranged slot) reliably triggers a
-- refresh, but equipping ammo straight into the Ammo slot doesn't always
-- fire UNIT_INVENTORY_CHANGED/BAG_UPDATE the same way - leaving the
-- display stuck at the old count until something else happened to
-- trigger a refresh. Registering this as well covers that gap.
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
-- Thrown weapons use durability as their ammo; this event fires as it drops.
-- Wrapped in pcall in case this client doesn't know the event.
pcall(frame.RegisterEvent, frame, "UPDATE_INVENTORY_DURABILITY")
frame:RegisterEvent("MERCHANT_SHOW")
frame:RegisterEvent("MERCHANT_CLOSED")
-- Ammo costs and boss ammo swaps.
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
pcall(frame.RegisterEvent, frame, "ENCOUNTER_START") -- not on every client

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        -- First load: start from the SimpleAmmoCount settings if available
        -- (they become the Default profile).
        if AmmoSmartDB == nil and type(SimpleAmmoCountDB) == "table" then
            AmmoSmartDB = DeepCopy(SimpleAmmoCountDB)
            self.importedOldSettings = true
        end
        if OldAddon.IsLoaded() then
            OldAddon.Disable()
            self.oldAddonRunning = true
        end

        AmmoSmartDB = Profiles.UpgradeRoot(AmmoSmartDB)
        Profiles.LoadForCharacter()
        ApplyPosition()
        ApplyIconSize()
        ApplyLockState()
        ApplyOnScreenIconVisibility()

        BuildTabButtons()
        BuildGeneralTab()
        BuildAppearanceTab()
        BuildBrokerTab()
        BuildRestockTab()
        ns.BuildBossAmmoTab()
        Profiles.BuildTab()
        SkinOptionsPanelAsWindow()
        SelectTab(1)

        CreateMinimapButton()

        UpdateAmmoDisplay()
    elseif event == "PLAYER_ENTERING_WORLD" then
        UpdateAmmoDisplay()
        ns.Costs.OnEnteringWorld(arg1) -- arg1: first login (not a /reload) starts a new session
        ns.BossAmmo.OnZoneChanged()
        -- Shown once, after login, so it isn't lost in the loading screen.
        if self.oldAddonRunning then
            OldAddon.ShowPopup(self.importedOldSettings)
            self.oldAddonRunning = nil
            self.importedOldSettings = nil
        end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then
            UpdateAmmoDisplay()
        end
    elseif event == "BAG_UPDATE" then
        UpdateAmmoDisplay()
        RefreshAmmoMenuIfShown()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        UpdateAmmoDisplay()
        RefreshAmmoMenuIfShown()
    elseif event == "UPDATE_INVENTORY_DURABILITY" then
        UpdateAmmoDisplay()
        OnDurabilityChangedForRepair()
    elseif event == "MERCHANT_SHOW" then
        OnMerchantShow()
        ns.Costs.OnMerchantShow()
    elseif event == "MERCHANT_CLOSED" then
        OnMerchantClosed()
    elseif event == "PLAYER_REGEN_DISABLED" then
        ns.Costs.OnCombatStart()
        ns.BossAmmo.OnCombatStart()
    elseif event == "PLAYER_REGEN_ENABLED" then
        ns.Costs.OnCombatEnd()
        ns.BossAmmo.OnCombatEnd()
    elseif event == "PLAYER_TARGET_CHANGED" then
        ns.Costs.OnTargetChanged()
        ns.BossAmmo.OnTargetChanged()
    elseif event == "ENCOUNTER_START" then
        ns.Costs.MarkBossFight()
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        ns.Costs.OnZoneChanged()
        ns.BossAmmo.OnZoneChanged()
    end
end)

frame:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then
        ns.ToggleOptions()
    elseif button == "LeftButton" then
        if ns.frameDragged then
            ns.frameDragged = false
        else
            ToggleAmmoMenu()
        end
    end
end)

frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("AmmoSmart")
    GameTooltip:AddLine(L.TOOLTIP_CHOOSE_AMMO, 1, 1, 1)
    GameTooltip:AddLine(L.TOOLTIP_OPTIONS, 1, 1, 1)
    GameTooltip:Show()
end)
frame:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)
