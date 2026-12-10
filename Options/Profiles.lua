--------------------------------------------------------------------------
-- AmmoSmart: Options/Profiles.lua
-- Options: Profiles tab.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local Chat = ns.Chat
local DeepCopy = ns.DeepCopy
local FitButtonWidth = ns.FitButtonWidth
local L = ns.L
local Profiles = ns.Profiles
local ApplyIconSize = ns.ApplyIconSize
local ApplyLockState = ns.ApplyLockState
local ApplyOnScreenIconVisibility = ns.ApplyOnScreenIconVisibility
local ApplyPosition = ns.ApplyPosition
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay
local tabFrames = ns.tabFrames

-- ---- Profiles tab ----
-- Choose, create, copy, reset and delete profiles (see Profiles above).

-- Re-applies everything after the current profile changes.
function Profiles.Apply()
    ApplyPosition()
    ApplyIconSize()
    ApplyLockState()
    ApplyOnScreenIconVisibility()
    UpdateAmmoDisplay()
    for _, tabFrame in ipairs(tabFrames) do
        if tabFrame.RefreshValues then tabFrame.RefreshValues() end
    end
end

-- Yes/No confirmation; onYes runs only on Yes.
function Profiles.Confirm(text, onYes)
    if not (StaticPopupDialogs and StaticPopup_Show) then return end
    local key = "AMMOSMART_PROFILE_CONFIRM"
    if not StaticPopupDialogs[key] then
        StaticPopupDialogs[key] = {
            text = "%s",
            button1 = YES or "Yes",
            button2 = NO or "No",
            OnAccept = function(self, data) if data then data() end end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show(key, text, nil, onYes)
end

-- A dropdown listing getItems(); picking one calls onPick(name).
function Profiles.MakeDropdown(globalName, parent, getItems, onPick, isChecked)
    local dd = CreateFrame("Frame", globalName, parent, "UIDropDownMenuTemplate")
    UIDropDownMenu_SetWidth(dd, 200)
    UIDropDownMenu_Initialize(dd, function(self, level)
        local items = getItems()
        if #items == 0 then
            local info = UIDropDownMenu_CreateInfo()
            info.text = L.OPT_PROFILE_NONE
            info.disabled = true
            info.notCheckable = true
            UIDropDownMenu_AddButton(info, level)
            return
        end
        for _, name in ipairs(items) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = name
            if isChecked then
                info.checked = isChecked(name)
            else
                info.notCheckable = true
            end
            info.func = function()
                if CloseDropDownMenus then CloseDropDownMenus() end
                onPick(name)
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    return dd
end

function Profiles.BuildTab()
    local tab = Profiles.tab
    if not (UIDropDownMenu_Initialize and UIDropDownMenu_CreateInfo) then return end

    local function OtherProfiles(includeDefault)
        local list, current = {}, Profiles.GetCurrentName()
        for _, name in ipairs(Profiles.GetNames()) do
            if name ~= current and (includeDefault or name ~= Profiles.DEFAULT) then
                list[#list + 1] = name
            end
        end
        return list
    end

    local currentText = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    currentText:SetPoint("TOPLEFT", 20, -20)
    currentText:SetWidth(380)
    currentText:SetJustifyH("LEFT")

    local hint = tab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", currentText, "BOTTOMLEFT", 0, -6)
    hint:SetWidth(370)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.OPT_PROFILE_HINT)

    -- Use profile
    local useLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    useLabel:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -16)
    useLabel:SetText(L.OPT_PROFILE_USE)
    local useDropdown = Profiles.MakeDropdown("AmmoSmartProfileUseDropdown", tab,
        function() return Profiles.GetNames() end,
        function(name)
            Profiles.Set(name)
            Profiles.Apply()
        end,
        function(name) return name == Profiles.GetCurrentName() end)
    useDropdown:SetPoint("TOPLEFT", useLabel, "BOTTOMLEFT", -16, -2)

    -- New profile
    local newLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    newLabel:SetPoint("TOPLEFT", useLabel, "BOTTOMLEFT", 0, -42)
    newLabel:SetText(L.OPT_PROFILE_NEW)

    local newBox = CreateFrame("EditBox", nil, tab, "InputBoxTemplate")
    newBox:SetWidth(180)
    newBox:SetHeight(20)
    newBox:SetPoint("TOPLEFT", newLabel, "BOTTOMLEFT", 6, -6)
    newBox:SetAutoFocus(false)
    newBox:SetMaxLetters(32)

    local createBtn = CreateFrame("Button", nil, tab, "UIPanelButtonTemplate")
    createBtn:SetWidth(80)
    createBtn:SetHeight(22)
    createBtn:SetPoint("LEFT", newBox, "RIGHT", 8, 0)
    createBtn:SetText(L.OPT_PROFILE_CREATE)
    FitButtonWidth(createBtn, 80, 160)

    local function CreateProfile()
        local name = (newBox:GetText() or ""):gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", "")
        newBox:ClearFocus()
        if name == "" then return end
        if AmmoSmartDB.profiles[name] then
            Chat(string.format(L.MSG_PROFILE_EXISTS, name))
            return
        end
        AmmoSmartDB.profiles[name] = DeepCopy(ns.profile) -- starts from the current settings
        newBox:SetText("")
        Profiles.Set(name)
        Profiles.Apply()
    end
    createBtn:SetScript("OnClick", CreateProfile)
    newBox:SetScript("OnEnterPressed", CreateProfile)
    newBox:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)

    local newHint = tab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    newHint:SetPoint("TOPLEFT", newBox, "BOTTOMLEFT", -6, -4)
    newHint:SetWidth(370)
    newHint:SetJustifyH("LEFT")
    newHint:SetText(L.OPT_PROFILE_NEW_HINT)

    -- Copy settings from
    local copyLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    copyLabel:SetPoint("TOPLEFT", newHint, "BOTTOMLEFT", 0, -16)
    copyLabel:SetText(L.OPT_PROFILE_COPY)
    local copyDropdown = Profiles.MakeDropdown("AmmoSmartProfileCopyDropdown", tab,
        function() return OtherProfiles(true) end,
        function(name)
            local current = Profiles.GetCurrentName()
            Profiles.Confirm(string.format(L.POPUP_PROFILE_COPY, name, current), function()
                local source = AmmoSmartDB.profiles[name]
                if source then
                    Profiles.ReplaceCurrent(source)
                    Profiles.Apply()
                end
            end)
        end)
    copyDropdown:SetPoint("TOPLEFT", copyLabel, "BOTTOMLEFT", -16, -2)

    -- Delete profile
    local deleteLabel = tab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    deleteLabel:SetPoint("TOPLEFT", copyLabel, "BOTTOMLEFT", 0, -42)
    deleteLabel:SetText(L.OPT_PROFILE_DELETE)
    local deleteDropdown = Profiles.MakeDropdown("AmmoSmartProfileDeleteDropdown", tab,
        function() return OtherProfiles(false) end,
        function(name)
            Profiles.Confirm(string.format(L.POPUP_PROFILE_DELETE, name), function()
                AmmoSmartDB.profiles[name] = nil
                -- Characters that used it get their own copy of Default
                -- the next time they log in.
                for character, used in pairs(AmmoSmartDB.profileKeys) do
                    if used == name then AmmoSmartDB.profileKeys[character] = nil end
                end
                Profiles.Apply()
            end)
        end)
    deleteDropdown:SetPoint("TOPLEFT", deleteLabel, "BOTTOMLEFT", -16, -2)

    -- Reset current profile
    local resetBtn = CreateFrame("Button", nil, tab, "UIPanelButtonTemplate")
    resetBtn:SetWidth(140)
    resetBtn:SetHeight(22)
    resetBtn:SetPoint("TOPLEFT", deleteLabel, "BOTTOMLEFT", 0, -44)
    resetBtn:SetText(L.OPT_PROFILE_RESET)
    FitButtonWidth(resetBtn, 140, 260)
    resetBtn:SetScript("OnClick", function()
        Profiles.Confirm(string.format(L.POPUP_PROFILE_RESET, Profiles.GetCurrentName()), function()
            Profiles.ReplaceCurrent(nil)
            Profiles.Apply()
        end)
    end)

    tab.RefreshValues = function()
        currentText:SetText(string.format(L.OPT_PROFILE_CURRENT, "|cffffffff" .. Profiles.GetCurrentName() .. "|r"))
        UIDropDownMenu_SetText(useDropdown, Profiles.GetCurrentName())
        UIDropDownMenu_SetText(copyDropdown, L.OPT_PROFILE_CHOOSE)
        UIDropDownMenu_SetText(deleteDropdown, L.OPT_PROFILE_CHOOSE)
    end
    tab.RefreshValues()
end
