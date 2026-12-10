--------------------------------------------------------------------------
-- AmmoSmart: Options/Appearance.lua
-- Options: Appearance tab.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local Chat = ns.Chat
local FitButtonWidth = ns.FitButtonWidth
local GetGlobal = ns.GetGlobal
local L = ns.L
local GetIconFromItemID = ns.GetIconFromItemID
local ApplyIconSize = ns.ApplyIconSize
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay
local MakeColorSwatch = ns.MakeColorSwatch
local iconPicker = ns.iconPicker
local ShowIconPicker = ns.ShowIconPicker
local appearanceTab = ns.appearanceTab

-- ---- Appearance tab: icon size, custom icon picker ----

local function BuildAppearanceTab()
    local sizeSlider = CreateFrame("Slider", "AmmoSmartSizeSlider", appearanceTab, "OptionsSliderTemplate")
    sizeSlider:SetPoint("TOPLEFT", 20, -20)
    sizeSlider:SetWidth(200)
    sizeSlider:SetMinMaxValues(20, 64)
    sizeSlider:SetValueStep(1)
    GetGlobal(sizeSlider:GetName() .. "Low"):SetText("20")
    GetGlobal(sizeSlider:GetName() .. "High"):SetText("64")
    GetGlobal(sizeSlider:GetName() .. "Text"):SetText(L.OPT_ICON_SIZE)

    local sizeValueText = appearanceTab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sizeValueText:SetPoint("TOPLEFT", sizeSlider, "BOTTOMLEFT", 0, -6)
    sizeSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value + 0.5)
        ns.profile.iconSize = value
        sizeValueText:SetText(string.format(L.OPT_CURRENT_PX, value))
        ApplyIconSize()
    end)

    local customLabel = appearanceTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    customLabel:SetPoint("TOPLEFT", sizeValueText, "BOTTOMLEFT", 0, -30)
    customLabel:SetText(L.OPT_CUSTOM_ICON)

    -- Drag-and-drop target (WeakAuras-style): drop an item from your
    -- bags/inventory onto this square to use that item's icon. Uses a
    -- plain empty-slot texture for the border rather than a Backdrop
    -- template, since that's available unchanged across every client
    -- generation.
    local dropButton = CreateFrame("Button", nil, appearanceTab)
    dropButton:SetWidth(40)
    dropButton:SetHeight(40)
    dropButton:SetPoint("TOPLEFT", customLabel, "BOTTOMLEFT", 0, -10)
    dropButton:EnableMouse(true)

    local slotBG = dropButton:CreateTexture(nil, "BACKGROUND")
    slotBG:SetAllPoints(dropButton)
    slotBG:SetTexture("Interface\\Buttons\\UI-EmptySlot")

    local previewTex = dropButton:CreateTexture(nil, "ARTWORK")
    previewTex:SetPoint("TOPLEFT", 4, -4)
    previewTex:SetPoint("BOTTOMRIGHT", -4, 4)

    local dropHint = appearanceTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dropHint:SetPoint("LEFT", dropButton, "RIGHT", 10, 0)
    dropHint:SetWidth(120)
    dropHint:SetJustifyH("LEFT")
    dropHint:SetText(L.OPT_DROP_HINT)

    -- GetItemIcon() is a plain icon-path lookup that works immediately
    -- even for items the client hasn't fully cached yet, unlike
    -- GetItemInfo()/GetItemInfoInstant() which can return nothing on
    -- the first call for an item you haven't recently seen. It's used
    -- as the primary path here, with the others as fallback.
    local function ApplyCustomIcon(icon)
        if not icon then return end
        ns.profile.customIcon = icon
        UpdateAmmoDisplay()
        previewTex:SetTexture(icon)
    end

    local function HandleDroppedItem()
        local infoType, itemID, itemLink = GetCursorInfo()
        if infoType == "item" then
            local icon = GetIconFromItemID(itemID or itemLink)
            if icon then
                ApplyCustomIcon(icon)
            else
                Chat(L.MSG_ICON_NOT_FOUND_ITEM)
            end
        end
        ClearCursor()
    end

    dropButton:SetScript("OnReceiveDrag", HandleDroppedItem)
    dropButton:SetScript("OnMouseUp", function()
        if GetCursorInfo() then
            HandleDroppedItem()
        end
    end)

    -- Manual entry: type an item ID and press Enter.
    local idLabel = appearanceTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    idLabel:SetPoint("TOPLEFT", dropButton, "BOTTOMLEFT", 0, -14)
    idLabel:SetText(L.OPT_ENTER_ID)

    local idBox = CreateFrame("EditBox", nil, appearanceTab, "InputBoxTemplate")
    idBox:SetWidth(80)
    idBox:SetHeight(20)
    idBox:SetPoint("LEFT", idLabel, "RIGHT", 12, 0)
    idBox:SetAutoFocus(false)
    idBox:SetNumeric(true)
    idBox:SetMaxLetters(8)
    idBox:SetScript("OnEnterPressed", function(self)
        local text = self:GetText()
        local icon = GetIconFromItemID(text)
        if icon then
            ApplyCustomIcon(icon)
        else
            Chat(string.format(L.MSG_ICON_NOT_FOUND_ID, tostring(text)))
        end
        self:ClearFocus()
    end)

    local chooseBtn = CreateFrame("Button", nil, appearanceTab, "UIPanelButtonTemplate")
    chooseBtn:SetWidth(120)
    chooseBtn:SetHeight(22)
    chooseBtn:SetPoint("TOPLEFT", idLabel, "BOTTOMLEFT", 0, -16)
    chooseBtn:SetText(L.OPT_BROWSE)
    FitButtonWidth(chooseBtn, 120, 160)
    chooseBtn:SetScript("OnClick", ShowIconPicker)

    local autoBtn = CreateFrame("Button", nil, appearanceTab, "UIPanelButtonTemplate")
    autoBtn:SetWidth(160)
    autoBtn:SetHeight(22)
    autoBtn:SetPoint("LEFT", chooseBtn, "RIGHT", 8, 0)
    autoBtn:SetText(L.OPT_AUTO_ICON)
    FitButtonWidth(autoBtn, 160, 190)
    autoBtn:SetScript("OnClick", function()
        ns.profile.customIcon = nil
        UpdateAmmoDisplay()
        previewTex:SetTexture(nil)
    end)

    local hint = appearanceTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", chooseBtn, "BOTTOMLEFT", 0, -16)
    hint:SetWidth(320)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.OPT_ICON_HINT)

    -- Color swatches are anchored to the element above them, not to
    -- fixed absolute coordinates, so they can never overlap anything
    -- above no matter how tall its label/value text ends up being.
    local normalLabel, normalSwatch = MakeColorSwatch(appearanceTab, L.OPT_NORMAL_COLOR, hint, "BOTTOMLEFT", 0, -24,
        function() return ns.profile.textColor end,
        function(r, g, b)
            ns.profile.textColor.r = r
            ns.profile.textColor.g = g
            ns.profile.textColor.b = b
        end)

    local lowLabel, lowSwatch = MakeColorSwatch(appearanceTab, L.OPT_LOW_AMMO_COLOR, normalLabel, "BOTTOMLEFT", 0, -20,
        function() return ns.profile.lowAmmoColor end,
        function(r, g, b)
            ns.profile.lowAmmoColor.r = r
            ns.profile.lowAmmoColor.g = g
            ns.profile.lowAmmoColor.b = b
        end)

    iconPicker.RefreshPreview = function()
        previewTex:SetTexture(ns.profile.customIcon)
    end

    appearanceTab.RefreshValues = function()
        normalSwatch.Refresh()
        lowSwatch.Refresh()
        sizeSlider:SetValue(ns.profile.iconSize)
        sizeValueText:SetText(string.format(L.OPT_CURRENT_PX, ns.profile.iconSize))
        previewTex:SetTexture(ns.profile.customIcon)
    end
end

-- Shared with later files.
ns.BuildAppearanceTab = BuildAppearanceTab
