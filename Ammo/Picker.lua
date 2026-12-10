--------------------------------------------------------------------------
-- AmmoSmart: Ammo/Picker.lua
-- Ammo picker: left-click the on-screen icon to choose ammo from your bags.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local Chat = ns.Chat
local L = ns.L
local SafeCall = ns.SafeCall
local SetSolidColor = ns.SetSolidColor
local ItemInfoFull = ns.ItemInfoFull
local ItemInfoInstant = ns.ItemInfoInstant
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local GetRangedWeaponType = ns.GetRangedWeaponType
local THROWN_SUBCLASS_ID = ns.THROWN_SUBCLASS_ID
local WEAPON_CLASS_ID = ns.WEAPON_CLASS_ID
local GetIconFromItemID = ns.GetIconFromItemID
local frame = ns.frame

-- ---------------------------------------------------------------------
-- Ammo picker: left-click the on-screen icon to list the ammo in your
-- bags that works with your equipped ranged weapon, and click one to
-- equip it.
--   Bow / Crossbow equipped      -> Arrows only
--   Gun equipped                 -> Bullets only
--   Anything else (no ranged weapon, thrown, unknown) -> nothing to pick
-- ---------------------------------------------------------------------

ns.frameDragged = false -- set while dragging so the drag's mouse-up doesn't open the picker

local PROJECTILE_CLASS_ID = 6
local PICKER_KIND_BY_PROJECTILE_SUBCLASS = { [2] = "ARROW", [3] = "BULLET" }
local PICKER_MAX_ROWS = 12
local PICKER_ROW_HEIGHT = 24

local function ClassifyPickerKindFromText(text)
    if not text then return nil end
    local lower = tostring(text):lower()
    if lower:find("arrow") then return "ARROW" end
    if lower:find("bullet") then return "BULLET" end
    if lower:find("thrown") then return "THROWN" end
    return nil
end

local pickerKindCache = {} -- itemID -> kind (only positive results are cached)

-- Returns "ARROW", "BULLET", "THROWN", or nil if the item isn't one of those.
local function GetPickerKind(itemID)
    if pickerKindCache[itemID] then return pickerKindCache[itemID] end

    local kind
    do
        local _, _, subType, _, _, classID, subclassID = ItemInfoInstant(itemID)
        if classID == PROJECTILE_CLASS_ID and PICKER_KIND_BY_PROJECTILE_SUBCLASS[subclassID] then
            kind = PICKER_KIND_BY_PROJECTILE_SUBCLASS[subclassID]
        elseif classID == WEAPON_CLASS_ID and subclassID == THROWN_SUBCLASS_ID then
            kind = "THROWN"
        elseif classID == nil or classID == PROJECTILE_CLASS_ID then
            kind = ClassifyPickerKindFromText(subType)
        end
    end
    if not kind then
        local _, _, _, _, _, _, subType, _, _, _, _, classID, subclassID = ItemInfoFull(itemID)
        if classID == PROJECTILE_CLASS_ID and PICKER_KIND_BY_PROJECTILE_SUBCLASS[subclassID] then
            kind = PICKER_KIND_BY_PROJECTILE_SUBCLASS[subclassID]
        elseif classID == WEAPON_CLASS_ID and subclassID == THROWN_SUBCLASS_ID then
            kind = "THROWN"
        elseif classID == nil or classID == PROJECTILE_CLASS_ID then
            kind = ClassifyPickerKindFromText(subType)
        end
    end

    if kind then pickerKindCache[itemID] = kind end
    return kind
end

-- Which kinds of item suit the currently equipped ranged weapon.
--   Bow / Crossbow  -> Arrows        Gun -> Bullets
--   Classic clients, no bow/crossbow/gun (none or Thrown) -> Thrown weapons
local function GetWantedPickerKinds()
    local weaponType = GetRangedWeaponType()
    if weaponType == "BOW" or weaponType == "CROSSBOW" then
        return { ARROW = true }
    elseif weaponType == "GUN" then
        return { BULLET = true }
    end
    -- No bow/crossbow/gun equipped. On the Classic clients that means no
    -- ranged weapon or a Thrown weapon, and Thrown weapons are the "ammo" there,
    -- so offer those. On WoW: Forever Thrown weapons aren't ammo, so
    -- there's nothing to pick.
    if THROWN_USES_STACK_COUNT then
        return { THROWN = true }
    end
    return {}
end

-- Reads one bag slot: itemID, stack count, hyperlink, icon (all may be nil).
local function ReadBagSlot(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
        if type(info) == "table" and info.itemID then
            return info.itemID, info.stackCount or 1, info.hyperlink, info.iconFileID
        end
    end
    local icon, count, _, _, _, _, link, _, _, itemID = SafeCall(GetContainerItemInfo, bag, slot)
    if itemID then
        return itemID, count or 1, link, icon
    end
    return nil
end

local function GetBagSlotCount(bag)
    local n
    if C_Container and C_Container.GetContainerNumSlots then
        n = SafeCall(C_Container.GetContainerNumSlots, bag)
    end
    if not n then
        n = SafeCall(GetContainerNumSlots, bag)
    end
    return n or 0
end

local function GetItemDisplayName(itemID, link)
    if link then
        local fromLink = link:match("%[(.-)%]")
        if fromLink then return fromLink end
    end
    if C_Item and C_Item.GetItemNameByID then
        local name = SafeCall(C_Item.GetItemNameByID, itemID)
        if name then return name end
    end
    return "Item " .. tostring(itemID)
end

-- Scans the bags and returns a list of { itemID, name, count, icon, bag,
-- slot, kind } (one per distinct item, stacks summed), sorted by name.
local function CollectPickerEntries(wanted)
    local byID, list = {}, {}
    for bag = 0, 5 do
        for slot = 1, GetBagSlotCount(bag) do
            local itemID, count, link, icon = ReadBagSlot(bag, slot)
            if itemID then
                local entry = byID[itemID]
                if entry then
                    entry.count = entry.count + count
                else
                    local kind = GetPickerKind(itemID)
                    if kind and wanted[kind] then
                        entry = {
                            itemID = itemID,
                            name = GetItemDisplayName(itemID, link),
                            count = count,
                            icon = icon or GetIconFromItemID(itemID),
                            bag = bag,
                            slot = slot,
                            kind = kind,
                        }
                        byID[itemID] = entry
                        list[#list + 1] = entry
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local ammoMenu = CreateFrame("Frame", "AmmoSmartAmmoMenu", UIParent)
ammoMenu:SetFrameStrata("DIALOG")
ammoMenu:SetWidth(230)
ammoMenu:SetHeight(60)
ammoMenu:EnableMouse(true)
ammoMenu:Hide()

local ammoMenuBG = ammoMenu:CreateTexture(nil, "BACKGROUND")
ammoMenuBG:SetAllPoints(ammoMenu)
SetSolidColor(ammoMenuBG, 0.05, 0.05, 0.08, 0.92)

local ammoMenuTitle = ammoMenu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
ammoMenuTitle:SetPoint("TOPLEFT", 10, -8)

local ammoMenuEmpty = ammoMenu:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
ammoMenuEmpty:SetPoint("TOPLEFT", 10, -30)
ammoMenuEmpty:SetWidth(210)
ammoMenuEmpty:SetJustifyH("LEFT")

local ammoMenuMore = ammoMenu:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
ammoMenuMore:SetJustifyH("LEFT")

local ammoMenuRows = {}

local function HideAmmoMenu()
    ammoMenu:Hide()
end

local function EquipPickerEntry(entry)
    if SafeCall(InCombatLockdown) then
        Chat(L.MSG_NO_AMMO_COMBAT)
        return
    end
    -- UseContainerItem would sell/bank the item if one of these is open.
    if (MerchantFrame and MerchantFrame:IsShown()) or (BankFrame and BankFrame:IsShown()) then
        Chat(L.MSG_CLOSE_VENDOR)
        return
    end
    -- Bags may have shifted since the list was built; make sure the slot
    -- still holds the item we're about to use.
    local currentID = ReadBagSlot(entry.bag, entry.slot)
    if currentID ~= entry.itemID then
        Chat(L.MSG_BAGS_CHANGED)
        return
    end
    if C_Container and C_Container.UseContainerItem then
        SafeCall(C_Container.UseContainerItem, entry.bag, entry.slot)
    elseif UseContainerItem then
        SafeCall(UseContainerItem, entry.bag, entry.slot)
    end
end

local function GetPickerRow(index)
    local row = ammoMenuRows[index]
    if row then return row end

    row = CreateFrame("Button", nil, ammoMenu)
    row:SetHeight(PICKER_ROW_HEIGHT)
    row:SetWidth(218)
    row:SetPoint("TOPLEFT", ammoMenu, "TOPLEFT", 6, -28 - (index - 1) * PICKER_ROW_HEIGHT)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.iconTex = row:CreateTexture(nil, "ARTWORK")
    row.iconTex:SetWidth(20)
    row.iconTex:SetHeight(20)
    row.iconTex:SetPoint("LEFT", 2, 0)
    row.iconTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.countFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.countFS:SetPoint("RIGHT", -4, 0)

    row.nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.nameFS:SetPoint("LEFT", row.iconTex, "RIGHT", 6, 0)
    row.nameFS:SetPoint("RIGHT", row.countFS, "LEFT", -6, 0)
    row.nameFS:SetJustifyH("LEFT")

    row:SetScript("OnClick", function(self)
        if self.entry then
            EquipPickerEntry(self.entry)
        end
        HideAmmoMenu()
    end)

    ammoMenuRows[index] = row
    return row
end

local function RefreshAmmoMenu()
    local wanted = GetWantedPickerKinds()

    ammoMenuTitle:SetText(L.PICKER_TITLE)

    local entries = CollectPickerEntries(wanted)
    local shown = math.min(#entries, PICKER_MAX_ROWS)

    for i = 1, shown do
        local entry = entries[i]
        local row = GetPickerRow(i)
        row.entry = entry
        row.iconTex:SetTexture(entry.icon)
        row.nameFS:SetText(entry.name)
        row.countFS:SetText(tostring(entry.count))
        row:Show()
    end
    for i = shown + 1, #ammoMenuRows do
        ammoMenuRows[i].entry = nil
        ammoMenuRows[i]:Hide()
    end

    ammoMenuEmpty:SetText("")
    ammoMenuMore:SetText("")
    local height
    if #entries == 0 then
        if next(wanted) then
            if wanted.THROWN then
                ammoMenuEmpty:SetText(L.PICKER_EMPTY_THROWN)
            else
                ammoMenuEmpty:SetText(L.PICKER_EMPTY_NONE)
            end
        else
            ammoMenuEmpty:SetText(L.PICKER_EQUIP_WEAPON)
        end
        -- Translated messages can wrap onto more lines than the English
        -- text, so size the empty-state menu to fit what was written.
        local textHeight = ammoMenuEmpty.GetStringHeight and ammoMenuEmpty:GetStringHeight()
        height = math.max(70, (tonumber(textHeight) or 0) + 42)
    else
        height = 34 + shown * PICKER_ROW_HEIGHT
        if #entries > shown then
            ammoMenuMore:SetPoint("TOPLEFT", ammoMenu, "TOPLEFT", 10, -(height - 2))
            ammoMenuMore:SetText(string.format(L.PICKER_MORE, #entries - shown))
            height = height + 16
        end
    end
    ammoMenu:SetHeight(height)
end

local function ShowAmmoMenu()
    RefreshAmmoMenu()

    -- Open below the icon, or above it if the icon is in the lower half
    -- of the screen.
    ammoMenu:ClearAllPoints()
    local _, centerY = frame:GetCenter()
    local screenHeight = UIParent:GetHeight()
    if centerY and screenHeight and centerY < screenHeight / 2 then
        ammoMenu:SetPoint("BOTTOM", frame, "TOP", 0, 22)
    else
        ammoMenu:SetPoint("TOP", frame, "BOTTOM", 0, -4)
    end
    ammoMenu:Show()
end

local function ToggleAmmoMenu()
    if ammoMenu:IsShown() then
        HideAmmoMenu()
    else
        ShowAmmoMenu()
    end
end

local function RefreshAmmoMenuIfShown()
    if ammoMenu:IsShown() then
        RefreshAmmoMenu()
    end
end

if UISpecialFrames then
    table.insert(UISpecialFrames, "AmmoSmartAmmoMenu") -- Escape closes it
end

-- Shared with later files.
ns.CollectPickerEntries = CollectPickerEntries
ns.EquipPickerEntry = EquipPickerEntry
ns.GetBagSlotCount = GetBagSlotCount
ns.GetItemDisplayName = GetItemDisplayName
ns.GetWantedPickerKinds = GetWantedPickerKinds
ns.ReadBagSlot = ReadBagSlot
ns.GetPickerKind = GetPickerKind
ns.HideAmmoMenu = HideAmmoMenu
ns.RefreshAmmoMenuIfShown = RefreshAmmoMenuIfShown
ns.ToggleAmmoMenu = ToggleAmmoMenu
