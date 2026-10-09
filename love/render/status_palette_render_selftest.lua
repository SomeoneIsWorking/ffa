-- Asserts that the Dark status's decoded palette registers reach the two render surfaces that carry
-- DMG palette semantics, and that the Moogle pose family still selects a different pose once the
-- authoritative status byte is carried to the render call.
--
-- The registers are decoded from the byte-identical FFA ROM at the recorded `ld A, nn` operand
-- offsets, so nothing here restates a remembered byte:
--
--   * bank00 setDarkGraphicEffect $01f4-$0203 writes BGP $3f and OBP1 $bf, and
--     removeDarkGraphicEffect $0204-$0213 writes BGP $e4 and OBP1 $d0.
--   * love/render/status_palette.lua turns those four bytes into DMG shade numbers and into the
--     colour table each shade number resolves to on a ramp.
--   * love/render/sprite_geometry.lua applies the object table to the billboard vertices and
--     love/render/terrain_art_geometry.lua applies the background table to the terrain-art atlas,
--     and this selftest drives both through the shipping Diorama draw with a stubbed device.

local ColourScheme = require("love.render.colour_scheme")
local Diorama = require("love.render.diorama")
local MetatileKinds = require("love.world.metatile_kinds")
local Palette = require("love.render.palette")
local PlayerAssets = require("love.assets.player")
local PlayerRender = require("love.render.player")
local PlayerStatus = require("love.game.player_status")
local Settings = require("love.app.settings")
local Simulation = require("love.game.simulation")
local SpriteGeometry = require("love.render.sprite_geometry")
local StatusPalette = require("love.render.status_palette")
local TerrainArtGeometry = require("love.render.terrain_art_geometry")
local TerrainGeometry = require("love.render.terrain_geometry")
local TerrainPictures = require("love.render.terrain_pictures")

local Selftest = {}

local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local ROM_SIZE = 0x40000
local DIRECTIONS = { "east", "west", "north", "south" }

-- `scripts/build-rom.sh` must print byte-identical before this reads it; a ROM of the wrong size is
-- a refusal, not a fixture.
local function read_rom()
    local file = io.open(ROM_PATH, "rb")
    assert(file, ROM_PATH .. " is missing; run scripts/build-rom.sh and require byte-identical")
    local bytes = file:read("*a")
    file:close()
    assert(#bytes == ROM_SIZE, string.format("%s has %d bytes, not the FFA base image's %d",
        ROM_PATH, #bytes, ROM_SIZE))
    return bytes
end

local function shade_list(family)
    return table.concat(family.shades, ",")
end

local function presentation()
    return { scheme = ColourScheme.GAME_BOY, settings = Settings.load(Settings.memory_store(
        "tilt_shift false\ncontact_shadows false\ndiorama_base false\n")), kinds = MetatileKinds.NONE }
end

-- ---------------------------------------------------------- 1. the decoded registers

local function assert_decoded_registers(rom)
    local palette = assert(StatusPalette.from_rom(rom, PlayerAssets.DARK_PALETTE_OPERANDS))
    local registers = palette.registers
    assert(registers.dark_background == 0x3F and registers.dark_object == 0xBF
        and registers.normal_background == 0xE4 and registers.normal_object == 0xD0,
        "the four operands at bank00 $01f5/$01fa/$0205/$020a must decode to $3f, $bf, $e4 and $d0")
    -- Bits 1-0 are colour 0: $3f = 00 11 11 11 and $bf = 10 11 11 11 put colours 0-2 on shade 3.
    assert(shade_list(palette.background.dark) == "3,3,3,0"
        and shade_list(palette.object.dark) == "3,3,3,2",
        "the Dark registers must decode to shade numbers 3,3,3,0 and 3,3,3,2")
    -- $e4 = 11 10 01 00 and $d0 = 11 01 00 00.
    assert(shade_list(palette.background.normal) == "0,1,2,3"
        and shade_list(palette.object.normal) == "0,0,1,3",
        "the restored registers must decode to shade numbers 0,1,2,3 and 0,0,1,3")
    assert(palette.background.dark.darkest_fraction == 3
        and palette.object.dark.darkest_fraction == 3
        and palette.background.normal.darkest_fraction == 1,
        "the darkest-shade count must come from the decoded register, not a written-down constant")

    -- BGP $e4 is the identity, so the base table is the Game Boy ramp in source colour order.
    local base = StatusPalette.base_colors()
    for number = 1, StatusPalette.SOURCE_COLOUR_COUNT do
        assert(base[number] == Palette.GB_RAMP[number],
            "the base table must resolve source colour n to ramp shade n")
    end
    assert(StatusPalette.colors(nil, palette.background.normal.shades) == base,
        "decoded BGP $e4 and the base table must be the same interned table")
    local object_dark = StatusPalette.object_colors(palette, true)
    assert(object_dark[1] ~= base[1] and object_dark[2] ~= base[2],
        "OBP1 $bf must move both the transparent and an opaque source colour off the base ramp")
    return palette
end

-- --------------------------------------------------- 2. the billboard colour table

local function same(first, second)
    return first[1] == second[1] and first[2] == second[2] and first[3] == second[3]
        and first[4] == second[4]
end

local function assert_sprite_vertex_colours(palette)
    local tile, blank = {}, {}
    for index = 1, 128 do tile[index], blank[index] = 0, 0 end
    tile[1], tile[2], tile[3] = 1, 2, 3
    local pose = { tiles = { tile, blank }, attr = 0 }
    local function colours(colors)
        local resolved, vertices = {}, SpriteGeometry.build(pose, "actor", colors)
        for index = 1, #vertices, 6 do
            local vertex = vertices[index]
            resolved[#resolved + 1] = { vertex[4], vertex[5], vertex[6], vertex[7] }
        end
        return resolved
    end
    local cleared = colours(nil)
    assert(#cleared == 3, "three opaque source pixels must produce three coloured actor quads")
    for source = 1, StatusPalette.SOURCE_COLOUR_COUNT - 1 do
        assert(same(cleared[source], Palette.GB_RAMP[source + 1]),
            "a clear status must draw every opaque source pixel on its own ramp shade")
    end
    local object_dark = StatusPalette.object_colors(palette, true)
    local darkened = colours(object_dark)
    assert(#darkened == #cleared, "Dark must repaint the billboard without changing which pixels are opaque")
    for source = 1, #cleared do
        assert(same(darkened[source], object_dark[source + 1]),
            "Dark must repaint every opaque billboard pixel through decoded OBP1 $bf")
    end
    assert(object_dark[2] == object_dark[3] and object_dark[3] == Palette.GB_RAMP[4]
        and object_dark[4] == Palette.GB_RAMP[3],
        "OBP1 $bf must put colours 1 and 2 on the darkest shade and colour 3 on shade 2")
    local _, resolved_error = StatusPalette.resolve(StatusPalette.base_colors(), 9)
    assert(resolved_error:match("no colour") ~= nil,
        "a source colour number outside the ramp must refuse with its reason")
end

-- ------------------------------------------------------ 3. the terrain-art colour table

-- One authored cell on map $00 room (0,0), whose source metatile cycles all four source colour
-- numbers.
local function world_fixture()
    local metatile = {}
    for index = 0, 255 do metatile[index + 1] = index % 4 end
    local art = { metatile_count = 2, metatiles = { metatile, metatile }, rooms = { { 1 } }, map = 0x00,
        width = 16, height = 16, attributes = { 0x0030, 0x0030 } }
    local world = {
        cells = { { x = 0, z = 0, level = 0 } },
        support_caps = {},
        support_sides = {},
        project_position = function(_, source) return { x = source.x, y = 0, z = source.z } end,
    }
    return world, art
end

local function gb_ramp() return Palette.GB_RAMP end

local function assert_atlas_colours(palette)
    local world, art = world_fixture()
    local geometry = assert(TerrainArtGeometry.build(world, art, TerrainGeometry.surfaces(world),
        TerrainPictures.new(world, art, MetatileKinds.NONE)))
    assert(geometry.atlas_width == 256 and geometry.atlas_height == 16,
        "the terrain-art fixture packs its two metatiles and the base slot into one atlas row")
    local cleared = TerrainArtGeometry.atlas_colors(geometry, StatusPalette.BASE.shades, gb_ramp)
    local dark_shades = StatusPalette.background(palette, true).shades
    local darkened = TerrainArtGeometry.atlas_colors(geometry, dark_shades, gb_ramp)
    local background_dark = StatusPalette.background_colors(palette, true)
    local filled = 0
    for pixel = 1, geometry.atlas_width * geometry.atlas_height do
        local source = geometry.atlas_pixels[pixel]
        if source then
            filled = filled + 1
            assert(cleared[pixel] == Palette.GB_RAMP[source + 1],
                "a clear status must draw every atlas pixel on its own ramp shade")
            assert(darkened[pixel] == background_dark[source + 1],
                "Dark must repaint every terrain-art pixel through decoded BGP $3f")
        else
            assert(cleared[pixel] == false and darkened[pixel] == false, "an unused atlas slot stays empty")
        end
    end
    assert(filled == 3 * 256, "both metatiles and the base slot must reach the atlas")
    assert(background_dark[1] == background_dark[2] and background_dark[2] == background_dark[3]
        and background_dark[4] == Palette.GB_RAMP[1],
        "BGP $3f must darken colours 0-2 and turn colour 3 light")
    return cleared, darkened
end

-- ------------------------------------------ 4. the shipping draw with a stubbed device

local function stub_love(record)
    local function has_texcoords(format)
        for _, field in ipairs(format) do
            local name = type(field) == "table" and (field.name or field[1]) or field
            if name == "VertexTexCoord" then return true end
        end
        return false
    end
    return {
        _version_major = 12,
        image = { newImageData = function(width, height)
            local data = { pixels = {}, width = width, height = height }
            function data:setPixel(x, y, red, green, blue, alpha)
                self.pixels[y * width + x + 1] = { red, green, blue, alpha }
            end
            return data
        end },
        graphics = {
            clear = function() end,
            setColor = function() end,
            push = function() end,
            pop = function() end,
            translate = function() end,
            circle = function() end,
            draw = function() end,
            setDepthMode = function() end,
            setShader = function() end,
            newShader = function() return { send = function() end, release = function() end } end,
            newImage = function(data)
                local image = { pixels = data.pixels, setFilter = function() end,
                    release = function() end }
                record.images[#record.images + 1] = image
                return image
            end,
            newMesh = function(format, vertices, mode, usage)
                assert(mode == "triangles" and usage == "static")
                local mesh = { textured = has_texcoords(format), vertices = vertices,
                    texture = nil, release = function() end }
                function mesh:setTexture(texture) self.texture = texture end
                record.meshes[#record.meshes + 1] = mesh
                return mesh
            end,
        },
    }
end

local function vertex_colors(mesh)
    local seen = {}
    for index = 1, #mesh.vertices, 6 do
        local vertex = mesh.vertices[index]
        seen[#seen + 1] = { vertex[4], vertex[5], vertex[6], vertex[7] }
    end
    return seen
end

local function player_with(simulation, status)
    simulation.status = PlayerStatus.new(status)
    return simulation
end

local NO_PROPS = {}

local function draw(record, world, simulation, art)
    local before_meshes, before_images = #record.meshes, #record.images
    Diorama.draw(world, simulation, 800, 600, NO_PROPS, nil, nil, nil, art, nil, presentation())
    local meshes, images = {}, {}
    for index = before_meshes + 1, #record.meshes do meshes[#meshes + 1] = record.meshes[index] end
    for index = before_images + 1, #record.images do images[#images + 1] = record.images[index] end
    return meshes, images
end

local function assert_dark_reaches_both_surfaces(rom, palette, atlas_cleared, atlas_darkened)
    local world, art = world_fixture()
    local simulation = Simulation.new({ x = 0, y = 0, z = 0 }, world)
    simulation.poses = assert(PlayerAssets.decode_pose_set(rom))
    player_with(simulation, 0)
    assert(simulation.status.flags == 0, "the status owner starts with no bits")

    local record = { meshes = {}, images = {} }
    local previous_love = love
    love = stub_love(record)
    local clear_meshes, clear_images = draw(record, world, simulation, art)
    local billboard_clear = clear_meshes[#clear_meshes]
    assert(not billboard_clear.textured and clear_meshes[1].textured and #clear_images == 1,
        "the first frame of a flat cell must upload the terrain-art tops and their atlas, then the billboard")
    player_with(simulation, PlayerStatus.DARK)
    assert(simulation.status.flags == PlayerStatus.DARK, "the status owner must hold the Dark bit")
    local dark_meshes, dark_images = draw(record, world, simulation, art)
    assert(#dark_meshes == 1 and not dark_meshes[1].textured,
        "Dark must replace only the billboard mesh")
    assert(#dark_images == 1, "Dark must swap the tops to a new atlas image rather than re-encoding")
    local billboard_dark = dark_meshes[1]
    love = previous_love
    Diorama.release()

    -- The billboard: the same opaque pixels, the decoded OBP1 $bf colours.
    local clear_colors, dark_colors = vertex_colors(billboard_clear), vertex_colors(billboard_dark)
    assert(#clear_colors > 0 and #clear_colors == #dark_colors,
        "Dark must repaint the billboard without changing which pixels are opaque")
    local base, object_dark = StatusPalette.base_colors(), StatusPalette.object_colors(palette, true)
    local function only_from(colors, allowed, label)
        for _, color in ipairs(colors) do
            local found = false
            for _, candidate in ipairs(allowed) do
                if same(color, candidate) then
                    found = true
                    break
                end
            end
            assert(found, label)
        end
    end
    only_from(clear_colors, { base[2], base[3], base[4] },
        "a clear billboard must use only the ramp's opaque source colours")
    only_from(dark_colors, { object_dark[2], object_dark[3], object_dark[4] },
        "the Dark billboard must use only the decoded OBP1 $bf colours")
    local changed = 0
    for index, color in ipairs(dark_colors) do
        if not same(color, clear_colors[index]) then changed = changed + 1 end
    end
    assert(changed == #dark_colors,
        "every opaque billboard pixel must change when the decoded register is applied")

    -- The tops atlas: the same source indices, the decoded BGP $3f colours, at full alpha.
    local atlas_clear, atlas_dark = clear_images[1], dark_images[1]
    for pixel, expected in ipairs(atlas_cleared) do
        if expected then
            assert(same(atlas_clear.pixels[pixel], expected),
                "the clear tops upload must be the base terrain-art atlas, pixel for pixel")
            assert(same(atlas_dark.pixels[pixel], atlas_darkened[pixel]),
                "the Dark tops upload must be the decoded BGP $3f terrain-art atlas, pixel for pixel")
            assert(not same(atlas_dark.pixels[pixel], atlas_clear.pixels[pixel]),
                "every terrain-art pixel must change when the decoded register is applied")
        else
            assert(atlas_clear.pixels[pixel] == nil, "an unused atlas slot uploads no pixel")
        end
    end
end

-- ---------------------------------------------------- 5. the Moogle pose family

local function assert_moogle_pose_family(rom)
    local pose_set = assert(PlayerAssets.decode_pose_set(rom))
    local world = { cells = {}, support_caps = {}, support_sides = {},
        project_position = function(_, source) return source end }
    local simulation = Simulation.new({ x = 0, y = 0, z = 0 }, world)
    simulation.poses = pose_set
    for index, facing in ipairs(DIRECTIONS) do
        for _, walking in ipairs({ false, true }) do
            simulation.facing, simulation.walking = facing, walking
            player_with(simulation, 0)
            local normal = assert(PlayerRender.pose(pose_set, simulation),
                "a clear status must resolve a normal pose")
            player_with(simulation, PlayerStatus.MOOGLE)
            local moogle = assert(PlayerRender.pose(pose_set, simulation),
                "Moogle must resolve a pose of its own")
            assert(moogle ~= normal, "Moogle must select a different pose than the normal entry")
            assert(moogle.animation == normal.animation + PlayerAssets.MOOGLE_ANIMATION_OFFSET
                and moogle.moogle == true and normal.moogle == false,
                "the Moogle pose must be the normal pose plus bank01 $4976's $c0 form offset")
            for tile = 1, 4 do
                assert(moogle.source_tiles[tile] >= PlayerAssets.MOOGLE_TILE_FIRST
                    and moogle.source_tiles[tile] <= PlayerAssets.MOOGLE_TILE_LAST,
                    "the Moogle pose must draw source gfxMoogle tiles $9c-$b3")
                assert(normal.source_tiles[tile] < PlayerAssets.MOOGLE_TILE_FIRST
                    or normal.source_tiles[tile] > PlayerAssets.MOOGLE_TILE_LAST,
                    "the normal pose must not reuse a gfxMoogle tile")
            end
            assert(PlayerRender.pose_index(simulation) == index + (walking and 4 or 0) + 8,
                "the resolved Moogle pose must be the one its set index names")
            assert(PlayerRender.dark_active(simulation) == false,
                "Moogle must not stand in for the Dark palette register")
        end
    end
end

function Selftest.run()
    local rom = read_rom()
    local palette = assert_decoded_registers(rom)
    assert_sprite_vertex_colours(palette)
    local atlas_cleared, atlas_darkened = assert_atlas_colours(palette)
    assert_dark_reaches_both_surfaces(rom, palette, atlas_cleared, atlas_darkened)
    assert_moogle_pose_family(rom)
    return true
end


return Selftest
