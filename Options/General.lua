--------------------------------------------------------------------------
-- AmmoSmart: Options/General.lua
-- Options: General tab.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local FitButtonWidth = ns.FitButtonWidth
local GetGlobal = ns.GetGlobal
local ICON_ADDON = ns.ICON_ADDON
local L = ns.L
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local ApplyOnScreenIconVisibility = ns.ApplyOnScreenIconVisibility
local ApplyPosition = ns.ApplyPosition
local SetLocked = ns.SetLocked
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay
local generalTab = ns.generalTab
local optionsPanel = ns.optionsPanel

-- ---- General tab: title, lock, low-ammo color/threshold, reset ----

local function BuildGeneralTab()
    local title = optionsPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(L.OPTIONS_TITLE)

    local titleIcon = optionsPanel:CreateTexture(nil, "ARTWORK")
    titleIcon:SetWidth(20)
    titleIcon:SetHeight(20)
    titleIcon:SetPoint("LEFT", title, "RIGHT", 6, 0)
    titleIcon:SetTexture(ICON_ADDON)

    local lockCheck = CreateFrame("CheckButton", "AmmoSmartLockCheck", generalTab, "UICheckButtonTemplate")
    lockCheck:SetPoint("TOPLEFT", 16, -16)
    GetGlobal(lockCheck:GetName() .. "Text"):SetText(L.OPT_LOCK)
    lockCheck:SetScript("OnClick", function(self)
        SetLocked(self:GetChecked() and true or false)
    end)

    local lowCheck = CreateFrame("CheckButton", "AmmoSmartLowCheck", generalTab, "UICheckButtonTemplate")
    lowCheck:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 0, -30)
    GetGlobal(lowCheck:GetName() .. "Text"):SetText(L.OPT_LOW_COLOR)
    lowCheck:SetScript("OnClick", function(self)
        ns.profile.useLowAmmoColor = self:GetChecked() and true or false
        UpdateAmmoDisplay()
    end)

    local slider = CreateFrame("Slider", "AmmoSmartThresholdSlider", generalTab, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", lowCheck, "BOTTOMLEFT", 4, -36)
    slider:SetWidth(200)
    slider:SetMinMaxValues(1, 400)
    slider:SetValueStep(1)
    GetGlobal(slider:GetName() .. "Low"):SetText("1")
    GetGlobal(slider:GetName() .. "High"):SetText("400")
    GetGlobal(slider:GetName() .. "Text"):SetText(L.OPT_LOW_THRESHOLD)

    local sliderValueText = generalTab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sliderValueText:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -6)
    slider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value + 0.5)
        ns.profile.lowAmmoThreshold = value
        sliderValueText:SetText(string.format(L.OPT_CURRENT, value))
        UpdateAmmoDisplay()
    end)

    -- The thrown durability slider only applies where Thrown weapons use
    -- durability (WoW: Forever). On the Classic clients a Thrown weapon's
    -- stack count is checked against the Low Ammo Threshold above instead.
    local thrownSlider, thrownValueText
    local belowSliders = sliderValueText
    if not THROWN_USES_STACK_COUNT then
        thrownSlider = CreateFrame("Slider", "AmmoSmartThrownThresholdSlider", generalTab, "OptionsSliderTemplate")
        thrownSlider:SetPoint("TOPLEFT", sliderValueText, "BOTTOMLEFT", 0, -34)
        thrownSlider:SetWidth(200)
        thrownSlider:SetMinMaxValues(1, 100)
        thrownSlider:SetValueStep(1)
        GetGlobal(thrownSlider:GetName() .. "Low"):SetText("1")
        GetGlobal(thrownSlider:GetName() .. "High"):SetText("100")
        GetGlobal(thrownSlider:GetName() .. "Text"):SetText(L.OPT_LOW_THROWN)

        thrownValueText = generalTab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        thrownValueText:SetPoint("TOPLEFT", thrownSlider, "BOTTOMLEFT", 0, -6)
        thrownSlider:SetScript("OnValueChanged", function(self, value)
            value = math.floor(value + 0.5)
            ns.profile.lowThrownDurability = value
            thrownValueText:SetText(string.format(L.OPT_CURRENT, value))
            UpdateAmmoDisplay()
        end)
        belowSliders = thrownValueText
    end

    local onlyLowCheck = CreateFrame("CheckButton", "AmmoSmartOnlyLowCheck", generalTab, "UICheckButtonTemplate")
    onlyLowCheck:SetPoint("TOPLEFT", belowSliders, "BOTTOMLEFT", -4, -16)
    GetGlobal(onlyLowCheck:GetName() .. "Text"):SetText(L.OPT_ONLY_LOW)
    onlyLowCheck:SetScript("OnClick", function(self)
        ns.profile.onlyShowWhenLow = self:GetChecked() and true or false
        ApplyOnScreenIconVisibility()
    end)

    local resetBtn = CreateFrame("Button", nil, generalTab, "UIPanelButtonTemplate")
    resetBtn:SetWidth(140)
    resetBtn:SetHeight(22)
    resetBtn:SetPoint("TOPLEFT", onlyLowCheck, "BOTTOMLEFT", 0, -14)
    resetBtn:SetText(L.OPT_RESET)
    FitButtonWidth(resetBtn, 140, 210)
    resetBtn:SetScript("OnClick", function()
        ns.profile.point = { "CENTER", "UIParent", "CENTER", 0, 150 }
        ApplyPosition()
    end)

    local hint = generalTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", resetBtn, "BOTTOMLEFT", 4, -14)
    hint:SetWidth(320)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.OPT_TIP)

    generalTab.RefreshValues = function()
        lockCheck:SetChecked(ns.profile.locked)
        lowCheck:SetChecked(ns.profile.useLowAmmoColor)
        onlyLowCheck:SetChecked(ns.profile.onlyShowWhenLow)
        slider:SetValue(ns.profile.lowAmmoThreshold)
        sliderValueText:SetText(string.format(L.OPT_CURRENT, ns.profile.lowAmmoThreshold))
        if thrownSlider then
            thrownSlider:SetValue(ns.profile.lowThrownDurability)
            thrownValueText:SetText(string.format(L.OPT_CURRENT, ns.profile.lowThrownDurability))
        end
    end
end

-- Shared with later files.
ns.BuildGeneralTab = BuildGeneralTab
