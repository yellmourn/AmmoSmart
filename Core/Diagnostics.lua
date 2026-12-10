--------------------------------------------------------------------------
-- AmmoSmart: Core/Diagnostics.lua
-- Developer diagnostics (not reachable from any command at the moment).
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local GetGlobal = ns.GetGlobal
local SafeCall = ns.SafeCall
local ClassifyWeaponTypeFromText = ns.ClassifyWeaponTypeFromText
local GetRangedWeaponType = ns.GetRangedWeaponType
local scanTooltip = ns.scanTooltip
local ExtractItemID = ns.ExtractItemID
local GetAmmoSlot = ns.GetAmmoSlot
local GetAmmoTextureAndCount = ns.GetAmmoTextureAndCount

local function PrintDiag(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffAS-Diag:|r " .. msg)
end

local function RunDiagnostics(itemIDStr)
    PrintDiag("C_Item exists: " .. tostring(C_Item ~= nil))
    if C_Item then
        PrintDiag("  C_Item.GetItemCount exists: " .. tostring(C_Item.GetItemCount ~= nil))
        PrintDiag("  C_Item.GetItemIconByID exists: " .. tostring(C_Item.GetItemIconByID ~= nil))
        PrintDiag("  C_Item.GetItemInfoInstant exists: " .. tostring(C_Item.GetItemInfoInstant ~= nil))
        PrintDiag("  C_Item.GetItemInfo exists: " .. tostring(C_Item.GetItemInfo ~= nil))
    end

    PrintDiag("C_Container exists: " .. tostring(C_Container ~= nil))
    if C_Container then
        PrintDiag("  C_Container.GetContainerNumSlots exists: " .. tostring(C_Container.GetContainerNumSlots ~= nil))
        PrintDiag("  C_Container.GetContainerItemInfo exists: " .. tostring(C_Container.GetContainerItemInfo ~= nil))
    end
    PrintDiag("GetContainerNumSlots (global) exists: " .. tostring(GetContainerNumSlots ~= nil))
    PrintDiag("GetContainerItemInfo (global) exists: " .. tostring(GetContainerItemInfo ~= nil))

    PrintDiag("C_Macro exists: " .. tostring(C_Macro ~= nil))
    if C_Macro then
        PrintDiag("  C_Macro.GetNumMacroIcons exists: " .. tostring(C_Macro.GetNumMacroIcons ~= nil))
        PrintDiag("  C_Macro.GetMacroIconInfo exists: " .. tostring(C_Macro.GetMacroIconInfo ~= nil))
        PrintDiag("  C_Macro.GetAllMacroIcons exists: " .. tostring(C_Macro.GetAllMacroIcons ~= nil))
    end

    PrintDiag("GetNumMacroIcons exists: " .. tostring(GetNumMacroIcons ~= nil))
    if GetNumMacroIcons then
        local ok, n = pcall(GetNumMacroIcons)
        PrintDiag("  call ok=" .. tostring(ok) .. " count=" .. tostring(n))
    end
    PrintDiag("GetMacroIconInfo exists: " .. tostring(GetMacroIconInfo ~= nil))
    if GetMacroIconInfo then
        local ok, tex = pcall(GetMacroIconInfo, 1)
        PrintDiag("  call(1) ok=" .. tostring(ok) .. " texture=" .. tostring(tex))
    end

    local id = tonumber(itemIDStr)
    if not id then
        PrintDiag("No item ID given - skipping item-icon checks. Use /as debug <itemID>.")
        return
    end

    if C_Item then
        if C_Item.GetItemIconByID then
            local ok, tex = pcall(C_Item.GetItemIconByID, id)
            PrintDiag("C_Item.GetItemIconByID(" .. id .. ") ok=" .. tostring(ok) .. " texture=" .. tostring(tex))
        end
        if C_Item.GetItemInfoInstant then
            local ok, a, b, c, d, e = pcall(C_Item.GetItemInfoInstant, id)
            PrintDiag("C_Item.GetItemInfoInstant(" .. id .. ") ok=" .. tostring(ok) .. " icon(5th val)=" .. tostring(e))
        end
        if C_Item.GetItemInfo then
            local ok, name, link, q, lvl, minlvl, itype, isub, stack, eloc, texture = pcall(C_Item.GetItemInfo, id)
            PrintDiag("C_Item.GetItemInfo(" .. id .. ") ok=" .. tostring(ok) .. " name=" .. tostring(name) .. " texture(10th val)=" .. tostring(texture))
        end
    end

    PrintDiag("GetItemIcon exists: " .. tostring(GetItemIcon ~= nil))
    if GetItemIcon then
        local ok, tex = pcall(GetItemIcon, id)
        PrintDiag("  call(" .. id .. ") ok=" .. tostring(ok) .. " texture=" .. tostring(tex))
    end

    PrintDiag("GetItemInfoInstant exists: " .. tostring(GetItemInfoInstant ~= nil))
    if GetItemInfoInstant then
        local ok, a, b, c, d, e = pcall(GetItemInfoInstant, id)
        PrintDiag("  call(" .. id .. ") ok=" .. tostring(ok) .. " icon(5th val)=" .. tostring(e))
    end

    PrintDiag("GetItemInfo exists: " .. tostring(GetItemInfo ~= nil))
    if GetItemInfo then
        local ok, name, link, q, lvl, minlvl, itype, isub, stack, eloc, texture = pcall(GetItemInfo, id)
        PrintDiag("  call(" .. id .. ") ok=" .. tostring(ok) .. " name=" .. tostring(name) .. " texture(10th val)=" .. tostring(texture))
    end

    -- Bag-scan fallback check: does any bag slot report this itemID?
    local found = false
    for bag = 0, 4 do
        local numSlots
        if C_Container and C_Container.GetContainerNumSlots then
            local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
            if ok then numSlots = n end
        end
        if not numSlots and GetContainerNumSlots then
            local ok, n = pcall(GetContainerNumSlots, bag)
            if ok then numSlots = n end
        end
        numSlots = numSlots or 0
        for slot = 1, numSlots do
            if C_Container and C_Container.GetContainerItemInfo then
                local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
                if ok and info and info.itemID == id then
                    PrintDiag("Found in bag " .. bag .. " slot " .. slot .. " via C_Container, icon=" .. tostring(info.iconFileID))
                    found = true
                end
            end
            if GetContainerItemInfo then
                local ok, slotIcon, _, _, _, _, _, _, _, _, slotItemID = pcall(GetContainerItemInfo, bag, slot)
                if ok and slotItemID == id then
                    PrintDiag("Found in bag " .. bag .. " slot " .. slot .. " via global, icon=" .. tostring(slotIcon))
                    found = true
                end
            end
        end
    end
    if not found then
        PrintDiag("Item " .. id .. " not found in bags via either container API (or neither API exists).")
    end
end

local function RunWeaponDiagnostics()
    local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
    PrintDiag("GetInventorySlotInfo('RangedSlot') = " .. tostring(rangedSlot))
    if not rangedSlot then
        PrintDiag("No RangedSlot on this client - weapon-type detection can't work at all.")
        return
    end

    local itemID = SafeCall(GetInventoryItemID, "player", rangedSlot)
    PrintDiag("GetInventoryItemID('player', " .. rangedSlot .. ") = " .. tostring(itemID))
    if not itemID then
        PrintDiag("Nothing equipped in the ranged slot (or the read failed) - equip a bow/gun/crossbow and retry.")
        return
    end

    local texture = SafeCall(GetInventoryItemTexture, "player", rangedSlot)
    PrintDiag("GetInventoryItemTexture = " .. tostring(texture))
    PrintDiag("Classified from texture = " .. tostring(ClassifyWeaponTypeFromText(texture)))
    PrintDiag("Final GetRangedWeaponType() result = " .. tostring(GetRangedWeaponType()))

    scanTooltip:ClearLines()
    local ok, err = pcall(scanTooltip.SetInventoryItem, scanTooltip, "player", rangedSlot)
    PrintDiag("scanTooltip:SetInventoryItem ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err))))

    local numLines = SafeCall(function() return scanTooltip:NumLines() end)
    PrintDiag("Tooltip line count: " .. tostring(numLines))

    for i = 1, 8 do
        local lineFS = GetGlobal(scanTooltip:GetName() .. "TextLeft" .. i)
        if lineFS then
            local ok2, text = pcall(lineFS.GetText, lineFS)
            PrintDiag("  line " .. i .. ": " .. (ok2 and tostring(text) or ("ERROR: " .. tostring(text))))
        else
            PrintDiag("  line " .. i .. ": (no such FontString global)")
        end
    end
end

local function RunAmmoDiagnostics()
    local slotID = GetAmmoSlot()
    PrintDiag("GetInventorySlotInfo('AmmoSlot') = " .. tostring(slotID))
    if not slotID then
        PrintDiag("No AmmoSlot on this client - ammo tracking can't work at all.")
        return
    end

    local itemID = SafeCall(GetInventoryItemID, "player", slotID)
    PrintDiag("GetInventoryItemID('player', " .. slotID .. ") = " .. tostring(itemID))

    local texture = SafeCall(GetInventoryItemTexture, "player", slotID)
    PrintDiag("GetInventoryItemTexture = " .. tostring(texture))

    local c_itemCount
    if C_Item and C_Item.GetItemCount then
        c_itemCount = SafeCall(C_Item.GetItemCount, itemID)
    end
    PrintDiag("C_Item.GetItemCount(itemID) = " .. tostring(c_itemCount))

    local legacyCount = SafeCall(GetInventoryItemCount, "player", slotID)
    PrintDiag("GetInventoryItemCount('player', " .. slotID .. ") = " .. tostring(legacyCount))

    local finalTexture, finalCount = GetAmmoTextureAndCount(slotID)
    PrintDiag("GetAmmoTextureAndCount() result: texture=" .. tostring(finalTexture) .. " count=" .. tostring(finalCount))
end

-- Prints what the item-info API reports for the equipped ranged weapon,
-- mirroring: /run local l = GetInventoryItemLink("player", 16); if l then
-- print("Weapon Type:", select(7, C_Item.GetItemInfo(l))) end
-- but for the Ranged slot, with every relevant field labeled.
local function RunRangedInfoDiagnostics()
    local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
    PrintDiag("GetInventorySlotInfo('RangedSlot') = " .. tostring(rangedSlot))
    if not rangedSlot then
        PrintDiag("No RangedSlot on this client.")
        return
    end

    local link = SafeCall(GetInventoryItemLink, "player", rangedSlot)
    if not link then
        PrintDiag("No ranged weapon equipped (GetInventoryItemLink returned nothing).")
        return
    end
    PrintDiag("GetInventoryItemLink('player', " .. rangedSlot .. ") = " .. tostring(link))
    PrintDiag("Item ID = " .. tostring(ExtractItemID(link)))

    if C_Item and C_Item.GetItemInfo then
        local name, _, quality, ilvl, minLevel, itemType, itemSubType, stackCount, equipLoc, icon, _, classID, subclassID =
            SafeCall(C_Item.GetItemInfo, link)
        if name then
            PrintDiag("C_Item.GetItemInfo:")
            PrintDiag("  name = " .. tostring(name))
            PrintDiag("  quality = " .. tostring(quality) .. ", itemLevel = " .. tostring(ilvl) .. ", minLevel = " .. tostring(minLevel))
            PrintDiag("  type (6th) = " .. tostring(itemType))
            PrintDiag("  Weapon Type / subType (7th) = " .. tostring(itemSubType))
            PrintDiag("  stackCount = " .. tostring(stackCount) .. ", equipLoc = " .. tostring(equipLoc))
            PrintDiag("  icon = " .. tostring(icon))
            PrintDiag("  classID = " .. tostring(classID) .. ", subclassID = " .. tostring(subclassID))
        else
            PrintDiag("C_Item.GetItemInfo returned nothing (item data may not be cached yet - run the command again in a moment).")
        end
    else
        PrintDiag("C_Item.GetItemInfo does not exist on this client.")
    end

    if C_Item and C_Item.GetItemInfoInstant then
        local _, instType, instSubType, instEquipLoc, instIcon, instClassID, instSubclassID =
            SafeCall(C_Item.GetItemInfoInstant, link)
        PrintDiag("C_Item.GetItemInfoInstant: type = " .. tostring(instType) .. ", subType = " .. tostring(instSubType) ..
            ", equipLoc = " .. tostring(instEquipLoc) .. ", classID = " .. tostring(instClassID) ..
            ", subclassID = " .. tostring(instSubclassID))
    else
        PrintDiag("C_Item.GetItemInfoInstant does not exist on this client.")
    end

    PrintDiag("Addon's own GetRangedWeaponType() = " .. tostring(GetRangedWeaponType()))
end
