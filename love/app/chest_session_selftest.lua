local ChestSession = require("love.app.chest_session")
local Collision = require("love.game.room_object_collision")
local Conversion = require("love.game.death_chest_conversion")
local Inventory = require("love.game.inventory")
local Message = require("love.game.message_controller")
local Progression = require("love.game.progression")
local Lifecycle = require("love.game.room_npc_lifecycle")
local Runner = require("love.game.npc_chest_script_runner")
local ScriptEvents = require("love.game.script_events")
local Simulation = require("love.game.simulation")
local Touch = require("love.game.player_script_touch")

local Selftest = {}

local function chest_assets()
    local actors = {}
    for actor_id = 0x0C, 0x0F do
        local flags = actor_id == 0x0F and 0xA9 or 0x87
        actors[actor_id] = {
            definition = { actor_id = actor_id, collision_byte = flags,
                record_bytes = string.char(flags, 0) .. string.rep("\0", 22) },
            stats = { speed = 4, record_bytes = string.char(4, 8) .. string.rep("\0", 12) },
            pose = { tiles = { "pose" } },
        }
    end
    return { actors = actors }
end

function Selftest.run()
    local ordered = Collision.first_overlap(4, { x = 0, y = 0, z = 0 }, {
        { object_id = 9, position = { x = 0.5, y = 0, z = 0.5 } },
        { object_id = 7, position = { x = 0.25, y = 0, z = 0.25 } },
    })
    assert(ordered.ok and ordered.object_id == 7)
    assert(not Collision.first_overlap(4, { x = 0, y = 0, z = 0 }, {
        { object_id = 7, position = { x = 1, y = 0, z = 0 } },
    }).overlaps)
    assert(Collision.first_overlap(4, { x = 0, y = 0, z = 0 }, {
        { object_id = 7, position = { x = 0.9999, y = 0, z = 0 } },
    }).overlaps)
    assert(not Collision.first_overlap(4, { x = 0, y = 0, z = 0 }, {
        { object_id = 7, position = { x = 0, y = 0, z = 0 }, active = false },
    }).overlaps)
    assert(not Collision.first_overlap(4, { x = 0, y = 0, z = 0 }, {
        { object_id = 7, position = { x = 0, y = 0, z = 0 } },
        { object_id = 7, position = { x = 0, y = 0, z = 0 } },
    }).ok)
    local snapped = Collision.snap_position_to_nearest_tile_8px({ x = 4, y = 252 })
    assert(snapped.ok and snapped.position.x == 8 and snapped.position.y == 0)
    local east = Touch.resolve({ x = 26, y = 16 }, { x = 18, y = 18 }, 8)
    assert(east.ok and east.target_source.x == 16 and east.player_source.x == 32
        and east.player_direction == 4 and east.contact_direction == 1)
    local north = Touch.resolve({ x = 16, y = 2 }, { x = 18, y = 18 }, 8)
    assert(north.ok and north.player_source.y == 0 and north.player_direction == 8)
    local same = Touch.resolve({ x = 16, y = 16 }, { x = 16, y = 16 }, 2)
    assert(same.ok and same.contact_direction == 2 and same.player_source.x == 0)
    assert(not Touch.resolve({ x = -1, y = 0 }, { x = 0, y = 0 }, 1).ok)

    local world = {
        room_position = function() return { x = 0, z = 0 } end,
        source_pixel_position = function(_, position)
            return { x = math.floor(position.x * 16 + 0.5),
                y = math.floor(position.z * 16 + 0.5) }
        end,
        floor_at = function() return 0 end,
        floor_for_step = function() return 0 end,
    }
    local source = { kind = "source_npc", object_id = 8, actor_id = 0x11, active = true,
        collision_flags = 0x90, position = { x = 1, y = 0, z = 1 } }
    local blocker = { kind = "source_npc", object_id = 7, actor_id = 0x12, active = true,
        collision_flags = 0x90, position = { x = 1, y = 0, z = 1 } }
    local rolls, cursor = { 0, 0, 0, 0 }, 0
    local random = { next_byte = function()
        cursor = cursor + 1
        return rolls[cursor]
    end }
    local lifecycle = assert(Lifecycle.new({ blocker, source }, chest_assets(), random, world))
    source.active = false
    local selection = Conversion.resolve(true, 0x11, { 0x11, 0x12, 0x14 }, 0x438,
        { x = 1, y = 0, z = 1 })
    assert(lifecycle:commit_death(8, selection).ok and cursor == 2)
    local progression = assert(Progression.new())
    local inventory = assert(Inventory.new({ [9] = { default_amount = 1, multi_use = false } },
        { [1] = {} }, { [1] = {} }))
    local decoded = { programs = { [0x438] = { instructions = {
        { op = "give_item", operand = 0 },
        { op = "change_into_empty_chest" },
        { op = "message", bytes = string.char(0x10, 0xBA, 0x12, 0x11) },
        { op = "end" },
    } } } }
    local runner = Runner.new(decoded, ScriptEvents.new(progression, inventory), random)
    assert(runner.error == "")
    local player = Simulation.new({ x = 1, y = 0, z = 1 }, world)
    local message = Message.new()
    local session = assert(ChestSession.new(lifecycle, world, player, message, runner))
    assert(session:try_touch().ok and not runner:is_active())
    blocker.position.x = 3
    blocker.position.z = 3
    local touched = session:try_touch()
    assert(touched.ok and touched.touched and touched.object_id == 8 and runner:is_active()
        and player.position.x == 1 and player.position.z == 2 and player.facing == "east")
    assert(session:tick(0).blocks_gameplay and inventory.item_slots[1] == 9)
    assert(session:tick(0).blocks_gameplay and lifecycle.chests[1].actor_id == 0x0F
        and cursor == 4 and session.active_object_id == 8)
    assert(session:tick(0).blocks_gameplay and message:is_active())
    local ticks, acknowledgements = 0, 0
    while runner:is_active() and ticks < 128 do
        local held = message.phase == Message.WAITING and 16 or 0
        local result = session:tick(held)
        assert(result.ok and result.blocks_gameplay)
        if held ~= 0 then acknowledgements = acknowledgements + 1 end
        ticks = ticks + 1
    end
    assert(ticks < 128 and acknowledgements > 0 and not message:is_active()
        and runner.state == Runner.COMPLETED and session.active_object_id == nil
        and #lifecycle.chests == 1 and lifecycle.chests[1].open_script_index == nil)
    assert(not session:try_touch().touched and not session:tick(0).blocks_gameplay)
    return true
end

return Selftest
