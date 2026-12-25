-- A save brings back how the player stood: names, song, the tiles under the feet, the companion the script flags name,
-- the mount and the boat on its water, through the shipping App and the save's own text.
local Activation = require("love.app.room_story_activation_selftest")
local App = require("love.app")
local Follower = require("love.app.follower")
local Inventory = require("love.game.inventory")
local MapArt = require("love.assets.map_art")
local RoomFlow = require("love.app.room_flow")
local RoomTileMutation = require("love.game.room_tile_mutation")
local SaveCodec = require("love.game.save_codec")
local SaveResume = require("love.app.save_resume")
local SessionLifecycle = require("love.app.session_lifecycle")
local SessionSnapshot = require("love.game.session_snapshot")

local Selftest = {}

local function saved(app)
    local captured = SessionSnapshot.capture(app, SaveResume.capture(app))
    assert(captured.ok, captured.error)
    local encoded = SaveCodec.encode(captured.snapshot, 1)
    assert(encoded.ok, encoded.error)
    local decoded = SaveCodec.decode(encoded.bytes)
    assert(decoded.ok, decoded.error)
    return decoded.snapshot, encoded.bytes
end

local function load_save(app, snapshot)
    local restored = SessionLifecycle.restore_save(app, snapshot)
    assert(restored.ok, restored.error)
    Activation.finish_story(app)
end

local function flags(set)
    local bytes = {}
    for index = 1, 16 do bytes[index] = set[index - 1] or 0 end
    return { script_flags = bytes }
end

local function assert_companions()
    local cases = { { {}, nil }, { { [0x0A] = 0x40 }, 1 }, { { [0x0A] = 0x21 }, 2 }, { { [0x0A] = 0x01 }, 7 },
        { { [0x0A] = 0x80 }, nil }, { { [0x0B] = 0x80 }, 9 }, { { [0x0B] = 0x80, [0x04] = 0x40 }, 8 } }
    for _, case in ipairs(cases) do assert(SaveResume.companion(flags(case[1])) == case[2], "02:73B2's order") end
end

-- An open metatile other than the one there.
local function other_open_tile(app, current)
    for metatile, word in ipairs(app.map_collision.metatile_attributes) do
        if metatile - 1 ~= current and RoomTileMutation.open_land(word) and word < 0x4000 then return metatile - 1 end
    end
end

local function assert_standing(app)
    local room, cell = app.room_session.active_room, SaveResume.cells_under(app)[1]
    local function under() return MapArt.room(app.room_art_runtime:current(), room.x, room.z)[cell.y * 10 + cell.x + 1] end
    local drawn = under()
    local dug = assert(other_open_tile(app, drawn))
    assert(RoomTileMutation.apply(app.room_art_runtime, app.map_collision.metatile_attributes, app.world, room,
        { tile = dug, x = cell.x, y = cell.y }).ok)
    app.message_controller:set_names("DUKE", "ELL")
    assert(app.audio_session:music_request(5).ok)
    assert(app.progression:set_script_flag(0x51, true).ok)
    assert(app.audio_session:play_jingle(0x1C).ok, "a jingle is not the place's song")
    local snapshot, bytes = saved(app)
    assert(snapshot.resume.music == 5 and snapshot.resume.tiles[1] == dug)
    app.message_controller:set_names(nil, nil)
    assert(app.audio_session:music_request(9).ok)
    load_save(app, snapshot)
    local names, follower = app.message_controller.names, Follower.current(app)
    assert(names.hero == "DUKE" and names.heroine == "ELL")
    assert(under() == dug and dug ~= drawn, "the dug tile stays dug under the player")
    assert(follower and follower.actor_id == 1 and follower.runtime_slot == 0
        and follower.position.x == app.simulation.position.x, "the companion stands with the player")
    -- A save of before says nothing of all this and still loads.
    local old = bytes:gsub("hero.*$", "")
    old = SaveCodec.decode(old .. "checksum=" .. string.format("%08x", SaveCodec.hash(old)) .. "\n")
    assert(old.ok and old.snapshot.resume == nil, old.error)
    load_save(app, old.snapshot)
    assert(app.message_controller.names.hero == nil and under() == drawn and Follower.current(app))
end

local function water_place(app)
    for z = 1, app.map_collision.height * 8 - 1 do
        for x = 1, app.map_collision.width * 10 - 1 do
            local at = { x = x, z = z }
            at.y = app.simulation.water:ground_at(at)
            if at.y and not app.world:ground_at(at) and x % 10 > 1 and x % 10 < 9 and z % 8 > 1 then return at end
        end
    end
end

local function assert_mounted(app)
    app.simulation.form = "chocobo"
    load_save(app, (saved(app)))
    assert(app.simulation.form == "chocobo" and app.simulation.speed == 2 and Follower.current(app).out_of_view,
        "the companion is out of sight under its rider")
    app.simulation.form = "chocoboat"
    app.simulation.position = assert(water_place(app), "map $00 has water")
    assert(RoomFlow.activate(app, true).ok)
    Activation.finish_story(app)
    local afloat = saved(app)
    app.simulation.form = "normal"
    load_save(app, afloat)
    assert(app.simulation.form == "chocoboat" and app.world:ground_at(app.simulation.position) == nil
        and app.simulation.water:ground_at(app.simulation.position), "the boat is back on its water")
    app:update(App.FIXED_STEP_SECONDS)
    afloat.resume.form = "normal"
    assert(not SessionSnapshot.restore(app, afloat).ok, "nobody stands on water")
end

-- A ride in the minecart goes on, and a hero on foot loads on foot from within one.
local function assert_riding(app)
    local simulation = app.simulation
    local afoot = saved(app)
    simulation.script_pose = "minecart"
    local riding = saved(app)
    assert(riding.resume.form == "minecart", "the save knows the ride")
    simulation.script_pose = nil
    load_save(app, riding)
    assert(simulation.script_pose == "minecart" and simulation.form == "normal" and simulation.speed == 1, "the ride goes on")
    load_save(app, afoot)
    assert(simulation.script_pose == nil and simulation.form == "normal")
end

-- The hero fights with the gear of the save, not with what a new game starts with.
local function assert_armed(app)
    local inventory, combat = app.inventory, app.player_combat
    local AXE, IRON = 2, 18
    assert(inventory:give_equipment(AXE).ok and inventory:give_equipment(IRON).ok)
    assert(inventory:equip_equipment(AXE) and inventory:equip_equipment(IRON))
    local CURE, BONE_KEY, held = 9, 0x20, 0
    assert(inventory:give_item(BONE_KEY).added)
    for _ = 1, 3 do assert(inventory:give_item(CURE).added) end
    assert(inventory:equip_item(CURE))
    local function amount() return inventory.item_amounts[inventory:_find_masked(inventory.item_slots, CURE)] end
    held = amount()
    local snapshot = saved(app)
    assert(inventory:equip_equipment(1) and inventory:equip_equipment(17))
    combat.weapon_id, combat.armor_id = 1, 17
    inventory:remove_item(BONE_KEY)
    assert(inventory:consume_equipped_item().ok and amount() < held)
    load_save(app, snapshot)
    assert(inventory:contains_item(BONE_KEY), "the story's things are in the save")
    assert(inventory.equipped_item_id % 0x80 == CURE and amount() == held, "the item in hand comes back with another amount")
    assert(inventory.equipped_weapon_id == AXE and combat.weapon_id == AXE, "a loaded hero swings another weapon")
    assert(inventory.equipped_armor_id == IRON and combat.armor_id == IRON, "a loaded hero wears other armour")
    -- A save with FFA's twelve places for gear loads with the rest empty (plan 0195).
    local _, now = saved(app)
    local old = now:gsub("checksum=.*$", ""):gsub("(inventory_equipment=)([%d,]+)", function(key, list)
        local kept = {}
        for id in list:gmatch("%d+") do if #kept < Inventory.GUEST_EQUIPMENT_CAPACITY then kept[#kept + 1] = id end end
        return key .. table.concat(kept, ",")
    end)
    local decoded = SaveCodec.decode(old .. "checksum=" .. string.format("%08x", SaveCodec.hash(old)) .. "\n")
    assert(decoded.ok and #decoded.snapshot.inventory.equipment_slots == Inventory.EQUIPMENT_CAPACITY, decoded.error)
    load_save(app, decoded.snapshot)
    assert(inventory.equipped_weapon_id == AXE)
end

function Selftest.run(filesystem, rom)
    assert_companions()
    local app = Activation.unharmed(Activation.new_session(filesystem, rom))
    Activation.finish_story(app)
    assert_armed(app)
    assert_standing(app)
    assert_riding(app)
    assert_mounted(app)
    print("save resume: names, song, the two tiles underfoot, the flags' companion, the minecart, the mount, the boat and the gear come back")
    return true
end

return Selftest
