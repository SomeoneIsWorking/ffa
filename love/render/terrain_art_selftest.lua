local ColourScheme = require("love.render.colour_scheme")
local Geometry = require("love.render.terrain_art_geometry")
local Palette = require("love.render.palette")
local Projection = require("love.render.projection")
local Shaders = require("love.render.shaders")
local StaticSceneGpu = require("love.render.static_scene_gpu")
local PictureClasses = require("love.render.picture_classes")
local StatusPalette = require("love.render.status_palette")
local SurfaceModels = require("love.render.surface_models")
local TerrainGeometry = require("love.render.terrain_geometry")
local TerrainPictures = require("love.render.terrain_pictures")
local TerrainShape = require("love.render.terrain_shape")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local Selftest = {}

-- Map $00 room (1,1): a two-level house (roof row, facade row) above grass, a tree, and a rock shelf
-- whose cliff FFA draws on its front row and whose plateau top FFA draws plain; each cell carries
-- AoM's top, face and seen classes.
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
        { x = 12, z = 10, level = 0, id = GRASS, top = "grass", seen = "grass" },
        { x = 13, z = 9, level = 3, id = CLIFF, top = "rock", face = "rock", seen = "rock-face" },
        { x = 13, z = 10, level = 0, id = GRASS, top = "grass", seen = "grass" },
    }
    for _, cell in ipairs(cells) do room[cell_index(cell.x, cell.z)] = cell.id end
    local art = { metatile_count = 6, metatiles = metatiles, rooms = { [18] = room }, map = 0x00, width = 16,
        height = 16, attributes = { 0, 0, 0, 0, 0, 0 } }
    local world = { cells = cells, support_caps = {}, support_sides = {} }
    local classes = PictureClasses.of(world, art)
    assert(classes[ROOF] == "house" and classes[FACADE] == "house-face" and classes[CLIFF] == "rock-face"
        and classes[GRASS] == "grass" and classes[TREE] == "tree",
        "a picture's class is what AoM shows where FFA draws it, upright when its camera sees a face")
    local faces = PictureClasses.faces(world, art, classes)
    assert(faces.rock == CLIFF and faces.house == FACADE and faces.grass == nil and faces.dominant == CLIFF,
        "a class's face picture is the one seen upright as that class; grass has none; rock faces dominate")
    local grounds = PictureClasses.grounds(world, art, classes)
    assert(grounds.house == ROOF and grounds.grass == GRASS and grounds.rock == ROCK and grounds.tree == TREE,
        "a class's ground picture is the flat picture of that class FFA draws most on its cells")
    local pictures = TerrainPictures.new(world, art, classes, faces, grounds)
    local geometry = Geometry.build(world, art, TerrainGeometry.surfaces(world), pictures)
    assert(quads_showing(geometry.tops, FACADE) == 0 and quads_showing(geometry.sides, FACADE) == 1,
        "a house front shows once, on the house's side, and no top shows a door")
    assert(pictures:top(cells[1]) == ROOF and pictures:top(cells[2]) == ROOF,
        "a house top shows the map's roof wherever FFA draws its front")
    local front = pictures:side({ cell = cells[2], facing = "south", y0 = 0, y1 = 2 }, BASE)
    assert(#front == 1 and front[1].id == FACADE and front[1].y0 == 0 and front[1].y1 == 2
        and front[1].v0 == 0 and front[1].v1 == 1, "a house front is its facade once over the whole drop")
    assert(pictures:top(cells[4]) == GRASS, "a tree's cell shows the ground nearest it")
    local cliff = pictures:side({ cell = cells[7], facing = "south", y0 = 0, y1 = 3 }, BASE)
    assert(#cliff == 3 and cliff[1].id == CLIFF and cliff[1].y1 == 3 and cliff[3].id == CLIFF and cliff[3].y0 == 0,
        "a rock face FFA draws as a cliff shows that cliff, once per level")
    local plateau = pictures:side({ cell = cells[5], facing = "south", y0 = 0.5, y1 = 3 }, BASE)
    assert(#plateau == 3 and plateau[1].id == CLIFF and plateau[3].y0 == 0.5 and plateau[3].v1 == 0.5,
        "a rock face FFA draws plain shows the map's cliff picture, its top rows on a short band")
    local bank = pictures:side({ cell = cells[3], facing = "south", y0 = -0.5, y1 = 0 }, BASE)
    assert(#bank == 1 and bank[1].id == GRASS and bank[1].v1 == 0.5,
        "a step shorter than a level of a class with no face picture continues its top down")
    local drop = pictures:side({ cell = cells[3], facing = "south", y0 = -1, y1 = 0 }, BASE)
    assert(#drop == 1 and drop[1].id == CLIFF, "a drop of a level with no face picture of its class shows the dominant face")
    assert(pictures:top(cells[7]) == ROCK and pictures:top(cells[5]) == ROCK,
        "a top shows its class's ground picture, not what FFA draws on its cell")
    local classless = { x = 13, z = 10, level = 0 }
    assert(TerrainPictures.new({ cells = { classless } }, art, classes, faces, grounds):top(classless)
        == GRASS, "a cell without AoM classes shows FFA's own picture")
    assert(quads_showing(geometry.sides, BASE) > 0, "a side down to the open edge is the base")
    assert(quads_showing(geometry.tops, geometry.contour_slot) == 3,
        "the house front and both shelf cells carry a contour above their drop; open edges do not")
    world.climbs = { { start_x = 13.5, start_z = 9.5, end_x = 13.5, end_z = 10.5, world_start_x = 13.5,
        world_start_z = 9.5, world_end_x = 13.5, world_end_z = 10.5, bottom = 0, top = 3 } }
    assert(PictureClasses.climb(world, art, faces, grounds) == nil,
        "a climb over only ground and face pictures names no vine")
    local vined = TerrainPictures.new(world, art, classes, faces, grounds, TREE)
    local vine = vined:side({ cell = cells[7], facing = "south", x0 = 13, x1 = 14, z0 = 9, z1 = 10, y0 = 0, y1 = 3 }, BASE)
    assert(#vine == 3 and vine[1].id == TREE and vine[3].id == TREE, "a side a steep climb crosses shows the vine")
    local beside = vined:side({ cell = cells[5], facing = "south", x0 = 12, x1 = 13, z0 = 9, z1 = 10, y0 = 0, y1 = 3 }, BASE)
    assert(beside[1].id == CLIFF, "a side no climb crosses keeps its face")
    world.climbs[1].top = 1
    assert(vined:side({ cell = cells[7], facing = "south", x0 = 13, x1 = 14, z0 = 9, z1 = 10, y0 = 0, y1 = 1 }, BASE)[1].id
        == CLIFF, "a walkable slope is no vine")
    world.climbs = nil
    local groups = SurfaceModels.groups(world, TREE_MODEL)
    assert(#groups == 1 and groups[1].entry.class == "tree" and #groups[1].origins == 1
        and groups[1].origins[1].x == 11 and groups[1].origins[1].y == 0 and groups[1].origins[1].z == 10,
        "a tree stands on each cell whose AoM top is a tree")
    return art, world
end

local function check_shape()
    -- A north-east corner cell beside a higher north neighbour and a lower west one, and a stone
    -- block between grass and a plateau.
    local corner = { x = 1, z = 1, level = 0, walkable = true, top = "grass", corner = "ne" }
    local world = { cells = {
        corner,
        { x = 1, z = 0, level = 2, walkable = true, top = "path" },
        { x = 0, z = 1, level = 0, walkable = true, top = "grass" },
        { x = 4, z = 0, level = 3, walkable = true, top = "path" },
        { x = 4, z = 1, level = 1, walkable = false, top = "rock" },
        { x = 3, z = 1, level = 0, walkable = true, top = "grass" },
    } }
    local shape = TerrainShape.new(world, 4)
    assert(shape:split(1, 1) and shape:height_at(1.9, 1.1) == 2 and shape:height_at(1.1, 1.9) == 0
        and shape:height_at(1.6, 1.4) == 2 and shape:height_at(1.4, 1.6) == 0,
        "a corner cell is voxel columns: its corner's triangle, diagonal included, high, the rest low")
    local high, low = 0, 0
    for _, piece in ipairs(shape.pieces) do
        if piece.cell == corner then
            local area = (piece.x1 - piece.x0) * (piece.z1 - piece.z0) * 16
            if piece.level == 2 then
                high = high + area
            else
                low = low + area
            end
        end
    end
    assert(high == 10 and low == 6, "four steps per cell: ten columns on the high side, six on the low")
    assert(shape:height_at(4.5, 1.5) == 3 and not shape:split(4, 1),
        "a stone block rises to the plateau beside it")
    for _, piece in ipairs(shape.pieces) do
        if piece.cell == world.cells[5] then
            assert(piece.picture == world.cells[4], "a merged block shows its plateau's ground")
        end
    end
end

function Selftest.run()
    check_shape()
    local art, world = check_pictures()
    local open = Geometry.build(world, art, TerrainGeometry.surfaces(world), TerrainPictures.new(world, art, PictureClasses.of(world, art), {}))
    local south_west = open.tops[1]
    assert(south_west[1] == 10 and south_west[2] == 2 and south_west[3] == 9
        and south_west[4] == 0 and south_west[5] == 1,
        "a cell's top shows its metatile with the tile's first row to the north")
    assert(open.atlas_pixels[17] == 1 and open.atlas_pixels[1] == 0
        and open.atlas_pixels[97] == Geometry.BASE_COLOUR_NUMBER and open.base_slot == BASE,
        "atlas pixels keep the decoded colour numbers and the base slot follows the metatiles")

    local based = Geometry.build(world, art, TerrainGeometry.surfaces(world, TerrainGeometry.base_levels(world)),
        TerrainPictures.new(world, art, PictureClasses.of(world, art), {}))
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
    assert(not pcall(Geometry.build, world, art, TerrainGeometry.surfaces(world), TerrainPictures.new(world, art, PictureClasses.of(world, art), {})),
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
    assert(released.mesh == 3 and released.image == 2 and released.shader == 0,
        "terrain art GPU resources have bounded scene lifetime; shaders are shared by every scene")
    Shaders.release()
    love = previous_love
    assert(released.shader == 2, "the shared shaders go with the renderer")
    return true
end

return Selftest
