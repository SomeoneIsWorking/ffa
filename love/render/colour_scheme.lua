-- The colour mode's authored ramps (data/palettes/colour.txt) and which ramp each surface uses: a
-- picture's ramp is its map's palette for the AoM class it shows (love/render/picture_classes.lua),
-- an upright class (`rock-face`) falling back to its class. The Game Boy mode is the scheme with no
-- file: every surface resolves to Palette.GB_RAMP.
local Palette = require("love.render.palette")
local PictureClasses = require("love.render.picture_classes")

local ColourScheme = {}
ColourScheme.__index = ColourScheme

ColourScheme.PATH = "data/palettes/colour.txt"
ColourScheme.SPRITE_CLASSES = { player = true, npc = true, projectile = true, cure = true, heal = true, mute = true, sleep = true,
    fire = true, ice = true, lightning = true, nuke = true, blow = true, dust = true }
-- The palette of a picture no authored cell shows.
ColourScheme.UNSEEN = "unseen"

local function parse_colour(text, where)
    local hex = text:match("^#(%x%x%x%x%x%x)$")
    assert(hex, where .. ": colour " .. text .. " is not #rrggbb")
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255,
        tonumber(hex:sub(5, 6), 16) / 255, 1 }
end

local function parse_map(text, where)
    if text == "*" then return "*" end
    local value = text:match("^%x%x$")
    assert(value, where .. ": map " .. text .. " is not two hex digits or *")
    return tonumber(value, 16)
end

local function fields_of(line)
    local fields = {}
    for field in line:gmatch("%S+") do fields[#fields + 1] = field end
    return fields
end

function ColourScheme.parse(text, source)
    local scheme = setmetatable({ mode = "colour", palettes = {}, maps = {}, sprites = {},
        hud = nil, base = nil }, ColourScheme)
    local pending = {}
    local line_number = 0
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        line_number = line_number + 1
        local where = string.format("%s:%d", source, line_number)
        local fields = fields_of(raw:gsub("%s#%s.*", ""):gsub("^#%s.*", ""):gsub("^#$", ""))
        local verb = fields[1]
        if verb == "palette" then
            assert(#fields == 6, where .. ": palette needs a name and four colours")
            assert(not scheme.palettes[fields[2]], where .. ": palette " .. fields[2] .. " is defined twice")
            local ramp = {}
            for shade = 1, 4 do ramp[shade] = parse_colour(fields[shade + 2], where) end
            scheme.palettes[fields[2]] = ramp
        elseif verb == "map" then
            assert(#fields >= 3, where .. ": map needs class=palette pairs")
            local classes = scheme.maps[parse_map(fields[2], where)] or {}
            scheme.maps[parse_map(fields[2], where)] = classes
            for index = 3, #fields do
                local class, name = fields[index]:match("^(%l+%-?%l*)=(%S+)$")
                assert(class, where .. ": " .. fields[index] .. " is not class=palette")
                classes[class] = name
                pending[#pending + 1] = { name = name, where = where }
            end
        elseif verb == "sprite" then
            assert(#fields == 3 and ColourScheme.SPRITE_CLASSES[fields[2]], where .. ": sprite needs a known class and a palette")
            scheme.sprites[fields[2]] = fields[3]
            pending[#pending + 1] = { name = fields[3], where = where }
        elseif verb == "hud" or verb == "base" then
            assert(#fields == 2, where .. ": " .. verb .. " needs one palette")
            scheme[verb] = fields[2]
            pending[#pending + 1] = { name = fields[2], where = where }
        else
            assert(verb == nil, where .. ": unknown record " .. tostring(verb))
        end
    end
    for _, reference in ipairs(pending) do
        assert(scheme.palettes[reference.name], reference.where .. ": palette " .. reference.name .. " is not defined")
    end
    assert(scheme.maps["*"] and scheme.maps["*"][ColourScheme.UNSEEN],
        source .. " needs a `map *` default with an " .. ColourScheme.UNSEEN .. " palette")
    for class in pairs(ColourScheme.SPRITE_CLASSES) do
        assert(scheme.sprites[class], source .. " assigns no palette to sprite class " .. class)
    end
    assert(scheme.hud and scheme.base, source .. " needs hud and base palettes")
    return scheme
end

function ColourScheme.load(filesystem)
    return ColourScheme.parse(filesystem:read(ColourScheme.PATH), ColourScheme.PATH)
end

-- The Game Boy mode: one ramp for every surface.
ColourScheme.GAME_BOY = setmetatable({ mode = "gb" }, ColourScheme)

function ColourScheme:_named(name)
    return assert(self.palettes[name], "colour scheme has no palette " .. tostring(name))
end

-- The ramp of an AoM class on a map, nil for a picture no cell shows.
function ColourScheme:class_ramp(map, class)
    if self.mode == "gb" then return Palette.GB_RAMP end
    class = class or ColourScheme.UNSEEN
    local own, all = self.maps[map] or {}, self.maps["*"]
    local base = PictureClasses.base(class)
    -- A dungeon's look names palettes themselves.
    local name = own[class] or all[class] or own[base] or all[base] or self.palettes[class] and class
    assert(name, string.format("colour scheme gives class %s on map $%02x no palette", class, map))
    return self:_named(name)
end

-- The diorama base and the table it stands on.
function ColourScheme:base_ramp()
    if self.mode == "gb" then return Palette.GB_RAMP end
    return self:_named(self.base)
end

function ColourScheme:sprite_ramp(class)
    if self.mode == "gb" then return Palette.GB_RAMP end
    return self:_named(assert(self.sprites[class], "unknown sprite class " .. tostring(class)))
end

-- The colours of the eight spells, a blow and what is left of the fallen, in a row, four each.
local SPELLS = { "cure", "heal", "mute", "sleep", "fire", "ice", "lightning", "nuke", "blow", "dust" }
function ColourScheme:spell_ramps()
    if not self.spells then
        local row = {}
        for _, spell in ipairs(SPELLS) do
            for shade = 1, 4 do row[#row + 1] = self:sprite_ramp(spell)[shade] end
        end
        self.spells = row
    end
    return self.spells
end

function ColourScheme:hud_ramp()
    if self.mode == "gb" then return Palette.GB_RAMP end
    return self:_named(self.hud)
end

return ColourScheme
