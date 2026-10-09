-- The diorama presentation's testable math: the camera basis, the tilt-shift radius curve, the
-- contact shadow fan, metatile kinds and the colour scheme's per-tile ramp selection from the shipped
-- data/palettes/colour.txt and data/diorama/metatiles.
local ColourScheme = require("love.render.colour_scheme")
local ContactShadow = require("love.render.contact_shadow")
local MetatileKinds = require("love.world.metatile_kinds")
local Palette = require("love.render.palette")
local Projection = require("love.render.projection")
local TiltShift = require("love.render.tilt_shift")

local Selftest = {}

local EPSILON = 1e-9

local function dot(first, second)
    return first[1] * second[1] + first[2] * second[2] + first[3] * second[3]
end

local function assert_projection()
    local right, up, forward = Projection.RIGHT, Projection.UP, Projection.FORWARD
    for _, axis in ipairs({ right, up, forward }) do
        assert(math.abs(dot(axis, axis) - 1) < EPSILON, "camera basis axes must be unit length")
    end
    assert(math.abs(dot(right, up)) < EPSILON and math.abs(dot(right, forward)) < EPSILON
        and math.abs(dot(up, forward)) < EPSILON, "camera basis must be orthogonal")
    assert(right[2] == 0 and right[3] == 0, "screen x must follow world x alone, as FFA's view does")
    local pitch = math.deg(math.asin(-forward[2]))
    assert(math.abs(pitch - Projection.PITCH_DEGREES) < 1e-6, "the camera looks down at the authored pitch")

    local camera = { x = 4, y = 1, z = 6 }
    local projection = Projection.new(camera, 1500, 1000, 20)
    local x, y = projection:screen(camera)
    assert(math.abs(x - 750) < 1e-6 and math.abs(y - 1000 * Projection.CENTRE_HEIGHT) < 1e-6,
        "the camera point sits at the frame's centre column and CENTRE_HEIGHT row")
    local _, north_y = projection:screen({ x = 4, y = 1, z = 5 })
    local _, raised_y = projection:screen({ x = 4, y = 2, z = 6 })
    assert(north_y < y and raised_y < y, "north and up both move a point up the screen")
    assert(projection:depth({ x = 4, y = 1, z = 7 }) < projection:depth(camera)
        and projection:depth({ x = 4, y = 2, z = 6 }) < projection:depth(camera),
        "south and up are both nearer the camera")
    assert(math.abs(projection.scale - 100) < 1e-6, "the frame shows VIEW_WIDTH by VIEW_HEIGHT world units")
end

local function assert_tilt_shift()
    local height, focus = 720, 360
    assert(TiltShift.radius(focus, focus, height) == 0, "the focus row is sharp")
    local band_edge = focus + TiltShift.BAND * height
    assert(TiltShift.radius(band_edge, focus, height) == 0, "the whole band around the focus is sharp")
    local full = focus + (TiltShift.BAND + TiltShift.RAMP) * height
    assert(math.abs(TiltShift.radius(full, focus, height) - TiltShift.MAX_RADIUS) < EPSILON,
        "the blur reaches its full radius at the end of the ramp")
    assert(math.abs(TiltShift.radius(height * 2, focus, height) - TiltShift.MAX_RADIUS) < EPSILON,
        "the blur never exceeds its full radius")
    local previous = 0
    for row = focus, height do
        local radius = TiltShift.radius(row, focus, height)
        assert(radius >= previous, "the blur grows monotonically away from the focus")
        assert(math.abs(radius - TiltShift.radius(2 * focus - row, focus, height)) < EPSILON,
            "the blur is symmetric about the focus row")
        previous = radius
    end
    assert(math.abs(TiltShift.radius(1440, 720, 1440) - 2 * TiltShift.MAX_RADIUS) < EPSILON,
        "the full radius scales with the frame height")
end

local function assert_contact_shadow()
    local colour = { 0.1, 0.2, 0.3, 1 }
    local vertices = ContactShadow.vertices(colour)
    assert(#vertices == 3 * ContactShadow.SEGMENTS, "one fan triangle per segment")
    for index, vertex in ipairs(vertices) do
        assert(vertex[2] == 0 and vertex[4] == colour[1] and vertex[5] == colour[2] and vertex[6] == colour[3],
            "the shadow lies flat and keeps the given ramp colour")
        if index % 3 == 1 then
            assert(vertex[1] == 0 and vertex[3] == 0 and vertex[7] == ContactShadow.OPACITY,
                "each triangle starts at the opaque centre")
        else
            local ellipse = (vertex[1] / ContactShadow.RADIUS_X) ^ 2 + (vertex[3] / ContactShadow.RADIUS_Z) ^ 2
            assert(vertex[7] == 0 and math.abs(ellipse - 1) < 1e-9, "the rim is clear and on the oval")
        end
    end
end

local function read(path)
    local file = assert(io.open(path, "rb"))
    local text = file:read("*a")
    file:close()
    return text
end

local FILESYSTEM = {
    read = function(_, path) return read(path) end,
    list = function(_, path)
        local items, pipe = {}, assert(io.popen("ls " .. path))
        for line in pipe:lines() do items[#items + 1] = line end
        pipe:close()
        return items
    end,
}

local function shipped_kinds()
    return MetatileKinds.load(FILESYSTEM, function(name) return { name = name } end)
end

local function assert_metatile_kinds()
    local of = MetatileKinds.of_attributes
    assert(of(0x0030) == "ground" and of(0x0530) == "ground", "land bits make ground whatever the attack class")
    assert(of(0x07c0) == "water", "map $00's water word is water")
    assert(of(0x0700) == "low", "both mode bits without land or water make a low obstacle")
    assert(of(0x0100) == "solid" and of(0x0000) == "solid", "everything else is solid")
    assert(not pcall(of, nil), "a metatile without an attribute word has no kind")
    local kinds = shipped_kinds()
    assert(kinds:role(0x00, 0x37, 0x0000) == "model" and kinds:model(0x00, 0x37).voxels.name == "conifer"
        and kinds:role(0x0e, 0x37, 0x0030) == "upright" and kinds:role(0x0e, 0x1c, 0x0000) == "model",
        "$37 is map $00's conifer but Topple's door; Topple's tree is $1c")
    assert(kinds:role(0x00, 0x0b, 0x0030) == "hanging" and kinds:role(0x00, 0x51, 0x0000) == "upright"
        and kinds:role(0x00, 0x41, 0x0000) == "fill" and kinds:role(0x0e, 0x0f, 0x0000) == "picture",
        "the vine hangs, the cliff face stands up, the shelf fills, a sign stays where FFA drew it")
    assert(kinds:role(0x03, 0x00, 0x0030) == "fill" and kinds:role(0x03, 0x01, 0x0000) == "picture",
        "a map without a file takes its kinds from the attribute words")
    assert(not pcall(MetatileKinds.parse, "door $37\n", "bad"), "an unknown kind is refused")
    assert(not pcall(MetatileKinds.parse, "tree $37\n", "bad"), "a tree without a model is refused")
    assert(not pcall(MetatileKinds.parse, "roof $60\nsign $60\n", "bad"), "a metatile named twice is refused")
end

local function assert_colour_scheme()
    local scheme = ColourScheme.parse(read(ColourScheme.PATH), ColourScheme.PATH, shipped_kinds())
    local named = scheme.palettes
    assert(scheme:metatile_ramp(0x00, 0x05, 0x0030) == named.meadow, "overworld ground is meadow")
    assert(scheme:metatile_ramp(0x00, 0x06, 0x07c0) == named.lake, "overworld water is lake")
    assert(scheme:metatile_ramp(0x00, 0x07, 0x0700) == named.tilled, "a low obstacle is tilled")
    assert(scheme:metatile_ramp(0x00, 0x08, 0x0000) == named.stone, "overworld solid is stone")
    assert(scheme:metatile_ramp(0x0e, 0x05, 0x0030) == named.village, "Topple overrides ground with village")
    assert(scheme:metatile_ramp(0x0e, 0x60, 0x0000) == named.clay, "Topple's named roof metatile is clay")
    assert(scheme:metatile_ramp(0x0e, 0x1c, 0x0000) == named.pine, "Topple's $1c gate tree is pine")
    assert(scheme:metatile_ramp(0x00, 0x37, 0x0000) == named.pine, "the overworld's conifer is pine")
    assert(scheme:metatile_ramp(0x0e, 0x0f, 0x0000) == named.clay, "Topple's shop sign is clay")
    assert(scheme:metatile_ramp(0x0e, 0x08, 0x0000) == named.stone, "an unnamed kind falls back to map *")
    assert(scheme:metatile_ramp(0x0d, 0x08, 0x0000) == named.cavern, "cave walls are cavern")
    assert(scheme:metatile_ramp(0x03, 0x08, 0x0030) == named.hearth, "interior floors are hearth")
    assert(scheme:kind_ramp(0x00, "base") == named.walnut, "the diorama base is walnut")
    assert(scheme:sprite_ramp("player") == named.hero and scheme:sprite_ramp("npc") == named.folk
        and scheme:sprite_ramp("projectile") == named.spark, "each sprite class has its palette")
    assert(scheme:hud_ramp() == named.parchment, "the HUD is parchment")
    for name, ramp in pairs(named) do
        assert(#ramp == 4, name .. " maps exactly FFA's four shades")
    end

    local gb = ColourScheme.GAME_BOY
    assert(gb:metatile_ramp(0x0e, 0x60, 0x0000) == Palette.GB_RAMP and gb:kind_ramp(0x00, "base") == Palette.GB_RAMP
        and gb:sprite_ramp("player") == Palette.GB_RAMP and gb:hud_ramp() == Palette.GB_RAMP,
        "Game Boy mode resolves every surface to the one GB ramp")

    local minimal = "palette a #000000 #111111 #222222 #333333\nmap * ground=a\n"
        .. "sprite player a\nsprite npc a\nsprite projectile a\nhud a\nbase a\n"
    local none = MetatileKinds.NONE
    assert(pcall(ColourScheme.parse, minimal, "minimal", none), "a complete minimal scheme parses")
    assert(not pcall(ColourScheme.parse, minimal .. "map 00 water=missing\n", "dangling", none),
        "a reference to an undefined palette is refused")
    assert(not pcall(ColourScheme.parse, minimal:gsub("#333333", "#33"), "short", none), "a malformed colour is refused")
    assert(not pcall(ColourScheme.parse, minimal:gsub("hud a\n", ""), "no hud", none),
        "a scheme without a HUD palette is refused")
end

function Selftest.run()
    assert_projection()
    assert_tilt_shift()
    assert_contact_shadow()
    assert_metatile_kinds()
    assert_colour_scheme()
    return true
end

return Selftest
