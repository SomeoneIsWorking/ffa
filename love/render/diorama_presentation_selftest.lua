-- The diorama presentation's testable math: the camera basis, the tilt-shift radius curve, the
-- contact shadow fan and the colour scheme's per-class ramp selection from the shipped
-- data/palettes/colour.txt.
local ColourScheme = require("love.render.colour_scheme")
local ContactShadow = require("love.render.contact_shadow")
local Palette = require("love.render.palette")
local Diorama = require("love.render.diorama")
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

local function assert_colour_scheme()
    local scheme = ColourScheme.parse(read(ColourScheme.PATH), ColourScheme.PATH)
    local named = scheme.palettes
    assert(scheme:class_ramp(0x00, "grass") == named.meadow, "overworld grass is meadow")
    assert(scheme:class_ramp(0x00, "water") == named.lake, "overworld water is lake")
    assert(scheme:class_ramp(0x00, "rock") == named.stone and scheme:class_ramp(0x00, "rock-face") == named.stone,
        "an upright class without its own palette takes its class's")
    assert(scheme:class_ramp(0x0e, "path") == named.village, "Topple overrides paths with village")
    assert(scheme:class_ramp(0x0e, "house") == named.clay and scheme:class_ramp(0x0e, "house-face") == named.timber,
        "roofs are clay and house fronts timber")
    assert(scheme:class_ramp(0x0e, "tree") == named.pine, "trees are pine")
    assert(scheme:class_ramp(0x0d, "rock") == named.cavern, "cave walls are cavern")
    assert(scheme:class_ramp(0x03, "floor") == named.hearth, "interior floors are hearth")
    assert(scheme:class_ramp(0x00, nil) == named.meadow, "a picture no cell shows takes the unseen palette")
    assert(not pcall(scheme.class_ramp, scheme, 0x00, "treacle"), "a class without a palette is refused")
    assert(scheme:base_ramp() == named.walnut, "the diorama base is walnut")
    assert(scheme:sprite_ramp("player") == named.hero and scheme:sprite_ramp("npc") == named.folk
        and scheme:sprite_ramp("projectile") == named.spark, "each sprite class has its palette")
    assert(scheme:hud_ramp() == named.parchment, "the HUD is parchment")
    for name, ramp in pairs(named) do
        assert(#ramp == 4, name .. " maps exactly FFA's four shades")
    end

    local gb = ColourScheme.GAME_BOY
    assert(gb:class_ramp(0x0e, "house") == Palette.GB_RAMP and gb:base_ramp() == Palette.GB_RAMP
        and gb:sprite_ramp("player") == Palette.GB_RAMP and gb:hud_ramp() == Palette.GB_RAMP,
        "Game Boy mode resolves every surface to the one GB ramp")

    local minimal = "palette a #000000 #111111 #222222 #333333\nmap * grass=a unseen=a\n"
        .. "sprite player a\nsprite npc a\nsprite projectile a\nhud a\nbase a\n"
    for class in pairs(ColourScheme.SPRITE_CLASSES) do
        if not minimal:find("sprite " .. class, 1, true) then minimal = minimal .. "sprite " .. class .. " a\n" end
    end
    assert(pcall(ColourScheme.parse, minimal, "minimal"), "a complete minimal scheme parses")
    assert(not pcall(ColourScheme.parse, minimal .. "map 00 water=missing\n", "dangling"),
        "a reference to an undefined palette is refused")
    assert(not pcall(ColourScheme.parse, minimal:gsub("#333333", "#33"), "short"), "a malformed colour is refused")
    assert(not pcall(ColourScheme.parse, minimal:gsub("hud a\n", ""), "no hud"),
        "a scheme without a HUD palette is refused")
    assert(not pcall(ColourScheme.parse, minimal:gsub(" unseen=a", ""), "no unseen"),
        "a scheme without an unseen palette is refused")
end

-- A step into the next room slides the frame to it; a stair to another map or a room further off cuts.
local function assert_slide()
    local function room(x, z, map) return { indoors = true, map = map or 2, x0 = x * 10, x1 = x * 10 + 10, z0 = z * 8, z1 = z * 8 + 8 } end
    local first, east, far = room(0, 0), room(1, 0), room(3, 0)
    local focus, leaving = Diorama.sliding_focus(first, nil, 10)
    assert(focus.x == 5 and not leaving, "the first room shows at once")
    focus, leaving = Diorama.sliding_focus(east, nil, 11)
    assert(focus.x == 5 and leaving == first, "the slide starts at the room just left")
    focus, leaving = Diorama.sliding_focus(east, nil, 11.2)
    assert(focus.x > 5 and focus.x < 15 and leaving == first, "the slide is on its way")
    focus, leaving = Diorama.sliding_focus(east, nil, 11.5)
    assert(focus.x == 15 and not leaving, "the slide ends at the new room")
    focus, leaving = Diorama.sliding_focus(far, nil, 12)
    assert(focus.x == 35 and not leaving, "a room that is no neighbour shows at once")
    focus, leaving = Diorama.sliding_focus(room(2, 0, 3), nil, 13)
    assert(focus.x == 25 and not leaving, "another map's room shows at once")
    Diorama.release()
end

function Selftest.run()
    assert_slide()
    assert_projection()
    assert_tilt_shift()
    assert_contact_shadow()
    assert_colour_scheme()
    return true
end

return Selftest
