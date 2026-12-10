--------------------------------------------------------------------------
-- AmmoSmart: Core/Profiles.lua
-- Per-character profiles inside the account-wide AmmoSmartDB.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local CopyDefaults = ns.CopyDefaults
local DeepCopy = ns.DeepCopy
local DEFAULTS = ns.DEFAULTS
local SafeCall = ns.SafeCall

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
    ns.profile = root.profiles[name]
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
    for k in pairs(ns.profile) do ns.profile[k] = nil end
    if source then
        for k, v in pairs(source) do ns.profile[k] = DeepCopy(v) end
    end
    CopyDefaults(DEFAULTS, ns.profile)
end

-- Shared with later files.
ns.Profiles = Profiles
