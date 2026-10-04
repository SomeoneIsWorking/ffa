local Palette = {}

Palette.FFA = {
    { 0.035, 0.047, 0.075, 0 },
    { 0.18, 0.24, 0.23, 1 },
    { 0.62, 0.58, 0.42, 1 },
    { 0.95, 0.89, 0.52, 1 },
}

-- A DMG palette register holds one two-bit shade number per source colour number, 0 (white) through
-- 3 (black), and that is a different axis from FFA[1] above, which is indexed by the 2bpp source
-- colour number itself. The two are kept apart so a decoded register never silently restates the
-- identity ramp. Shade 3 is the scene's own background colour at full opacity, because FFA[1] is
-- the transparent entry and cannot also stand in for an opaque darkest shade.
Palette.FFA_SHADES = {
    Palette.FFA[4],
    Palette.FFA[3],
    Palette.FFA[2],
    { Palette.FFA[1][1], Palette.FFA[1][2], Palette.FFA[1][3], 1 },
}

return Palette
