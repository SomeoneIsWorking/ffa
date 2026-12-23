-- The skull over a cave mouth: a pale worn dome standing out of the cliff the mouth opens in, with two deep sockets under
-- a brow and the hole of a nose, so the cave gapes as its jaw (love/render/stage_cave.lua).
local StageCave = require("love.render.stage_cave")
local StageModels = require("love.render.stage_models")

local StageSkull = {}

local PICTURES = StageModels.PICTURES
local painted, scaled = StageModels.painted, StageModels.scaled

-- The dome: how far over the cave's floor its middle is, its half width and half height, and how far it stands out.
local DOME = { over = 2.62, wide = 0.9, high = 0.92, out = 0.14 }
-- A socket: how far from the middle, how far over the floor, half width and half height. The camera flattens a cliff by half.
local SOCKET = { aside = 0.36, over = 2.62, wide = 0.23, high = 0.46, sides = 10 }
local NOSE = { over = 2.02, wide = 0.08, high = 0.16 }
local DARK, HOLLOW = { 0.05, 0.05, 0.07 }, { 0.3, 0.28, 0.27 }

local function hole(builder, light, x, y, z, wide, high, slant)
    local points = {}
    for step = 0, SOCKET.sides - 1 do
        local angle = step * 2 * math.pi / SOCKET.sides
        local across = math.cos(angle) * wide
        points[#points + 1] = { x + across, y + math.sin(angle) * high - across * slant, z }
    end
    painted(builder, PICTURES.rock_shade, 3, light, points)
end

function StageSkull.skull(builder, cave)
    local face, middle = cave.z + 1, cave.x + cave.width / 2
    local light = builder:light(middle, cave.bottom + DOME.over, face + 0.3)
    StageCave.block(builder, light, middle, cave.bottom + DOME.over, face, DOME.wide, DOME.high, DOME.out, 80)
    local front = face + DOME.out + 0.02
    for side = -1, 1, 2 do
        local x, y = middle + side * SOCKET.aside, cave.bottom + SOCKET.over
        -- The lower rim catches a little light; the slant gives the skull its scowl.
        hole(builder, HOLLOW, x, y - 0.06, front, SOCKET.wide * 1.15, SOCKET.high * 1.08, -side * 0.5)
        hole(builder, DARK, x, y, front + 0.01, SOCKET.wide, SOCKET.high, -side * 0.5)
    end
    hole(builder, DARK, middle, cave.bottom + NOSE.over, front, NOSE.wide, NOSE.high, 0)
end

return StageSkull
