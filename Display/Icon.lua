--------------------------------------------------------------------------
-- AmmoSmart: Display/Icon.lua
-- The on-screen ammo icon: its frame, count and LOW/OUT text, updates,
-- position, size and lock.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local L = ns.L
local SafeCall = ns.SafeCall
local unpack = ns.unpack
local THROWN_USES_STACK_COUNT = ns.THROWN_USES_STACK_COUNT
local GetRangedWeaponType = ns.GetRangedWeaponType
local IsThrownWeaponEquipped = ns.IsThrownWeaponEquipped
local DEFAULT_ICON = ns.DEFAULT_ICON
local ICON_NO_WEAPON = ns.ICON_NO_WEAPON
local ICON_OUT_POUCH = ns.ICON_OUT_POUCH
local ICON_OUT_QUIVER = ns.ICON_OUT_QUIVER
local brokerObj = ns.brokerObj
local GetBrokerIcon = ns.GetBrokerIcon
local SetBrokerIcon = ns.SetBrokerIcon

-- ---------------------------------------------------------------------
-- Main Frame (the on-screen icon)
-- ---------------------------------------------------------------------

local frame = CreateFrame("Button", "AmmoSmartFrame", UIParent)
frame:SetFrameStrata("MEDIUM")
frame:SetMovable(true)
frame:RegisterForDrag("LeftButton")

local icon = frame:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints(frame)
icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trim default icon border
frame.icon = icon

-- No decorative border texture: the ornamental "slot" art (e.g.
-- UI-Quickslot2) is a fixed-proportion asset that doesn't scale
-- cleanly with a user-adjustable icon size, so it's left out entirely
-- and only the plain icon is shown.

local countText = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
countText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 2, -2)
frame.countText = countText

-- Status text ("LOW" / "OUT"), shown just above the icon. Its font size
-- scales with the icon (see ApplyIconSize) and is centered above it.
local statusText = frame:CreateFontString(nil, "OVERLAY")
statusText:SetPoint("BOTTOM", frame, "TOP", 0, 2)
statusText:SetJustifyH("CENTER")
statusText:Hide()
frame.statusText = statusText


-- Core update logic
-- ---------------------------------------------------------------------

local ammoSlotAvailable = nil
local ammoSlotID = nil

local function GetAmmoSlot()
    if ammoSlotAvailable == false then return nil end
    if ammoSlotID then return ammoSlotID end

    local slotID = SafeCall(GetInventorySlotInfo, "AmmoSlot")
    if slotID then
        ammoSlotID = slotID
        ammoSlotAvailable = true
        return slotID
    end
    ammoSlotAvailable = false
    return nil
end

local function GetAmmoTextureAndCount(slotID)
    local texture, count

    local itemID = SafeCall(GetInventoryItemID, "player", slotID)
    if itemID then
        texture = SafeCall(GetInventoryItemTexture, "player", slotID)
    end

    if C_Item and C_Item.GetItemCount then
        count = SafeCall(C_Item.GetItemCount, itemID)
    end
    if not count then
        count = SafeCall(GetInventoryItemCount, "player", slotID)
    end

    return texture, count or 0
end

-- State for the "only show when low or out" option. ApplyOnScreenIconVisibility
-- is defined further down (it needs the frame); it is declared here so
-- UpdateAmmoDisplay can call it.
local ApplyOnScreenIconVisibility
local ammoNeedsAttention = false -- true when ammo is at/below the threshold or empty
ns.optionsPanelOpen = false   -- icon stays visible while options are open so it can be positioned

-- Broker text in the same color as the on-screen count: the text color
-- normally, the low-ammo color when low or out (DataBroker displays
-- support |cAARRGGBB color codes).
local function ColorBrokerText(text, color)
    color = color or { r = 1, g = 1, b = 1 }
    local function hex(v) return math.floor(math.max(0, math.min(1, tonumber(v) or 1)) * 255 + 0.5) end
    return string.format("|cff%02x%02x%02x%s|r", hex(color.r), hex(color.g), hex(color.b), tostring(text))
end

local function UpdateAmmoDisplay()
    local db = ns.profile

    -- Thrown weapon equipped (WoW: Forever; on the Classic clients Thrown weapons
    -- are counted like ammo further down): thrown weapons use their durability as their
    -- "ammo", so show the weapon's own icon with its current durability
    -- (just the current number, e.g. 175 for 175/200) in the same font and
    -- colors as the ammo count. LOW/OUT follow the thrown durability
    -- threshold instead of the ammo threshold.
    if IsThrownWeaponEquipped() and not THROWN_USES_STACK_COUNT then
        local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
        local weaponTexture = rangedSlot and SafeCall(GetInventoryItemTexture, "player", rangedSlot)
        icon:SetTexture(weaponTexture or DEFAULT_ICON)

        local durability = rangedSlot and SafeCall(GetInventoryItemDurability, rangedSlot)
        local brokerText = ColorBrokerText(L.BROKER_THROWN, db.textColor) -- fallback when no durability reading is available
        if type(durability) == "number" then
            durability = math.floor(durability + 0.5)
            local isOut = durability <= 0
            local threshold = db.lowThrownDurability or 20
            local isLow = (not isOut) and db.useLowAmmoColor and durability <= threshold
            ammoNeedsAttention = isOut or durability <= threshold

            countText:SetText(tostring(durability))
            local color = db.textColor
            if isLow or isOut then
                color = db.lowAmmoColor
            end
            countText:SetTextColor(color.r, color.g, color.b, 1)
            brokerText = ColorBrokerText(durability, color)

            if isOut then
                statusText:SetText(L.STATUS_OUT)
                statusText:SetTextColor(db.lowAmmoColor.r, db.lowAmmoColor.g, db.lowAmmoColor.b, 1)
                statusText:Show()
            elseif isLow then
                statusText:SetText(L.STATUS_LOW)
                statusText:SetTextColor(db.lowAmmoColor.r, db.lowAmmoColor.g, db.lowAmmoColor.b, 1)
                statusText:Show()
            else
                statusText:Hide()
            end
        else
            -- No durability reading available for this item.
            ammoNeedsAttention = false
            countText:SetText("")
            statusText:Hide()
        end
        ApplyOnScreenIconVisibility()

        if brokerObj then
            SetBrokerIcon(GetBrokerIcon(weaponTexture or DEFAULT_ICON))
            brokerObj.text = brokerText
        end
        return
    end

    local slotID = GetAmmoSlot()

    -- Classic clients: a Thrown weapon's stack count is its ammo, read from the
    -- Ranged slot instead of the Ammo slot.
    local thrownStack = false
    if THROWN_USES_STACK_COUNT and IsThrownWeaponEquipped() then
        local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
        if rangedSlot then
            slotID = rangedSlot
            thrownStack = true
        end
    end

    local texture
    local count = 0

    if slotID then
        texture, count = GetAmmoTextureAndCount(slotID)
    end

    -- Ammo cost tracking (Ammo/Costs.lua) counts drops in this during combat.
    if ns.Costs then
        ns.Costs.OnAmmoCount(slotID and SafeCall(GetInventoryItemID, "player", slotID) or nil, count)
    end

    -- "Out" covers every way of having nothing to shoot/throw: no ammo
    -- slot support, nothing equipped in it, or a stack that's hit zero -
    -- GetAmmoTextureAndCount already collapses all of those to count=0.
    local isOut = count <= 0
    local isLow = (not isOut) and db.useLowAmmoColor and count <= db.lowAmmoThreshold

    -- Drives the "only show when low or out" option. This uses the
    -- threshold alone, so it works even if the low-ammo text color is off.
    ammoNeedsAttention = isOut or count <= db.lowAmmoThreshold
    ApplyOnScreenIconVisibility()

    -- A user-chosen custom icon normally overrides the auto-detected
    -- one, but the out-of-ammo replacement icon (which depends on the
    -- equipped ranged weapon type) takes priority over both, since its
    -- whole purpose is to surface that status rather than be masked by
    -- an unrelated custom choice.
    local displayTexture
    if isOut then
        local weaponType = GetRangedWeaponType()
        if weaponType == "BOW" or weaponType == "CROSSBOW" then
            displayTexture = ICON_OUT_QUIVER
        elseif weaponType == "GUN" then
            displayTexture = ICON_OUT_POUCH
        else
            -- No ranged weapon equipped at all: show the placeholder
            -- crate. (Thrown weapons are not tracked by this addon.)
            local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
            local rangedItemID = rangedSlot and SafeCall(GetInventoryItemID, "player", rangedSlot)
            if not rangedItemID then
                displayTexture = ICON_NO_WEAPON
            end
        end
    end
    if thrownStack and not isOut then
        displayTexture = texture -- show the equipped thrown weapon itself
    end
    displayTexture = displayTexture or db.customIcon or texture or DEFAULT_ICON
    icon:SetTexture(displayTexture)

    local countStr
    if not slotID then
        countStr = "-"
    else
        countStr = tostring(count)
    end
    countText:SetText(countStr)

    local color = db.textColor
    if isLow or isOut then
        color = db.lowAmmoColor
    end
    countText:SetTextColor(color.r, color.g, color.b, 1)

    if isOut then
        statusText:SetText(L.STATUS_OUT)
        statusText:SetTextColor(db.lowAmmoColor.r, db.lowAmmoColor.g, db.lowAmmoColor.b, 1)
        statusText:Show()
    elseif isLow then
        statusText:SetText(L.STATUS_LOW)
        statusText:SetTextColor(db.lowAmmoColor.r, db.lowAmmoColor.g, db.lowAmmoColor.b, 1)
        statusText:Show()
    else
        statusText:Hide()
    end

    -- DataBroker icon: the on-screen icon or the AmmoSmart logo, depending
    -- on the Broker / Minimap tab setting. The minimap button stays the logo.
    if brokerObj then
        SetBrokerIcon(GetBrokerIcon(displayTexture))
        brokerObj.text = ColorBrokerText(countStr, color)
    end
end


-- ---------------------------------------------------------------------
-- Position / Lock / Size handling
-- ---------------------------------------------------------------------

local function ApplyPosition()
    local db = ns.profile
    frame:ClearAllPoints()
    frame:SetPoint(unpack(db.point))
end

local function ApplyIconSize()
    local size = ns.profile.iconSize or 36
    frame:SetWidth(size)
    frame:SetHeight(size)

    -- Status text scales with the icon. Its box is a little wider than the
    -- icon (centered on it) so longer translated words never get cut off.
    local fontSize = math.max(8, math.floor(size * 0.32))
    -- STANDARD_TEXT_FONT is the client's own text font, so Cyrillic and
    -- Chinese/Korean status words render (the Latin-only FRIZQT__ font
    -- has no glyphs for them). On English clients it is the same font.
    statusText:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.ttf", fontSize, "OUTLINE")
    statusText:SetWidth(math.floor(size * 1.6))
end

local function ApplyLockState()
    local db = ns.profile
    -- Mouse stays enabled either way so right-click-for-options keeps
    -- working; only dragging is gated by the lock.
    frame:EnableMouse(true)
    if db.locked then
        frame:SetScript("OnDragStart", nil)
        frame:SetScript("OnDragStop", nil)
    else
        frame:SetScript("OnDragStart", function(self)
            ns.frameDragged = true
            ns.HideAmmoMenu()
            self:StartMoving()
        end)
        frame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local p, _, rp, x, y = self:GetPoint()
            ns.profile.point = { p, "UIParent", rp, x, y }
        end)
    end
end

local function SetLocked(state)
    ns.profile.locked = state
    ApplyLockState()
end

function ApplyOnScreenIconVisibility()
    local db = ns.profile
    local show = db.showOnScreenIcon ~= false
    if show and db.onlyShowWhenLow and not ammoNeedsAttention and not ns.optionsPanelOpen then
        show = false
    end
    frame:SetShown(show)
end

-- Shared with later files.
ns.ApplyIconSize = ApplyIconSize
ns.ApplyLockState = ApplyLockState
ns.ApplyOnScreenIconVisibility = ApplyOnScreenIconVisibility
ns.ApplyPosition = ApplyPosition
ns.frame = frame
ns.GetAmmoSlot = GetAmmoSlot
ns.GetAmmoTextureAndCount = GetAmmoTextureAndCount
ns.SetLocked = SetLocked
ns.UpdateAmmoDisplay = UpdateAmmoDisplay
