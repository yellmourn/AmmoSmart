--------------------------------------------------------------------------
-- AmmoSmart: Options/Widgets.lua
-- Small UI helpers shared by the options tabs.
--------------------------------------------------------------------------
local _, ns = ...
if ns.dormant then return end -- not an ammo class (see Core/Init.lua)

-- Shared from earlier files (see the ns.<name> exports at the end of each).
local SetSolidColor = ns.SetSolidColor
local UpdateAmmoDisplay = ns.UpdateAmmoDisplay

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

-- Shared with later files.
ns.MakeColorSwatch = MakeColorSwatch
