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

-- Pan Docs: bits 1-0 hold colour number 0's shade, bits 3-2 colour 1, bits 5-4 colour 2, bits 7-6
-- colour 3 (src/core/dmg_palette.cpp reads the same order).
function StatusPalette.shade_numbers(register)
    if not is_byte(register) then
        return failure("a DMG palette register must be an unsigned byte")
    end
    local shades = {}
    for colour = 0, StatusPalette.SOURCE_COLOUR_COUNT - 1 do
        shades[colour + 1] = math.floor(register / (4 ^ colour)) % StatusPalette.SHADE_COUNT
    end
    return { register = register, shades = shades, darkest_fraction = count_darkest(shades) }
end

-- Interned per ramp and shade list, so a render cache can key on table identity.
local interned = setmetatable({}, { __mode = "k" })

-- A ramp two shades lighter, white hot: what a struck figure flashes in.
local glaring = setmetatable({}, { __mode = "k" })
function StatusPalette.glare(ramp)
    glaring[ramp] = glaring[ramp] or { ramp[1], ramp[1], ramp[1], ramp[3] }
    return glaring[ramp]
end

-- One shade lighter inside the same outline: a figure nothing can touch.
local paling = setmetatable({}, { __mode = "k" })
function StatusPalette.pale(ramp)
    paling[ramp] = paling[ramp] or { ramp[1], ramp[1], ramp[2], ramp[4] }
    return paling[ramp]
end

-- The colour each source colour number shows: the ramp's colour for the shade the register gives it.
function StatusPalette.colors(ramp, shades)
    ramp = ramp or Palette.GB_RAMP
    local by_ramp = interned[ramp]
    if not by_ramp then
        by_ramp = {}
        interned[ramp] = by_ramp
    end
    local key = table.concat(shades, ",")
    local colors = by_ramp[key]
    if not colors then
        colors = {}
        for index, shade in ipairs(shades) do
            colors[index] = assert(ramp[shade + 1], "decoded palette shade has no ramp colour")
        end
        by_ramp[key] = colors
    end
    return colors
end

local function family(register)
    local decoded = assert(StatusPalette.shade_numbers(register))
    return { register = register, shades = decoded.shades, darkest_fraction = decoded.darkest_fraction }
end

-- BGP $e4, which removeDarkGraphicEffect restores: every source colour on its own shade.
StatusPalette.BASE = family(0xE4)

function StatusPalette.base_colors(ramp)
    return StatusPalette.colors(ramp, StatusPalette.BASE.shades)
end

-- The single rule every surface resolves through: a source colour number indexes the surface's
-- shade-resolved colour table. A nil table is the Game Boy ramp's base.
function StatusPalette.resolve(colors, source_color_number)
    local resolved = (colors or StatusPalette.base_colors())[source_color_number + 1]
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

-- The colours one DMG surface presents on `ramp`. Dark replaces the register bank00 $01f4-$0203
-- writes for that surface; without Dark the surface keeps BGP $e4's identity.
function StatusPalette.background_colors(palette, dark, ramp)
    if not dark then return StatusPalette.base_colors(ramp) end
    return StatusPalette.colors(ramp, StatusPalette.background(palette, true).shades)
end

-- OBP1 is FFA's shared object palette; $bf applies to the player's OBJ surface while Dark is set.
function StatusPalette.object_colors(palette, dark, ramp)
    if not dark then return StatusPalette.base_colors(ramp) end
    return StatusPalette.colors(ramp, StatusPalette.object(palette, true).shades)
end

return StatusPalette
