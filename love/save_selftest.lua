package.path = "./?.lua;./?/init.lua;" .. package.path

local PlayerStatus = require("love.game.player_status")
local Progression = require("love.game.progression")
local Inventory = require("love.game.inventory")
local SaveCodec = require("love.game.save_codec")
local SaveStore = require("love.game.save_store")
local SaveController = require("love.game.save_controller")
local SessionSnapshot = require("love.game.session_snapshot")
local NativeMenu = require("love.game.native_menu")
local Input = require("love.input")
local App = require("love.app")
local PlayerVitals = require("love.game.player_vitals")
local PlayerMana = require("love.game.player_mana")
local PlayerStats = require("love.game.player_stats")
local WillCharge = require("love.game.will_charge")
local PlayerEffects = require("love.game.player_effects")
local PlayerCombat = require("love.game.player_combat")
local ModalLadder = require("love.app.modal_ladder")

local progression = assert(Progression.new(3, 42, 120))
assert(progression:set_script_flag(7).ok and progression:get_script_flag(7).set)
local inventory = assert(Inventory.new({ [9] = { multi_use = true, default_amount = 2 } }, { [1] = {} }, {
    [1] = { power = 4, category_flags = Inventory.CATEGORY_WEAPON },
    [17] = { power = 2, category_flags = Inventory.CATEGORY_ARMOR },
    [28] = { power = 0, category_flags = Inventory.CATEGORY_SHIELD },
    [39] = { power = 2, category_flags = Inventory.CATEGORY_HELM },
}))
assert(inventory:give_item(9).added and inventory:give_magic(1).added
    and inventory:give_equipment(1).added and inventory:equip_weapon(1)
    and inventory:equip_magic(1) and inventory:equip_item(9))
assert(inventory:install_equipped_loadout({ weapon_id = 1, helm_id = 39, armor_id = 17, shield_id = 28 }).ok)

local status = PlayerStatus.new()
assert(status:inflict(PlayerStatus.POISON + PlayerStatus.DARK).ok)
for _ = 1, 7 do
    assert(status:tick(19, 19, 0).ok)
end
local snapshot = {
    version = SaveCodec.VERSION, map = 0x00,
    position = { x = 16, y = 0, z = 16 }, facing = "south",
    player_vitals = { current_hp = 13, max_hp = 19 }, player_mana = { current_mana = 4, max_mana = 6 },
    player_stats = { stamina = 2, power = 2, wisdom = 2, will = 2 }, will = { charge = 1, subpoint = 0 },
    status = status:snapshot(), random = { state0 = 4, state1 = 9 },
    progression = progression:snapshot(), inventory = inventory:snapshot(),
}
local encoded = SaveCodec.encode(snapshot, 3)
assert(encoded.ok and #encoded.bytes < SaveCodec.MAX_BYTES)
-- FFA's payload carries only the wStatusEffect flag byte, so a load re-primes each active status to
-- its full duration rather than restoring the seven ticks this fixture had already spent. The
-- decoded value is therefore the full 480, not the 473 the live snapshot held.
local decoded = SaveCodec.decode(encoded.bytes)
assert(decoded.ok and decoded.generation == 3 and decoded.snapshot.map == 0x00 and decoded.snapshot.position.x == 16
    and decoded.snapshot.status.duration_remaining[PlayerStatus.POISON] == 480)
-- wWillCharge, wWillChargeSubPoint and the RNG pair are outside the payload, so a decoded save
-- carries none of them; Inventory:restore recomputes the derived equipment powers.
assert(decoded.snapshot.will == nil and decoded.snapshot.random == nil
    and decoded.snapshot.inventory.equipment_powers == nil)
local tampered = encoded.bytes:gsub("player_vitals=13,19", "player_vitals=12,19", 1)
assert(not SaveCodec.decode(tampered).ok)
assert(not SaveCodec.encode(snapshot, 0).ok)
assert(not SaveCodec.decode("FFA_LOVE_SAVE_V1\n").ok)

local files = {}
local filesystem = {
    create_directory = function() return true end,
    exists = function(_, path) return files[path] ~= nil end,
    read = function(_, path) return files[path] end,
    write = function(_, path, bytes) files[path] = bytes; return true end,
}
local store = SaveStore.new(filesystem)
local saved = store:save(1, snapshot)
assert(saved.ok and saved.generation == 1)
local saved_again = store:save(1, snapshot)
assert(saved_again.ok and saved_again.generation == 2 and saved_again.path ~= saved.path)
local loaded = store:load(1)
assert(loaded.ok and loaded.generation == 2)
local summary = store:inspect(2)
assert(summary.ok and not summary.available and summary.state == "empty")
files[saved_again.path] = files[saved_again.path]:gsub("checksum=[0-9a-f]+", "checksum=00000000", 1)
loaded = store:load(1)
assert(loaded.ok and loaded.generation == 1)

local current = snapshot
local controller = SaveController.new(store,
    function() return { ok = true, snapshot = current } end,
    function(next_snapshot) current = next_snapshot; return { ok = true } end)
assert(controller:execute("save", 2).ok)
current = { version = SaveCodec.VERSION, map = 0x00, position = { x = 32, y = 0, z = 16 }, facing = "east",
    player_vitals = { current_hp = 2, max_hp = 19 }, player_mana = { current_mana = 4, max_mana = 6 },
    player_stats = { stamina = 2, power = 2, wisdom = 2, will = 2 }, will = { charge = 1, subpoint = 0 },
    status = PlayerStatus.new():snapshot(), random = { state0 = 0, state1 = 0 },
    progression = progression:snapshot(), inventory = inventory:snapshot() }
assert(controller:execute("load", 2).ok and current.position.x == 16)
assert(not controller:execute("delete", 1).ok)
current = { version = SaveCodec.VERSION, map = 0x00, position = { x = 32, y = 0, z = 16 }, facing = "east",
    player_vitals = { current_hp = 2, max_hp = 19 }, player_mana = { current_mana = 4, max_mana = 6 },
    player_stats = { stamina = 2, power = 2, wisdom = 2, will = 2 }, will = { charge = 1, subpoint = 0 },
    status = PlayerStatus.new():snapshot(), random = { state0 = 0, state1 = 0 },
    progression = progression:snapshot(), inventory = inventory:snapshot() }
local refused_controller = SaveController.new(store,
    function() return { ok = true, snapshot = current } end,
    function(next_snapshot)
        if next_snapshot.position.x == 16 then
            return { ok = false, error = "fixture restore refusal" }
        end
        current = next_snapshot
        return { ok = true }
    end)
local refused = refused_controller:execute("load", 2)
assert(not refused.ok and current.position.x == 32)

-- 02:4DC1-4DF4: a weapon put on leaves the worn one in its slot.
do
    local bag = assert(Inventory.new({ [9] = {} }, { [1] = {} }, {
        [1] = { power = 4, category_flags = Inventory.CATEGORY_WEAPON, name = "Broad" },
        [4] = { power = 10, category_flags = Inventory.CATEGORY_WEAPON, name = "Chain" } }))
    bag.equipped_weapon_id = 1
    assert(bag:give_equipment(4).ok and bag:equip_equipment(4) and bag.equipped_weapon_id == 4
        and bag.equipment_slots[1] == 1 and bag.equipment_powers[1] == 4 and not bag:contains_equipment(4))
    local bag_menu = NativeMenu.new(bag)
    bag_menu.open, bag_menu.page = true, NativeMenu.EQUIPMENT
    local rows = bag_menu:view({}, {}, bag.equipment_definitions).options
    assert(#rows == 2 and rows[1].label:find("Chain", 1, true) and rows[1].label:find("in use", 1, true)
        and rows[2].label:find("Broad", 1, true) and not rows[2].label:find("in use", 1, true))
    assert(bag:equip_equipment(1) and bag.equipped_weapon_id == 1 and bag:contains_equipment(4))
end

local menu_combat = assert(PlayerCombat.from_equipment(inventory.equipment_definitions))
local menu = NativeMenu.new(inventory, function()
    return PlayerCombat.refresh_from_inventory(menu_combat, inventory,
        { stamina = 2, power = 2, wisdom = 2, will = 2 })
end)
assert(menu:handle(Input.MENU).kind == "opened")
assert(menu:is_open())
assert(menu:handle(Input.A).selected and inventory.equipped_item_id % Inventory.MULTI_USE_MASK == 9)
menu:handle(Input.RIGHT)
assert(menu:handle(Input.A).selected and inventory.equipped_magic_id == 1)
menu:handle(Input.RIGHT)
assert(menu:handle(Input.A).selected and menu_combat.weapon_id == 1)
menu:handle(Input.RIGHT)
menu:handle(Input.DOWN)
local action = menu:handle(Input.A)
assert(action.kind == "changed" and not action.selected)
action = menu:handle(Input.A)
assert(action.kind == "execute" and action.operation == "save" and action.slot == 2)
assert(menu:handle(Input.B).kind == "closed" and not menu:is_open())

local restored_status = PlayerStatus.new()
local fixture_world = { ground_at = function(_, position) return position.y == 0 and 0 or nil end }
local app = {
    simulation = {
        position = { x = 1, y = 0, z = 1 }, facing = "east", walking = true, navigation = fixture_world,
    },
    world_map = 0x00,
    world_maps = { entry = function(_, map) return map == 0x00 and { world = fixture_world } or nil end },
    player_status = restored_status, player_vitals = assert(PlayerVitals.new(19, 19)),
    player_mana = assert(PlayerMana.new(6, 6)), player_stats = assert(PlayerStats.new()),
    will_charge = WillCharge.new(1, 0), random_state = { state0 = 0, state1 = 0 },
    progression = assert(Progression.new()), inventory = assert(Inventory.new({ [9] = { multi_use = true,
        default_amount = 2 } }, { [1] = {} }, { [1] = { power = 4, category_flags = Inventory.CATEGORY_WEAPON },
        [17] = { power = 2, category_flags = Inventory.CATEGORY_ARMOR }, [28] = { power = 0,
            category_flags = Inventory.CATEGORY_SHIELD }, [39] = { power = 2, category_flags = Inventory.CATEGORY_HELM } })),
    attack_runtime = { timeline = {}, destroy_all = function(self) self.timeline = nil end }, projectile_runtime = {
        clear = function(self) self.cleared = true end,
    }, status_infliction = { reset = function(self) self.reset_called = true end },
    attack = { NORMAL = 0, state = 2, dispatch_requested = true },
}
app.player_effects = PlayerEffects.new(app.inventory, app.inventory.item_definitions, app.inventory.spell_definitions,
    app.player_vitals, app.player_mana, app.player_status, app.random_state, app.will_charge, app.player_stats,
    function() return { ok = true } end)
assert(app.inventory:install_equipped_loadout({ weapon_id = 1, helm_id = 39, armor_id = 17, shield_id = 28 }).ok)
local captured = SessionSnapshot.capture(app)
assert(captured.ok and captured.snapshot.position.x == 16 and captured.snapshot.map == 0x00)
captured.snapshot.map = 0x0E
local unauthored = SessionSnapshot.restore(app, captured.snapshot)
assert(not unauthored.ok and unauthored.error:find("map $0e has no authored world", 1, true))
captured.snapshot.map = 0x00
app.simulation.position = { x = 2, y = 0, z = 2 }
assert(SessionSnapshot.restore(app, captured.snapshot).ok)
assert(app.simulation.position.x == 1 and app.simulation.position.z == 1
    and app.attack_runtime.timeline == nil and app.projectile_runtime.cleared
    and app.status_infliction.reset_called and app.attack.state == 0)
assert(not SessionSnapshot.restore(app, {
    version = SaveCodec.VERSION, map = 0x00, position = { x = 99999, y = 0, z = 0 }, facing = "east",
    player_vitals = { current_hp = 1, max_hp = 19 }, player_mana = { current_mana = 6, max_mana = 6 },
    player_stats = { stamina = 2, power = 2, wisdom = 2, will = 2 }, will = { charge = 1, subpoint = 0 },
    status = PlayerStatus.new():snapshot(), random = { state0 = 0, state1 = 0 },
    progression = progression:snapshot(), inventory = inventory:snapshot(),
}).ok)

local host = App.new({ read = function() return "" end, exists = function() return false end,
    list = function() return {} end }, {})
host.status_infliction = { is_active = function() return false end }
host.attack_runtime = { is_active = function() return false end }
host.save_controller = { execute = function(_, operation, slot)
    return { ok = true, operation = operation, slot = slot }
end }
assert(ModalLadder.advance_player_menu(host, { newly_pressed_buttons = Input.MENU }))
ModalLadder.advance_player_menu(host, { newly_pressed_buttons = Input.RIGHT })
ModalLadder.advance_player_menu(host, { newly_pressed_buttons = Input.RIGHT })
ModalLadder.advance_player_menu(host, { newly_pressed_buttons = Input.RIGHT })
local host_action = ModalLadder.advance_player_menu(host, { newly_pressed_buttons = Input.A })
assert(host_action and host.player_menu.message == "Press Z again to save slot 1")
host_action = ModalLadder.advance_player_menu(host, { newly_pressed_buttons = Input.A })
assert(host_action and host.player_menu.message == "Saved slot 1")

print("LÖVE save selftest: versioned codec, redundant slots, rollback seam, and menu passed")
