--------------------------------------------------------------------------
-- AmmoSmart: Ammo/BossAmmo.lua
-- Boss ammo swaps: targeting a boss out of combat (in a dungeon or raid,
-- or an open-world boss like Azuregos) while other ammo is equipped asks
-- whether to switch to your boss ammo; after the fight it offers to switch
-- back to your trash ammo.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local L = ns.L
local SafeCall = ns.SafeCall
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local IsThrownWeaponEquipped = ns.IsThrownWeaponEquipped
local GetAmmoSlot = ns.GetAmmoSlot
local GetPickerKind = ns.GetPickerKind
local GetWantedPickerKinds = ns.GetWantedPickerKinds
local GetItemDisplayName = ns.GetItemDisplayName
local ReadBagSlot = ns.ReadBagSlot
local GetBagSlotCount = ns.GetBagSlotCount
local EquipPickerEntry = ns.EquipPickerEntry
local GetRangedSlotID = ns.GetRangedSlotID
local Costs = ns.Costs

local BossAmmo = {}
local SWAP_POPUP = "AMMOSMART_BOSS_AMMO"
local askedFor = {} -- boss GUIDs already asked about (Yes or Not now)
-- Set when boss ammo was equipped from the prompt; in the open world the
-- switch-back offer only comes after that (so keeping good ammo equipped
-- while questing doesn't bring it up after every fight).
local swappedForBoss = false

-- The ammo the display is tracking: the Ammo slot, or on the Classic
-- clients an equipped Thrown weapon (they are stacks there).
function BossAmmo.GetEquippedAmmoID()
    if THROWN_USES_STACK_COUNT and IsThrownWeaponEquipped() then
        return SafeCall(GetInventoryItemID, "player", GetRangedSlotID())
    end
    local slot = GetAmmoSlot()
    return slot and SafeCall(GetInventoryItemID, "player", slot) or nil
end

-- First bag slot holding itemID, plus the total in the bags:
-- { itemID, name, count, bag, slot }, or nil if there's none.
function BossAmmo.FindInBags(itemID)
    if not itemID then return nil end
    local found
    for bag = 0, 5 do
        for slot = 1, GetBagSlotCount(bag) do
            local id, count, link = ReadBagSlot(bag, slot)
            if id == itemID then
                if found then
                    found.count = found.count + (count or 1)
                else
                    found = { itemID = id, name = GetItemDisplayName(id, link), count = count or 1, bag = bag, slot = slot }
                end
            end
        end
    end
    return found
end

-- Whether this ammo fits the equipped ranged weapon (arrows for bows and
-- crossbows, bullets for guns, Thrown weapons on the Classic clients).
local function FitsWeapon(itemID)
    local kind = itemID and GetPickerKind(itemID)
    return kind and GetWantedPickerKinds()[kind] and true or false
end

function BossAmmo.Equip(itemID)
    local entry = BossAmmo.FindInBags(itemID)
    if entry then EquipPickerEntry(entry) end -- refuses in combat or with a vendor/bank open
    local db = ns.profile
    swappedForBoss = (db and itemID == db.bossAmmoID) and true or false
end

local function ShowSwapPopup(text, itemID)
    if not (StaticPopupDialogs and StaticPopup_Show) then return end
    if not StaticPopupDialogs[SWAP_POPUP] then
        StaticPopupDialogs[SWAP_POPUP] = {
            text = "%s",
            button1 = L.BUTTON_SWAP,
            button2 = L.BUTTON_NOT_NOW,
            OnAccept = function(self, data) if data then BossAmmo.Equip(data) end end,
            timeout = 0,
            whileDead = false,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show(SWAP_POPUP, text, nil, itemID)
end

local function HideSwapPopup()
    if StaticPopup_Hide then SafeCall(StaticPopup_Hide, SWAP_POPUP) end
end

-- Out of combat: targeting a living, hostile boss (see Costs.IsBossUnit:
-- dungeon/raid bosses and open-world bosses) while other ammo is
-- equipped asks once per boss.
function BossAmmo.OnTargetChanged()
    local db = ns.profile
    if not (db and db.bossAmmoPrompt and db.bossAmmoID) then return end
    if SafeCall(InCombatLockdown) then return end
    if not Costs.IsBossUnit("target") or SafeCall(UnitIsDead, "target") then return end
    if not SafeCall(UnitCanAttack, "player", "target") then return end
    local guid = SafeCall(UnitGUID, "target") or "?"
    if askedFor[guid] then return end
    if BossAmmo.GetEquippedAmmoID() == db.bossAmmoID or not FitsWeapon(db.bossAmmoID) then return end
    local entry = BossAmmo.FindInBags(db.bossAmmoID)
    if not entry then return end
    askedFor[guid] = true
    ShowSwapPopup(string.format(L.POPUP_BOSS_AMMO, entry.name, Costs.FormatCount(entry.count)), entry.itemID)
end

-- Can't swap ammo in combat, so the question goes away when a fight starts.
function BossAmmo.OnCombatStart()
    HideSwapPopup()
end

-- After a fight with boss ammo equipped, offer to switch back to trash
-- ammo: always in a dungeon or raid; in the open world only after boss
-- ammo was equipped from the boss prompt.
function BossAmmo.OnCombatEnd()
    local db = ns.profile
    if not (db and db.bossAmmoPrompt and db.bossAmmoID and db.trashAmmoID) then return end
    if db.trashAmmoID == db.bossAmmoID then return end
    if not (Costs.InGroupInstance() or swappedForBoss) then return end
    if BossAmmo.GetEquippedAmmoID() ~= db.bossAmmoID or not FitsWeapon(db.trashAmmoID) then return end
    local entry = BossAmmo.FindInBags(db.trashAmmoID)
    if not entry then return end
    swappedForBoss = false -- offered once; after that it's up to you
    ShowSwapPopup(string.format(L.POPUP_TRASH_AMMO, entry.name, Costs.FormatCount(entry.count)), entry.itemID)
end

function BossAmmo.OnZoneChanged()
    askedFor = {}
    HideSwapPopup()
end

-- Shared with later files.
ns.BossAmmo = BossAmmo
