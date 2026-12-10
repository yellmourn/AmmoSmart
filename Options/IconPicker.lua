--------------------------------------------------------------------------
-- AmmoSmart: Options/IconPicker.lua
-- Custom icon picker popup (Appearance tab).
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local FitButtonWidth = ns.FitButtonWidth
local L = ns.L
local SafeCall = ns.SafeCall
local SetSolidColor = ns.SetSolidColor
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay

-- ---------------------------------------------------------------------
-- Icon picker popup (built from the game's own macro icon list)
-- ---------------------------------------------------------------------

local ICON_COLS = 8
local ICON_ROWS = 5
local ICONS_PER_PAGE = ICON_COLS * ICON_ROWS

-- Built entirely from plain frames/textures (no named template) so it
-- doesn't depend on any particular template being registered on this
-- hybrid client.
local iconPicker = CreateFrame("Frame", "AmmoSmartIconPicker", UIParent)
iconPicker:SetWidth(360)
iconPicker:SetHeight(300)
iconPicker:SetPoint("CENTER")
iconPicker:SetFrameStrata("DIALOG")
iconPicker:SetMovable(true)
iconPicker:EnableMouse(true)
iconPicker:RegisterForDrag("LeftButton")
iconPicker:SetScript("OnDragStart", iconPicker.StartMoving)
iconPicker:SetScript("OnDragStop", iconPicker.StopMovingOrSizing)
iconPicker:Hide()

local iconPickerBG = iconPicker:CreateTexture(nil, "BACKGROUND")
iconPickerBG:SetAllPoints(iconPicker)
SetSolidColor(iconPickerBG, 0, 0, 0, 0.85)

local iconPickerTitle = iconPicker:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
iconPickerTitle:SetPoint("TOP", 0, -12)
iconPickerTitle:SetText(L.ICON_PICKER_TITLE)

local iconPickerClose = CreateFrame("Button", nil, iconPicker, "UIPanelCloseButton")
iconPickerClose:SetPoint("TOPRIGHT", -5, -5)

iconPicker.buttons = {}
local iconPickerPage = 1

for i = 1, ICONS_PER_PAGE do
    local row = math.floor((i - 1) / ICON_COLS)
    local col = (i - 1) % ICON_COLS
    local btn = CreateFrame("Button", nil, iconPicker)
    btn:SetWidth(32)
    btn:SetHeight(32)
    btn:SetPoint("TOPLEFT", 16 + col * 40, -36 - row * 40)

    local tex = btn:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints(btn)
    btn.icon = tex

    btn:SetScript("OnClick", function(self)
        if self.texturePath then
            ns.profile.customIcon = self.texturePath
            UpdateAmmoDisplay()
            if iconPicker.RefreshPreview then
                iconPicker.RefreshPreview()
            end
            iconPicker:Hide()
        end
    end)

    iconPicker.buttons[i] = btn
end

-- Bag icons are used as a fallback source if the macro-icon API turns
-- out to be unavailable on this client too (per /as debug findings).
local function CollectBagIcons()
    local icons, seen = {}, {}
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
            local icon, itemID
            if C_Container and C_Container.GetContainerItemInfo then
                local info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
                if info then
                    icon, itemID = info.iconFileID, info.itemID
                end
            end
            if not icon then
                local slotIcon, _, _, _, _, _, _, _, _, slotItemID = SafeCall(GetContainerItemInfo, bag, slot)
                icon, itemID = slotIcon, slotItemID
            end
            if icon and itemID and not seen[itemID] then
                seen[itemID] = true
                table.insert(icons, icon)
            end
        end
    end
    return icons
end

local function GetMacroIconCount()
    if C_Macro and C_Macro.GetNumMacroIcons then
        local n = SafeCall(C_Macro.GetNumMacroIcons)
        if n and n > 0 then return n end
    end
    return SafeCall(GetNumMacroIcons) or 0
end

local function GetMacroIconTexture(idx)
    if C_Macro and C_Macro.GetMacroIconInfo then
        local tex = SafeCall(C_Macro.GetMacroIconInfo, idx)
        if tex then return tex end
    end
    return SafeCall(GetMacroIconInfo, idx)
end

local function RefreshIconPickerPage()
    local totalIcons = GetMacroIconCount()
    local sourceIsBags = false
    local bagIcons

    if totalIcons == 0 then
        bagIcons = CollectBagIcons()
        totalIcons = #bagIcons
        sourceIsBags = true
    end

    local totalPages = math.max(1, math.ceil(totalIcons / ICONS_PER_PAGE))
    if iconPickerPage > totalPages then iconPickerPage = totalPages end
    if iconPickerPage < 1 then iconPickerPage = 1 end

    local startIdx = (iconPickerPage - 1) * ICONS_PER_PAGE + 1
    for i = 1, ICONS_PER_PAGE do
        local btn = iconPicker.buttons[i]
        local idx = startIdx + i - 1
        if idx <= totalIcons then
            local texture = sourceIsBags and bagIcons[idx] or GetMacroIconTexture(idx)
            btn.icon:SetTexture(texture)
            btn.texturePath = texture
            btn:Show()
        else
            btn:Hide()
        end
    end
    iconPicker.pageText:SetText(string.format(L.ICON_PICKER_PAGE, iconPickerPage, totalPages) .. (sourceIsBags and L.ICON_PICKER_FROM_BAGS or ""))
end

local prevPageBtn = CreateFrame("Button", nil, iconPicker, "UIPanelButtonTemplate")
prevPageBtn:SetWidth(70)
prevPageBtn:SetHeight(22)
prevPageBtn:SetPoint("BOTTOMLEFT", 16, 12)
prevPageBtn:SetText(L.BTN_PREV)
FitButtonWidth(prevPageBtn, 70, 110)
prevPageBtn:SetScript("OnClick", function()
    iconPickerPage = iconPickerPage - 1
    RefreshIconPickerPage()
end)

local nextPageBtn = CreateFrame("Button", nil, iconPicker, "UIPanelButtonTemplate")
nextPageBtn:SetWidth(70)
nextPageBtn:SetHeight(22)
nextPageBtn:SetPoint("LEFT", prevPageBtn, "RIGHT", 8, 0)
nextPageBtn:SetText(L.BTN_NEXT)
FitButtonWidth(nextPageBtn, 70, 110)
nextPageBtn:SetScript("OnClick", function()
    iconPickerPage = iconPickerPage + 1
    RefreshIconPickerPage()
end)

iconPicker.pageText = iconPicker:CreateFontString(nil, "OVERLAY", "GameFontNormal")
iconPicker.pageText:SetPoint("LEFT", nextPageBtn, "RIGHT", 12, 0)

local function ShowIconPicker()
    RefreshIconPickerPage()
    iconPicker:Show()
end

-- Shared with later files.
ns.iconPicker = iconPicker
ns.ShowIconPicker = ShowIconPicker
