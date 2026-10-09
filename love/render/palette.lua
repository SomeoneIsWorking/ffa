-- The Game Boy mode's four shades, indexed by DMG shade number + 1: shade 0 is the LCD's lightest
-- and shade 3 its darkest. Colour mode replaces this ramp per surface (love/render/colour_scheme.lua).
local Palette = {}

Palette.GB_RAMP = {
    { 0.878, 0.906, 0.784, 1 },
    { 0.604, 0.678, 0.506, 1 },
    { 0.310, 0.384, 0.337, 1 },
    { 0.090, 0.129, 0.137, 1 },
}

return Palette
