-- The records of what people built on designed ground, beside its huts and castles: columns, balustrades, towers, battlements and
-- halls (models: love/render/stage_temple.lua, stage_bastion.lua, stage_alps.lua). Each reads as `KIND x0 x1 z AREA? name=value…`
-- and joins `stage.masonry`; love/world/stage_records.lua takes them in.
local StageMasonry = {}

-- What may be said of each kind, and whether the player is kept off its cells.
local KINDS = {
    pillar = { high = 6, blocks = true, engaged = 0 }, entablature = { high = 6 }, rail = { high = 0.85, blocks = true }, cornice = { drop = 1, high = 0.3 },
    emblem = {}, lattice = { high = 4 }, stairhead = {}, pilaster = { high = 5 }, doorway = { high = 3 }, pennon = { high = 4 }, window = { high = 3 },
    tower = { high = 6, blocks = true, roof = "cone" }, crenel = { side = "south", z1 = false }, gatehouse = { high = 4, gate = "open" },
    hall = { high = 1.6, depth = 3, blocks = false }, summit = { high = 3, wide = 3 }, puff = { size = 1, over = 0 }, steps = { drop = 1, runs = 0.45 },
}
StageMasonry.KINDS = KINDS

local function value_of(token)
    return tonumber(token) or token
end

local function reader(kind, known)
    return function(stage, row, where)
        local work = { kind = kind, x = assert(tonumber(row[2]), where), z = assert(tonumber(row[4]), where) }
        work.x1 = assert(tonumber(row[3]), where .. ": a " .. kind .. " needs x0 x1 z")
        for name, value in pairs(known) do if name ~= "blocks" then work[name] = value end end
        for index = 5, #row do
            local name, value = row[index]:match("^(%l%w*)=(%S+)$")
            assert(name and (known[name] ~= nil or name == "y"), where .. ": a " .. kind .. " has no " .. row[index])
            work[name] = value_of(value)
        end
        local area = stage:area_at(math.floor(work.x), math.floor(work.z))
        work.y = work.y or assert(area, where .. ": the " .. kind .. " is off the plan").level
        work.y1 = work.y + (work.high or 0) + 2
        if kind == "steps" then
            -- The player climbs them where they are drawn.
            for _, climb in ipairs(stage.climbs) do
                if climb.kind == "stairs" and climb.z == work.z and climb.x >= work.x and climb.x <= work.x1 then climb.run, climb.broad = work.runs, true end
            end
        end
        if known.blocks then
            -- A round column or tower is as deep as it is wide.
            -- One built against a wall keeps only its front cells.
            local deep = (kind == "rail" or work.engaged == 1) and 1 or math.max(1, work.x1 - work.x + 1)
            for z = work.z - deep + 1, work.z do
                for x = work.x, work.x1 do
                    stage.blocked[z * 65536 + x] = true
                    -- Who passes a column or a tower is drawn clear of it (love/render/outdoor_place.lua).
                    local ground = kind ~= "rail" and stage:area_at(x, z)
                    local over = ground and work.y + work.high - ground.level or 0
                    if over > 0 then stage.housed[z * 65536 + x] = over end
                end
            end
        end
        if kind == "doorway" then
            -- Its dark opening is flat: who walks in is taken away before it, not behind it (love/render/outdoor_place.lua).
            for x = work.x, work.x1 do stage.housed[work.z * 65536 + x] = work.high end
        end
        stage.masonry[#stage.masonry + 1] = work
    end
end

-- `seal MODEL $xx x z…`: what stands on a walked cell as long as FFA draws picture $xx there: a gate, or rock that a story opens.
local function seal(stage, row, where)
    local tile = assert(tonumber((row[3] or ""):match("^%$(%x%x)$") or "", 16), where .. ": a seal needs its picture")
    assert(#row > 3 and #row % 2 == 1, where .. ": seals are MODEL $xx x z…")
    for index = 4, #row, 2 do
        local x, z = tonumber(row[index]), tonumber(row[index + 1])
        local area = assert(stage:area_at(x, z), where .. ": the seal is off the plan")
        assert(area.kind == "walk", where .. ": a seal keeps nobody out of " .. area.name)
        stage.plants[#stage.plants + 1] = { kind = row[2], tile = tile, x = x, z = z, y = area.level, row = z - area.row }
    end
end

-- Adds the records to a sheet's parser.
function StageMasonry.register(parser)
    for kind, known in pairs(KINDS) do
        assert(not parser[kind], kind .. " is another record already")
        parser[kind] = reader(kind, known)
    end
    parser.seal = seal
end

return StageMasonry
