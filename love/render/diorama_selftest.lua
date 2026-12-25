local Diorama = require("love.render.diorama")
local BossCamera = require("love.render.boss_camera")
local IndoorPlace = require("love.render.indoor_place")
local OutdoorPlace = require("love.render.outdoor_place")
local KitTiles = require("love.world.kit_tiles")
local Projection = require("love.render.projection")
local TerrainGeometry = require("love.render.terrain_geometry")
local PropGeometry = require("love.render.prop_geometry")
local ColourScheme = require("love.render.colour_scheme")
local Settings = require("love.app.settings")

local Selftest = {}

-- A hero half in the west wall's tiles is drawn against the wall, in the open doorway of rows 3 and 4 where it is.
local function assert_beside_walls()
    local tiles = {}
    for cell = 1, 80 do
        local column, row = (cell - 1) % 10, math.floor((cell - 1) / 10)
        tiles[cell] = (row == 7 or column == 0 and row ~= 3 and row ~= 4 or column == 9) and 0x10 or column == 0 and 0x20 or 0
    end
    local art = { width = 1, height = 1, rooms = { tiles } }
    local stage = { indoors = true, kit = { tiles = KitTiles.castle, x = 0, z = 0 } }
    local function x(at, feet) return IndoorPlace.position(stage, art, { x = at, z = feet }).x end
    assert(x(1, 2) == 1.5625 and x(9, 2) == 8.4375 and x(5, 2) == 5 and x(1.25, 7) == 1.5625, "a wall hides no half of a sprite")
    local function z(feet) return IndoorPlace.position(stage, art, { x = 5, z = feet }).z end
    assert(math.abs(z(7) - 6.68) < 1e-9 and z(6.5) == 6.5 and z(3) == 3, "the near wall hides the feet behind it")
    assert(IndoorPlace.position(stage, art, { x = 1, z = 0 }).z >= 0, "a sprite is drawn outside its room (issue 0239)")
    assert(x(0.125, 2) == 0 and x(9.875, 2) < 10, "a sprite is drawn beside its room (issue 0239)")
    tiles[5], tiles[6], tiles[4], tiles[7] = 0x03, 0x14, 0x10, 0x10
    assert(z(1.6) == 1.6 and z(0) == 1.34 and z(0.8) > 1.34 and z(0.8) < 1.6, "a sprite is behind the dark of the far doorway (issue 0270)")
    assert(IndoorPlace.position(stage, art, { x = 4, z = 1 }).z >= 1.34, "a sprite is behind the wall beside the far doorway")
    assert(x(1, 4.5) == 1 and x(9, 4.5) == 8.4375, "a doorway is walked through")
end

-- Outdoors a sprite is drawn clear of the walls its feet touch: a parapet in the south, a wall in the north and one beside it.
local function assert_clear_of_walls()
    local cells = {}
    for x = 0, 9 do
        for z = 0, 9 do
            local high = z == 7 and x < 5 and 0.4 or z < 2 and 3 or x == 9 and 2 or nil
            cells[x .. "," .. z] = { area = { kind = high and "rock" or "walk", level = high or 0 } }
        end
    end
    cells["7,4"].area = { kind = "water", level = 0 }
    local stage = { cells = cells, housed = { ["1,4"] = 2 }, decks = {}, key = function(x, z) return x .. "," .. z end,
        area_at = function(self, x, z) local cell = self.cells[self.key(x, z)] return cell and cell.area end }
    local function at(x, z) local anchor = OutdoorPlace.anchor(stage, { x = x, y = 0, z = z }, { x = x, y = 0, z = z }) return anchor.x, anchor.z end
    local function z(x, feet) return select(2, at(x, feet)) end
    assert(math.abs(z(3, 7) - 6.75) < 1e-9 and math.abs(z(3, 6.875) - 6.75) < 1e-9 and z(3, 6.5) == 6.5, "a parapet hides the feet behind it")
    assert(z(6, 7) == 7 and z(5.5, 7) == 7, "a wall that ends moves nobody beyond it")
    assert(z(3, 2) == 2.25 and z(3, 2.5) == 2.5, "a sprite lies in the face of the wall behind it")
    assert(at(9, 5) == 8.4375 and at(8, 6) == 8 and at(8.9, 2) == 8.4375, "a wall beside it hides half a sprite")
    assert(z(7.5, 5) == 5.15 and z(7.5, 5.5) == 5.5, "feet at the water's edge stand in the water")
    assert(at(2, 4.5) == 2.5625 and z(1.5, 5) == 5.25, "a town house hides half a sprite")
    assert(math.abs(at(8, 4.75) - 8.5625) < 1e-9, "half a sprite stands on the water beside it")
    cells["7,3"].area, stage.decks["7,4"] = { kind = "water", level = -3 }, 0
    assert(at(6.9, 4.75) == 6.9 and z(7.5, 4) == 4.15 and z(7.5, 5) == 5, "a bridge is no water, and the water behind it no bridge (issue 0272)")
    local stair = OutdoorPlace.anchor(stage, { x = 8.9, y = 0, z = 6 }, { x = 8.9, y = 0, z = 6, climbing = true, on_stairs = true })
    assert(stair.x == 8.4375 and stair.climbing, "the wall beside a stair hides half a sprite (issue 0275)")
    stage.walk = { ["3,1"] = { climb = {} } }
    assert(z(3.5, 2) == 2 and z(6, 2) == 2.25, "nobody is moved off the foot of a stair")
end

-- A boss's room is shown whole and still wherever the hero stands in it; without one the camera is on him.
local function assert_boss_camera()
    local camera = BossCamera.new()
    local function at(z, fighting, now) return camera:focus({ x = 44, y = 0, z = z + 2 }, { x = 44, y = 0, z = z }, fighting, now) end
    assert(at(63, false, 1).z == 65 and at(63, true, 1).z == 65, "the camera is on the hero")
    local low, high = at(63, true, 3), at(58, true, 4)
    assert(math.abs(low.z - high.z) < 1e-9 and low.x == 45 and math.abs(low.z - 62.2) < 1e-9, "a boss's room stands still")
    assert(at(63, false, 6).z == 65, "the camera returns to the hero")
end

-- A climber is nearer the camera than the leaves (9 px off the rock) and where it was on the screen.
local function assert_before_leaves()
    local hang = 3 / 16
    local stage = { covers = function() return true end,
        lift = function() return { x = 2.5, y = 1, z = 4 + hang, climbing = true, on_vine = true } end }
    local drawn, hung = Diorama.jump_anchors({}, { position = { x = 2.5, y = 3, z = 1 } }, stage)
    local projection = Projection.new({ x = 2, y = 1, z = 4 }, 800, 600, 20)
    local x, y = projection:screen(drawn)
    local hung_x, hung_y = projection:screen(hung)
    assert(math.abs(x - hung_x) < 1e-6 and math.abs(y - hung_y) < 1e-6, "a climber moves on the screen")
    -- The leaf on the same line of sight.
    assert(drawn.z - 4 > 9 / 16, "a climber hangs behind the vine's leaves")
end

-- The chain carries the hero over a chasm three cells wide, between ground drawn five rows down (issue 0241).
local function assert_over_a_chasm()
    local Stage = require("love.world.stage")
    local stage = setmetatable({ walk = {}, rooms = { [Stage.key(0, 0)] = true }, waters = {}, cells = {}, raised = {}, landings = {} }, Stage)
    for _, column in ipairs({ 1, 2, 6, 7 }) do
        stage.walk[Stage.key(column, 3)] = { level = 2, z = 8, area = { row = 5 } }
    end
    stage.walk[Stage.key(4, 5)] = { level = 0, z = 10, area = { row = 5 } }
    for x = 1.5, 7.5, 0.25 do
        local at = Diorama.sprite_anchor(nil, { x = x, y = 2, z = 3.5 }, stage)
        assert(at and at.x == x and at.y == 2 and at.z == 8.5 and (at.flying or false) == (x >= 3 and x < 6), "the flight over a chasm sags or ends")
    end
end

function Selftest.run()
    assert_clear_of_walls()
    assert_boss_camera()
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
    local stepped = TerrainGeometry.build({ support_caps = {}, support_sides = {},
        cells = { { x = 0, z = 0, level = 0 }, { x = 1, z = 0, level = -0.5 } } })
    local side_low, side_high = math.huge, -math.huge
    -- Tops come first, then sides: vertices 13-18 are the east side of the higher cell.
    for index = 13, 18 do
        side_low = math.min(side_low, stepped.vertices[index][2])
        side_high = math.max(side_high, stepped.vertices[index][2])
    end
    assert(stepped.face_count == 3 and side_low == -0.5 and side_high == 0,
        "a floor beside a sunken authored cell must close the gap down to that cell's level")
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
        "prop geometry must preserve the authored anchor, VOX axis, and palette mapping")

    local previous_love = love
    local calls = {}
    local uploads = 0
    local uploaded = {}
    local origins = {}
    local released_meshes, released_shaders = 0, 0
    local sprite_pixels, blank_column = {}, {}
    for index = 1, 128 do sprite_pixels[index], blank_column[index] = 0, 0 end
    sprite_pixels[1] = 3
    local player = { position = { x = 0, y = 2, z = 0 }, facing = "east",
        poses = { poses = { { tiles = { sprite_pixels, blank_column } } } } }
    love = { graphics = {
        clear = function() calls[#calls + 1] = "clear" end,
        setColor = function() end,
        newMesh = function(_, vertices, mode)
            assert(mode == "triangles")
            uploads = uploads + 1
            uploaded[uploads] = vertices
            local mesh = { id = uploads, release = function()
                released_meshes = released_meshes + 1
                calls[#calls + 1] = "release_mesh"
            end }
            return mesh
        end,
        newShader = function(source)
            assert(source:find("authored_projection", 1, true)
                and source:find("authored_origin", 1, true))
            return {
                send = function(_, name, value)
                    assert((name == "authored_projection" and #value == 4)
                        or (name == "authored_origin" and #value == 3))
                    if name == "authored_origin" then origins[#origins + 1] = value end
                    calls[#calls + 1] = name == "authored_projection" and "matrix" or "origin"
                end,
                release = function()
                    released_shaders = released_shaders + 1
                    calls[#calls + 1] = "release_shader"
                end,
            }
        end,
        setDepthMode = function(mode, write)
            calls[#calls + 1] = mode and (mode .. tostring(write)) or "depth_off"
        end,
        setShader = function(value)
            calls[#calls + 1] = value and "shader_on" or "shader_off"
        end,
        draw = function(value)
            assert(value.id >= 1 and value.id <= uploads)
            calls[#calls + 1] = "mesh_draw"
        end,
        circle = function() calls[#calls + 1] = "player" end,
    } }
    local presentation = { scheme = ColourScheme.GAME_BOY, settings = Settings.load(Settings.memory_store(
        "tilt_shift false\ncontact_shadows false\ndiorama_base false\n")) }
    local function draw(draw_world, draw_props, actors, projectiles)
        Diorama.draw(draw_world, player, 800, 600, draw_props, actors, projectiles, nil, nil, nil, presentation)
    end
    draw(world, props)
    draw(world, props)
    assert(uploads == 3, "unchanged authored scene and pose must reuse their GPU meshes")
    assert(#uploaded[1] == 18 and #uploaded[2] == 60 and #uploaded[3] == 6,
        "production upload must contain terrain, exposed authored prop faces and the actor")
    player.position.x = 0.25
    draw(world, props)
    assert(uploads == 3 and math.abs(origins[#origins][1] - 0.25) < 0.001,
        "movement must update the world origin without rebuilding the unchanged pose")
    local npc = { active = true, position = { x = 0, z = 0 },
        pose = { tiles = { sprite_pixels, blank_column } } }
    local projectile = { position = { x = 0, z = 0 },
        pose = { tiles = { sprite_pixels, blank_column } } }
    draw(world, props, { npc }, { projectile })
    assert(uploads == 5 and #uploaded[4] == 6 and #uploaded[5] == 6,
        "NPC and projectile use the production world-space sprite pass")
    draw(world, props)
    draw(world, {})
    assert(uploads == 6, "changing prop placements must invalidate only the static scene mesh")
    local replacement_world = {
        cells = world.cells, support_caps = world.support_caps,
        support_sides = world.support_sides, project_position = world.project_position,
    }
    draw(replacement_world)
    local walking_pose = { tiles = { sprite_pixels, blank_column } }
    player.poses.poses[5] = walking_pose
    player.walking = true
    draw(replacement_world)
    assert(uploads == 8, "changing a source pose must replace only its actor mesh")
    player.poses = nil
    draw(replacement_world)
    Diorama.release()
    love = previous_love
    assert(uploads == 8 and #uploaded[7] == 18,
        "replacing the world must upload the new terrain and release the old scene")
    local trace = table.concat(calls, ",")
    assert(trace:find("matrix,origin,lesstrue,shader_on,mesh_draw,shader_off,depth_off", 1, true)
        and trace:find("matrix,origin,lequaltrue,shader_on,mesh_draw,shader_off,depth_off", 1, true),
        "static geometry and opaque actor pixels must share 3D projection and depth testing")
    assert(released_meshes == uploads and released_shaders == 1,
        "world replacement, pose changes, fallback, and shutdown must release GPU resources")
    assert(trace:find("player", 1, true), "missing ROM art keeps the explicit diagnostic player marker")
    local feet_world = { project_position = function(_, position) return { x = position.x, y = 0.5, z = position.z } end }
    local feet = Diorama.sprite_anchor(feet_world, { x = 8.5, y = 0, z = 63 })
    assert(feet.x == 8.5 and feet.y == 0.5 and feet.z == 63,
        "a sprite stands on its feet: FFA's object x is its centre and y its feet line, with no cell offset")
    assert_beside_walls()
    assert_before_leaves()
    assert_over_a_chasm()
    return true
end

return Selftest
