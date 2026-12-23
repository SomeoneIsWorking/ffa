-- FFA's vine: what the player climbs, and the ivy on rock and walls nobody climbs. One stem winds down the rock, a leaf to each
-- side of it in every tile; at its head it ends in a young shoot, at its foot it roots, and where it hangs free a shoot hangs from it.
local Projection = require("love.render.projection")
local StageModels = require("love.render.stage_models")

local StageVine = {}

local PICTURES, PIXEL = StageModels.PICTURES, 1 / 16
local polygon, scaled, chance = StageModels.polygon, StageModels.scaled, StageModels.chance

-- Which pixels of FFA's vine tile are the vine, first and last column of each row; the rest is rock.
StageVine.MASK = { { 5, 8 }, { 5, 8 }, { 5, 8 }, { 6, 12 }, { 6, 13 }, { 6, 14 }, { 6, 15 }, { 7, 15 }, { 7, 14 },
    { 2, 9 }, { 1, 9 }, { 0, 9 }, { 0, 9 }, { 0, 9 }, { 0, 8 }, { 0, 8 } }
-- The winding stem in that tile: { first row, last row, first column, last column }, edges in pixels.
-- How far up balances one unit toward the camera, on screen.
local RISE = -Projection.UP[3] / Projection.UP[2]
local STEM = { { 0, 3, 5, 9 }, { 3, 9, 6, 10 }, { 9, 13, 7, 10 }, { 13, 14, 6, 9 }, { 14, 16, 5, 9 } }
-- Its two leaves: edge at the stem, outer edge, rows, all in pixels.
local LEAVES = { { stem = 9, tip = 16, top = 3, bottom = 9 }, { stem = 7, tip = 0, top = 9, bottom = 16 } }
-- How far the stem hangs before the rock, how far a leaf's rib and tip lift off it, and how much bigger than in
-- FFA's tile a leaf is: taller, because the camera looks down on the cliff.
-- `wind` is how far the stem swings from side to side in a tile.
local VINE = { out = 0.17, rib = 0.04, tip = 0.1, wide = 1.12, tall = 1.75, droop = 0.02, wind = 0.07 }

-- How far the stem has swung at a distance down the vine: right above a right leaf, left above a left one.
local function swing(down)
    return VINE.wind * math.sin((down - 0.12) * 2 * math.pi)
end

-- One leaf on the rock, folded along its rib, growing from the stem at height `y`; with `shadow`, only its dark on the rock.
local function vine_leaf(builder, id, leaf, light, x, y, z, turn, shadow)
    local size = 1 + 0.18 * (turn - 0.5)
    local width, half = (leaf.tip - leaf.stem) * PIXEL * VINE.wide * size, (leaf.bottom - leaf.top) * PIXEL * VINE.tall * size / 2
    local u0, u1, v0, v1 = leaf.stem * PIXEL, leaf.tip * PIXEL, leaf.top * PIXEL, leaf.bottom * PIXEL
    local vm, droop = (v0 + v1) / 2, VINE.droop + 0.06 * turn
    local root_x = x + leaf.stem * PIXEL
    local rib, tip = shadow and 0 or VINE.rib, shadow and 0 or VINE.tip
    local function at(along, up, out, sway)
        -- What stands out from the rock is raised by as much as the camera sees it drop, so the leaf stays round.
        return { root_x + width * along, y - droop * along + half * up + out * RISE, z + out, u0 + (u1 - u0) * along,
            vm - (vm - v0) * up, shadow and 0 or sway }
    end
    local root, end_ = at(0, 0, 0.02, 0), at(1, 0, tip + rib, 0.1)
    local over_root, over_end = at(0, 1, 0, 0), at(1, 1, tip, 0.1)
    local under_root, under_end = at(0, -1, 0, 0), at(1, -1, tip, 0.1)
    if shadow then
        for _, corners in ipairs({ { under_root, under_end, over_end, over_root } }) do polygon(builder, id, light, corners) end
        return
    end
    polygon(builder, id, scaled(light, 1.1), { root, end_, over_end, over_root })
    polygon(builder, id, scaled(light, 0.92), { under_root, under_end, end_, root })
end

-- Its ends --------------------------------------------------------------------------------------------

-- Drawn pixel for pixel like FFA's vine, 0 light to 3 dark: the young shoot it ends in, and its foot, parting into roots.
local SHOOT = {
}
local FOOT = {
}

-- One of them, standing before the wall: `y` is the height its stem's end is at, `way` 1 up from there, -1 hanging down.
local function drawn(builder, light, rows, x, y, z, way)
    local tall = PIXEL * Projection.UPRIGHT
    for row, line in ipairs(rows) do
        local from = way > 0 and y + (#rows - row) * tall or y - (#rows - row + 1) * tall
        local column = 1
        while column <= #line do
            local ink, last = line:sub(column, column), column
            while line:sub(last + 1, last + 1) == ink do last = last + 1 end
            if ink ~= "." then
                local x0, x1 = x + (column - 1) * PIXEL, x + last * PIXEL
                StageModels.painted(builder, PICTURES.vine, tonumber(ink), light, { { x0, from, z }, { x1, from, z }, { x1, from + tall, z }, { x0, from + tall, z } })
            end
            column = last + 1
        end
    end
    return #rows * tall
end

-- How much room a vine has beyond its two ends: nil at the top where it reaches the wall's edge, at the bottom where it roots.
local function rooms(builder, climb)
    local wall, before = builder.stage:area_at(climb.x, climb.z), builder.stage:area_at(climb.x, climb.z + 1)
    local over = wall and wall.level - climb.top.level or 0
    local under = before and climb.bottom.level - before.level or 0
    return over > 0.1 and over or nil, under > 0.1 and under or nil
end

-- FFA's vine: one stem winding down the rock, a round leaf to the right and one to the left in every tile.
function StageVine.vine(builder, climb)
    local x, z = climb.x, climb.z + 1
    local id = builder.atlas.cutout_slots[PICTURES.vine]
    local top, _, under = climb.top.level, rooms(builder, climb)
    -- Whole tiles of it: on the ground the last goes into the turf, a hanging one stops short.
    local length = climb.top.level - climb.bottom.level
    local drop = not under and math.ceil(length - 0.01) or math.max(1, math.floor(length + 0.01))
    for tile = 0, drop - 1 do
        local ceiling = top - tile
        local light = builder:light(x + 0.5, ceiling - 0.5, z + 0.3)
        local dark = scaled(light, 0.3)
        for _, piece in ipairs(STEM) do
            local y1, y0, x0, x1 = ceiling - piece[1] * PIXEL, ceiling - piece[2] * PIXEL, x + piece[3] * PIXEL, x + piece[4] * PIXEL
            local u0, v0, u1, v1 = piece[3] * PIXEL, piece[1] * PIXEL, piece[4] * PIXEL, piece[2] * PIXEL
            local over, under = swing(top - y1), swing(top - y0)
            local function stem(lit, right, down, out)
                polygon(builder, id, lit, { { x0 + under + right, y0 - down, z + out, u0, v1 }, { x1 + under + right, y0 - down, z + out, u1, v1 },
                    { x1 + over + right, y1 - down, z + out, u1, v0 }, { x0 + over + right, y1 - down, z + out, u0, v0 } })
            end
            stem(light, 0, 0, VINE.out)
            stem(dark, 0.07, 0.05, 0.135)
        end
        -- The foot has leaves of its own.
        for side = 1, (tile == drop - 1 and not under) and 1 or #LEAVES do
            local leaf = LEAVES[side]
            local y = ceiling - (leaf.top + leaf.bottom) / 2 * PIXEL
            local turn, at_x = chance(x + side, ceiling, 13), x + swing(top - y)
            vine_leaf(builder, id, leaf, light, at_x, y, z + VINE.out + 0.01, turn)
            vine_leaf(builder, id, leaf, dark, at_x + 0.08, y - 0.07, z + 0.14, turn, true)
        end
    end
    local before = z + VINE.out + 0.02
    drawn(builder, builder:light(x + 0.5, top, z + 0.3), SHOOT, x + swing(0), top - 0.02, before, 1)
    local light = builder:light(x + 0.5, top - drop + 0.2, z + 0.4)
    if not under then
        drawn(builder, light, FOOT, x, climb.bottom.level, before + 0.08, 1)
    else
        -- Where little room is left below, the hanging shoot starts higher.
        local reach = #SHOOT * PIXEL * Projection.UPRIGHT
        drawn(builder, light, SHOOT, x + swing(0), top - drop + math.max(0, reach - (under + length - drop)), before, -1)
    end
end

return StageVine
