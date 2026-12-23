-- FFA's vine: what the player climbs, and the ivy on rock and walls nobody climbs. One stem winds down the rock, a leaf to each
-- side of it in every tile; at its head it creeps over the edge, at its foot it roots, and where it hangs free it thins to a tip.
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

-- Turns a polygon so that the camera sees its front.
local function shown(points)
    local area = 0
    for index, a in ipairs(points) do
        local b = points[index % #points + 1]
        area = area + a[1] * (b[2] * 0.53 - b[3] * 0.85) - b[1] * (a[2] * 0.53 - a[3] * 0.85)
    end
    if area >= 0 then return points end
    local back = {}
    for index = #points, 1, -1 do back[#back + 1] = points[index] end
    return back
end

-- A small leaf from `root`, reaching `along` it and as far as `across` to each side of its rib, both { x, y, z }.
local function sprig(builder, id, light, root, along, across)
    local leaf = LEAVES[1]
    local u0, u1, v0, vm = leaf.stem * PIXEL, leaf.tip * PIXEL, leaf.top * PIXEL, (leaf.top + leaf.bottom) / 2 * PIXEL
    for _, half in ipairs({ { 1, v0, 1.1 }, { -1, leaf.bottom * PIXEL, 0.9 } }) do
        local function at(far, side, u, v)
            return { root[1] + along[1] * far + across[1] * side, root[2] + along[2] * far + across[2] * side, root[3] + along[3] * far + across[3] * side, u, v, 0.05 * far }
        end
        polygon(builder, id, scaled(light, half[3]), shown({ at(0, 0, u0, vm), at(1, 0, u1, vm), at(1, half[1], u1, half[2]), at(0, half[1], u0, half[2]) }))
    end
end

-- A stem through `points` { x, y, z }, thinning from `wide` to a point.
local function tendril(builder, id, light, points, wide)
    for index = 1, #points - 1 do
        local a, b = points[index], points[index + 1]
        local dx, dy = b[1] - a[1], (b[2] - a[2]) * 0.53 - (b[3] - a[3]) * 0.85
        local length = math.max(1e-6, math.sqrt(dx * dx + dy * dy))
        -- Its width lies across the way it runs on screen.
        local nx, ny = -dy / length, dx / length
        local function side(point, at, sign, u)
            local half = sign * wide * (1 - 0.85 * (at - 1) / (#points - 1)) / 2
            return { point[1] + nx * half, point[2] + ny * half * 0.53, point[3] - ny * half * 0.85, u, (at % 2) * 2 / 16 }
        end
        polygon(builder, id, light, shown({ side(a, index, 1, 5 * PIXEL), side(a, index, -1, 8 * PIXEL), side(b, index + 1, -1, 8 * PIXEL), side(b, index + 1, 1, 5 * PIXEL) }))
    end
end

-- What a vine's two ends come to: on the ground, over the wall's edge, or free on the wall with so much room to grow on.
local function ends(builder, climb)
    local wall, before = builder.stage:area_at(climb.x, climb.z), builder.stage:area_at(climb.x, climb.z + 1)
    local over = wall and wall.level - climb.top.level or 0
    local under = before and climb.bottom.level - before.level or 0
    local crown = over > 0.1 and { room = over } or { turf = not wall or wall.top == PICTURES.grass, edge = true }
    return crown, under > 0.1 and { room = under } or { ground = true }
end

-- The last of the stem on the wall, growing thinner up (`way` 1) or down (-1), its leaves smaller and smaller.
local function tip(builder, id, light, x, y, z, way, room)
    local reach, stem_x = math.min(0.75, room * 0.8), x + 7 * PIXEL
    local points = {}
    for step = 0, 4 do
        local far = step / 4
        points[#points + 1] = { stem_x + 0.09 * math.sin(far * math.pi * 1.4) * way, y + way * reach * far, z + VINE.out - 0.08 * far }
    end
    tendril(builder, id, light, points, 4 * PIXEL)
    for step = 2, 4 do
        local root, side, size = points[step], step % 2 == 0 and 1 or -1, 0.44 - 0.07 * step
        sprig(builder, id, light, root, { side * size, way * size * 0.55, 0.05 }, { -side * way * size * 0.3, size * 0.75, 0.03 })
    end
    sprig(builder, id, light, points[5], { 0.05, way * 0.34, 0.03 }, { 0.1, 0, 0 })
end

-- The stem comes over the edge, creeps back over the turf and thins out there.
local function crest(builder, id, light, x, y, z, turf)
    local stem_x = x + 7 * PIXEL
    local points = { { stem_x, y, z + VINE.out }, { stem_x + 0.01, y + 0.07, z + 0.05 }, { stem_x - 0.05, y + 0.05, z - 0.14 } }
    if turf then
        for _, point in ipairs({ { stem_x - 0.12, y + 0.045, z - 0.32 }, { stem_x - 0.05, y + 0.04, z - 0.5 }, { stem_x + 0.09, y + 0.035, z - 0.64 } }) do points[#points + 1] = point end
    end
    tendril(builder, id, light, points, 4 * PIXEL)
    for index = 2, #points do
        local root, side, size = points[index], index % 2 == 0 and 1 or -1, 0.52 - 0.055 * index
        local lean = 0.12 + 0.12 * chance(x + index, z, 17)
        sprig(builder, id, light, { root[1], root[2] + 0.02, root[3] }, { side * size, 0.07, -lean }, { side * 0.04, 0.02, -size * 0.5 })
    end
    local last = points[#points]
    sprig(builder, id, light, { last[1], last[2] + 0.02, last[3] }, { 0.12, 0.03, -0.22 }, { 0.09, 0, 0.05 })
end

-- Where it comes out of the ground: the stem parts into roots, and young leaves crowd round them.
local function rooted(builder, id, light, x, y, z)
    local stem_x = x + 7 * PIXEL
    local start = { stem_x, y + 0.2, z + VINE.out }
    for _, root in ipairs({ { -0.3, 0.3 }, { -0.03, 0.42 }, { 0.27, 0.33 } }) do
        tendril(builder, id, scaled(light, 0.85), { start, { stem_x + root[1] * 0.35, y + 0.05, z + VINE.out + 0.06 }, { stem_x + root[1], y + 0.02, z + root[2] } }, 4 * PIXEL)
    end
    for index, leaf in ipairs({ { -0.1, 0.24, -0.34, 0.12, 0.05 }, { 0.12, 0.24, 0.36, 0.14, 0.02 }, { -0.12, 0.34, -0.24, 0.05, 0.14 }, { 0.1, 0.36, 0.25, 0.05, 0.12 }, { 0, 0.38, -0.05, 0.05, 0.22 } }) do
        local size = 0.85 + 0.3 * chance(x + index, z, 19)
        local along = { leaf[3] * size, leaf[4] * size, leaf[5] * size }
        sprig(builder, id, scaled(light, index % 2 == 0 and 1 or 0.9), { stem_x + leaf[1], y + 0.04, z + leaf[2] }, along,
            math.abs(leaf[3]) > 0.1 and { 0, 0.09, -0.12 } or { 0.12, 0, 0 })
    end
end

-- FFA's vine: one stem winding down the rock, a round leaf to the right and one to the left in every tile.
function StageVine.vine(builder, climb)
    local x, z = climb.x, climb.z + 1
    local id = builder.atlas.cutout_slots[PICTURES.vine]
    local top, crown, foot = climb.top.level, ends(builder, climb)
    -- Whole tiles of it: on the ground the last goes into the turf, a hanging one stops short.
    local length = climb.top.level - climb.bottom.level
    local drop = foot.ground and math.ceil(length - 0.01) or math.max(1, math.floor(length + 0.01))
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
        for side, leaf in ipairs(LEAVES) do
            local y = ceiling - (leaf.top + leaf.bottom) / 2 * PIXEL
            local turn, at_x = chance(x + side, ceiling, 13), x + swing(top - y)
            vine_leaf(builder, id, leaf, light, at_x, y, z + VINE.out + 0.01, turn)
            vine_leaf(builder, id, leaf, dark, at_x + 0.08, y - 0.07, z + 0.14, turn, true)
        end
    end
    local over, under = scaled(builder:light(x + 0.5, top, z - 0.3), 0.9), builder:light(x + 0.5, top - drop + 0.2, z + 0.4)
    if crown.edge then crest(builder, id, over, x, top, z, crown.turf) else tip(builder, id, over, x, top, z, 1, crown.room) end
    if foot.ground then rooted(builder, id, under, x, climb.bottom.level, z) else tip(builder, id, under, x, top - drop, z, -1, foot.room + length - drop) end
end

return StageVine
