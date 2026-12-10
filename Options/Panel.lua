--------------------------------------------------------------------------
-- AmmoSmart: Options/Panel.lua
-- The options window: frame, footer, tab buttons, open/close and the
-- window frame art.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local ADDON_NAME = ns.ADDON_NAME
local CreateCompatFrame = ns.CreateCompatFrame
local FitButtonWidth = ns.FitButtonWidth
local IS_ENGLISH_LOCALE = ns.IS_ENGLISH_LOCALE
local L = ns.L
local SafeCall = ns.SafeCall
local SetSolidColor = ns.SetSolidColor
local CLIENT = ns.CLIENT
local CLIENT_ERA = ns.CLIENT_ERA
local CLIENT_FOREVER = ns.CLIENT_FOREVER
local CLIENT_TBC = ns.CLIENT_TBC
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local Profiles = ns.Profiles
local ApplyOnScreenIconVisibility = ns.ApplyOnScreenIconVisibility

-- ---------------------------------------------------------------------
-- Options Panel (tabbed)
-- ---------------------------------------------------------------------

local optionsPanel = CreateCompatFrame("Frame", "AmmoSmartOptions", UIParent)
optionsPanel:SetWidth(500)
optionsPanel:SetHeight((THROWN_USES_STACK_COUNT and 590 or 615) + (IS_ENGLISH_LOCALE and 0 or 16))
optionsPanel:Hide()

-- Footer on every tab: addon version and the game client it detected.
local CLIENT_DISPLAY_NAME = {
    [CLIENT_ERA] = "WoW: Classic",
    [CLIENT_TBC] = "WoW: Burning Crusade Classic",
    [CLIENT_FOREVER] = "WoW: Forever",
}
local addonVersion
if C_AddOns and C_AddOns.GetAddOnMetadata then
    addonVersion = SafeCall(C_AddOns.GetAddOnMetadata, ADDON_NAME, "Version")
end
if not addonVersion and GetAddOnMetadata then
    addonVersion = SafeCall(GetAddOnMetadata, ADDON_NAME, "Version")
end
local footerText = optionsPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
footerText:SetPoint("BOTTOMLEFT", 16, 12)
footerText:SetText(string.format(L.FOOTER, tostring(addonVersion or "?"), CLIENT_DISPLAY_NAME[CLIENT] or tostring(CLIENT)))

-- Keep the icon visible while the options are open (even with "only show
-- when low or out" on) so it can still be positioned and previewed.
optionsPanel:SetScript("OnShow", function()
    ns.optionsPanelOpen = true
    ApplyOnScreenIconVisibility()
end)
optionsPanel:SetScript("OnHide", function()
    ns.optionsPanelOpen = false
    ApplyOnScreenIconVisibility()
end)

-- Tab content sits below the title + tab-button row, never under them:
-- each content frame's TOPLEFT is offset down from the panel's, rather
-- than the frame sharing the panel's own top-left corner.
local CONTENT_TOP_OFFSET = -82

local function CreateTabContentFrame()
    local f = CreateFrame("Frame", nil, optionsPanel)
    f:SetPoint("TOPLEFT", optionsPanel, "TOPLEFT", 0, CONTENT_TOP_OFFSET)
    f:SetPoint("BOTTOMRIGHT", optionsPanel, "BOTTOMRIGHT", 0, 0)
    return f
end

local generalTab = CreateTabContentFrame()

local appearanceTab = CreateTabContentFrame()
appearanceTab:Hide()

local brokerTab = CreateTabContentFrame()
brokerTab:Hide()

local restockTab = CreateTabContentFrame()
restockTab:Hide()

local bossTab = CreateTabContentFrame()
bossTab:Hide()

Profiles.tab = CreateTabContentFrame()
Profiles.tab:Hide()

local tabFrames = { generalTab, appearanceTab, brokerTab, restockTab, bossTab, Profiles.tab }
local tabButtons = {}

local function SelectTab(index)
    for i, tabFrame in ipairs(tabFrames) do
        if i == index then
            tabFrame:Show()
            tabButtons[i]:Disable()
        else
            tabFrame:Hide()
            tabButtons[i]:Enable()
        end
    end
end

local function BuildTabButtons()
    local labels = { L.TAB_GENERAL, L.TAB_APPEARANCE, L.TAB_BROKER, L.TAB_RESTOCK, L.TAB_BOSS_AMMO, L.TAB_PROFILES }
    local baseWidths = { 70, 90, 110, 70, 80, 70 }
    local prev
    for i, label in ipairs(labels) do
        local btn = CreateFrame("Button", nil, optionsPanel, "UIPanelButtonTemplate")
        btn:SetHeight(22)
        btn:SetWidth(baseWidths[i])
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        else
            btn:SetPoint("TOPLEFT", 16, -48)
        end
        btn:SetText(label)
        btn:SetScript("OnClick", function() SelectTab(i) end)
        tabButtons[i] = btn
        prev = btn
    end

    -- Each tab is as wide as its label (translations can be longer than
    -- the English). If the row doesn't fit the window, switch the tabs to
    -- the smaller button font first; only if it still doesn't fit, shrink
    -- them all evenly.
    local available = (tonumber(optionsPanel:GetWidth()) or 420) - 32
    local gaps = 4 * (#tabButtons - 1)
    local function FitAll(minWidths, padding)
        local widths, total = {}, gaps
        for i, btn in ipairs(tabButtons) do
            FitButtonWidth(btn, minWidths[i], 200, padding)
            widths[i] = tonumber(btn:GetWidth()) or minWidths[i]
            total = total + widths[i]
        end
        return widths, total
    end
    local widths, total = FitAll(baseWidths)
    if total > available then
        local minWidths = {}
        for i, btn in ipairs(tabButtons) do
            if btn.SetNormalFontObject and GameFontNormalSmall then
                btn:SetNormalFontObject(GameFontNormalSmall)
                if GameFontHighlightSmall then btn:SetHighlightFontObject(GameFontHighlightSmall) end
                if GameFontDisableSmall then btn:SetDisabledFontObject(GameFontDisableSmall) end
            end
            minWidths[i] = 40
        end
        widths, total = FitAll(minWidths, 16)
    end
    if total > available then
        local scale = (available - gaps) / (total - gaps)
        for i, btn in ipairs(tabButtons) do
            btn:SetWidth(math.floor(widths[i] * scale))
        end
    end
end


local function ToggleOptionsImpl()
    if optionsPanel:IsShown() then
        optionsPanel:Hide()
    else
        for _, tabFrame in ipairs(tabFrames) do
            if tabFrame.RefreshValues then tabFrame.RefreshValues() end
        end
        SelectTab(1)
        optionsPanel:Show()
    end
end
ns.ToggleOptions = ToggleOptionsImpl

-- ---------------------------------------------------------------------
-- Options window chrome
-- ---------------------------------------------------------------------

local function SkinOptionsPanelAsWindow()
    optionsPanel:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    optionsPanel:SetFrameStrata("DIALOG")
    optionsPanel:SetMovable(true)
    optionsPanel:EnableMouse(true)
    optionsPanel:RegisterForDrag("LeftButton")
    optionsPanel:SetScript("OnDragStart", optionsPanel.StartMoving)
    optionsPanel:SetScript("OnDragStop", optionsPanel.StopMovingOrSizing)

    local bg = optionsPanel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(optionsPanel)
    SetSolidColor(bg, 0, 0, 0, 0.8)

    if optionsPanel.SetBackdrop then
        optionsPanel:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 }
        })
    end

    local closeBtn = CreateFrame("Button", nil, optionsPanel, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", -5, -5)
end

-- Shared with later files.
ns.bossTab = bossTab
ns.appearanceTab = appearanceTab
ns.brokerTab = brokerTab
ns.BuildTabButtons = BuildTabButtons
ns.generalTab = generalTab
ns.optionsPanel = optionsPanel
ns.restockTab = restockTab
ns.SelectTab = SelectTab
ns.SkinOptionsPanelAsWindow = SkinOptionsPanelAsWindow
ns.tabFrames = tabFrames
