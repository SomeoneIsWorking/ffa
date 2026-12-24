-- Trees an axe has just felled, and the marsh's big leaves a sickle has just cut. FFA clears the tile at once and so does the walk here; what is kept is the fall, for the eye
-- (love/render/stage_felling.lua) and the ear (love/game/wood_sounds.lua).
local AttackTile = require("love.game.attack_tile")

local TreeFelling = {}
TreeFelling.__index = TreeFelling

-- FFA's ticks from the axe's stroke: the tree shivers, falls, lies, and is gone.
TreeFelling.STROKE, TreeFelling.LANDED, TreeFelling.GOING, TreeFelling.GONE = 9, 42, 60, 84
-- A cut plant's leaves have flown, settled and gone.
TreeFelling.SETTLED, TreeFelling.CLEARED = 44, 66
-- An axe's own classes, a tree that leaves a stump and one that leaves none, and the sickle's.
local CLASSES = { [4] = "tree", [5] = "tree", [6] = "leaves" }
local SOUNDS, LASTS = { tree = "chop", leaves = "swish" }, { tree = TreeFelling.GONE, leaves = TreeFelling.CLEARED }
local WAYS = { east = { 1, 0 }, west = { -1, 0 }, north = { 0, -1 }, south = { 0, 1 } }

-- `play(name)` sounds "chop", "crash" and "swish".
function TreeFelling.new(play)
    return setmetatable({ play = play, falling = {}, since = {} }, TreeFelling)
end

-- One stroke may fell three trees: sounds closer together than this are one.
local APART = 7
function TreeFelling:sound(name)
    if (self.since[name] or APART) >= APART then self.play(name) self.since[name] = 0 end
end

-- "tree", "leaves", or nil for what neither an axe nor a sickle clears.
function TreeFelling.felled(attributes) return CLASSES[AttackTile.class_of(attributes)] end

-- The plant at a picture cell of a map falls away from who struck it. `stands` is whether a whole plant is seen there: anything
-- else an axe breaks only sounds.
function TreeFelling:strike(map, x, row, facing, stands, kind)
    self:sound(SOUNDS[kind])
    if stands then
        local way = WAYS[facing] or WAYS.south
        self.falling[#self.falling + 1] = { kind = kind, map = map, x = x, row = row, way_x = way[1], way_z = way[2], age = 0 }
    end
end

function TreeFelling:tick()
    for name, ticks in pairs(self.since) do self.since[name] = ticks + 1 end
    for index = #self.falling, 1, -1 do
        local tree = self.falling[index]
        tree.age = tree.age + 1
        if tree.kind == "tree" and tree.age == TreeFelling.LANDED - 6 then self:sound("crash") end
        if tree.age >= LASTS[tree.kind] then table.remove(self.falling, index) end
    end
end

return TreeFelling
