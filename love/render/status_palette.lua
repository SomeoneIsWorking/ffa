-- The Dark status's palette consequence, decoded from the guest's own registers.
--
-- bank00 setDarkGraphicEffect $01f4-$0203 writes BGP $3f and OBP1 $bf from two `ld A, nn`
-- immediates and removeDarkGraphicEffect $0204-$0213 writes BGP $e4 and OBP1 $d0, setting and
-- clearing wPlayerSpecialFlags bit 1 either way. This adapter owns what those bytes mean: a DMG
-- palette register packs one two-bit shade number per source colour number, most significant pair
-- first, where shade 0 is white and shade 3 is black. Nothing here invents a colour -- the register
-- bytes come from the ROM (love/assets/player.lua reads the four operands) and the shade numbers
-- resolve through the project's own ramp in love/render/palette.lua.
--
-- A DMG palette register selects a hardware shade; it does not itself name a colour. That is why
-- the adapter publishes the decoded shade numbers alongside the colours they resolve to, and why
-- `darkest_fraction` is computed from the decoded register rather than written down.
--
-- The two surfaces that carry DMG palette semantics apply these families through `resolve`:
-- love/render/sprite_geometry.lua for the OBJ billboards and love/render/terrain_art_geometry.lua
-- for the BG terrain-art atlas. The authored 3D mesh has no source colour number and therefore no
-- claim from a palette register.

local Palette = require("love.render.palette")

local StatusPalette = {}

StatusPalette.SOURCE_COLOUR_COUNT = 4
StatusPalette.SHADE_COUNT = 4

local function failure(message)
    return nil, message
end

local function is_byte(value)
    return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= 0xFF
end

local function count_darkest(shades)
    local darkest = 0
    for _, shade in ipairs(shades) do
        if shade == StatusPalette.SHADE_COUNT - 1 then darkest = darkest + 1 end
    end
    return darkest
end

-- bits 7-6 hold colour number 0, bits 5-4 colour number 1, bits 3-2 colour number 2, bits 1-0
-- colour number 3.
function StatusPalette.shade_numbers(register)
    if not is_byte(register) then
        return failure("a DMG palette register must be an unsigned byte")
    end
    local shades = {}
    for colour = 0, StatusPalette.SOURCE_COLOUR_COUNT - 1 do
        shades[colour + 1] = math.floor(register / (2 ^ (2 * (StatusPalette.SOURCE_COLOUR_COUNT - 1 - colour))))
            % StatusPalette.SHADE_COUNT
    end
    return { register = register, shades = shades, darkest_fraction = count_darkest(shades) }
end

local function colors_for(shades)
    local colors = {}
    for index, shade in ipairs(shades) do
        colors[index] = assert(Palette.FFA_SHADES[shade + 1],
            "decoded palette shade has no project colour")
    end
    return colors
end

-- One decoded family. `shade_numbers` is deliberately also a field so a caller can report the
-- recovered value without re-deriving it from the colours.
local function family(register)
    local decoded = assert(StatusPalette.shade_numbers(register))
    return { register = register, shades = decoded.shades, darkest_fraction = decoded.darkest_fraction,
        colors = colors_for(decoded.shades) }
end

-- The host's own ramp, expressed as a shade table so that every surface resolves colours through
-- one rule instead of each pass indexing love/render/palette.lua for itself. Palette.FFA runs
-- light-to-dark as the source colour number rises and Palette.FFA_SHADES runs light-to-dark as the
-- shade number falls, so source colour number n is shade (SHADE_COUNT - 1 - n).
--
-- That is not a convenient restatement of the guest's normal BGP: it is the same colour table
-- removeDarkGraphicEffect's $e4 decodes to, so the disassembly itself says $e4 is the ordinary
-- background palette. Only colour number 0 differs from FFA[1] in alpha, which is why this table
-- resolves it to the opaque shade-3 colour the background and the OBJ surfaces both draw.
local BASE_SHADES = {}
for colour = 0, StatusPalette.SHADE_COUNT - 1 do
    BASE_SHADES[colour + 1] = StatusPalette.SHADE_COUNT - 1 - colour
end
StatusPalette.BASE = { shades = BASE_SHADES, darkest_fraction = count_darkest(BASE_SHADES),
    colors = colors_for(BASE_SHADES) }

function StatusPalette.base_colors()
    return StatusPalette.BASE.colors
end

-- The single rule both DMG surfaces resolve through: a source colour number indexes the surface's
-- shade-resolved colour table. A pass with no table has no Dark register to apply and draws the
-- base ramp, which is what it has always drawn.
function StatusPalette.resolve(colors, source_color_number)
    local resolved = (colors or StatusPalette.BASE.colors)[source_color_number + 1]
    if not resolved then
        return failure(string.format("source colour number %s has no colour in this ramp",
            tostring(source_color_number)))
    end
    return resolved
end

-- The four source registers, in the order bank00 $01f4-$0213 writes and restores them.
function StatusPalette.from_registers(dark_background, dark_object, normal_background, normal_object)
    local names = { "dark_background", "dark_object", "normal_background", "normal_object" }
    local registers = { dark_background = dark_background, dark_object = dark_object,
        normal_background = normal_background, normal_object = normal_object }
    for _, name in ipairs(names) do
        if not is_byte(registers[name]) then
            return failure(string.format("the %s palette register decoded as %s, not an unsigned byte",
                name, tostring(registers[name])))
        end
    end
    return { registers = registers,
        background = { dark = family(dark_background), normal = family(normal_background) },
        object = { dark = family(dark_object), normal = family(normal_object) } }
end

-- Read the recorded `ld A, nn` operand bytes. The caller owns the ROM; this adapter only refuses a
-- ROM too short to hold them rather than substituting a remembered register value.
function StatusPalette.from_rom(rom, operands)
    if type(rom) ~= "string" then
        return failure("the Dark palette decode needs the FFA ROM bytes")
    end
    if type(operands) ~= "table" then
        return failure("the Dark palette decode needs the recorded bank00 operand offsets")
    end
    local missing
    for _, offset in pairs(operands) do
        if offset + 1 > #rom then missing = offset break end
    end
    if missing then
        return failure(string.format("ROM has %d bytes; the Dark palette operand at $%04x is out of "
            .. "bounds", #rom, missing))
    end
    return StatusPalette.from_registers(rom:byte(operands.dark_background + 1),
        rom:byte(operands.dark_object + 1), rom:byte(operands.normal_background + 1),
        rom:byte(operands.normal_object + 1))
end

-- Interned selection so a render cache can key on table identity rather than rebuilding per frame.
function StatusPalette.background(palette, dark)
    assert(palette and palette.background, "the Dark palette adapter has no decoded background family")
    return dark and palette.background.dark or palette.background.normal
end

function StatusPalette.object(palette, dark)
    assert(palette and palette.object, "the Dark palette adapter has no decoded object family")
    return dark and palette.object.dark or palette.object.normal
end

-- The colours one DMG surface presents. Dark replaces the register bank00 $01f4-$0203 writes for
-- that surface; without Dark the surface keeps the base ramp, and for the background that ramp is
-- the same colour table removeDarkGraphicEffect's $e4 restores.
function StatusPalette.background_colors(palette, dark)
    if not dark then return StatusPalette.BASE.colors end
    return StatusPalette.background(palette, true).colors
end

-- OBP1 is FFA's shared object palette, so the same $d0 and $bf pair the Dark routine writes is the
-- pair scriptOpCodeFlashScreen, both fade ramps and bossUpdate use for objects. Applying $bf to the
-- player's OBJ surface while Dark is set is that register's literal claim; without Dark the host
-- keeps the base ramp rather than adopting the guest's whole-screen object default.
function StatusPalette.object_colors(palette, dark)
    if not dark then return StatusPalette.BASE.colors end
    return StatusPalette.object(palette, true).colors
end

return StatusPalette
