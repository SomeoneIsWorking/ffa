-- What each FFA metatile picture shows, per guest map: the one kind colour mode picks a palette by and
-- the diorama builds a picture's shape by. data/diorama/metatiles/MM.metatiles names kinds judged from
-- the pictures (`KIND $ID... [model=NAME paint=game|tile]`); an unnamed metatile takes its kind from
-- its attribute word, the bytes checkTileCollision 00:190F masks: land $30, water $c0, modes $100/$200.
local MetatileKinds = {}
MetatileKinds.__index = MetatileKinds

MetatileKinds.PATH = "data/diorama/metatiles"

-- How the diorama shows each named kind: `model` stands a voxel model on the cell, `upright` shows the
-- picture once at the foot of the face it bounds, `hanging` hangs it down the whole face, `fill` may
-- cover a cell whose own picture left its top, `picture` lies flat where FFA drew it.
MetatileKinds.ROLES = {
    tree = "model", bush = "model",
    facade = "upright", cliff = "upright",
    vine = "hanging",
    ground = "fill", rock = "fill", roof = "fill",
    sign = "picture",
}
local PAINTS = { game = true, tile = true }

local function bits(word, low_bit, count)
    return math.floor(word / 2 ^ low_bit) % 2 ^ count
end

-- The kind an attribute word gives a metatile no file names.
function MetatileKinds.of_attributes(attributes)
    assert(type(attributes) == "number", "a metatile needs its attribute word to have a kind")
    if bits(attributes, 4, 2) ~= 0 then return "ground" end
    if bits(attributes, 6, 2) ~= 0 then return "water" end
    if bits(attributes, 8, 2) == 3 then return "low" end
    return "solid"
end

local function fields_of(line)
    local fields = {}
    for field in line:gmatch("%S+") do fields[#fields + 1] = field end
    return fields
end

-- One map's file: { [id] = { kind, model = { name, paint } } }.
function MetatileKinds.parse(text, source)
    local named = {}
    local line_number = 0
    for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
        line_number = line_number + 1
        local where = string.format("%s:%d", source, line_number)
        local fields = fields_of(raw:gsub("#.*", ""))
        if #fields > 0 then
            local kind = fields[1]
            local role = MetatileKinds.ROLES[kind]
            assert(role, where .. ": unknown kind " .. kind)
            local entry = { kind = kind }
            local ids = {}
            for index = 2, #fields do
                local id = fields[index]:match("^%$(%x%x)$")
                local key, value = fields[index]:match("^(%a+)=(%S+)$")
                if id then
                    ids[#ids + 1] = tonumber(id, 16)
                elseif key == "model" or key == "paint" then
                    entry.model = entry.model or {}
                    entry.model[key == "model" and "name" or "paint"] = value
                else
                    error(where .. ": " .. fields[index] .. " is not a $NN metatile id, model= or paint=")
                end
            end
            assert(#ids > 0, where .. ": " .. kind .. " names no metatile")
            assert((role == "model") == (entry.model ~= nil), where .. ": model= and paint= belong to tree and bush")
            if entry.model then
                assert(entry.model.name and not entry.model.name:find("[/\\.]"), where .. ": model= needs a bare .vox name")
                assert(PAINTS[entry.model.paint], where .. ": paint= must be game or tile")
            end
            for _, id in ipairs(ids) do
                assert(not named[id], string.format("%s: $%02x is named twice", where, id))
                named[id] = entry
            end
        end
    end
    return named
end

-- Every map's file under PATH. `models(name)` returns the parsed .vox a model= names.
function MetatileKinds.load(filesystem, models)
    local kinds = setmetatable({ maps = {} }, MetatileKinds)
    for _, file in ipairs(filesystem:list(MetatileKinds.PATH)) do
        local map = file:match("^(%x%x)%.metatiles$")
        if map then
            local path = MetatileKinds.PATH .. "/" .. file
            local named = MetatileKinds.parse(filesystem:read(path), path)
            for _, entry in pairs(named) do
                if entry.model then entry.model.voxels = models(entry.model.name) end
            end
            kinds.maps[tonumber(map, 16)] = named
        end
    end
    return kinds
end

-- No file at all: every kind comes from the attribute word.
MetatileKinds.NONE = setmetatable({ maps = {} }, MetatileKinds)

function MetatileKinds:_named(map, id)
    local named = self.maps[map]
    return named and named[id]
end

function MetatileKinds:kind(map, id, attributes)
    local named = self:_named(map, id)
    return named and named.kind or MetatileKinds.of_attributes(attributes)
end

function MetatileKinds:role(map, id, attributes)
    local kind = self:kind(map, id, attributes)
    return MetatileKinds.ROLES[kind] or "picture"
end

-- The voxel model a model-role metatile stands up as: { name, paint, voxels }.
function MetatileKinds:model(map, id)
    local named = self:_named(map, id)
    return named and named.model
end

return MetatileKinds
