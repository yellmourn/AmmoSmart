--------------------------------------------------------------------------
-- AmmoSmart: Options/Restock.lua
-- Options: Restock tab.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local GetGlobal = ns.GetGlobal
local L = ns.L
local CLIENT = ns.CLIENT
local CLIENT_FOREVER = ns.CLIENT_FOREVER
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local RESTOCK_THROWN_MAX_STACKS = ns.RESTOCK_THROWN_MAX_STACKS
local RoundRestockAmount = ns.RoundRestockAmount
local restockTab = ns.restockTab

-- ---- Restock tab: auto-restock ammo at vendors ----

local function BuildRestockTab()
    local enableCheck = CreateFrame("CheckButton", "AmmoSmartRestockCheck", restockTab, "UICheckButtonTemplate")
    enableCheck:SetPoint("TOPLEFT", 16, -16)
    GetGlobal(enableCheck:GetName() .. "Text"):SetText(L.OPT_RESTOCK_ENABLE)

    local fillCheck = CreateFrame("CheckButton", "AmmoSmartRestockFillCheck", restockTab, "UICheckButtonTemplate")
    fillCheck:SetPoint("TOPLEFT", enableCheck, "BOTTOMLEFT", 0, -10)
    GetGlobal(fillCheck:GetName() .. "Text"):SetText(L.OPT_RESTOCK_FILL)

    local amountLabel = restockTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    amountLabel:SetPoint("TOPLEFT", fillCheck, "BOTTOMLEFT", 4, -18)
    amountLabel:SetText(L.OPT_RESTOCK_AMOUNT)

    local amountBox = CreateFrame("EditBox", nil, restockTab, "InputBoxTemplate")
    amountBox:SetWidth(60)
    amountBox:SetHeight(20)
    amountBox:SetPoint("LEFT", amountLabel, "RIGHT", 12, 0)
    amountBox:SetAutoFocus(false)
    amountBox:SetNumeric(true)
    amountBox:SetMaxLetters(5)

    local amountHint = restockTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    amountHint:SetPoint("TOPLEFT", amountLabel, "BOTTOMLEFT", 0, -8)
    amountHint:SetWidth(320)
    amountHint:SetJustifyH("LEFT")
    amountHint:SetText(L.OPT_RESTOCK_AMOUNT_HINT)

    local function SaveAmount(self)
        local amount = RoundRestockAmount(self:GetText())
        ns.profile.restockAmount = amount
        self:SetText(tostring(amount))
    end
    amountBox:SetScript("OnEnterPressed", function(self) SaveAmount(self); self:ClearFocus() end)
    amountBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(ns.profile.restockAmount)); self:ClearFocus()
    end)
    amountBox:SetScript("OnEditFocusLost", SaveAmount)

    local limitLabel = restockTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    limitLabel:SetPoint("TOPLEFT", amountHint, "BOTTOMLEFT", 0, -20)
    limitLabel:SetText(L.OPT_RESTOCK_LIMIT)

    local function MakeCoinBox(anchor, width, maxLetters, coinTexture)
        local box = CreateFrame("EditBox", nil, restockTab, "InputBoxTemplate")
        box:SetWidth(width)
        box:SetHeight(20)
        box:SetPoint("LEFT", anchor, "RIGHT", 12, 0)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetMaxLetters(maxLetters)
        local coin = restockTab:CreateTexture(nil, "ARTWORK")
        coin:SetWidth(13)
        coin:SetHeight(13)
        coin:SetPoint("LEFT", box, "RIGHT", 2, 0)
        coin:SetTexture(coinTexture)
        return box, coin
    end
    local goldBox, goldCoin = MakeCoinBox(limitLabel, 50, 5, "Interface\\MoneyFrame\\UI-GoldIcon")
    local silverBox = MakeCoinBox(goldCoin, 26, 2, "Interface\\MoneyFrame\\UI-SilverIcon")

    local function ShowLimit()
        local limit = tonumber(ns.profile.restockLimit) or 0
        goldBox:SetText(tostring(math.floor(limit / 10000)))
        silverBox:SetText(tostring(math.floor((limit % 10000) / 100)))
    end
    local function SaveLimit()
        local gold = tonumber(goldBox:GetText()) or 0
        local silver = tonumber(silverBox:GetText()) or 0
        if silver > 99 then silver = 99 end
        ns.profile.restockLimit = gold * 10000 + silver * 100
        ShowLimit()
    end
    for _, box in ipairs({ goldBox, silverBox }) do
        box:SetScript("OnEnterPressed", function(self) SaveLimit(); self:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(self) ShowLimit(); self:ClearFocus() end)
        box:SetScript("OnEditFocusLost", SaveLimit)
    end

    local limitHint = restockTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    limitHint:SetPoint("TOPLEFT", limitLabel, "BOTTOMLEFT", 0, -8)
    limitHint:SetWidth(320)
    limitHint:SetJustifyH("LEFT")
    limitHint:SetText(L.OPT_RESTOCK_LIMIT_HINT)

    local info = restockTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    info:SetPoint("TOPLEFT", limitHint, "BOTTOMLEFT", 0, -20)
    info:SetWidth(320)
    info:SetJustifyH("LEFT")
    info:SetText(THROWN_USES_STACK_COUNT and L.OPT_RESTOCK_INFO_CLASSIC or L.OPT_RESTOCK_INFO)

    -- WoW: Forever: Thrown weapon repair prompt. Classic clients: Thrown
    -- weapon restock (they are stacks there). Both sit below the ammo
    -- settings, and each is separate from the ammo auto-restock checkbox.
    local repairCheck, thrownCheck, stacksLabel, stacksBox
    if CLIENT == CLIENT_FOREVER then
        repairCheck = CreateFrame("CheckButton", "AmmoSmartThrownRepairCheck", restockTab, "UICheckButtonTemplate")
        repairCheck:SetPoint("TOPLEFT", info, "BOTTOMLEFT", -4, -20)
        GetGlobal(repairCheck:GetName() .. "Text"):SetText(L.OPT_REPAIR_THROWN)

        local repairHint = restockTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        repairHint:SetPoint("TOPLEFT", repairCheck, "BOTTOMLEFT", 4, -4)
        repairHint:SetWidth(320)
        repairHint:SetJustifyH("LEFT")
        repairHint:SetText(L.OPT_REPAIR_THROWN_HINT)

        repairCheck:SetScript("OnClick", function(self)
            ns.profile.thrownRepairEnabled = self:GetChecked() and true or false
        end)
    elseif THROWN_USES_STACK_COUNT then
        thrownCheck = CreateFrame("CheckButton", "AmmoSmartRestockThrownCheck", restockTab, "UICheckButtonTemplate")
        thrownCheck:SetPoint("TOPLEFT", info, "BOTTOMLEFT", -4, -20)
        GetGlobal(thrownCheck:GetName() .. "Text"):SetText(L.OPT_RESTOCK_THROWN)

        stacksLabel = restockTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        stacksLabel:SetPoint("TOPLEFT", thrownCheck, "BOTTOMLEFT", 4, -14)
        stacksLabel:SetText(L.OPT_RESTOCK_THROWN_STACKS)

        stacksBox = CreateFrame("EditBox", nil, restockTab, "InputBoxTemplate")
        stacksBox:SetWidth(30)
        stacksBox:SetHeight(20)
        stacksBox:SetPoint("LEFT", stacksLabel, "RIGHT", 12, 0)
        stacksBox:SetAutoFocus(false)
        stacksBox:SetNumeric(true)
        stacksBox:SetMaxLetters(2)

        local thrownHint = restockTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        thrownHint:SetPoint("TOPLEFT", stacksLabel, "BOTTOMLEFT", 0, -8)
        thrownHint:SetWidth(320)
        thrownHint:SetJustifyH("LEFT")
        thrownHint:SetText(string.format(L.OPT_RESTOCK_THROWN_HINT, RESTOCK_THROWN_MAX_STACKS))

        local function SaveStacks(self)
            local stacks = math.floor(tonumber(self:GetText()) or 1)
            if stacks < 1 then stacks = 1 end
            if stacks > RESTOCK_THROWN_MAX_STACKS then stacks = RESTOCK_THROWN_MAX_STACKS end
            ns.profile.restockThrownStacks = stacks
            self:SetText(tostring(stacks))
        end
        stacksBox:SetScript("OnEnterPressed", function(self) SaveStacks(self); self:ClearFocus() end)
        stacksBox:SetScript("OnEscapePressed", function(self)
            self:SetText(tostring(ns.profile.restockThrownStacks)); self:ClearFocus()
        end)
        stacksBox:SetScript("OnEditFocusLost", SaveStacks)
    end

    -- The amount box is only used when "fill empty slots" is off, and none
    -- of the settings matter while auto-restock itself is off.
    local function SetBoxEnabled(box, on)
        if on then box:EnableMouse(true) else box:ClearFocus(); box:EnableMouse(false) end
        box:SetAlpha(on and 1 or 0.4)
    end
    local function UpdateEnabledState()
        local on = ns.profile.restockEnabled and true or false
        local useAmount = on and not ns.profile.restockFillEmpty
        if on then fillCheck:Enable() else fillCheck:Disable() end
        fillCheck:SetAlpha(on and 1 or 0.5)
        SetBoxEnabled(amountBox, useAmount)
        amountLabel:SetAlpha(useAmount and 1 or 0.5)
        local thrownOn = thrownCheck and ns.profile.restockThrownEnabled and true or false
        if stacksBox then
            SetBoxEnabled(stacksBox, thrownOn)
            stacksLabel:SetAlpha(thrownOn and 1 or 0.5)
        end
        local limitOn = on or thrownOn -- the spending limit covers both
        SetBoxEnabled(goldBox, limitOn)
        SetBoxEnabled(silverBox, limitOn)
        limitLabel:SetAlpha(limitOn and 1 or 0.5)
    end

    enableCheck:SetScript("OnClick", function(self)
        ns.profile.restockEnabled = self:GetChecked() and true or false
        UpdateEnabledState()
    end)
    fillCheck:SetScript("OnClick", function(self)
        ns.profile.restockFillEmpty = self:GetChecked() and true or false
        UpdateEnabledState()
    end)
    if thrownCheck then
        thrownCheck:SetScript("OnClick", function(self)
            ns.profile.restockThrownEnabled = self:GetChecked() and true or false
            UpdateEnabledState()
        end)
    end

    restockTab.RefreshValues = function()
        enableCheck:SetChecked(ns.profile.restockEnabled)
        fillCheck:SetChecked(ns.profile.restockFillEmpty)
        if repairCheck then repairCheck:SetChecked(ns.profile.thrownRepairEnabled) end
        if thrownCheck then
            thrownCheck:SetChecked(ns.profile.restockThrownEnabled)
            local stacks = math.floor(tonumber(ns.profile.restockThrownStacks) or 1)
            if stacks < 1 then stacks = 1 end
            if stacks > RESTOCK_THROWN_MAX_STACKS then stacks = RESTOCK_THROWN_MAX_STACKS end
            ns.profile.restockThrownStacks = stacks
            stacksBox:SetText(tostring(stacks))
        end
        ns.profile.restockAmount = RoundRestockAmount(ns.profile.restockAmount)
        amountBox:SetText(tostring(ns.profile.restockAmount))
        ShowLimit()
        UpdateEnabledState()
    end
end

-- Shared with later files.
ns.BuildRestockTab = BuildRestockTab
