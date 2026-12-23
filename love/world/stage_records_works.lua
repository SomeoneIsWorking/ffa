-- Records of what people have built that no overworld place has: battlements (love/render/stage_rampart.lua), and
-- the dunes round them (love/render/stage_dune.lua). Each adds a thing to `stage.works`, which love/render/stage_works.lua draws. `picture` reads a `$xx` token.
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
end
