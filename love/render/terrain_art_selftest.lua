local ColourScheme = require("love.render.colour_scheme")
local Geometry = require("love.render.terrain_art_geometry")
local Palette = require("love.render.palette")
local StaticSceneGpu = require("love.render.static_scene_gpu")
local StatusPalette = require("love.render.status_palette")
local TerrainGeometry = require("love.render.terrain_geometry")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local Selftest = {}

function Selftest.run()
    local pixels = {}
    local blank = {}
    for index = 1, 256 do pixels[index] = index == 1 and 3 or 0 end
    for index = 1, 256 do blank[index] = 0 end
    local rooms = {}
    rooms[18] = { 1 }
    local art = { metatile_count = 2, metatiles = { blank, pixels }, rooms = rooms, map = 0x00, width = 16,
        height = 16, attributes = { 0x0530, 0x0400 } }
    local world = { cells = { { x = 10, z = 8, level = 3 } }, support_caps = {}, support_sides = {} }
    local open = Geometry.build(world, art, TerrainGeometry.surfaces(world))
    assert(#open.tops == 6 and #open.sides == 4 * 3 * 6 and open.atlas_width == 256 and open.atlas_height == 16,
        "a lone cell three levels up shows its top and four sides of three one-metatile bands each")
    local south_west = open.tops[1]
    assert(south_west[1] == 10 and south_west[2] == 3 and south_west[3] == 9
        and south_west[4] == 16 / 256 and south_west[5] == 1,
        "a cell's top shows its own metatile with the tile's first row to the north")
    local band_top_left = open.sides[6]
    assert(band_top_left[2] == 3 and band_top_left[4] == 16 / 256 and band_top_left[5] == 0,
        "a side shows the cell's own metatile with its first row at the side's top edge")
    assert(open.atlas_pixels[17] == 3 and open.atlas_pixels[18] == 0
        and open.atlas_pixels[33] == Geometry.BASE_COLOUR_NUMBER and open.base_slot == 2,
        "atlas pixels keep the decoded colour numbers and the base slot follows the metatiles")

    local based = Geometry.build(world, art, TerrainGeometry.surfaces(world, TerrainGeometry.base_level(world)))
    assert(#based.sides == (4 + 4) * 6, "with a base, the open edge drops one level to it and the base band follows")

    local colors = Geometry.atlas_colors(open, StatusPalette.BASE.shades, function() return Palette.GB_RAMP end)
    local side_colors = Geometry.atlas_colors(open, Geometry.side_shades(StatusPalette.BASE.shades),
        function() return Palette.GB_RAMP end)
    assert(colors[17] == Palette.GB_RAMP[4] and colors[18] == Palette.GB_RAMP[1] and side_colors[18] == Palette.GB_RAMP[2]
        and side_colors[17] == Palette.GB_RAMP[4],
        "tops resolve BGP $e4 on the ramp; sides draw every shade one step darker, clamped at the darkest")

    rooms[18] = nil
    assert(not pcall(Geometry.build, world, art, TerrainGeometry.surfaces(world)), "missing source room art must fail")
    rooms[18] = { 1 }
    pixels[1] = 4
    assert(not pcall(Geometry.build, world, art, TerrainGeometry.surfaces(world)), "invalid source palette index must fail")
    pixels[1] = 3

    local previous_love = love
    local released = { mesh = 0, image = 0, shader = 0 }
    local meshes, images = 0, 0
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
                assert(format == WorldMeshGpu.vertex_format(true))
                meshes = meshes + 1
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
    local scene = StaticSceneGpu.new(world, {}, art, false)
    assert(meshes == 2 and scene.terrain_mesh == nil,
        "an art world draws its tops and painted sides without a flat colour mesh")
    scene:draw({ matrix = { {}, {}, {}, {} } }, ColourScheme.GAME_BOY, StatusPalette.BASE.shades)
    scene:draw({ matrix = { {}, {}, {}, {} } }, ColourScheme.GAME_BOY, StatusPalette.BASE.shades)
    assert(images == 2, "tops and sides each resolve one image per scheme and shade table, reused across frames")
    scene:release()
    love = previous_love
    assert(released.mesh == 2 and released.image == 2 and released.shader == 2,
        "terrain art GPU resources have bounded scene lifetime")
    return true
end

return Selftest
