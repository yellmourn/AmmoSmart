--------------------------------------------------------------------------
-- AmmoSmart: Core/Init.lua
-- Shared setup: addon namespace, chat output, the class check, API
-- compatibility helpers, default settings and table helpers.
--------------------------------------------------------------------------

local ADDON_NAME = "AmmoSmart"
local ICON_ADDON = "Interface\\AddOns\\AmmoSmart\\Icon" -- AmmoSmart logo (addon list, options title, minimap button)

-- Localized text. The files in Locales/ fill ns.L (English first, then the
-- player's language on top of it). A key missing from every file falls back
-- to showing the key itself instead of raising an error.
local _, ns = ...
ns = ns or {}
local L = ns.L or {}

-- ns.profile: settings in use by this character, one profile inside the
-- account-wide AmmoSmartDB (see Core/Profiles.lua). nil until ADDON_LOADED.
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
    ns.dormant = true -- every later file checks this and stops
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
-- padding: extra width around the label (default 24).
local function FitButtonWidth(btn, minWidth, maxWidth, padding)
    local fontString = btn.GetFontString and btn:GetFontString()
    local textWidth = fontString and fontString.GetStringWidth and tonumber(fontString:GetStringWidth())
    if textWidth then
        btn:SetWidth(math.min(maxWidth or 9999, math.max(minWidth, math.ceil(textWidth + (padding or 24)))))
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
    -- Boss Ammo tab. bossAmmoID / trashAmmoID (item IDs) have no default.
    bossAmmoPrompt = false,
    costChat = true,
    restockThrownEnabled = false, -- Classic clients only
    restockThrownStacks = 1,
    thrownRepairEnabled = false,  -- WoW: Forever only
}

local function DeepCopy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for k, v in pairs(value) do copy[k] = DeepCopy(v) end
    return copy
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

-- Shared with later files.
ns.ADDON_NAME = ADDON_NAME
ns.Chat = Chat
ns.CopyDefaults = CopyDefaults
ns.CreateCompatFrame = CreateCompatFrame
ns.DeepCopy = DeepCopy
ns.DEFAULTS = DEFAULTS
ns.FitButtonWidth = FitButtonWidth
ns.GetGlobal = GetGlobal
ns.ICON_ADDON = ICON_ADDON
ns.IS_ENGLISH_LOCALE = IS_ENGLISH_LOCALE
ns.L = L
ns.SafeCall = SafeCall
ns.SetSolidColor = SetSolidColor
ns.unpack = unpack
