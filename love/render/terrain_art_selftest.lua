local Geometry = require("love.render.terrain_art_geometry")
local StaticSceneGpu = require("love.render.static_scene_gpu")
local WorldMeshGpu = require("love.render.world_mesh_gpu")

local Selftest = {}

function Selftest.run()
    local pixels = {}
    local blank = {}
    for index = 1, 256 do pixels[index] = index == 1 and 3 or 0 end
    for index = 1, 256 do blank[index] = 0 end
    local rooms = {}
    rooms[18] = { 1 }
    local art = { metatile_count = 2, metatiles = { blank, pixels }, rooms = rooms, map = 0x00, width = 16, height = 16 }
    local world = { cells = { { x = 10, z = 8, level = 3 } }, support_caps = {}, support_sides = {} }
    local geometry = Geometry.build(world, art)
    assert(geometry.face_count == 1 and geometry.atlas_width == 256 and geometry.atlas_height == 16)
    assert(geometry.vertices[1][1] == 10 and geometry.vertices[1][2] == 3
        and geometry.vertices[1][3] == 8 and geometry.vertices[1][4] == 16 / 256
        and geometry.vertices[3][4] == 32 / 256 and geometry.vertices[3][5] == 1,
        "authored map-space cell must select its source room/metatile and 16x16 atlas slot")
    assert(geometry.atlas_pixels[17] == 3 and geometry.atlas_pixels[18] == 0,
        "atlas pixels retain the decoded source palette indices")
    rooms[18] = nil
    assert(not pcall(Geometry.build, world, art), "missing source room art must fail")
    rooms[18] = { 1 }
    pixels[1] = 4
    assert(not pcall(Geometry.build, world, art), "invalid source palette index must fail")
    pixels[1] = 3
    world.cells[1].level = 0

    local previous_love = love
    local image_pixels, released = {}, { mesh = 0, image = 0, shader = 0 }
    local scene_mesh, scene_image
    love = { _version_major = 12,
        image = { newImageData = function(width, height)
            assert(width == 256 and height == 16)
            return { setPixel = function(_, x, y, red, green, blue, alpha)
                image_pixels[y * width + x + 1] = { red, green, blue, alpha }
            end }
        end },
        graphics = {
            newImage = function()
                scene_image = { setFilter = function(_, min, mag)
                    assert(min == "nearest" and mag == "nearest")
                end, release = function() released.image = released.image + 1 end }
                return scene_image
            end,
            newMesh = function(format, vertices)
                assert(format == WorldMeshGpu.vertex_format(true)
                    and #vertices == #geometry.vertices and vertices[1][4] == geometry.vertices[1][4])
                scene_mesh = { setTexture = function(_, texture)
                    assert(texture == scene_image)
                end, release = function() released.mesh = released.mesh + 1 end }
                return scene_mesh
            end,
            newShader = function(source)
                assert(source:find("Texel(texture, texture_coords)", 1, true))
                return { send = function() end,
                    release = function() released.shader = released.shader + 1 end }
            end,
            setColor = function() end, setDepthMode = function() end,
            setShader = function() end, draw = function(mesh) assert(mesh == scene_mesh) end,
        },
    }
    local scene = StaticSceneGpu.new(world, {}, art)
    assert(scene.face_count == 1 and scene.mesh == nil and scene.art_gpu.image == scene_image,
        "flat authored world must render through the source-art mesh without a dummy color mesh")
    assert(image_pixels[17][4] == 1 and image_pixels[17][1] > image_pixels[1][1],
        "source shade zero is opaque terrain and shade three keeps its palette color")
    scene:draw({ matrix = { {}, {}, {}, {} } })
    scene:release()
    love = previous_love
    assert(released.mesh == 1 and released.image == 1 and released.shader == 1,
        "terrain art GPU resources have bounded scene lifetime")
    return true
end

return Selftest
