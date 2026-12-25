-- Records of what people have built that no overworld place has: battlements (love/render/stage_rampart.lua), and
-- the dunes round them (love/render/stage_dune.lua); a ship in the air (love/render/stage_ship.lua, stage_rigging.lua) among its
-- clouds (stage_cloud.lua). Each adds a thing to `stage.works`, which love/render/stage_works.lua draws. `picture` reads a `$xx` token.
return function(Parser, key, picture)
    local function add(stage, thing)
        stage.works[#stage.works + 1] = thing
        return thing
    end

    -- Battlements along one edge (n, s, w or e) of the wall cells x0..x1, z0..z1.
    function Parser.battlement(stage, row, where)
        local x0, z0, x1, z1 = tonumber(row[2]), tonumber(row[3]), tonumber(row[4]), tonumber(row[5])
        assert(#row == 6 and x0 <= x1 and z0 <= z1 and row[6]:match("^[nswe]$"), where .. ": battlement is x0 z0 x1 z1 n|s|w|e")
        for z = z0, z1 do
            for x = x0, x1 do
                local area = assert(stage:area_at(x, z), where .. ": the battlement is off the plan")
                assert(area.kind == "rock", where .. ": the battlement stands where the player walks")
                add(stage, { kind = "merlon", x = x, z = z, y = area.level, edge = row[6] })
            end
        end
    end

    -- Dunes: x z of the middle, their reach across and down, and their height.
    function Parser.dune(stage, row, where)
        assert(#row % 5 == 1, where .. ": dunes are x z width length height")
        for index = 2, #row, 5 do
            local x, z, high = tonumber(row[index]), tonumber(row[index + 1]), tonumber(row[index + 4])
            local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": the dune is off the plan")
            assert(area.kind == "rock", where .. ": the dune lies where the player walks")
            add(stage, { kind = "dune", x = x, z = z, y = area.level, width = tonumber(row[index + 2]), length = tonumber(row[index + 3]), high = high })
        end
    end

    -- A ship hanging in the air over the water LETTER: the ends of its straight sides, how far its stem rakes aft for each
    -- level down, and the deck's outline as x z pairs. Its deck is every cell of the areas with `growth=hull`.
    function Parser.hull(stage, row, where)
        assert(#row > 11 and #row % 2 == 1 and not stage.hull, where .. ": hull is LETTER fore aft rake x z...")
        local hull = { water = assert(stage.areas[row[2]], where), fore = tonumber(row[3]), aft = tonumber(row[4]), rake = tonumber(row[5]),
            points = {}, x0 = math.huge, x1 = -math.huge }
        local area = 0
        for index = 6, #row, 2 do
            local x, z = tonumber(row[index]), tonumber(row[index + 1])
            hull.points[#hull.points + 1] = { x, z }
            hull.x0, hull.x1 = math.min(hull.x0, x), math.max(hull.x1, x)
        end
        for index, a in ipairs(hull.points) do
            local b = hull.points[index % #hull.points + 1]
            area = area + a[1] * b[2] - b[1] * a[2]
        end
        assert(area > 0, where .. ": the outline goes west, north, east, south")
        rawset(getmetatable(stage).__index, "hull", hull)
        -- Outward normals at the corners, so that the side curves from piece to piece.
        local count = #hull.points
        local function normal(index)
            local a, b = hull.points[(index - 2) % count + 1], hull.points[index % count + 1]
            local dx, dz = b[1] - a[1], b[2] - a[2]
            local length = math.sqrt(dx * dx + dz * dz)
            return { dz / length, -dx / length }
        end
        for index, a in ipairs(hull.points) do
            local b, na, nb = hull.points[index % count + 1], normal(index), normal(index % count + 1)
            local cuts = { 0, 1 }
            if a[2] == b[2] then
                na, nb = { 0, b[1] > a[1] and -1 or 1 }, { 0, b[1] > a[1] and -1 or 1 }
                for x = math.floor(math.min(a[1], b[1])) + 1, math.ceil(math.max(a[1], b[1])) - 1 do table.insert(cuts, (x - a[1]) / (b[1] - a[1])) end
                table.sort(cuts)
            end
            for cut = 1, #cuts - 1 do
                local function at(part) return { a[1] + (b[1] - a[1]) * part, a[2] + (b[2] - a[2]) * part } end
                local function lean(part) return { na[1] + (nb[1] - na[1]) * part, na[2] + (nb[2] - na[2]) * part } end
                local piece = { kind = "shipside", hull = hull, a = at(cuts[cut]), b = at(cuts[cut + 1]), na = lean(cuts[cut]), nb = lean(cuts[cut + 1]) }
                if piece.a[1] > piece.b[1] then piece.a, piece.b, piece.na, piece.nb = piece.b, piece.a, piece.nb, piece.na end
                piece.x, piece.z = (piece.a[1] + piece.b[1]) / 2, (piece.a[2] + piece.b[2]) / 2 - 0.01
                piece.y = assert(stage:area_at(math.floor(piece.x), math.floor(piece.z)), where .. ": the outline leaves the plan").level
                hull.level = piece.y
                for _, climb in ipairs(stage.climbs) do
                    piece.open = piece.open or climb.look ~= nil and math.floor(piece.x) == climb.x and math.abs(piece.z - climb.z - 1) < 0.1
                end
                add(stage, piece)
            end
        end
    end

    local function on_ground(stage, row, where, kind)
        local x, z = tonumber(row[2]), tonumber(row[3])
        return add(stage, { kind = kind, x = x, z = z, y = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": " .. kind .. " is off the plan").level })
    end

    -- A ship's mast: x z height, and half its lower yard's length (0 for none).
    function Parser.mast(stage, row, where)
        local mast = on_ground(stage, row, where, "mast")
        mast.high, mast.yard = tonumber(row[4]), assert(tonumber(row[5]), where .. ": mast is x z height yard")
        mast.y1, mast.x1 = mast.y + mast.high, mast.x + math.ceil(mast.yard)
        stage.blocked[key(mast.x, mast.z)] = true
    end
    -- A ship's fittings, on its deck or over its ends, x z each: the hatches and coils are walked over.
    for _, kind in ipairs({ "bowsprit", "lantern", "helm", "grating", "coil" }) do
        Parser[kind] = function(stage, row, where)
            assert(#row > 1 and #row % 2 == 1 and stage.hull, where .. ": " .. kind .. " is x z pairs on a ship")
            for index = 2, #row, 2 do on_ground(stage, { kind, row[index], row[index + 1] }, where, kind).y = stage.hull.level end
        end
    end

    -- What hangs in place of the vine on a climb already recorded, and FFA's picture of it: ladder|chain x z $xx.
    function Parser.hung(stage, row, where)
        for _, climb in ipairs(stage.climbs) do
            if climb.x == tonumber(row[3]) and climb.z == tonumber(row[4]) then climb.look, climb.tile = row[2], picture(row[5], where) return end
        end
        error(where .. ": no climb hangs there")
    end

    -- A slatted gallery on a ship's side: x0 x1 z of its cells.
    function Parser.gallery(stage, row, where)
        local x0, x1, z = tonumber(row[2]), tonumber(row[3]), tonumber(row[4])
        for x = x0, x1 do
            local area = assert(stage:area_at(x, z), where .. ": the gallery is off the plan")
            add(stage, { kind = "gallery", x = x, z = z, y = area.level, x0 = x0, gallery_end = x1 })
        end
    end

    -- Square ports in a ship's side: x and z of the cell before each, whose level is their foot.
    function Parser.port(stage, row, where)
        assert(#row % 3 == 1, where .. ": ports are x z height")
        for index = 2, #row, 3 do
            add(stage, { kind = "port", x = tonumber(row[index]), z = tonumber(row[index + 1]), y = tonumber(row[index + 2]) })
        end
    end

    -- A ship's deckhouse: x0..x1, z of its front wall, ground, door x or `-`, its depth in cells, and how far short of that its back wall stands.
    function Parser.deckhouse(stage, row, where)
        local house = { kind = "deckhouse", x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]), area = assert(stage.areas[row[5]], where),
            door = tonumber(row[6]), depth = tonumber(row[7]), short = tonumber(row[8]) }
        for z = house.z - house.depth + 1, house.z do
            for x = house.x0, house.x1 do
                assert(stage:area_at(x, z) == house.area, where .. ": the deckhouse is not on its deck")
                stage.blocked[key(x, z)] = true
            end
        end
        stage.town[#stage.town + 1] = house
    end

    -- Clouds: x and z of the middle, height in the world, and size.
    function Parser.cloud(stage, row, where)
        assert(#row % 4 == 1, where .. ": clouds are x z height size")
        for index = 2, #row, 4 do
            add(stage, { kind = "cloud", x = tonumber(row[index]), z = tonumber(row[index + 1]), y = tonumber(row[index + 2]), size = tonumber(row[index + 3]) })
        end
    end

    -- A cottage under thatch: x0..x1, z of its front wall, ground, door x or `-`, its depth in cells, and `$xx`, the sign over its door.
    function Parser.cottage(stage, row, where)
        local house = { kind = "cottage", x0 = tonumber(row[2]), x1 = tonumber(row[3]), z = tonumber(row[4]), area = assert(stage.areas[row[5]], where),
            door = tonumber(row[6]), depth = tonumber(row[7]), sign = row[8] and picture(row[8], where) }
        for z = house.z - house.depth + 1, house.z do
            for x = house.x0, house.x1 do
                assert(stage:area_at(x, z) == house.area, where .. ": the cottage is not on its ground")
                stage.blocked[key(x, z)] = true
            end
        end
        stage.town[#stage.town + 1] = house
    end

    -- Pinnacles of rock, bare or snowed on: x z of the middle, their reach at the foot, and height.
    for _, kind in ipairs({ "peak", "snowpeak", "stack", "snowstack" }) do
        Parser[kind] = function(stage, row, where)
            assert(#row > 1 and #row % 4 == 1, where .. ": " .. kind .. "s are x z width height")
            for index = 2, #row, 4 do
                local x, z = tonumber(row[index]), tonumber(row[index + 1])
                local area = assert(stage:area_at(math.floor(x), math.floor(z)), where .. ": the peak is off the plan")
                assert(area.kind ~= "walk", where .. ": the peak stands where the player walks")
                local peak = add(stage, { kind = kind, x = x, z = z, y = area.level, width = tonumber(row[index + 2]), high = tonumber(row[index + 3]) })
                peak.y1, peak.x1 = peak.y + peak.high, math.ceil(x + peak.width)
            end
        end
    end

    -- A round column on one cell: x z height, and `broken` when its head is gone.
    function Parser.column(stage, row, where)
        assert(row[5] == nil or row[5] == "broken", where .. ": column is x z height [broken]")
        local column = on_ground(stage, row, where, "column")
        column.high, column.broken = tonumber(row[4]), row[5] == "broken"
        column.y1, column.x1 = column.y + column.high, column.x
        stage.blocked[key(column.x, column.z)], stage.housed[key(column.x, column.z)] = true, column.high
    end

    -- Brick facing on the south faces of the cells z, from x0 on: how high it still stands on each.
    function Parser.facing(stage, row, where)
        local x0, z = tonumber(row[2]), tonumber(row[3])
        for index = 4, #row do
            local x, high = x0 + index - 4, tonumber(row[index])
            local cliff, ground = stage:area_at(x, z), stage:area_at(x, z + 1)
            assert(cliff and ground and cliff.level - ground.level >= high, where .. ": there is no wall to face at " .. x)
            if high > 0 then add(stage, { kind = "facing", x = x, z = z, y = ground.level, high = high, full = cliff.level - ground.level }) end
        end
    end
end
