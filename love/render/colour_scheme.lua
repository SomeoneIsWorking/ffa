-- The colour mode's authored ramps (data/palettes/colour.txt) and which ramp each surface uses. The
-- Game Boy mode is the scheme with no file: every surface resolves to Palette.GB_RAMP.
local Palette = require("love.render.palette")
local SurfaceKind = require("love.render.surface_kind")

local ColourScheme = {}
ColourScheme.__index = ColourScheme

ColourScheme.PATH = "data/palettes/colour.txt"
ColourScheme.SPRITE_CLASSES = { player = true, npc = true, projectile = true }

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
    local scheme = setmetatable({ mode = "colour", palettes = {}, maps = {}, metatiles = {}, sprites = {},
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
            assert(#fields >= 3, where .. ": map needs kind=palette pairs")
            local kinds = scheme.maps[parse_map(fields[2], where)] or {}
            scheme.maps[parse_map(fields[2], where)] = kinds
            for index = 3, #fields do
                local kind, name = fields[index]:match("^(%a+)=(%S+)$")
                assert(kind, where .. ": " .. fields[index] .. " is not kind=palette")
                kinds[kind] = name
                pending[#pending + 1] = { name = name, where = where }
            end
        elseif verb == "metatile" then
            assert(#fields >= 4, where .. ": metatile needs a map, ids and a kind")
            local map = parse_map(fields[2], where)
            assert(map ~= "*", where .. ": metatile kinds belong to one map")
            local kinds = scheme.metatiles[map] or {}
            scheme.metatiles[map] = kinds
            for index = 3, #fields - 1 do
                local id = fields[index]:match("^%$(%x%x)$")
                assert(id, where .. ": " .. fields[index] .. " is not a $NN metatile id")
                kinds[tonumber(id, 16)] = fields[#fields]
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
    assert(scheme.maps["*"], source .. " needs a `map *` default")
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

-- The kind a metatile of `map` is coloured as.
function ColourScheme:metatile_kind(map, id, attributes)
    local named = self.metatiles and self.metatiles[map]
    return named and named[id] or SurfaceKind.of(attributes)
end

-- The ramp of a kind on a map; `base` is the diorama base.
function ColourScheme:kind_ramp(map, kind)
    if self.mode == "gb" then return Palette.GB_RAMP end
    if kind == "base" then return self:_named(self.base) end
    local own = self.maps[map]
    local name = own and own[kind] or self.maps["*"][kind]
    assert(name, string.format("colour scheme gives kind %s on map $%02x no palette", kind, map))
    return self:_named(name)
end

function ColourScheme:metatile_ramp(map, id, attributes)
    if self.mode == "gb" then return Palette.GB_RAMP end
    return self:kind_ramp(map, self:metatile_kind(map, id, attributes))
end

function ColourScheme:sprite_ramp(class)
    if self.mode == "gb" then return Palette.GB_RAMP end
    return self:_named(assert(self.sprites[class], "unknown sprite class " .. tostring(class)))
end

function ColourScheme:hud_ramp()
    if self.mode == "gb" then return Palette.GB_RAMP end
    return self:_named(self.hud)
end

return ColourScheme
