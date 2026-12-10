--[[
    AmmoSmart
    Shows the icon of your currently equipped Quiver/Ammo Pouch (or a default
    quiver icon if you have none equipped) along with a text count of how
    many Arrows/Bullets you currently have.

    Slash commands:
        /as            - toggle the options panel
        /as lock       - lock the icon in place
        /as unlock     - unlock the icon so it can be dragged
]]

local ADDON_NAME = "AmmoSmart"
local ICON_ADDON = "Interface\\AddOns\\AmmoSmart\\Icon" -- AmmoSmart logo (addon list, options title, minimap button)

-- Localized text. The files in Locales/ fill ns.L (English first, then the
-- player's language on top of it). A key missing from every file falls back
-- to showing the key itself instead of raising an error.
local _, ns = ...
ns = ns or {}
local L = ns.L or {}

-- Settings in use by this character: one profile inside the account-wide
-- CurrentProfile (see Profiles below). nil until ADDON_LOADED.
local CurrentProfile
if not getmetatable(L) then
    setmetatable(L, { __index = function(_, key) return key end })
end

local clientLocale = (GetLocale and GetLocale()) or "enUS"
local IS_ENGLISH_LOCALE = (clientLocale == "enUS" or clientLocale == "enGB")

local function Chat(message)
    DEFAULT_CHAT_FRAME:AddMessage("AmmoSmart: " .. message)
end

-- Ammo classes only: bail out before creating any frames, events, slash
-- commands, or DataBroker objects on any other class. Hunters use
-- arrows/bullets; rogues and warriors keep the same class list.
-- (If the class can't be determined at all, the addon loads rather than
-- silently disappearing for an eligible character.)
local AMMO_CLASSES = { HUNTER = true, ROGUE = true, WARRIOR = true }
local _, playerClass = UnitClass("player")
if playerClass and not AMMO_CLASSES[playerClass] then
    return
end

-- ---------------------------------------------------------------------
-- Compatibility layer
-- WoW: Forever mixes Modern and Classic API, so nothing here assumes a
-- single API generation. Every Blizzard call that differs between the
-- two is routed through one of these helpers.
-- ---------------------------------------------------------------------

local SUPPORTS_BACKDROP_TEMPLATE = (BackdropTemplateMixin ~= nil)
local unpack = table.unpack or unpack

local function CreateCompatFrame(frameType, name, parent, template)
    local wantedTemplate = template
    if SUPPORTS_BACKDROP_TEMPLATE and template then
        wantedTemplate = template .. ",BackdropTemplate"
    end
    -- A named template that isn't registered on this client throws a
    -- Lua error rather than failing quietly, so fall back to a plain
    -- frame (no template) rather than risk that on an unfamiliar
    -- hybrid client.
    local ok, f = pcall(CreateFrame, frameType, name, parent, wantedTemplate)
    if ok then return f end
    return CreateFrame(frameType, name, parent)
end

-- Widens a button to fit its label (translations can be longer than the
-- English text), within minWidth..maxWidth. If the label width can't be
-- measured, the button keeps its current width.
local function FitButtonWidth(btn, minWidth, maxWidth)
    local fontString = btn.GetFontString and btn:GetFontString()
    local textWidth = fontString and fontString.GetStringWidth and tonumber(fontString:GetStringWidth())
    if textWidth then
        btn:SetWidth(math.min(maxWidth or 9999, math.max(minWidth, math.ceil(textWidth + 24))))
    end
end

local function GetGlobal(name)
    return _G[name]
end

local function SetSolidColor(tex, r, g, b, a)
    if tex.SetColorTexture then
        tex:SetColorTexture(r, g, b, a or 1)
    else
        tex:SetTexture(r, g, b, a or 1)
    end
end

local function SafeCall(fn, ...)
    if not fn then return nil end
    -- Forward pcall's return values directly through a vararg helper
    -- rather than round-tripping them through a table: a table's #
    -- length is undefined once nil values appear among the results
    -- (which GetItemInfo's 17 return values routinely do), and that
    -- ambiguity can silently truncate exactly the value we need.
    local function OnResult(ok, ...)
        if not ok then return nil end
        return ...
    end
    return OnResult(pcall(fn, ...))
end

-- ---------------------------------------------------------------------
-- Defaults / SavedVariables
-- ---------------------------------------------------------------------

local DEFAULTS = {
    locked = false,
    point = { "CENTER", "UIParent", "CENTER", 0, 150 },
    iconSize = 36,
    textColor = { r = 1, g = 1, b = 1 },
    lowAmmoColor = { r = 1, g = 0.2, b = 0.2 },
    lowAmmoThreshold = 20,
    lowThrownDurability = 20,
    useLowAmmoColor = true,
    brokerIconSource = "AMMO", -- DataBroker icon: "AMMO" (same as the on-screen icon) or "LOGO"
    showOnScreenIcon = true,
    onlyShowWhenLow = false,
    restockEnabled = false,
    restockFillEmpty = true,
    restockAmount = 1000,
    restockLimit = 0, -- copper; 0 = no limit
    restockThrownEnabled = false, -- Classic clients only
    restockThrownStacks = 1,
    thrownRepairEnabled = false,  -- WoW: Forever only
}

-- ---------------------------------------------------------------------
-- Settings from SimpleAmmoCount (this addon's previous name)
-- WoW only loads an addon's saved settings while that addon is installed
-- and enabled. The .toc lists SimpleAmmoCount as an optional dependency,
-- so when it is still installed it loads first and its settings
-- (SimpleAmmoCountDB) are readable here. On AmmoSmart's first load (no
-- AmmoSmart settings yet) they are copied into the new AmmoSmart profile.
-- Whenever SimpleAmmoCount is found running alongside AmmoSmart it is
-- turned off for later sessions on this realm, since running both would
-- show two icons and buy ammo twice at vendors.
-- ---------------------------------------------------------------------
local OldAddon = { NAME = "SimpleAmmoCount", POPUP = "AMMOSMART_OLD_ADDON_RELOAD" }

local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = DeepCopy(v) end
    return copy
end

function OldAddon.IsLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        return C_AddOns.IsAddOnLoaded(OldAddon.NAME) and true or false
    end
    return IsAddOnLoaded and IsAddOnLoaded(OldAddon.NAME) and true or false
end

-- Turns SimpleAmmoCount off for all characters on this realm (takes
-- effect after /reload or the next login).
function OldAddon.Disable()
    if C_AddOns and C_AddOns.DisableAddOn then
        pcall(C_AddOns.DisableAddOn, OldAddon.NAME)
    elseif DisableAddOn then
        pcall(DisableAddOn, OldAddon.NAME, true)
    end
end

-- Popup shown after login when SimpleAmmoCount was found and turned off:
-- says the addon is now AmmoSmart (and that settings were imported, if
-- they were) and asks to reload the UI. Reload is the only button, and
-- Escape doesn't close it.
function OldAddon.ShowPopup(imported)
    if not (StaticPopupDialogs and StaticPopup_Show) then return end
    if not StaticPopupDialogs[OldAddon.POPUP] then
        StaticPopupDialogs[OldAddon.POPUP] = {
            text = "%s",
            button1 = L.BUTTON_RELOAD,
            OnAccept = function() ReloadUI() end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = false,
            preferredIndex = 3,
        }
    end
    local text = L.POPUP_OLD_ADDON_CHANGED
    if imported then text = text .. " " .. L.POPUP_OLD_ADDON_IMPORTED end
    text = text .. "\n\n" .. L.POPUP_OLD_ADDON_RELOAD
    StaticPopup_Show(OldAddon.POPUP, text)
end

local function CopyDefaults(src, dst)
    dst = dst or {}
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

-- ---------------------------------------------------------------------
-- Profiles
-- AmmoSmartDB (account-wide) holds:
--   profiles    name -> settings table (the keys in DEFAULTS)
--   profileKeys "Character - Realm" -> name of the profile it uses
--   minimap     minimap button visibility/position, shared by everyone
-- The first time a character loads AmmoSmart it gets its own profile,
-- named after it, starting as a copy of the "Default" profile. Settings
-- from before profiles existed (AmmoSmart 1.60.1m/n, or imported from
-- SimpleAmmoCount) become the Default profile.
-- ---------------------------------------------------------------------
local Profiles = { DEFAULT = "Default" } -- functions below; characterKey set at load

-- Shared by all characters (stored on the account-wide root, not in a
-- profile): the minimap button's visibility and position.
Profiles.MINIMAP_DEFAULTS = { hide = false, minimapPos = 215 }

function Profiles.GetCharacterKey()
    local name = SafeCall(UnitName, "player") or "?"
    local realm = SafeCall(GetRealmName) or "?"
    return name .. " - " .. realm
end

-- Converts whatever is saved into the profiles layout and fills in
-- anything missing. Returns the (possibly new) root table.
function Profiles.UpgradeRoot(root)
    if type(root) ~= "table" then root = {} end
    if type(root.profiles) ~= "table" then
        -- Settings from before profiles: they become the Default profile.
        local flat = root
        root = { profiles = {}, profileKeys = {} }
        if type(flat.minimap) == "table" then root.minimap = flat.minimap end
        flat.minimap = nil
        if next(flat) ~= nil then root.profiles[Profiles.DEFAULT] = flat end
    end
    if type(root.profileKeys) ~= "table" then root.profileKeys = {} end
    if type(root.minimap) ~= "table" then root.minimap = {} end
    -- Older versions stored the minimap button position as "angle";
    -- LibDBIcon uses "minimapPos" (same degrees), so carry it over.
    local mm = root.minimap
    if mm.angle and mm.minimapPos == nil then mm.minimapPos = mm.angle end
    mm.angle = nil
    CopyDefaults(Profiles.MINIMAP_DEFAULTS, mm)
    if type(root.profiles[Profiles.DEFAULT]) ~= "table" then root.profiles[Profiles.DEFAULT] = {} end
    for name, profile in pairs(root.profiles) do
        if type(profile) == "table" then
            profile.minimap = nil -- now shared on the root
            CopyDefaults(DEFAULTS, profile)
        else
            root.profiles[name] = nil
        end
    end
    return root
end

-- Switches this character to the named profile (created from the
-- defaults if it doesn't exist).
function Profiles.Set(name)
    local root = AmmoSmartDB
    if type(root.profiles[name]) ~= "table" then root.profiles[name] = {} end
    CopyDefaults(DEFAULTS, root.profiles[name])
    root.profileKeys[Profiles.characterKey] = name
    CurrentProfile = root.profiles[name]
end

-- Picks this character's profile at load: the one it used last time, or
-- (first time, or that profile was deleted) its own copy of Default.
function Profiles.LoadForCharacter()
    Profiles.characterKey = Profiles.GetCharacterKey()
    local root = AmmoSmartDB
    local name = root.profileKeys[Profiles.characterKey]
    if not (name and type(root.profiles[name]) == "table") then
        name = Profiles.characterKey
        if type(root.profiles[name]) ~= "table" then
            root.profiles[name] = DeepCopy(root.profiles[Profiles.DEFAULT])
        end
    end
    Profiles.Set(name)
end

function Profiles.GetNames()
    local names = {}
    for name in pairs(AmmoSmartDB.profiles) do names[#names + 1] = name end
    table.sort(names, function(x, y)
        if x == Profiles.DEFAULT then return true end
        if y == Profiles.DEFAULT then return false end
        return string.lower(x) < string.lower(y)
    end)
    return names
end

function Profiles.GetCurrentName()
    return AmmoSmartDB.profileKeys[Profiles.characterKey] or Profiles.DEFAULT
end

-- Replaces the contents of the current profile (keeps the same table, so
-- other characters sharing it see the change too). nil source = defaults.
function Profiles.ReplaceCurrent(source)
    for k in pairs(CurrentProfile) do CurrentProfile[k] = nil end
    if source then
        for k, v in pairs(source) do CurrentProfile[k] = DeepCopy(v) end
    end
    CopyDefaults(DEFAULTS, CurrentProfile)
end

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

-- ---------------------------------------------------------------------
-- Game client detection
-- The interface (TOC) number from GetBuildInfo() tells the clients apart:
--   11xxx  Classic Era (and Season of Discovery) - e.g. 11509 for 1.15.9
--   20xxx  Burning Crusade Classic / Anniversary - e.g. 20506 for 2.5.6
--   16xxx  WoW: Forever (1.60.x)
-- Retail-style numbers have six digits (e.g. 110002), so they can't be
-- confused with Classic Era's five-digit 11xxx. If the number can't be
-- read, WOW_PROJECT_ID is used as a fallback, and anything unrecognized
-- is treated like WoW: Forever, which is what the addon was built around.
--
-- The one gameplay difference that matters here: on the Classic clients
-- (Classic Era and Burning Crusade Classic) a Thrown weapon is a stackable
-- item whose stack count is its ammo (like arrows), while on WoW: Forever
-- Thrown weapons are not consumed and use durability instead.
-- ---------------------------------------------------------------------

local CLIENT_ERA, CLIENT_TBC, CLIENT_FOREVER = "ERA", "TBC", "FOREVER"

local function DetectClient()
    local toc = tonumber((select(4, SafeCall(GetBuildInfo))))
    if toc then
        if toc >= 11000 and toc < 12000 then return CLIENT_ERA, toc end
        if toc >= 20000 and toc < 21000 then return CLIENT_TBC, toc end
        if toc >= 16000 and toc < 17000 then return CLIENT_FOREVER, toc end
    end
    if WOW_PROJECT_ID and WOW_PROJECT_BURNING_CRUSADE_CLASSIC
        and WOW_PROJECT_ID == WOW_PROJECT_BURNING_CRUSADE_CLASSIC
        and not (toc and toc >= 21000) then
        return CLIENT_TBC, toc
    end
    if WOW_PROJECT_ID and WOW_PROJECT_CLASSIC and WOW_PROJECT_ID == WOW_PROJECT_CLASSIC
        and not (toc and toc >= 12000) then
        return CLIENT_ERA, toc
    end
    return CLIENT_FOREVER, toc
end

local CLIENT, CLIENT_TOC = DetectClient()
local THROWN_USES_STACK_COUNT = (CLIENT == CLIENT_ERA or CLIENT == CLIENT_TBC)

-- Item info lookups: the C_Item namespace where it exists, otherwise the
-- classic globals (Classic Era has the globals; some versions lack C_Item).
-- Return values are the same either way.
local function ItemInfoInstant(ref)
    if C_Item and C_Item.GetItemInfoInstant then
        return SafeCall(C_Item.GetItemInfoInstant, ref)
    elseif GetItemInfoInstant then
        return SafeCall(GetItemInfoInstant, ref)
    end
end

local function ItemInfoFull(ref)
    if C_Item and C_Item.GetItemInfo then
        return SafeCall(C_Item.GetItemInfo, ref)
    elseif GetItemInfo then
        return SafeCall(GetItemInfo, ref)
    end
end

local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Ammo_Quiver_02"

-- Out-of-ammo replacement icons, keyed by equipped ranged weapon type.
-- These are hardcoded texture paths rather than resolved via
-- GetIconFromItemID, since these specific items are very unlikely to be
-- in a player's bags (unlike the Sharp Arrow default), and the item-info
-- API this client would otherwise need is unavailable (per /as debug).
local ICON_OUT_QUIVER = "Interface\\Icons\\INV_Misc_Quiver_10"       -- Medium Quiver (134410) - Bow/Crossbow
local ICON_OUT_POUCH  = "Interface\\Icons\\INV_Misc_Ammo_Bullet_01" -- Small Ammo Pouch (133581) - Gun
local ICON_NO_WEAPON  = "Interface\\Icons\\INV_Crate_07"            -- Waterlogged Toolbox (236994) - no ranged weapon equipped

-- ---------------------------------------------------------------------
-- Ranged weapon type detection (for choosing the out-of-ammo icon)
-- Reads the weapon subtype of the item in the Ranged slot (18) from the
-- item-info API (confirmed via /as debugranged to report "Bows", "Guns",
-- "Crossbows"). C_Item.GetItemInfoInstant is tried first since
-- it works even when the item isn't cached yet, then C_Item.GetItemInfo
-- (7th return = subtype). The numeric weapon subclassID is checked before
-- the subtype text so it also works on non-English clients.
-- ---------------------------------------------------------------------

local scanTooltip = CreateFrame("GameTooltip", "AmmoSmartScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")

-- Crossbow is checked before Bow since "Crossbows" contains "bow" as a
-- substring.
local function ClassifyWeaponTypeFromText(text)
    if not text then return nil end
    local lower = tostring(text):lower()
    if lower:find("crossbow") then return "CROSSBOW" end
    if lower:find("bow") then return "BOW" end
    if lower:find("rifle") or lower:find("gun") or lower:find("pistol") or lower:find("blunderbuss") or lower:find("cannon") then return "GUN" end
    return nil
end

-- Weapon (classID 2) subclass IDs.
local WEAPON_CLASS_ID = 2
local THROWN_SUBCLASS_ID = 16
local WEAPON_SUBCLASS_TYPE = { [2] = "BOW", [3] = "GUN", [18] = "CROSSBOW" }

local function GetRangedWeaponType()
    local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
    if not rangedSlot then return nil end

    local link = SafeCall(GetInventoryItemLink, "player", rangedSlot)
    local itemRef = link or SafeCall(GetInventoryItemID, "player", rangedSlot)
    if not itemRef then return nil end

    do
        local _, _, subType, _, _, classID, subclassID = ItemInfoInstant(itemRef)
        if classID == WEAPON_CLASS_ID and WEAPON_SUBCLASS_TYPE[subclassID] then
            return WEAPON_SUBCLASS_TYPE[subclassID]
        end
        local fromSubType = ClassifyWeaponTypeFromText(subType)
        if fromSubType then return fromSubType end
    end

    do
        local _, _, _, _, _, _, subType, _, _, _, _, classID, subclassID = ItemInfoFull(itemRef)
        if classID == WEAPON_CLASS_ID and WEAPON_SUBCLASS_TYPE[subclassID] then
            return WEAPON_SUBCLASS_TYPE[subclassID]
        end
        local fromSubType = ClassifyWeaponTypeFromText(subType)
        if fromSubType then return fromSubType end
    end

    return nil
end

-- True if the item in the Ranged slot is a Thrown weapon. On WoW: Forever
-- Thrown weapons have no ammo count (they use durability), and on Classic
-- Era their stack count is the ammo. This is deliberately separate from
-- GetRangedWeaponType, which only identifies bow/crossbow/gun.
local function IsThrownWeaponEquipped()
    local rangedSlot = SafeCall(GetInventorySlotInfo, "RangedSlot")
    if not rangedSlot then return false end

    local link = SafeCall(GetInventoryItemLink, "player", rangedSlot)
    local itemRef = link or SafeCall(GetInventoryItemID, "player", rangedSlot)
    if not itemRef then return false end

    do
        local _, _, subType, _, _, classID, subclassID = ItemInfoInstant(itemRef)
        if classID == WEAPON_CLASS_ID and subclassID == THROWN_SUBCLASS_ID then return true end
        if subType and tostring(subType):lower():find("thrown") then return true end
    end
    do
        local _, _, _, _, _, _, subType, _, _, _, _, classID, subclassID = ItemInfoFull(itemRef)
        if classID == WEAPON_CLASS_ID and subclassID == THROWN_SUBCLASS_ID then return true end
        if subType and tostring(subType):lower():find("thrown") then return true end
    end
    return false
end

-- ---------------------------------------------------------------------
-- Generic item -> icon resolution (shared by the custom-icon picker and
-- the fixed Sharp Arrow icon used for the minimap button / broker
-- object below). This client exposes none of the classic globals
-- (confirmed via /as debug), so the C_Item namespace equivalents are
-- tried first, then the old globals kept as harmless no-op fallbacks in
-- case a future patch restores them, then a bag scan as a last resort.
-- ---------------------------------------------------------------------

local function ExtractItemID(candidate)
    if type(candidate) == "number" then return candidate end
    if type(candidate) == "string" then
        local fromLink = candidate:match("item:(%d+)")
        if fromLink then return tonumber(fromLink) end
        return tonumber(candidate)
    end
    return nil
end

local function GetIconFromItemID(candidate)
    local id = ExtractItemID(candidate)
    if not id then return nil end

    if C_Item then
        if C_Item.GetItemIconByID then
            local icon = SafeCall(C_Item.GetItemIconByID, id)
            if icon then return icon end
        end
        if C_Item.GetItemInfoInstant then
            local _, _, _, _, icon = SafeCall(C_Item.GetItemInfoInstant, id)
            if icon then return icon end
        end
        if C_Item.GetItemInfo then
            local _, _, _, _, _, _, _, _, _, texture = SafeCall(C_Item.GetItemInfo, id)
            if texture then return texture end
        end
    end

    local icon = SafeCall(GetItemIcon, id)
    if icon then return icon end

    local _, _, _, _, instantIcon = SafeCall(GetItemInfoInstant, id)
    if instantIcon then return instantIcon end

    local _, _, _, _, _, _, _, _, _, texture = SafeCall(GetItemInfo, id)
    if texture then return texture end

    -- Last resort: scan your bags for a stack of this itemID and read
    -- the icon straight off that slot, sidestepping the item-info
    -- functions entirely.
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
            if C_Container and C_Container.GetContainerItemInfo then
                local info = SafeCall(C_Container.GetContainerItemInfo, bag, slot)
                if info and info.itemID == id and info.iconFileID then
                    return info.iconFileID
                end
            end
            local slotIcon, _, _, _, _, _, _, _, _, slotItemID = SafeCall(GetContainerItemInfo, bag, slot)
            if slotItemID == id and slotIcon then
                return slotIcon
            end
        end
    end

    return nil
end

-- Sharp Arrow icon (item 2515): the fallback for the DataBroker icon when
-- it follows the on-screen icon and that has no texture yet. Resolved lazily and cached, since bag contents may not be
-- available at the very first call.
local SHARP_ARROW_ITEM_ID = 2515
local cachedBrokerMinimapIcon = nil

local function GetBrokerMinimapIcon()
    if cachedBrokerMinimapIcon then return cachedBrokerMinimapIcon end
    local icon = GetIconFromItemID(SHARP_ARROW_ITEM_ID)
    if icon then
        -- Only cache a real result; if the lookup failed (e.g. bags not
        -- readable yet), return the fallback but retry next time.
        cachedBrokerMinimapIcon = icon
        return icon
    end
    return DEFAULT_ICON
end

-- DataBroker icon, chosen on the Broker / Minimap tab: the same image as
-- the on-screen icon (equipped ammo, Thrown weapon, custom icon, or the
-- out-of-ammo icon), or the AmmoSmart logo. The minimap button always
-- shows the logo (see SetBrokerIcon).
local function GetBrokerIcon(onScreenTexture)
    local db = CurrentProfile
    if db and db.brokerIconSource == "LOGO" then return ICON_ADDON end
    return onScreenTexture or GetBrokerMinimapIcon()
end

-- ---------------------------------------------------------------------
-- DataBroker object (for Titan Panel / Bazooka / ChocolateBar / etc.)
-- ---------------------------------------------------------------------

local ldb = LibStub and LibStub:GetLibrary("LibDataBroker-1.1", true)
local dbicon = LibStub and LibStub:GetLibrary("LibDBIcon-1.0", true)
local brokerObj

local function ToggleOptions() end -- forward declaration, defined later

if ldb then
    brokerObj = ldb:NewDataObject(ADDON_NAME, {
        type = "data source",
        text = "AmmoSmart",
        icon = GetBrokerMinimapIcon(),
        OnClick = function()
            ToggleOptions()
        end,
        OnTooltipShow = function(tooltip)
            tooltip:AddLine("AmmoSmart")
            tooltip:AddLine(L.TOOLTIP_OPEN_OPTIONS)
        end,
    })
end

-- The minimap button (LibDBIcon) is built from the same DataBroker object,
-- so it would pick up every icon change. It always shows the AmmoSmart
-- logo instead: put the logo back right after each change.
local function ShowLogoOnMinimapButton()
    local button = dbicon and dbicon.GetMinimapButton and dbicon:GetMinimapButton(ADDON_NAME)
    if button and button.icon then button.icon:SetTexture(ICON_ADDON) end
end

local function SetBrokerIcon(texture)
    if not brokerObj then return end
    if brokerObj.icon ~= texture then brokerObj.icon = texture end
    ShowLogoOnMinimapButton()
end

-- ---------------------------------------------------------------------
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
local optionsPanelOpen = false   -- icon stays visible while options are open so it can be positioned

-- Broker text in the same color as the on-screen count: the text color
-- normally, the low-ammo color when low or out (DataBroker displays
-- support |cAARRGGBB color codes).
local function ColorBrokerText(text, color)
    color = color or { r = 1, g = 1, b = 1 }
    local function hex(v) return math.floor(math.max(0, math.min(1, tonumber(v) or 1)) * 255 + 0.5) end
    return string.format("|cff%02x%02x%02x%s|r", hex(color.r), hex(color.g), hex(color.b), tostring(text))
end

local function UpdateAmmoDisplay()
    local db = CurrentProfile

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
-- Ammo picker: left-click the on-screen icon to list the ammo in your
-- bags that works with your equipped ranged weapon, and click one to
-- equip it.
--   Bow / Crossbow equipped      -> Arrows only
--   Gun equipped                 -> Bullets only
--   Anything else (no ranged weapon, thrown, unknown) -> nothing to pick
-- ---------------------------------------------------------------------

local frameDragged = false -- set while dragging so the drag's mouse-up doesn't open the picker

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

-- ---------------------------------------------------------------------
-- Auto-restock
-- When a vendor window opens and auto-restock is on, buy Arrows (Bow,
-- Crossbow) or Bullets (Gun) for the equipped ranged weapon. On the
-- Classic clients, Thrown weapons have their own restock option (a number
-- of stacks); on WoW: Forever they are never bought.
--   * "Fill empty slots" on:  one vendor stack per stack that fits in the
--     empty slots of your Quiver (arrows) or Ammo Pouch (bullets).
--   * "Fill empty slots" off: the amount typed in the options (a multiple
--     of 200, the vendor stack size).
-- Purchases never go over the spending limit (0 = no limit) or the
-- money you have. With ammo equipped, only that same ammo is bought; with
-- none equipped, the highest-level ammo of the right type you can use.
-- ---------------------------------------------------------------------

local RESTOCK_STACK = 200          -- vendor stack size for arrows/bullets
local RESTOCK_MAX_AMOUNT = 10000
local BAG_FAMILY_QUIVER = 1        -- container family bit for quivers (arrows)
local BAG_FAMILY_AMMO_POUCH = 2    -- container family bit for ammo pouches (bullets)
local BUY_INTERVAL = 0.25          -- seconds between purchases, so none are dropped

local function RoundRestockAmount(value)
    value = tonumber(value) or 0
    local amount = math.floor((value + RESTOCK_STACK / 2) / RESTOCK_STACK) * RESTOCK_STACK
    if amount < RESTOCK_STACK then amount = RESTOCK_STACK end
    if amount > RESTOCK_MAX_AMOUNT then amount = RESTOCK_MAX_AMOUNT end
    return amount
end

-- Money as text with the g, s and c letters in gold, silver and copper
-- colors (the game's own coin colors), so 2c and 2g are easy to tell apart.
-- Used for the repair popup and the chat messages.
local GOLD_LETTER = "|cffffd700g|r"
local SILVER_LETTER = "|cffc7c7cfs|r"
local COPPER_LETTER = "|cffeda55fc|r"

local function FormatMoneyColored(copper)
    copper = math.floor(tonumber(copper) or 0)
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then return g .. GOLD_LETTER .. " " .. s .. SILVER_LETTER .. " " .. c .. COPPER_LETTER end
    if s > 0 then return s .. SILVER_LETTER .. " " .. c .. COPPER_LETTER end
    return c .. COPPER_LETTER
end

local QUIVER_CLASS_ID = 11
local QUIVER_FAMILY_BY_SUBCLASS = { [2] = BAG_FAMILY_QUIVER, [3] = BAG_FAMILY_AMMO_POUCH }

local function HasFamilyBit(family, familyBit)
    family = tonumber(family) or 0
    if bit and bit.band then return bit.band(family, familyBit) ~= 0 end
    return family % (familyBit * 2) >= familyBit
end

-- Some clients report a quiver/ammo pouch as an ordinary bag (family 0),
-- so also look at the bag item itself: item class 11 (Quiver) with
-- subclass 2 (Quiver) or 3 (Ammo Pouch).
local function GetBagItemFamily(bag)
    local invID
    if C_Container and C_Container.ContainerIDToInventoryID then
        invID = SafeCall(C_Container.ContainerIDToInventoryID, bag)
    end
    if not invID and ContainerIDToInventoryID then
        invID = SafeCall(ContainerIDToInventoryID, bag)
    end
    if not invID then return 0 end
    local bagItemID = SafeCall(GetInventoryItemID, "player", invID)
    if not bagItemID then return 0 end
    local _, _, _, _, _, classID, subclassID = ItemInfoInstant(bagItemID)
    if classID == QUIVER_CLASS_ID and QUIVER_FAMILY_BY_SUBCLASS[subclassID] then
        return QUIVER_FAMILY_BY_SUBCLASS[subclassID]
    end
    if GetItemFamily then
        return tonumber(SafeCall(GetItemFamily, bagItemID)) or 0
    end
    return 0
end

-- Free slots in bags 0-4: those in quivers/ammo pouches of the given
-- family, and those in ordinary bags.
local function CountFreeBagSlots(familyBit)
    local inFamily, general = 0, 0
    for bag = 0, 4 do
        local free, family
        if C_Container and C_Container.GetContainerNumFreeSlots then
            free, family = SafeCall(C_Container.GetContainerNumFreeSlots, bag)
        end
        if free == nil and GetContainerNumFreeSlots then
            free, family = SafeCall(GetContainerNumFreeSlots, bag)
        end
        free = tonumber(free) or 0
        family = tonumber(family) or 0
        if family == 0 and bag > 0 then family = GetBagItemFamily(bag) end
        if family == 0 then
            general = general + free
        elseif HasFamilyBit(family, familyBit) then
            inFamily = inFamily + free
        end
    end
    return inFamily, general
end

-- Vendor item info. Newer clients replaced GetMerchantItemInfo with
-- C_MerchantFrame.GetItemInfo (returns a table), so try both.
-- Returns name, price, stack size, number available (-1 = unlimited).
local function MerchantItemInfo(i)
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local info = SafeCall(C_MerchantFrame.GetItemInfo, i)
        if type(info) == "table" then
            return info.name, info.price, info.stackCount, info.numAvailable
        end
    end
    if GetMerchantItemInfo then
        local name, _, price, quantity, numAvailable = SafeCall(GetMerchantItemInfo, i)
        return name, price, quantity, numAvailable
    end
end

local function MerchantItemID(i)
    if GetMerchantItemID then
        local id = SafeCall(GetMerchantItemID, i)
        if id then return id, nil end
    end
    local link = GetMerchantItemLink and SafeCall(GetMerchantItemLink, i)
    return ExtractItemID(link), link
end

-- Required level of an item (nil if the client hasn't loaded it yet).
local function ItemRequiredLevel(itemID)
    local minLevel = select(5, ItemInfoFull(itemID))
    return tonumber(minLevel)
end

-- Finds the vendor item to buy (kind "ARROW", "BULLET" or "THROWN"):
--   * the item you have equipped (equippedID), if this vendor sells it;
--   * with nothing equipped, the highest-level item of that kind that
--     you are high enough level to use.
-- Returns the entry, or nil plus a reason ("NOT_SOLD", "NONE", "LOADING").
local function FindRestockItem(kind, equippedID)
    local numItems = tonumber(SafeCall(GetMerchantNumItems)) or 0
    if numItems == 0 then return nil, "LOADING" end

    if equippedID and GetPickerKind(equippedID) ~= kind then equippedID = nil end -- wrong kind for this weapon

    local playerLevel = tonumber(SafeCall(UnitLevel, "player")) or 0
    local best, bestLevel, bestPrice
    local missingInfo = false
    for i = 1, numItems do
        local itemID, link = MerchantItemID(i)
        if not itemID then
            missingInfo = true
        elseif GetPickerKind(itemID) == kind then
            local name, price, quantity, numAvailable = MerchantItemInfo(i)
            price = tonumber(price)
            numAvailable = tonumber(numAvailable) or -1
            if not price then
                missingInfo = true
            elseif numAvailable ~= 0 then
                local entry = {
                    index = i, itemID = itemID, price = price,
                    name = name or GetItemDisplayName(itemID, link),
                    batch = tonumber(quantity) or RESTOCK_STACK,
                    available = numAvailable,
                }
                if equippedID then
                    if itemID == equippedID then return entry end
                else
                    local reqLevel = ItemRequiredLevel(itemID)
                    if reqLevel == nil then missingInfo = true end
                    local level = reqLevel or 0
                    if level <= playerLevel then
                        if not bestLevel or level > bestLevel
                            or (level == bestLevel and price > bestPrice) then
                            best, bestLevel, bestPrice = entry, level, price
                        end
                    end
                end
            end
        end
    end
    if missingInfo then return nil, "LOADING" end
    if equippedID then return nil, "NOT_SOLD", equippedID end
    if best then return best end
    return nil, "NONE"
end

local function GetRangedSlotID()
    return SafeCall(GetInventorySlotInfo, "RangedSlot") or 18
end

-- Purchases run one at a time (BUY_INTERVAL apart) from this queue. It
-- counts single items, so it handles both vendor bundles (arrows/bullets
-- come 200 per purchase) and items sold one each but bought several at a
-- time (Thrown weapons, bought a stack per purchase).
--   remaining   items still to buy
--   perBuy      items per purchase
--   useQuantity pass the count to BuyMerchantItem (items sold one each)
--   price/batch vendor price and how many items that price buys
local restockQueue = { remaining = 0 }
local merchantOpen = false
local restockFrame = CreateFrame("Frame")
restockFrame:Hide()

local function FinishRestock()
    restockFrame:Hide()
    local q = restockQueue
    if q.bought and q.bought > 0 then
        Chat(string.format(L.MSG_RESTOCK_BOUGHT, q.bought, q.name, FormatMoneyColored(q.spent)))
        if q.limited then Chat(L.MSG_RESTOCK_LIMIT) end
    end
    q.remaining = 0
end

local function PurchaseCost(q, count)
    if q.useQuantity then return math.ceil(count * q.price / q.batch - 0.0001) end
    return q.price
end

restockFrame:SetScript("OnUpdate", function(self, elapsed)
    local q = restockQueue
    q.wait = (q.wait or 0) - elapsed
    if q.wait > 0 then return end
    q.wait = BUY_INTERVAL
    if not merchantOpen or q.remaining <= 0 then
        FinishRestock()
        return
    end
    local count = math.min(q.perBuy, q.remaining)
    local cost = PurchaseCost(q, count)
    if (tonumber(SafeCall(GetMoney)) or 0) < cost then
        FinishRestock()
        return
    end
    if q.useQuantity then
        SafeCall(BuyMerchantItem, q.index, count)
    else
        SafeCall(BuyMerchantItem, q.index)
    end
    q.remaining = q.remaining - count
    q.bought = q.bought + count
    q.spent = q.spent + cost
end)

local function StartRestockQueue(item, count, perBuy, useQuantity, batch, limited)
    restockQueue.index = item.index
    restockQueue.name = item.name
    restockQueue.price = item.price
    restockQueue.batch = batch
    restockQueue.perBuy = perBuy
    restockQueue.useQuantity = useQuantity
    restockQueue.remaining = count
    restockQueue.bought = 0
    restockQueue.spent = 0
    restockQueue.limited = limited
    restockQueue.wait = 0
    restockFrame:Show()
end

-- Money available for this visit: what you have, capped by the spending
-- limit (0 = no limit). Second return is true when the limit is the cap.
local function RestockBudget()
    local db = CurrentProfile
    local budget = tonumber(SafeCall(GetMoney)) or 0
    local limit = tonumber(db.restockLimit) or 0
    if limit > 0 and limit < budget then return limit, true end
    return budget, false
end

-- Shared "couldn't find it" handling. Returns true when finished, false
-- to retry because the vendor's items are still loading.
local function HandleRestockItemMissing(reason, equippedID, slotID, lastTry)
    if reason == "LOADING" and not lastTry then return false end
    if reason == "NOT_SOLD" then
        local link = slotID and SafeCall(GetInventoryItemLink, "player", slotID)
        Chat(string.format(L.MSG_RESTOCK_NOT_SOLD, GetItemDisplayName(equippedID, link)))
    end
    return true -- vendor doesn't sell it (e.g. not an ammo vendor)
end

-- Arrows (Bow, Crossbow) or Bullets (Gun).
local function RunAmmoRestock(kind, familyBit, lastTry)
    local db = CurrentProfile
    local ammoSlot = GetAmmoSlot()
    local equippedID = ammoSlot and SafeCall(GetInventoryItemID, "player", ammoSlot)

    local item, reason, notSoldID = FindRestockItem(kind, equippedID)
    if not item then return HandleRestockItemMissing(reason, notSoldID, ammoSlot, lastTry) end

    local batch = item.batch > 0 and item.batch or RESTOCK_STACK
    local slotCapacity = tonumber((select(8, ItemInfoFull(item.itemID)))) or batch
    local stacksPerSlot = math.max(1, math.floor(slotCapacity / batch))
    local freeAmmoBag, freeGeneral = CountFreeBagSlots(familyBit)

    local wanted
    if db.restockFillEmpty then
        wanted = freeAmmoBag * stacksPerSlot
        if wanted <= 0 then
            Chat(L.MSG_RESTOCK_NO_EMPTY)
            return true
        end
    else
        wanted = math.floor(RoundRestockAmount(db.restockAmount) / batch)
        local room = (freeAmmoBag + freeGeneral) * stacksPerSlot
        if wanted > room then wanted = room end
    end
    if item.available > 0 and wanted > item.available then wanted = item.available end
    if wanted <= 0 then return true end

    local budget, limited = RestockBudget()
    local affordable = item.price > 0 and math.floor(budget / item.price) or wanted
    local count = wanted
    if affordable < count then
        count = affordable
    else
        limited = false -- the limit didn't actually stop anything
    end
    if count <= 0 then
        Chat(string.format(L.MSG_RESTOCK_CANT_AFFORD, item.name))
        return true
    end

    StartRestockQueue(item, count * batch, batch, false, batch, limited)
    return true
end

-- Thrown weapons (Classic clients, where they are stacks): the chosen
-- number of stacks of the equipped Thrown weapon. With the Ranged slot
-- empty (e.g. the last stack ran out), the highest-level Thrown weapon you
-- can use. Nothing is bought while a bow, crossbow or gun is equipped.
local RESTOCK_THROWN_MAX_STACKS = 10

local function RunThrownRestock(lastTry)
    local db = CurrentProfile
    local rangedSlot = GetRangedSlotID()
    local equippedID = SafeCall(GetInventoryItemID, "player", rangedSlot)
    if equippedID and not IsThrownWeaponEquipped() then return true end

    local item, reason, notSoldID = FindRestockItem("THROWN", equippedID)
    if not item then return HandleRestockItemMissing(reason, notSoldID, rangedSlot, lastTry) end

    local stackSize = tonumber((select(8, ItemInfoFull(item.itemID))))
    if not stackSize then
        if not lastTry then return false end -- item details still loading
        return true
    end
    if stackSize < 1 then stackSize = 1 end

    local stacks = math.floor(tonumber(db.restockThrownStacks) or 1)
    if stacks < 1 then stacks = 1 end
    if stacks > RESTOCK_THROWN_MAX_STACKS then stacks = RESTOCK_THROWN_MAX_STACKS end

    local _, freeGeneral = CountFreeBagSlots(BAG_FAMILY_QUIVER)
    if freeGeneral <= 0 then
        Chat(string.format(L.MSG_RESTOCK_NO_ROOM, item.name))
        return true
    end
    if stacks > freeGeneral then stacks = freeGeneral end
    local wanted = stacks * stackSize

    local batch = item.batch > 0 and item.batch or 1
    local budget, limited = RestockBudget()
    local count, perBuy, useQuantity
    if batch > 1 then
        -- Sold in bundles: whole bundles only, like arrows/bullets.
        local purchases = math.max(1, math.floor(wanted / batch))
        if item.available > 0 and purchases > item.available then purchases = item.available end
        local affordable = item.price > 0 and math.floor(budget / item.price) or purchases
        if affordable < purchases then purchases = affordable else limited = false end
        count, perBuy, useQuantity = purchases * batch, batch, false
    else
        -- Sold one each: buy up to a stack per purchase.
        count = wanted
        if item.available > 0 and count > item.available then count = item.available end
        local affordable = item.price > 0 and math.floor(budget / item.price) or count
        if affordable < count then count = affordable else limited = false end
        perBuy = tonumber(SafeCall(GetMerchantItemMaxStack, item.index)) or stackSize
        if perBuy < 1 then perBuy = 1 end
        if perBuy > stackSize then perBuy = stackSize end
        useQuantity = true
    end
    if count <= 0 then
        Chat(string.format(L.MSG_RESTOCK_CANT_AFFORD, item.name))
        return true
    end

    StartRestockQueue(item, count, perBuy, useQuantity, batch, limited)
    return true
end

-- Returns true when finished (bought, or nothing to do), false to retry
-- because the vendor's item data hasn't loaded yet.
local function RunAutoRestock(lastTry)
    local db = CurrentProfile
    if not db or not merchantOpen then return true end
    if restockQueue.remaining > 0 then return true end

    local weaponType = GetRangedWeaponType()
    if weaponType == "BOW" or weaponType == "CROSSBOW" then
        if not db.restockEnabled then return true end
        return RunAmmoRestock("ARROW", BAG_FAMILY_QUIVER, lastTry)
    elseif weaponType == "GUN" then
        if not db.restockEnabled then return true end
        return RunAmmoRestock("BULLET", BAG_FAMILY_AMMO_POUCH, lastTry)
    end

    if THROWN_USES_STACK_COUNT and db.restockThrownEnabled then
        return RunThrownRestock(lastTry)
    end
    return true
end

-- The vendor's item list (and item details) can still be loading when the
-- window opens, so check a moment later and retry for a few seconds.
local RESTOCK_RETRY_DELAY = 0.5
local RESTOCK_MAX_TRIES = 8
local restockDelayFrame = CreateFrame("Frame")
restockDelayFrame:Hide()
restockDelayFrame:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) - elapsed
    if self.t > 0 then return end
    self.tries = (self.tries or 0) + 1
    local done = RunAutoRestock(self.tries >= RESTOCK_MAX_TRIES)
    if done then
        self:Hide()
    else
        self.t = RESTOCK_RETRY_DELAY
    end
end)

-- ---------------------------------------------------------------------
-- Thrown weapon repair
-- With the option on, opening a vendor that can repair while the equipped
-- Thrown weapon is damaged asks once whether to repair just that weapon
-- (the Ranged slot). "No" (or Escape) leaves it alone, and the question
-- isn't asked again until the vendor window is closed and opened again.
-- WoW: Forever only: on the Classic clients Thrown weapons are stacks and
-- are restocked instead (see RunThrownRestock).
-- ---------------------------------------------------------------------

local REPAIR_POPUP = "AMMOSMART_REPAIR_THROWN"
local thrownRepairAsked = false -- already asked during this vendor visit

-- Returns current, maximum durability when a Thrown weapon is equipped and
-- damaged; nil otherwise.
local function GetDamagedThrownDurability()
    if not IsThrownWeaponEquipped() then return nil end
    local current, maximum = SafeCall(GetInventoryItemDurability, GetRangedSlotID())
    current, maximum = tonumber(current), tonumber(maximum)
    if not current or not maximum or maximum <= 0 or current >= maximum then return nil end
    return math.floor(current + 0.5), math.floor(maximum + 0.5)
end

-- Repair cost of one item (equipped slot, or bag + slot). Newer clients
-- give it in C_TooltipInfo data (repairCost); older ones return it from
-- the tooltip Set call. This can be the full price, before any reputation
-- discount, so it is only used to find the Thrown weapon's share.
-- Returns 0 when there is nothing to repair or the cost can't be read.
local function ItemRepairCost(bagOrUnit, slot)
    local isBag = type(bagOrUnit) == "number"
    if C_TooltipInfo then
        local getter = isBag and C_TooltipInfo.GetBagItem or C_TooltipInfo.GetInventoryItem
        local data = getter and SafeCall(getter, bagOrUnit, slot)
        if type(data) == "table" then
            local cost = tonumber(data.repairCost)
            if cost and cost > 0 then return cost end
        end
    end
    scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    local cost
    if isBag then
        local _, c = SafeCall(scanTooltip.SetBagItem, scanTooltip, bagOrUnit, slot)
        cost = c
    else
        local _, _, c = SafeCall(scanTooltip.SetInventoryItem, scanTooltip, bagOrUnit, slot)
        cost = c
    end
    scanTooltip:Hide()
    cost = tonumber(cost)
    if cost and cost > 0 then return cost end
    return 0
end

local function ContainerSlotCount(bag)
    if C_Container and C_Container.GetContainerNumSlots then
        local n = SafeCall(C_Container.GetContainerNumSlots, bag)
        if n then return tonumber(n) or 0 end
    end
    if GetContainerNumSlots then return tonumber(SafeCall(GetContainerNumSlots, bag)) or 0 end
    return 0
end

local function IsDamaged(current, maximum)
    current, maximum = tonumber(current), tonumber(maximum)
    return current and maximum and maximum > 0 and current < maximum
end

-- True when nothing but the Thrown weapon needs repairing (equipped items
-- and bag items, the same items the vendor's Repair All covers).
local function ThrownIsOnlyDamagedItem()
    local rangedSlot = GetRangedSlotID()
    for slot = 1, 19 do
        if slot ~= rangedSlot and IsDamaged(SafeCall(GetInventoryItemDurability, slot)) then return false end
    end
    local bagDurability = (C_Container and C_Container.GetContainerItemDurability) or GetContainerItemDurability
    if not bagDurability then return false end
    for bag = 0, 4 do
        for slot = 1, ContainerSlotCount(bag) do
            if IsDamaged(SafeCall(bagDurability, bag, slot)) then return false end
        end
    end
    return true
end

-- What this vendor charges to repair the Thrown weapon, with its
-- reputation discount included. The vendor's Repair All total
-- (GetRepairAllCost) already has the discount, so:
--   * if the Thrown weapon is the only damaged item, that total is its
--     exact price;
--   * otherwise the total is split by each item's share of the item
--     repair prices (the discount is the same rate for every item).
-- nil if the cost can't be read. Until the vendor's total is available,
-- returns nil so the caller can try again; with lastTry it falls back to
-- the item's own repair price.
local function GetThrownRepairCost(lastTry)
    local vendorTotal = GetRepairAllCost and tonumber((SafeCall(GetRepairAllCost))) or 0
    if vendorTotal > 0 and ThrownIsOnlyDamagedItem() then return vendorTotal end

    local thrownBase = ItemRepairCost("player", GetRangedSlotID())
    if thrownBase <= 0 then return nil end
    if vendorTotal <= 0 then
        if lastTry or not GetRepairAllCost then return thrownBase end
        return nil
    end

    local baseTotal = 0
    for slot = 1, 19 do
        baseTotal = baseTotal + ItemRepairCost("player", slot)
    end
    for bag = 0, 4 do
        for slot = 1, ContainerSlotCount(bag) do
            baseTotal = baseTotal + ItemRepairCost(bag, slot)
        end
    end

    if baseTotal <= thrownBase then return vendorTotal end
    return math.max(1, math.floor(thrownBase * vendorTotal / baseTotal + 0.5))
end

local function RepairThrownWeapon()
    if not merchantOpen or not SafeCall(CanMerchantRepair) then return end
    if not GetDamagedThrownDurability() then return end
    if not (ShowRepairCursor and PickupInventoryItem) then return end

    local cost = GetThrownRepairCost(true)
    if cost and cost > (tonumber(SafeCall(GetMoney)) or 0) then
        Chat(L.MSG_REPAIR_THROWN_CANT_AFFORD)
        return
    end

    -- Clicking an item while the repair cursor is active repairs only that
    -- item, the same as using the vendor's single-item repair button.
    local wasInRepairMode = InRepairMode and SafeCall(InRepairMode)
    if not wasInRepairMode then SafeCall(ShowRepairCursor) end
    if InRepairMode and not SafeCall(InRepairMode) then return end
    SafeCall(PickupInventoryItem, GetRangedSlotID())
    if not wasInRepairMode then SafeCall(HideRepairCursor) end
    -- Safety net: if the click picked the weapon up instead, put it back.
    if CursorHasItem and SafeCall(CursorHasItem) then
        SafeCall(ClearCursor)
        return
    end

    if cost then Chat(string.format(L.MSG_REPAIR_THROWN_DONE, FormatMoneyColored(cost))) end
end

local function EnsureRepairPopup()
    if not StaticPopupDialogs or StaticPopupDialogs[REPAIR_POPUP] then return end
    StaticPopupDialogs[REPAIR_POPUP] = {
        text = "%s",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() RepairThrownWeapon() end,
        timeout = 0,
        whileDead = false,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

local function HideRepairPopup()
    if StaticPopup_Hide then SafeCall(StaticPopup_Hide, REPAIR_POPUP) end
end

-- Returns false to retry when the repair cost isn't readable yet (the
-- vendor's repair data can still be loading as the window opens); with
-- lastTry it shows the question anyway.
local function MaybeAskThrownRepair(lastTry)
    local db = CurrentProfile
    if CLIENT ~= CLIENT_FOREVER then return end -- Thrown weapons only have durability there
    if not (db and db.thrownRepairEnabled) or thrownRepairAsked or not merchantOpen then return end
    if not SafeCall(CanMerchantRepair) then return end
    local current, maximum = GetDamagedThrownDurability()
    if not current or not StaticPopup_Show then return end

    local cost = GetThrownRepairCost(lastTry)
    if not cost and not lastTry then return false end

    local text = L.REPAIR_THROWN_QUESTION .. "\n\n" .. string.format(L.REPAIR_THROWN_DURABILITY, current, maximum)
    if cost then
        text = text .. "\n" .. string.format(L.REPAIR_THROWN_COST, FormatMoneyColored(cost))
    end

    EnsureRepairPopup()
    thrownRepairAsked = true
    SafeCall(StaticPopup_Show, REPAIR_POPUP, text)
end

-- Asks shortly after the vendor opens, retrying a few times while the
-- repair cost isn't available yet.
local REPAIR_ASK_TRIES = 6
local repairAskFrame = CreateFrame("Frame")
repairAskFrame:Hide()
repairAskFrame:SetScript("OnUpdate", function(self, elapsed)
    self.t = self.t - elapsed
    if self.t > 0 then return end
    self.tries = self.tries + 1
    if MaybeAskThrownRepair(self.tries >= REPAIR_ASK_TRIES) == false then
        self.t = 0.25
    else
        self:Hide()
    end
end)

-- If the weapon gets repaired some other way (e.g. the vendor's Repair All)
-- while the question is up, close it.
local function OnDurabilityChangedForRepair()
    if merchantOpen and not GetDamagedThrownDurability() then HideRepairPopup() end
end

local function OnMerchantShow()
    merchantOpen = true
    thrownRepairAsked = false
    restockDelayFrame.t = 0.3
    restockDelayFrame.tries = 0
    restockDelayFrame:Show()
    repairAskFrame.t = 0.2
    repairAskFrame.tries = 0
    repairAskFrame:Show()
end

local function OnMerchantClosed()
    merchantOpen = false
    thrownRepairAsked = false
    repairAskFrame:Hide()
    HideRepairPopup()
    restockDelayFrame:Hide()
    if restockQueue.remaining > 0 then FinishRestock() end
end

-- ---------------------------------------------------------------------
-- Position / Lock / Size handling
-- ---------------------------------------------------------------------

local function ApplyPosition()
    local db = CurrentProfile
    frame:ClearAllPoints()
    frame:SetPoint(unpack(db.point))
end

local function ApplyIconSize()
    local size = CurrentProfile.iconSize or 36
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
    local db = CurrentProfile
    -- Mouse stays enabled either way so right-click-for-options keeps
    -- working; only dragging is gated by the lock.
    frame:EnableMouse(true)
    if db.locked then
        frame:SetScript("OnDragStart", nil)
        frame:SetScript("OnDragStop", nil)
    else
        frame:SetScript("OnDragStart", function(self)
            frameDragged = true
            HideAmmoMenu()
            self:StartMoving()
        end)
        frame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local p, _, rp, x, y = self:GetPoint()
            CurrentProfile.point = { p, "UIParent", rp, x, y }
        end)
    end
end

local function SetLocked(state)
    CurrentProfile.locked = state
    ApplyLockState()
end

function ApplyOnScreenIconVisibility()
    local db = CurrentProfile
    local show = db.showOnScreenIcon ~= false
    if show and db.onlyShowWhenLow and not ammoNeedsAttention and not optionsPanelOpen then
        show = false
    end
    frame:SetShown(show)
end

-- ---------------------------------------------------------------------
-- Shared UI helpers
-- ---------------------------------------------------------------------

local function MakeColorSwatch(parent, labelText, anchorFrame, anchorPoint, xOff, yOff, getColor, setColor)
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", anchorFrame, anchorPoint, xOff, yOff)
    label:SetText(labelText)

    local swatch = CreateFrame("Button", nil, parent)
    swatch:SetWidth(20)
    swatch:SetHeight(20)
    swatch:SetPoint("LEFT", label, "RIGHT", 10, 0)

    local swatchBG = swatch:CreateTexture(nil, "BACKGROUND")
    swatchBG:SetAllPoints(swatch)
    SetSolidColor(swatchBG, 1, 1, 1, 1)

    local tex = swatch:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints(swatch)

    local function RefreshSwatch()
        local c = getColor()
        SetSolidColor(tex, c.r, c.g, c.b, 1)
    end
    RefreshSwatch()
    swatch.Refresh = RefreshSwatch -- called again when the profile changes

    swatch:SetScript("OnClick", function()
        local c = getColor()

        local function OnChanged()
            local r, g, b = ColorPickerFrame:GetColorRGB()
            setColor(r, g, b)
            RefreshSwatch()
            UpdateAmmoDisplay()
        end

        local function OnCancel(prevValues)
            if prevValues then
                setColor(prevValues.r, prevValues.g, prevValues.b)
                RefreshSwatch()
                UpdateAmmoDisplay()
            end
        end

        if ColorPickerFrame.SetupColorPickerAndShow then
            ColorPickerFrame:SetupColorPickerAndShow({
                r = c.r, g = c.g, b = c.b,
                hasOpacity = false,
                swatchFunc = OnChanged,
                cancelFunc = OnCancel,
            })
        else
            ColorPickerFrame.func = OnChanged
            ColorPickerFrame.cancelFunc = OnCancel
            ColorPickerFrame.hasOpacity = false
            ColorPickerFrame.previousValues = { r = c.r, g = c.g, b = c.b }
            if ColorPickerFrame.SetColorRGB then
                ColorPickerFrame:SetColorRGB(c.r, c.g, c.b)
            end
            if ShowUIPanel then
                ShowUIPanel(ColorPickerFrame)
            else
                ColorPickerFrame:Show()
            end
        end
    end)

    return label, swatch
end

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
            CurrentProfile.customIcon = self.texturePath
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

-- ---------------------------------------------------------------------
-- Options Panel (tabbed)
-- ---------------------------------------------------------------------

local optionsPanel = CreateCompatFrame("Frame", "AmmoSmartOptions", UIParent)
optionsPanel:SetWidth(420)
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
    optionsPanelOpen = true
    ApplyOnScreenIconVisibility()
end)
optionsPanel:SetScript("OnHide", function()
    optionsPanelOpen = false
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

Profiles.tab = CreateTabContentFrame()
Profiles.tab:Hide()

local tabFrames = { generalTab, appearanceTab, brokerTab, restockTab, Profiles.tab }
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
    local labels = { L.TAB_GENERAL, L.TAB_APPEARANCE, L.TAB_BROKER, L.TAB_RESTOCK, L.TAB_PROFILES }
    local baseWidths = { 70, 90, 110, 70, 70 }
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

    -- Translated tab names can be wider than the English ones: widen each
    -- tab to fit its label, then shrink them all evenly if the row would
    -- run past the panel's right edge.
    local widths, total = {}, 4 * (#tabButtons - 1)
    for i, btn in ipairs(tabButtons) do
        FitButtonWidth(btn, baseWidths[i], 200)
        widths[i] = tonumber(btn:GetWidth()) or baseWidths[i]
        total = total + widths[i]
    end
    local available = 420 - 32
    if total > available then
        local scale = (available - 4 * (#tabButtons - 1)) / (total - 4 * (#tabButtons - 1))
        for i, btn in ipairs(tabButtons) do
            btn:SetWidth(math.floor(widths[i] * scale))
        end
    end
end

-- ---- General tab: title, lock, low-ammo color/threshold, reset ----

local function BuildGeneralTab()
    local title = optionsPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(L.OPTIONS_TITLE)

    local titleIcon = optionsPanel:CreateTexture(nil, "ARTWORK")
    titleIcon:SetWidth(20)
    titleIcon:SetHeight(20)
    titleIcon:SetPoint("LEFT", title, "RIGHT", 6, 0)
    titleIcon:SetTexture(ICON_ADDON)

    local lockCheck = CreateFrame("CheckButton", "AmmoSmartLockCheck", generalTab, "UICheckButtonTemplate")
    lockCheck:SetPoint("TOPLEFT", 16, -16)
    GetGlobal(lockCheck:GetName() .. "Text"):SetText(L.OPT_LOCK)
    lockCheck:SetScript("OnClick", function(self)
        SetLocked(self:GetChecked() and true or false)
    end)

    local lowCheck = CreateFrame("CheckButton", "AmmoSmartLowCheck", generalTab, "UICheckButtonTemplate")
    lowCheck:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 0, -30)
    GetGlobal(lowCheck:GetName() .. "Text"):SetText(L.OPT_LOW_COLOR)
    lowCheck:SetScript("OnClick", function(self)
        CurrentProfile.useLowAmmoColor = self:GetChecked() and true or false
        UpdateAmmoDisplay()
    end)

    local slider = CreateFrame("Slider", "AmmoSmartThresholdSlider", generalTab, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", lowCheck, "BOTTOMLEFT", 4, -36)
    slider:SetWidth(200)
    slider:SetMinMaxValues(1, 400)
    slider:SetValueStep(1)
    GetGlobal(slider:GetName() .. "Low"):SetText("1")
    GetGlobal(slider:GetName() .. "High"):SetText("400")
    GetGlobal(slider:GetName() .. "Text"):SetText(L.OPT_LOW_THRESHOLD)

    local sliderValueText = generalTab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    sliderValueText:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -6)
    slider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value + 0.5)
        CurrentProfile.lowAmmoThreshold = value
        sliderValueText:SetText(string.format(L.OPT_CURRENT, value))
        UpdateAmmoDisplay()
    end)

    -- The thrown durability slider only applies where Thrown weapons use
    -- durability (WoW: Forever). On the Classic clients a Thrown weapon's
    -- stack count is checked against the Low Ammo Threshold above instead.
    local thrownSlider, thrownValueText
    local belowSliders = sliderValueText
    if not THROWN_USES_STACK_COUNT then
        thrownSlider = CreateFrame("Slider", "AmmoSmartThrownThresholdSlider", generalTab, "OptionsSliderTemplate")
        thrownSlider:SetPoint("TOPLEFT", sliderValueText, "BOTTOMLEFT", 0, -34)
        thrownSlider:SetWidth(200)
        thrownSlider:SetMinMaxValues(1, 100)
        thrownSlider:SetValueStep(1)
        GetGlobal(thrownSlider:GetName() .. "Low"):SetText("1")
        GetGlobal(thrownSlider:GetName() .. "High"):SetText("100")
        GetGlobal(thrownSlider:GetName() .. "Text"):SetText(L.OPT_LOW_THROWN)

        thrownValueText = generalTab:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        thrownValueText:SetPoint("TOPLEFT", thrownSlider, "BOTTOMLEFT", 0, -6)
        thrownSlider:SetScript("OnValueChanged", function(self, value)
            value = math.floor(value + 0.5)
            CurrentProfile.lowThrownDurability = value
            thrownValueText:SetText(string.format(L.OPT_CURRENT, value))
            UpdateAmmoDisplay()
        end)
        belowSliders = thrownValueText
    end

    local onlyLowCheck = CreateFrame("CheckButton", "AmmoSmartOnlyLowCheck", generalTab, "UICheckButtonTemplate")
    onlyLowCheck:SetPoint("TOPLEFT", belowSliders, "BOTTOMLEFT", -4, -16)
    GetGlobal(onlyLowCheck:GetName() .. "Text"):SetText(L.OPT_ONLY_LOW)
    onlyLowCheck:SetScript("OnClick", function(self)
        CurrentProfile.onlyShowWhenLow = self:GetChecked() and true or false
        ApplyOnScreenIconVisibility()
    end)

    local resetBtn = CreateFrame("Button", nil, generalTab, "UIPanelButtonTemplate")
    resetBtn:SetWidth(140)
    resetBtn:SetHeight(22)
    resetBtn:SetPoint("TOPLEFT", onlyLowCheck, "BOTTOMLEFT", 0, -14)
    resetBtn:SetText(L.OPT_RESET)
    FitButtonWidth(resetBtn, 140, 210)
    resetBtn:SetScript("OnClick", function()
        CurrentProfile.point = { "CENTER", "UIParent", "CENTER", 0, 150 }
        ApplyPosition()
    end)

    local hint = generalTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", resetBtn, "BOTTOMLEFT", 4, -14)
    hint:SetWidth(320)
    hint:SetJustifyH("LEFT")
    hint:SetText(L.OPT_TIP)

    generalTab.RefreshValues = function()
        lockCheck:SetChecked(CurrentProfile.locked)
        lowCheck:SetChecked(CurrentProfile.useLowAmmoColor)
        onlyLowCheck:SetChecked(CurrentProfile.onlyShowWhenLow)
        slider:SetValue(CurrentProfile.lowAmmoThreshold)
        sliderValueText:SetText(string.format(L.OPT_CURRENT, CurrentProfile.lowAmmoThreshold))
        if thrownSlider then
            thrownSlider:SetValue(CurrentProfile.lowThrownDurability)
            thrownValueText:SetText(string.format(L.OPT_CURRENT, CurrentProfile.lowThrownDurability))
        end
    end
end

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
        CurrentProfile.iconSize = value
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
        CurrentProfile.customIcon = icon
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
        CurrentProfile.customIcon = nil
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
        function() return CurrentProfile.textColor end,
        function(r, g, b)
            CurrentProfile.textColor.r = r
            CurrentProfile.textColor.g = g
            CurrentProfile.textColor.b = b
        end)

    local lowLabel, lowSwatch = MakeColorSwatch(appearanceTab, L.OPT_LOW_AMMO_COLOR, normalLabel, "BOTTOMLEFT", 0, -20,
        function() return CurrentProfile.lowAmmoColor end,
        function(r, g, b)
            CurrentProfile.lowAmmoColor.r = r
            CurrentProfile.lowAmmoColor.g = g
            CurrentProfile.lowAmmoColor.b = b
        end)

    iconPicker.RefreshPreview = function()
        previewTex:SetTexture(CurrentProfile.customIcon)
    end

    appearanceTab.RefreshValues = function()
        normalSwatch.Refresh()
        lowSwatch.Refresh()
        sizeSlider:SetValue(CurrentProfile.iconSize)
        sizeValueText:SetText(string.format(L.OPT_CURRENT_PX, CurrentProfile.iconSize))
        previewTex:SetTexture(CurrentProfile.customIcon)
    end
end

-- ---- Broker / Minimap tab ----


local function BuildBrokerTab()
    local minimapCheck = CreateFrame("CheckButton", "AmmoSmartMinimapCheck", brokerTab, "UICheckButtonTemplate")
    minimapCheck:SetPoint("TOPLEFT", 20, -20)
    GetGlobal(minimapCheck:GetName() .. "Text"):SetText(L.OPT_SHOW_MINIMAP)
    minimapCheck:SetScript("OnClick", function(self)
        AmmoSmartDB.minimap.hide = not self:GetChecked()
        if dbicon and brokerObj then
            if AmmoSmartDB.minimap.hide then
                dbicon:Hide(ADDON_NAME)
            else
                dbicon:Show(ADDON_NAME)
                ShowLogoOnMinimapButton()
            end
        end
    end)

    local onScreenCheck = CreateFrame("CheckButton", "AmmoSmartOnScreenCheck", brokerTab, "UICheckButtonTemplate")
    onScreenCheck:SetPoint("TOPLEFT", minimapCheck, "BOTTOMLEFT", 0, -10)
    GetGlobal(onScreenCheck:GetName() .. "Text"):SetText(L.OPT_SHOW_ONSCREEN)
    onScreenCheck:SetScript("OnClick", function(self)
        CurrentProfile.showOnScreenIcon = self:GetChecked() and true or false
        ApplyOnScreenIconVisibility()
    end)

    -- Which icon DataBroker displays show. The minimap button always shows
    -- the AmmoSmart logo.
    local iconLabel = brokerTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    iconLabel:SetPoint("TOPLEFT", onScreenCheck, "BOTTOMLEFT", 4, -18)
    iconLabel:SetText(L.OPT_BROKER_ICON)

    local ammoIconCheck = CreateFrame("CheckButton", "AmmoSmartBrokerAmmoCheck", brokerTab, "UICheckButtonTemplate")
    ammoIconCheck:SetPoint("TOPLEFT", iconLabel, "BOTTOMLEFT", -4, -4)
    GetGlobal(ammoIconCheck:GetName() .. "Text"):SetText(L.OPT_BROKER_ICON_AMMO)

    local logoCheck = CreateFrame("CheckButton", "AmmoSmartBrokerLogoCheck", brokerTab, "UICheckButtonTemplate")
    logoCheck:SetPoint("TOPLEFT", ammoIconCheck, "BOTTOMLEFT", 0, -2)
    GetGlobal(logoCheck:GetName() .. "Text"):SetText(L.OPT_BROKER_ICON_LOGO)

    local iconHint = brokerTab:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    iconHint:SetPoint("TOPLEFT", logoCheck, "BOTTOMLEFT", 4, -4)
    iconHint:SetWidth(320)
    iconHint:SetJustifyH("LEFT")
    iconHint:SetText(L.OPT_BROKER_ICON_HINT)

    local function SetBrokerIconChoice(choice)
        CurrentProfile.brokerIconSource = choice
        ammoIconCheck:SetChecked(choice ~= "LOGO")
        logoCheck:SetChecked(choice == "LOGO")
        UpdateAmmoDisplay() -- refreshes the DataBroker icon
    end
    ammoIconCheck:SetScript("OnClick", function() SetBrokerIconChoice("AMMO") end)
    logoCheck:SetScript("OnClick", function() SetBrokerIconChoice("LOGO") end)

    local info = brokerTab:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    info:SetPoint("TOPLEFT", iconHint, "BOTTOMLEFT", 0, -20)
    info:SetWidth(320)
    info:SetJustifyH("LEFT")
    info:SetText(L.OPT_BROKER_INFO)

    brokerTab.RefreshValues = function()
        minimapCheck:SetChecked(not AmmoSmartDB.minimap.hide)
        onScreenCheck:SetChecked(CurrentProfile.showOnScreenIcon ~= false)
        ammoIconCheck:SetChecked(CurrentProfile.brokerIconSource ~= "LOGO")
        logoCheck:SetChecked(CurrentProfile.brokerIconSource == "LOGO")
    end
end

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
        CurrentProfile.restockAmount = amount
        self:SetText(tostring(amount))
    end
    amountBox:SetScript("OnEnterPressed", function(self) SaveAmount(self); self:ClearFocus() end)
    amountBox:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(CurrentProfile.restockAmount)); self:ClearFocus()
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
        local limit = tonumber(CurrentProfile.restockLimit) or 0
        goldBox:SetText(tostring(math.floor(limit / 10000)))
        silverBox:SetText(tostring(math.floor((limit % 10000) / 100)))
    end
    local function SaveLimit()
        local gold = tonumber(goldBox:GetText()) or 0
        local silver = tonumber(silverBox:GetText()) or 0
        if silver > 99 then silver = 99 end
        CurrentProfile.restockLimit = gold * 10000 + silver * 100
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
            CurrentProfile.thrownRepairEnabled = self:GetChecked() and true or false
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
            CurrentProfile.restockThrownStacks = stacks
            self:SetText(tostring(stacks))
        end
        stacksBox:SetScript("OnEnterPressed", function(self) SaveStacks(self); self:ClearFocus() end)
        stacksBox:SetScript("OnEscapePressed", function(self)
            self:SetText(tostring(CurrentProfile.restockThrownStacks)); self:ClearFocus()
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
        local on = CurrentProfile.restockEnabled and true or false
        local useAmount = on and not CurrentProfile.restockFillEmpty
        if on then fillCheck:Enable() else fillCheck:Disable() end
        fillCheck:SetAlpha(on and 1 or 0.5)
        SetBoxEnabled(amountBox, useAmount)
        amountLabel:SetAlpha(useAmount and 1 or 0.5)
        local thrownOn = thrownCheck and CurrentProfile.restockThrownEnabled and true or false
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
        CurrentProfile.restockEnabled = self:GetChecked() and true or false
        UpdateEnabledState()
    end)
    fillCheck:SetScript("OnClick", function(self)
        CurrentProfile.restockFillEmpty = self:GetChecked() and true or false
        UpdateEnabledState()
    end)
    if thrownCheck then
        thrownCheck:SetScript("OnClick", function(self)
            CurrentProfile.restockThrownEnabled = self:GetChecked() and true or false
            UpdateEnabledState()
        end)
    end

    restockTab.RefreshValues = function()
        enableCheck:SetChecked(CurrentProfile.restockEnabled)
        fillCheck:SetChecked(CurrentProfile.restockFillEmpty)
        if repairCheck then repairCheck:SetChecked(CurrentProfile.thrownRepairEnabled) end
        if thrownCheck then
            thrownCheck:SetChecked(CurrentProfile.restockThrownEnabled)
            local stacks = math.floor(tonumber(CurrentProfile.restockThrownStacks) or 1)
            if stacks < 1 then stacks = 1 end
            if stacks > RESTOCK_THROWN_MAX_STACKS then stacks = RESTOCK_THROWN_MAX_STACKS end
            CurrentProfile.restockThrownStacks = stacks
            stacksBox:SetText(tostring(stacks))
        end
        CurrentProfile.restockAmount = RoundRestockAmount(CurrentProfile.restockAmount)
        amountBox:SetText(tostring(CurrentProfile.restockAmount))
        ShowLimit()
        UpdateEnabledState()
    end
end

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
        AmmoSmartDB.profiles[name] = DeepCopy(CurrentProfile) -- starts from the current settings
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
ToggleOptions = ToggleOptionsImpl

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

-- ---------------------------------------------------------------------
-- Minimap button
-- ---------------------------------------------------------------------

-- The minimap button is created by LibDBIcon-1.0 from the DataBroker
-- object above. Using the standard library (instead of a hand-built
-- button) is what lets minimap-button manager addons such as Leatrix
-- Plus (Minimap Button Bag / "Combine addon buttons"), MinimapButtonButton
-- and similar detect, group, and reposition it correctly, including when
-- the minimap is made square or rescaled.
local function CreateMinimapButton()
    if not (dbicon and brokerObj) then return end
    if not dbicon:IsRegistered(ADDON_NAME) then
        dbicon:Register(ADDON_NAME, brokerObj, AmmoSmartDB.minimap)
    end
    ShowLogoOnMinimapButton()
end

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

-- ---------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------

SLASH_AMMOSMART1 = "/as"
SlashCmdList["AMMOSMART"] = function(msg)
    msg = msg or ""
    local lower = string.lower(msg)
    if lower == "lock" then
        SetLocked(true)
        Chat(L.MSG_LOCKED)
    elseif lower == "unlock" then
        SetLocked(false)
        Chat(L.MSG_UNLOCKED)
    else
        ToggleOptions()
    end
end

-- ---------------------------------------------------------------------
-- Event handling / init
-- ---------------------------------------------------------------------

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("UNIT_INVENTORY_CHANGED")
frame:RegisterEvent("BAG_UPDATE")
-- PLAYER_EQUIPMENT_CHANGED is the modern (Mainline) event for any
-- equipment slot changing, including the Ranged and Ammo slots. On this
-- hybrid client, equipping a weapon (Ranged slot) reliably triggers a
-- refresh, but equipping ammo straight into the Ammo slot doesn't always
-- fire UNIT_INVENTORY_CHANGED/BAG_UPDATE the same way - leaving the
-- display stuck at the old count until something else happened to
-- trigger a refresh. Registering this as well covers that gap.
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
-- Thrown weapons use durability as their ammo; this event fires as it drops.
-- Wrapped in pcall in case this client doesn't know the event.
pcall(frame.RegisterEvent, frame, "UPDATE_INVENTORY_DURABILITY")
frame:RegisterEvent("MERCHANT_SHOW")
frame:RegisterEvent("MERCHANT_CLOSED")

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        -- First load: start from the SimpleAmmoCount settings if available
        -- (they become the Default profile).
        if AmmoSmartDB == nil and type(SimpleAmmoCountDB) == "table" then
            AmmoSmartDB = DeepCopy(SimpleAmmoCountDB)
            self.importedOldSettings = true
        end
        if OldAddon.IsLoaded() then
            OldAddon.Disable()
            self.oldAddonRunning = true
        end

        AmmoSmartDB = Profiles.UpgradeRoot(AmmoSmartDB)
        Profiles.LoadForCharacter()
        ApplyPosition()
        ApplyIconSize()
        ApplyLockState()
        ApplyOnScreenIconVisibility()

        BuildTabButtons()
        BuildGeneralTab()
        BuildAppearanceTab()
        BuildBrokerTab()
        BuildRestockTab()
        Profiles.BuildTab()
        SkinOptionsPanelAsWindow()
        SelectTab(1)

        CreateMinimapButton()

        UpdateAmmoDisplay()
    elseif event == "PLAYER_ENTERING_WORLD" then
        UpdateAmmoDisplay()
        -- Shown once, after login, so it isn't lost in the loading screen.
        if self.oldAddonRunning then
            OldAddon.ShowPopup(self.importedOldSettings)
            self.oldAddonRunning = nil
            self.importedOldSettings = nil
        end
    elseif event == "UNIT_INVENTORY_CHANGED" then
        if arg1 == "player" then
            UpdateAmmoDisplay()
        end
    elseif event == "BAG_UPDATE" then
        UpdateAmmoDisplay()
        RefreshAmmoMenuIfShown()
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        UpdateAmmoDisplay()
        RefreshAmmoMenuIfShown()
    elseif event == "UPDATE_INVENTORY_DURABILITY" then
        UpdateAmmoDisplay()
        OnDurabilityChangedForRepair()
    elseif event == "MERCHANT_SHOW" then
        OnMerchantShow()
    elseif event == "MERCHANT_CLOSED" then
        OnMerchantClosed()
    end
end)

frame:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then
        ToggleOptions()
    elseif button == "LeftButton" then
        if frameDragged then
            frameDragged = false
        else
            ToggleAmmoMenu()
        end
    end
end)

frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("AmmoSmart")
    GameTooltip:AddLine(L.TOOLTIP_CHOOSE_AMMO, 1, 1, 1)
    GameTooltip:AddLine(L.TOOLTIP_OPTIONS, 1, 1, 1)
    GameTooltip:Show()
end)
frame:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)
