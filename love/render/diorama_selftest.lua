local Diorama = require("love.render.diorama")
local Projection = require("love.render.projection")
local TerrainGeometry = require("love.render.terrain_geometry")
local PropGeometry = require("love.render.prop_geometry")

local Selftest = {}

function Selftest.run()
    local world = {
        cells = { { x = 0, z = 0, level = 0 } },
        support_caps = { { x0 = 0, x1 = 1, z0 = 2, z1 = 3, y = 2 } },
        support_sides = { { x0 = 0, x1 = 1, z0 = 2, z1 = 2, y0 = 0, y1 = 2,
            facing = "north" } },
        project_position = function(_, source)
            assert(source.z == 0)
            return { x = source.x, y = 2, z = 2 }
        end,
    }
    local geometry = TerrainGeometry.build(world)
    assert(geometry.face_count == 3 and #geometry.vertices == 18,
        "floor, raised support cap, and cliff side must become 3D triangles")
    assert(geometry.vertices[7][2] == 2 and geometry.vertices[7][3] == 2
        and geometry.vertices[13][2] == 0 and geometry.vertices[15][2] == 2,
        "support cap and cliff side must retain distinct world-space heights")
    local projection = Projection.new({ x = 0, y = 2, z = 2 }, 800, 600, geometry.depth_extent)
    local centre_x, centre_y = projection:screen({ x = 0, y = 2, z = 2 })
    local _, raised_y = projection:screen({ x = 0, y = 3, z = 2 })
    assert(math.abs(centre_x - 400) < 0.001 and math.abs(centre_y - 312) < 0.001
        and raised_y < centre_y, "the same projection must position 3D surfaces and billboards")

    local model = {
        size = { x = 2, y = 1, z = 1 },
        voxels = { { x = 0, y = 0, z = 0, color = 1 },
            { x = 1, y = 0, z = 0, color = 1 } },
        occupancy = { ["0,0,0"] = true, ["1,0,0"] = true },
        palette = { { 0.25, 0.5, 0.75, 1 } },
    }
    local props = { { model = model, position = { x = 0.5, y = 1, z = 2.5 } } }
    local prop_geometry = PropGeometry.build(props)
    assert(prop_geometry.face_count == 10 and #prop_geometry.vertices == 60,
        "two adjacent authored voxels must omit both hidden internal faces")
    local first = prop_geometry.vertices[1]
    assert(math.abs(first[1] - 0.4375) < 0.00001 and first[2] == 1
        and math.abs(first[3] - 2.53125) < 0.00001 and first[4] == 0.25,
        "prop geometry must preserve Godot's anchor, VOX axis, and palette mapping")

    local previous_love = love
    local calls = {}
    local vertices_sent
    local uploads = 0
    local mesh = { release = function() calls[#calls + 1] = "release_mesh" end }
    local shader = {
        send = function(_, name, matrix)
            assert(name == "authored_projection" and #matrix == 4)
            calls[#calls + 1] = "matrix"
        end,
        release = function() calls[#calls + 1] = "release_shader" end,
    }
    love = { graphics = {
        clear = function() calls[#calls + 1] = "clear" end,
        setColor = function() end,
        newMesh = function(_, vertices, mode)
            assert(mode == "triangles")
            uploads = uploads + 1
            vertices_sent = vertices
            return mesh
        end,
        newShader = function(source)
            assert(source:find("authored_projection", 1, true))
            return shader
        end,
        setDepthMode = function(mode, write)
            calls[#calls + 1] = mode and (mode .. tostring(write)) or "depth_off"
        end,
        setShader = function(value)
            calls[#calls + 1] = value and "shader_on" or "shader_off"
        end,
        draw = function(value)
            assert(value == mesh)
            calls[#calls + 1] = "mesh_draw"
        end,
        circle = function() calls[#calls + 1] = "player" end,
    } }
    Diorama.draw(world, { position = { x = 0, y = 2, z = 0 }, facing = "east" }, 800, 600, props)
    Diorama.draw(world, { position = { x = 0, y = 2, z = 0 }, facing = "east" }, 800, 600, props)
    assert(uploads == 1, "unchanged authored world and props must reuse their GPU mesh")
    assert(vertices_sent and #vertices_sent == 78,
        "production upload must contain terrain plus exposed authored prop faces")
    Diorama.draw(world, { position = { x = 0, y = 2, z = 0 }, facing = "east" },
        800, 600, {})
    assert(uploads == 2, "changing prop placements must invalidate the static scene mesh")
    local replacement_world = {
        cells = world.cells, support_caps = world.support_caps,
        support_sides = world.support_sides, project_position = world.project_position,
    }
    Diorama.draw(replacement_world,
        { position = { x = 0, y = 2, z = 0 }, facing = "east" }, 800, 600)
    love = previous_love
    assert(uploads == 3 and vertices_sent and #vertices_sent == 18,
        "replacing the world must upload the new terrain and release the old scene")
    assert(table.concat(calls, ","):find("matrix,lesstrue,shader_on,mesh_draw,shader_off,depth_off", 1, true),
        "the static terrain and prop mesh must draw with depth writes before 2D actors")
    assert(calls[#calls] == "player")
    assert(table.concat(calls, ","):find("release_mesh,release_shader", 1, true),
        "replacing an authored world must release its prior GPU resources")
    return true
end

return Selftest
