--------------------------------------------------------------------------
-- AmmoSmart: Options/Broker.lua
-- Options: Broker / Minimap tab.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local ADDON_NAME = ns.ADDON_NAME
local GetGlobal = ns.GetGlobal
local L = ns.L
local brokerObj = ns.brokerObj
local dbicon = ns.dbicon
local ShowLogoOnMinimapButton = ns.ShowLogoOnMinimapButton
local ApplyOnScreenIconVisibility = ns.ApplyOnScreenIconVisibility
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay
local brokerTab = ns.brokerTab

-- ---- Broker / Minimap tab ----


local function BuildBrokerTab()
    local minimapCheck = CreateFrame("CheckButton", "AmmoSmartMinimapCheck", brokerTab, "UICheckButtonTemplate")
    minimapCheck:SetPoint("TOPLEFT", 20, -20)
    GetGlobal(minimapCheck:GetName() .. "Text"):SetText(L.OPT_SHOW_MINIMAP)
    minimapCheck:SetScript("OnClick", function(self)
        AmmoSmartDB.minimap.hide = not self:GetChecked()
        if dbicon and brokerObj then
            if AmmoSmartDB.minimap.hide then
                dbicon:Hide(ADDON_NAME)
            else
                dbicon:Show(ADDON_NAME)
                ShowLogoOnMinimapButton()
            end
        end
    end)

    local onScreenCheck = CreateFrame("CheckButton", "AmmoSmartOnScreenCheck", brokerTab, "UICheckButtonTemplate")
    onScreenCheck:SetPoint("TOPLEFT", minimapCheck, "BOTTOMLEFT", 0, -10)
    GetGlobal(onScreenCheck:GetName() .. "Text"):SetText(L.OPT_SHOW_ONSCREEN)
    onScreenCheck:SetScript("OnClick", function(self)
        ns.profile.showOnScreenIcon = self:GetChecked() and true or false
        ApplyOnScreenIconVisibility()
    end)

    -- Which icon DataBroker displays show. The minimap button always shows
    -- the AmmoSmart logo.
    local iconLabel = brokerTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    iconLabel:SetPoint("TOPLEFT", onScreenCheck, "BOTTOMLEFT", 4, -18)
    iconLabel:SetText(L.OPT_BROKER_ICON)

    local ammoIconCheck = CreateFrame("CheckButton", "AmmoSmartBrokerAmmoCheck", brokerTab, "UICheckButtonTemplate")
    ammoIconCheck:SetPoint("TOPLEFT", iconLabel, "BOTTOMLEFT", -4, -4)
    GetGlobal(ammoIconCheck:GetName() .. "Text"):SetText(L.OPT_BROKER_ICON_AMMO)

    local logoCheck = CreateFrame("CheckButton", "AmmoSmartBrokerLogoCheck", brokerTab, "UICheckButtonTemplate")
    logoCheck:SetPoint("TOPLEFT", ammoIconCheck, "BOTTOMLEFT", 0, -2)
    GetGlobal(logoCheck:GetName() .. "Text"):SetText(L.OPT_BROKER_ICON_LOGO)

    local iconHint = brokerTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    iconHint:SetPoint("TOPLEFT", logoCheck, "BOTTOMLEFT", 4, -4)
    iconHint:SetWidth(320)
    iconHint:SetJustifyH("LEFT")
    iconHint:SetText(L.OPT_BROKER_ICON_HINT)

    local function SetBrokerIconChoice(choice)
        ns.profile.brokerIconSource = choice
        ammoIconCheck:SetChecked(choice ~= "LOGO")
        logoCheck:SetChecked(choice == "LOGO")
        UpdateAmmoDisplay() -- refreshes the DataBroker icon
    end
    ammoIconCheck:SetScript("OnClick", function() SetBrokerIconChoice("AMMO") end)
    logoCheck:SetScript("OnClick", function() SetBrokerIconChoice("LOGO") end)

    local info = brokerTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info:SetPoint("TOPLEFT", iconHint, "BOTTOMLEFT", 0, -20)
    info:SetWidth(320)
    info:SetJustifyH("LEFT")
    info:SetText(L.OPT_BROKER_INFO)

    brokerTab.RefreshValues = function()
        minimapCheck:SetChecked(not AmmoSmartDB.minimap.hide)
        onScreenCheck:SetChecked(ns.profile.showOnScreenIcon ~= false)
        ammoIconCheck:SetChecked(ns.profile.brokerIconSource ~= "LOGO")
        logoCheck:SetChecked(ns.profile.brokerIconSource == "LOGO")
    end
end

-- Shared with later files.
ns.BuildBrokerTab = BuildBrokerTab
