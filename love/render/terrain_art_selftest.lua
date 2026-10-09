local ColourScheme = require("love.render.colour_scheme")
local Geometry = require("love.render.terrain_art_geometry")
local Palette = require("love.render.palette")
local Projection = require("love.render.projection")
local StaticSceneGpu = require("love.render.static_scene_gpu")
local PictureClasses = require("love.render.picture_classes")
local StatusPalette = require("love.render.status_palette")
local SurfaceModels = require("love.render.surface_models")
local TerrainGeometry = require("love.render.terrain_geometry")
local TerrainPictures = require("love.render.terrain_pictures")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local Selftest = {}

-- Map $00 room (1,1): a two-level house (roof row, facade row) above grass, a tree, and a rock shelf
-- whose cliff FFA draws on the shelf's front row; each cell carries AoM's top, face and seen classes.
local ROOF, FACADE, GRASS, CLIFF, ROCK, TREE = 0, 1, 2, 3, 4, 5
local BASE = 6
local TREE_MODEL = { size = { x = 1, y = 1, z = 1 }, voxels = { { x = 0, y = 0, z = 0, color = 1 } },
    occupancy = { ["0,0,0"] = true } }

local function cell_index(x, z)
    return (z % 8) * 10 + x % 10 + 1
end

local function slot_of(vertex)
    return math.floor(vertex[4] * 16 + 0.5)
end

-- How many quads of `vertices` show metatile `id`.
local function quads_showing(vertices, id)
    local count = 0
    for index = 1, #vertices, 6 do
        if slot_of(vertices[index]) == id then count = count + 1 end
    end
    return count
end

local function check_pictures()
    local metatiles = {}
    for id = 0, 5 do
        local pixels = {}
        for index = 1, 256 do pixels[index] = id % 4 end
        metatiles[id + 1] = pixels
    end
    local room = {}
    local cells = {
        { x = 10, z = 8, level = 2, id = ROOF, top = "house", seen = "house" },
        { x = 10, z = 9, level = 2, id = FACADE, top = "house", seen = "house-face" },
        { x = 10, z = 10, level = 0, id = GRASS, top = "grass", seen = "grass" },
        { x = 11, z = 10, level = 0, id = TREE, top = "tree", seen = "tree" },
        { x = 12, z = 9, level = 3, id = ROCK, top = "rock", seen = "rock" },
        { x = 13, z = 9, level = 3, id = CLIFF, top = "rock", face = "rock", seen = "rock-face" },
        { x = 13, z = 10, level = 0, id = GRASS, top = "grass", seen = "grass" },
    }
    for _, cell in ipairs(cells) do room[cell_index(cell.x, cell.z)] = cell.id end
    local art = { metatile_count = 6, metatiles = metatiles, rooms = { [18] = room }, map = 0x00, width = 16,
        height = 16, attributes = { 0, 0, 0, 0, 0, 0 } }
    local world = { cells = cells, support_caps = {}, support_sides = {} }
    local pictures = TerrainPictures.new(world, art, PictureClasses.of(world, art))
    local geometry = Geometry.build(world, art, TerrainGeometry.surfaces(world), pictures)
    assert(quads_showing(geometry.tops, FACADE) == 0 and quads_showing(geometry.sides, FACADE) == 1,
        "a house front shows once, where FFA draws it, and no top shows a door")
    assert(pictures:top(cells[1]) == ROOF and pictures:top(cells[2]) == ROOF,
        "a house top shows the nearest roof FFA draws, as no picture is drawn where its top is seen")
    local front = pictures:side({ cell = cells[2], facing = "south", y0 = 0, y1 = 2 }, BASE)
    assert(#front == 2 and front[1].id == ROOF and front[1].y0 == 1 and front[1].y1 == 2
        and front[2].id == FACADE and front[2].y0 == 0 and front[2].y1 == 1,
        "a face shows the pictures FFA draws where its camera sees each height: roof above the facade")
    local short = pictures:side({ cell = cells[2], facing = "south", y0 = 1.5, y1 = 2 }, BASE)
    assert(#short == 1 and short[1].id == ROOF and short[1].v0 == 0 and short[1].v1 == 0.5,
        "a band shorter than a unit shows the matching rows of its picture")
    assert(pictures:top(cells[4]) == GRASS, "a tree's cell shows the ground nearest it")
    local cliff = pictures:side({ cell = cells[6], facing = "south", y0 = 0, y1 = 3 }, BASE)
    assert(#cliff == 3 and cliff[1].id == CLIFF and cliff[3].id == CLIFF and cliff[3].y0 == 0,
        "a rock face shows FFA's cliff picture, the nearest one where FFA draws none")
    assert(pictures:top(cells[6]) == ROCK and pictures:top(cells[5]) == ROCK,
        "a shelf top shows FFA's rock top, not the cliff FFA draws on its front row")
    assert(quads_showing(geometry.sides, BASE) > 0, "a side down to the open edge is the base")
    local classes = PictureClasses.of(world, art)
    assert(classes[ROOF] == "house" and classes[FACADE] == "house-face" and classes[CLIFF] == "rock-face"
        and classes[GRASS] == "grass", "a picture's class is what AoM shows where FFA draws it")
    local groups = SurfaceModels.groups(world, TREE_MODEL)
    assert(#groups == 1 and groups[1].entry.class == "tree" and #groups[1].origins == 1
        and groups[1].origins[1].x == 11 and groups[1].origins[1].y == 0 and groups[1].origins[1].z == 10,
        "a tree stands on each cell whose AoM top is a tree")
    return art, world
end

function Selftest.run()
    local art, world = check_pictures()
    local open = Geometry.build(world, art, TerrainGeometry.surfaces(world), TerrainPictures.new(world, art, PictureClasses.of(world, art)))
    local south_west = open.tops[1]
    assert(south_west[1] == 10 and south_west[2] == 2 and south_west[3] == 9
        and south_west[4] == 0 and south_west[5] == 1,
        "a cell's top shows its metatile with the tile's first row to the north")
    assert(open.atlas_pixels[17] == 1 and open.atlas_pixels[1] == 0
        and open.atlas_pixels[97] == Geometry.BASE_COLOUR_NUMBER and open.base_slot == BASE,
        "atlas pixels keep the decoded colour numbers and the base slot follows the metatiles")

    local based = Geometry.build(world, art, TerrainGeometry.surfaces(world, TerrainGeometry.base_levels(world)),
        TerrainPictures.new(world, art, PictureClasses.of(world, art)))
    assert(#based.sides > #open.sides, "with a base, the open edge drops one level to it and the base band follows")
    local bases = TerrainGeometry.base_levels({ cells = { { x = 0, z = 0, level = -0.5 }, { x = 10, z = 0, level = -8 } } })
    assert(bases["0,0"] == -2 and bases["1,0"] == -9, "each room's base sits one level under its own lowest cell")

    local colors = Geometry.atlas_colors(open, StatusPalette.BASE.shades, function() return Palette.GB_RAMP end)
    local side_colors = Geometry.atlas_colors(open, Geometry.side_shades(StatusPalette.BASE.shades),
        function() return Palette.GB_RAMP end)
    assert(colors[49] == Palette.GB_RAMP[4] and colors[1] == Palette.GB_RAMP[1] and side_colors[1] == Palette.GB_RAMP[2]
        and side_colors[49] == Palette.GB_RAMP[4],
        "tops resolve BGP $e4 on the ramp; sides draw every shade one step darker, clamped at the darkest")

    local rooms = art.rooms
    art.rooms = {}
    assert(not pcall(PictureClasses.of, world, art), "missing source room art must fail")
    art.rooms = rooms
    art.metatiles[1][1] = 4
    assert(not pcall(Geometry.build, world, art, TerrainGeometry.surfaces(world), TerrainPictures.new(world, art, PictureClasses.of(world, art))),
        "invalid source palette index must fail")
    art.metatiles[1][1] = 0

    local previous_love = love
    local released = { mesh = 0, image = 0, shader = 0 }
    local meshes, model_meshes, images, model_draws = 0, 0, 0, 0
    love = { _version_major = 12,
        image = { newImageData = function(width, height)
            assert(width == 256 and height == 16)
            return { setPixel = function() end }
        end },
        graphics = {
            newImage = function()
                images = images + 1
                return { setFilter = function(_, min, mag)
                    assert(min == "nearest" and mag == "nearest")
                end, release = function() released.image = released.image + 1 end }
            end,
            newMesh = function(format)
                if format == WorldMeshGpu.vertex_format(true) then
                    meshes = meshes + 1
                else
                    assert(format == WorldMeshGpu.vertex_format(false))
                    model_meshes = model_meshes + 1
                end
                return { setTexture = function() end, release = function() released.mesh = released.mesh + 1 end }
            end,
            newShader = function()
                return { send = function() end,
                    release = function() released.shader = released.shader + 1 end }
            end,
            setColor = function() end, setDepthMode = function() end,
            setShader = function() end, draw = function() end,
        },
    }
    local scene = StaticSceneGpu.new(world, {}, art, false, TREE_MODEL)
    assert(meshes == 2 and scene.terrain_mesh == nil,
        "an art world draws its tops and painted sides without a flat colour mesh")
    local near = Projection.new({ x = 11, y = 0, z = 10 }, 800, 600, scene.depth_extent)
    local program_draw = scene.program.draw
    scene.program.draw = function(program, mesh, projection, origin, ...)
        if origin.x == 11 and origin.z == 10 then model_draws = model_draws + 1 end
        return program_draw(program, mesh, projection, origin, ...)
    end
    scene:draw(near, ColourScheme.GAME_BOY, StatusPalette.BASE.shades)
    scene:draw(near, ColourScheme.GAME_BOY, StatusPalette.BASE.shades)
    assert(images == 2 and model_meshes == 1, "tops, sides and each model resolve once per scheme and shade table")
    assert(model_draws == 2, "a model on screen is drawn at its cell every frame")
    scene:draw(Projection.new({ x = 60, y = 0, z = 60 }, 800, 600, scene.depth_extent), ColourScheme.GAME_BOY,
        StatusPalette.BASE.shades)
    assert(model_draws == 2, "a model far outside the frame is not drawn")
    scene:release()
    love = previous_love
    assert(released.mesh == 3 and released.image == 2 and released.shader == 2,
        "terrain art GPU resources have bounded scene lifetime")
    return true
end

return Selftest
