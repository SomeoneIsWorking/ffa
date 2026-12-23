-- High mountains: pointed peaks, and the sea of cloud that lies round them where FFA draws nothing but white.
local StageModels = require("love.render.stage_models")

local StageAlps = {}

local painted, polygon, scaled, chance = StageModels.painted, StageModels.polygon, StageModels.scaled, StageModels.chance
local PICTURES = StageModels.PICTURES
-- FFA's white cloud with its shaded hollows, whose class colours the cloud.
local CLOUD, SNOW = 0x5C, 0x25
local WHITE, LIGHT, DARK = 0, 1, 2
local SIDES, RINGS = 9, 5
local DRIFT = 0.5

-- A summit: a ragged pyramid with ridges running down from its top. Its foot reaches `wide` cells across, its top `high`.
local function summit(builder, work)
    local x, z, y = work.x + 0.5, work.z + 0.5, work.y
    local turn = chance(work.x, work.z, 231)
    local function at(ring, side)
        local part = ring / RINGS
        local angle = (side + turn) * 2 * math.pi / SIDES
        local ridge = side % 2 == 0 and 1.12 or 0.84
        local ragged = 0.9 + 0.2 * chance(work.x + side % SIDES, work.z + ring, 232)
        local reach = work.wide / 2 * (1 - part) ^ 1.25 * (ring == 0 and 1.05 or ridge * ragged)
        local out_x, out_z = math.cos(angle) * reach, math.sin(angle) * reach * 0.8
        local up = work.high * part * (ring == RINGS and 1 or 0.92 + 0.14 * chance(side % SIDES, ring + work.x, 233))
        return { x + out_x, y + up, z + out_z }, angle
    end
    local light = builder:light(x - work.wide * 0.2, y + work.high * 0.8, z + work.wide * 0.55)
    for ring = 0, RINGS - 1 do
        for side = 0, SIDES - 1 do
            local p, angle = at(ring, side)
            local q, r, s = at(ring, side + 1), at(ring + 1, side + 1), at(ring + 1, side)
            local middle = angle + math.pi / SIDES
            if math.sin(middle) > -0.55 then
                -- The picture lies on the slope as on a cliff, by the place and the height.
                local points, base_u, base_v = { p, q, r, s }, math.floor(math.min(p[1], q[1], r[1], s[1])), math.floor(math.min(-p[2], -q[2], -r[2], -s[2]))
                local wide, tall = 1, 1
                for _, point in ipairs(points) do wide, tall = math.max(wide, point[1] - base_u), math.max(tall, -point[2] - base_v) end
                for _, point in ipairs(points) do point[4], point[5] = (point[1] - base_u) / wide, (-point[2] - base_v) / tall end
                local shade = math.cos(middle) > 0.35
                polygon(builder, shade and PICTURES.rock_shade or ring > 2 and builder.atlas.light_slots[PICTURES.rock] or PICTURES.rock,
                    scaled(light, 1.1 - 0.12 * (1 - ring / RINGS)), points)
            end
        end
    end
end

-- One heap of cloud: a low dome, white on its lit side, shaded in rows of FFA's own dither at its foot.
local function heap(builder, x, z, y, size, salt)
    local sides, full = 12, { 1, 1, 1 }
    local rings = { { 1, 0, DARK, 0.96 }, { 0.95, 0.12, LIGHT, 0.92 }, { 0.78, 0.27, LIGHT, 1 }, { 0.5, 0.37, WHITE, 1 }, { 0, 0.42, WHITE, 1 } }
    local function at(ring, side)
        local angle = side * 2 * math.pi / sides
        local lump = 1 + 0.12 * math.sin(side * 2 * math.pi / sides * 3 + salt)
        return { x + math.cos(angle) * rings[ring][1] * size * lump, y + rings[ring][2] * size, z + math.sin(angle) * rings[ring][1] * size * 0.75 * lump, DRIFT }
    end
    for ring = 1, #rings - 1 do
        for side = 0, sides - 1 do
            local lit = side >= sides * 0.25 and side < sides * 0.8
            local number = lit and rings[ring + 1][3] or rings[ring][3]
            painted(builder, CLOUD, number, scaled(full, rings[ring][4]), { at(ring, side), at(ring, side + 1), at(ring + 1, side + 1), at(ring + 1, side) })
        end
    end
end

-- The top of a sea of cloud.
local function cloud(builder, x, z, level)
    -- Hollows between the heaps lie in the cloud's own shadow.
    painted(builder, CLOUD, DARK, { 1, 1, 1 }, { { x, level + 0.01, z + 1 }, { x + 1, level + 0.01, z + 1 }, { x + 1, level + 0.01, z }, { x, level + 0.01, z } })
    -- Heaps gather in long banks.
    local bank = math.sin(x * 0.45 + math.sin(z * 0.6) * 1.4) + math.sin(z * 0.9 + x * 0.16)
    if chance(x, z, 241) < 0.2 + 0.18 * (bank + 1) then
        local size = 0.8 + 0.75 * chance(x, z, 242)
        heap(builder, x + 0.2 + 0.6 * chance(x, z, 243), z + 0.5, level - 0.12, size, (x * 5 + z * 3) % 7)
    end
end

local function puff(builder, work)
    heap(builder, work.x + 0.5, work.z + 0.5, work.y + work.over, work.size, work.x % 7)
end

-- Snow left in the lee of stones on high bare rock.
local function firn(builder, x, z, level)
    for index = 0, 2 do
        if chance(x, z, 251 + index) > 0.45 then
            local at_x, at_z, wide = x + 0.2 + 0.6 * chance(x, z, 254 + index), z + 0.15 + index * 0.32, 0.16 + 0.24 * chance(x, z, 257 + index)
            local light = builder:light(at_x, level + 0.05, at_z)
            local points = {}
            for step = 0, 7 do
                local angle = step * math.pi / 4
                points[#points + 1] = { at_x + math.cos(angle) * wide * (0.8 + 0.4 * chance(step, x + z, 260)), level + 0.01, at_z + math.sin(angle) * wide * 0.45 }
            end
            painted(builder, SNOW, WHITE, light, points)
        end
    end
end

StageAlps.MODELS = { summit = summit, puff = puff }
StageAlps.GROWTHS = { cloud = cloud, firn = firn }

return StageAlps
