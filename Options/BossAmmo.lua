--------------------------------------------------------------------------
-- AmmoSmart: Options/BossAmmo.lua
-- Options: Boss Ammo tab (boss/trash ammo swaps, ammo cost reports and
-- ammo prices).
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local L = ns.L
local GetGlobal = ns.GetGlobal
local FitButtonWidth = ns.FitButtonWidth
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local Profiles = ns.Profiles
local GetItemDisplayName = ns.GetItemDisplayName
local GetWantedPickerKinds = ns.GetWantedPickerKinds
local CollectPickerEntries = ns.CollectPickerEntries
local FormatMoneyColored = ns.FormatMoneyColored
local Costs = ns.Costs
local bossTab = ns.bossTab

-- Dropdown choices: the ammo in your bags of the given kinds, plus any
-- extra item IDs (e.g. the current choice, even if it's all used up).
-- Returns names in order and a name -> itemID lookup.
local function AmmoChoices(kinds, extraIDs, withNone)
    local names, idByName, seen = {}, {}, {}
    if withNone then
        names[1] = L.OPT_AMMO_NONE
        idByName[L.OPT_AMMO_NONE] = false
    end
    local function add(itemID, name)
        if not itemID or seen[itemID] then return end
        seen[itemID] = true
        name = name or GetItemDisplayName(itemID)
        if idByName[name] ~= nil then name = name .. " (" .. itemID .. ")" end
        names[#names + 1] = name
        idByName[name] = itemID
    end
    for _, entry in ipairs(CollectPickerEntries(kinds)) do add(entry.itemID, entry.name) end
    for _, itemID in ipairs(extraIDs or {}) do add(itemID) end
    return names, idByName
end

local function NameOf(itemID)
    return itemID and GetItemDisplayName(itemID) or L.OPT_AMMO_NONE
end

local function BuildBossAmmoTab()
    if not (UIDropDownMenu_Initialize and Profiles.MakeDropdown) then return end
    local tab = bossTab

    -- ---- Boss / trash ammo ----
    local promptCheck = CreateFrame("CheckButton", "AmmoSmartBossPromptCheck", tab, "UICheckButtonTemplate")
    promptCheck:SetPoint("TOPLEFT", 16, -16)
    GetGlobal(promptCheck:GetName() .. "Text"):SetText(L.OPT_BOSS_PROMPT)
    promptCheck:SetScript("OnClick", function(self)
        ns.profile.bossAmmoPrompt = self:GetChecked() and true or false
    end)

    local promptHint = tab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    promptHint:SetPoint("TOPLEFT", promptCheck, "BOTTOMLEFT", 4, -2)
    promptHint:SetWidth(440)
    promptHint:SetJustifyH("LEFT")
    promptHint:SetText(L.OPT_BOSS_PROMPT_HINT)

    local function MakeAmmoPicker(globalName, labelText, anchor, yOffset, key)
        local label = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOffset)
        label:SetText(labelText)
        local idByName = {}
        local dropdown = Profiles.MakeDropdown(globalName, tab,
            function()
                local names
                names, idByName = AmmoChoices(GetWantedPickerKinds(), { ns.profile[key] }, true)
                return names
            end,
            function(name)
                local itemID = idByName[name]
                ns.profile[key] = itemID or nil
                UIDropDownMenu_SetText(GetGlobal(globalName), NameOf(ns.profile[key]))
            end,
            function(name) return (idByName[name] or nil) == ns.profile[key] end)
        dropdown:SetPoint("TOPLEFT", label, "BOTTOMLEFT", -16, -2)
        return label, dropdown
    end
    local bossLabel, bossDropdown = MakeAmmoPicker("AmmoSmartBossAmmoDropdown", L.OPT_BOSS_AMMO, promptHint, -14, "bossAmmoID")
    local trashLabel, trashDropdown = MakeAmmoPicker("AmmoSmartTrashAmmoDropdown", L.OPT_TRASH_AMMO, bossLabel, -42, "trashAmmoID")

    -- ---- Cost reports ----
    local costCheck = CreateFrame("CheckButton", "AmmoSmartCostChatCheck", tab, "UICheckButtonTemplate")
    costCheck:SetPoint("TOPLEFT", trashLabel, "BOTTOMLEFT", -4, -46)
    GetGlobal(costCheck:GetName() .. "Text"):SetText(L.OPT_COST_CHAT)
    costCheck:SetScript("OnClick", function(self)
        ns.profile.costChat = self:GetChecked() and true or false
    end)

    local costHint = tab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    costHint:SetPoint("TOPLEFT", costCheck, "BOTTOMLEFT", 4, -2)
    costHint:SetWidth(440)
    costHint:SetJustifyH("LEFT")
    costHint:SetText(L.OPT_COST_CHAT_HINT)

    -- ---- Ammo prices ----
    local priceItemID -- the ammo whose price is shown below
    local priceLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    priceLabel:SetPoint("TOPLEFT", costHint, "BOTTOMLEFT", 0, -14)
    priceLabel:SetText(L.OPT_PRICE_AMMO)

    local perLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    perLabel:SetPoint("TOPLEFT", priceLabel, "BOTTOMLEFT", 0, -40)
    perLabel:SetText(string.format(L.OPT_PRICE_PER, Costs.MANUAL_PRICE_PER))

    local function MakeCoinBox(anchor, width, maxLetters, coinTexture)
        local box = CreateFrame("EditBox", nil, tab, "InputBoxTemplate")
        box:SetWidth(width)
        box:SetHeight(20)
        box:SetPoint("LEFT", anchor, "RIGHT", 12, 0)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetMaxLetters(maxLetters)
        local coin = tab:CreateTexture(nil, "ARTWORK")
        coin:SetWidth(13)
        coin:SetHeight(13)
        coin:SetPoint("LEFT", box, "RIGHT", 2, 0)
        coin:SetTexture(coinTexture)
        return box, coin
    end
    local goldBox, goldCoin = MakeCoinBox(perLabel, 40, 4, "Interface\\MoneyFrame\\UI-GoldIcon")
    local silverBox, silverCoin = MakeCoinBox(goldCoin, 26, 2, "Interface\\MoneyFrame\\UI-SilverIcon")
    local copperBox = MakeCoinBox(silverCoin, 26, 2, "Interface\\MoneyFrame\\UI-CopperIcon")
    local coinBoxes = { goldBox, silverBox, copperBox }

    local priceInfo = tab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    priceInfo:SetPoint("TOPLEFT", perLabel, "BOTTOMLEFT", 0, -8)
    priceInfo:SetWidth(440)
    priceInfo:SetJustifyH("LEFT")

    local function ShowPrice()
        local manual = priceItemID and Costs.GetManualPrice(priceItemID) or 0
        goldBox:SetText(tostring(math.floor(manual / 10000)))
        silverBox:SetText(tostring(math.floor((manual % 10000) / 100)))
        copperBox:SetText(tostring(manual % 100))
        for _, box in ipairs(coinBoxes) do
            if priceItemID then box:Enable() else box:Disable() end
            box:SetAlpha(priceItemID and 1 or 0.5)
        end
        perLabel:SetAlpha(priceItemID and 1 or 0.5)
        local vendor = priceItemID and Costs.GetVendorPrice(priceItemID)
        if not priceItemID then
            priceInfo:SetText("")
        elseif vendor then
            priceInfo:SetText(string.format(L.OPT_PRICE_VENDOR, FormatMoneyColored(vendor * Costs.MANUAL_PRICE_PER + 0.5), Costs.MANUAL_PRICE_PER))
        else
            priceInfo:SetText(L.OPT_PRICE_NO_VENDOR)
        end
    end
    local function SavePrice()
        if not priceItemID then return end
        local gold = tonumber(goldBox:GetText()) or 0
        local silver = math.min(tonumber(silverBox:GetText()) or 0, 99)
        local copper = math.min(tonumber(copperBox:GetText()) or 0, 99)
        Costs.SetManualPrice(priceItemID, gold * 10000 + silver * 100 + copper)
        ShowPrice()
    end
    for _, box in ipairs(coinBoxes) do
        box:SetScript("OnEnterPressed", function(self) SavePrice(); self:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(self) ShowPrice(); self:ClearFocus() end)
        box:SetScript("OnEditFocusLost", SavePrice)
    end

    local priceIDByName = {}
    local priceDropdown = Profiles.MakeDropdown("AmmoSmartAmmoPriceDropdown", tab,
        function()
            local kinds = { ARROW = true, BULLET = true, THROWN = THROWN_USES_STACK_COUNT or nil }
            local extra = Costs.GetPricedItemIDs()
            extra[#extra + 1] = ns.profile.bossAmmoID
            extra[#extra + 1] = ns.profile.trashAmmoID
            local names
            names, priceIDByName = AmmoChoices(kinds, extra, false)
            return names
        end,
        function(name)
            priceItemID = priceIDByName[name]
            UIDropDownMenu_SetText(GetGlobal("AmmoSmartAmmoPriceDropdown"), name)
            ShowPrice()
        end,
        function(name) return priceIDByName[name] == priceItemID end)
    priceDropdown:SetPoint("TOPLEFT", priceLabel, "BOTTOMLEFT", -16, -2)

    -- ---- This session ----
    local sessionText = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    sessionText:SetPoint("TOPLEFT", priceInfo, "BOTTOMLEFT", 0, -22)
    sessionText:SetWidth(340)
    sessionText:SetJustifyH("LEFT")

    local resetBtn = CreateFrame("Button", nil, tab, "UIPanelButtonTemplate")
    resetBtn:SetWidth(80)
    resetBtn:SetHeight(22)
    resetBtn:SetPoint("LEFT", sessionText, "RIGHT", 8, 0)
    resetBtn:SetText(L.OPT_SESSION_RESET)
    FitButtonWidth(resetBtn, 80, 160)

    local function ShowSession()
        local s = Costs.Session()
        if Costs.TotalCount(s) > 0 then
            sessionText:SetText(string.format(L.OPT_SESSION, Costs.Describe(s, false)))
        else
            sessionText:SetText(L.OPT_SESSION_NONE)
        end
    end
    resetBtn:SetScript("OnClick", function()
        Costs.ResetSession()
        ShowSession()
    end)

    tab.RefreshValues = function()
        promptCheck:SetChecked(ns.profile.bossAmmoPrompt)
        costCheck:SetChecked(ns.profile.costChat ~= false)
        UIDropDownMenu_SetText(bossDropdown, NameOf(ns.profile.bossAmmoID))
        UIDropDownMenu_SetText(trashDropdown, NameOf(ns.profile.trashAmmoID))
        UIDropDownMenu_SetText(priceDropdown, priceItemID and GetItemDisplayName(priceItemID) or L.OPT_PRICE_CHOOSE)
        ShowPrice()
        ShowSession()
    end
    tab.RefreshValues()
end

-- Shared with later files.
ns.BuildBossAmmoTab = BuildBossAmmoTab
