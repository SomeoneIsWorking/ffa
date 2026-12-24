-- A carrying tile takes an NPC along between two of its actions: npcRunBehavior 03:407D finds the object
-- sliding and runs action $1B, call_03_4eb5, which moves it at the slide's own speed every tick.
local Mode = require("love.game.object_collision_mode")
local Playfield = require("love.game.playfield")
local Slide = require("love.game.object_slide")
local Walkability = require("love.world.walkability")

local NpcSlide = {}
NpcSlide.STEPS = { east = { x = 1, z = 0 }, west = { x = -1, z = 0 }, north = { x = 0, z = -1 }, south = { x = 0, z = 1 } }
NpcSlide.FACINGS = { [1] = "east", [2] = "west", [4] = "north", [8] = "south" }
-- call_00_177e 00:17A6: land, the fourth and water; what flies is not carried.
NpcSlide.MODES = { [1] = true, [4] = true, [5] = true }

local function on_grid(source)
    return source.x % 8 == 0 and source.y % 8 == 0
end

-- Asks the tiles under an NPC standing between two actions which way they carry it.
function NpcSlide.settle(entry, world, word_at, kept)
    entry.slide = nil
    local source = Playfield.source_of(world, entry.position)
    if not word_at or not source or not NpcSlide.MODES[Mode.of(entry.collision_flags)] then return end
    entry.slide = Slide.way(source, kept, NpcSlide.FACINGS[entry.direction], word_at)
end

-- One tick of action $1B; the NPC keeps the way it looks. A wall ends it, and so does the room's edge: processPhysicsForObject
-- asks checkPlayfieldBoundaryCollision for what is carried too (00:072D).
function NpcSlide.tick(entry, world, obstruction, word_at)
    local way, query = entry.slide, Walkability.step_query(Walkability.medium(world, obstruction, entry.collision_flags))
    local step = NpcSlide.STEPS[way]
    for _ = 1, Slide.SPEED do
        local from = entry.position
        local stood = Playfield.source_of(world, from)
        if stood and Playfield.at_edge(stood, way, entry.collision_flags) then
            entry.slide = nil
            return
        end
        local to = { x = from.x + step.x / 16, z = from.z + step.z / 16 }
        to.y = query(from, to)
        if not to.y then
            entry.slide = nil
            return
        end
        entry.position, entry.y = to, to.y
        local source = Playfield.source_of(world, to)
        if source and on_grid(source) then
            NpcSlide.settle(entry, world, word_at, way)
            return
        end
    end
end

return NpcSlide
