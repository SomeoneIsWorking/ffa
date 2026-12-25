-- What a chunk of a hand-designed stage is made of, worked out without the GPU: its vertices, packed as the meshes take them. It runs
-- on the threads of love/render/stage_workshop.lua.
local Kit = require("love.render.kit")
local StageArt = require("love.render.stage_art")
local StageCurtains = require("love.render.stage_curtains")
local StageFire = require("love.render.stage_fire")
local StageGeometry = require("love.render.stage_geometry")
local StageHearthFire = require("love.render.stage_hearth_fire")
local StageWater = require("love.render.stage_water")

local StageBuild = {}

-- By part of a chunk: how many floats a vertex begins with, and whether four bytes of colour follow them.
local PARTS = { mesh = { 5, true }, plant_mesh = { 5, true }, curtains = { 3, true }, water = { 9 }, fire = { 9 }, hearth = { 7 } }
StageBuild.GROUND = { "mesh", "water", "fire", "hearth", "curtains" }

-- `outdoor` is the overworld's art, whose pictures every outdoor place is built of. A room of the kit is one chunk.
function StageBuild.open(stage, art, outdoor)
    local pictures = StageArt.of(stage, art, outdoor)
    local field = StageGeometry.field(stage, pictures)
    local chunks = stage.kit and { Kit.chunk(field) } or StageGeometry.chunks(field)
    for number, chunk in ipairs(chunks) do chunk.number = number end
    return field, chunks, pictures
end

-- The player's choices of how things look: FFA's own vines or the twining ones, drawn fires or burning ones, which Mana Tree.
function StageBuild.choose(field, choices)
    field.ffa_vines, field.drawn_fire, field.mana_tree = choices.ffa_vines, choices.drawn_fire, choices.mana_tree
end

-- What the running game shows of a chunk: the key of its ground, which only a room of live tiles changes, and that of what stands on it.
function StageBuild.keys(chunk, art)
    if chunk.kit then return Kit.key(chunk, art), "" end
    return "ground", chunk:dressing_key(art)
end

local function cells_of(chunk)
    if not chunk.kit then return chunk.cells end
    local cells = {}
    for z = chunk.z0, chunk.z1 - 1 do
        for x = chunk.x0, chunk.x1 - 1 do cells[#cells + 1] = { x = x, z = z } end
    end
    return cells
end

-- The ground of a chunk as lists of vertices by part.
function StageBuild.ground(chunk, key)
    if chunk.kit then Kit.build(chunk, key) else StageGeometry.build(chunk) end
    local parts = { mesh = chunk.solid, water = StageWater.vertices(chunk), fire = StageFire.vertices(chunk.flames),
        hearth = StageHearthFire.vertices(chunk.hearths), curtains = StageCurtains.vertices(chunk, cells_of(chunk), chunk.block_bottom) }
    chunk.solid, chunk.water_tops, chunk.water_falls, chunk.pools_wet, chunk.flames, chunk.hearths = nil, nil, nil, nil, nil, nil
    return parts
end

function StageBuild.plants(chunk, key)
    return chunk.kit and {} or chunk:dressing(key)
end

-- A part's vertices as the bytes of its mesh, nil if it has none.
function StageBuild.pack(part, vertices)
    if #vertices == 0 then return nil end
    local ffi = require("ffi")
    local floats, coloured = PARTS[part][1], PARTS[part][2]
    local stride = floats + (coloured and 1 or 0)
    local data = love.data.newByteData(#vertices * stride * 4)
    local whole, bytes = ffi.cast("float *", data:getFFIPointer()), ffi.cast("uint8_t *", data:getFFIPointer())
    for index = 1, #vertices do
        local vertex, at = vertices[index], (index - 1) * stride
        for place = 1, floats do whole[at + place - 1] = vertex[place] end
        if coloured then
            for channel = 1, 4 do
                bytes[(at + floats) * 4 + channel - 1] = math.floor(math.max(0, math.min(1, vertex[floats + channel])) * 255 + 0.5)
            end
        end
    end
    return data
end

return StageBuild
