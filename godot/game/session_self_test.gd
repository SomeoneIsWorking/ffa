extends SceneTree

const InputFrame = preload("res://godot/game/input_frame.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const EnemyContactDamage = preload("res://godot/game/enemy_contact_damage.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const NpcBehavior = preload("res://godot/game/npc_behavior.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")
const SaveController = preload("res://godot/game/native_save_controller.gd")
const PlayerState = preload("res://godot/game/player_state.gd")

const MENU_SAVE_TEST_PATH := "user://ffa-native-session-menu-selftest-%d.save"

var _failures: Array[String] = []
var _checks: int = 0

func _init() -> void:
	call_deferred("_run_real_session")

func _run_real_session() -> void:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	_check(session._player != null, "real-ROM session initializes its native player")
	_check(session._sword_streams.size() == 16,
		"session prepares every directional attack stream during initialization")
	_check(not session.get_property_list().any(func(property: Dictionary) -> bool:
		return String(property.name) == "_rom"),
		"session has no source-ROM storage after cached initialization")
	_check(session._player_vitals != null and session._player_vitals.current_hp == 19 and
		session._player_vitals.max_hp == 19, "session installs explicit native player vitals")
	_check(session._player_mana != null and session._player_mana.current_mana == 6 and
		session._player_mana.max_mana == 6, "session installs explicit native player mana")
	_check(session._player_defense == 6, "session derives canonical player DP from Stamina, helm, and armor")
	_check(session._player_elemental_resistances == 0,
		"session derives the Bronze armor's empty elemental-resistance mask")
	_check(session._weapon_inputs.ok and session._weapon_inputs.attack_power == 6,
		"session resolves the configured Broad Sword AP during initialization")
	_check(session._weapon_inputs.shield_elements == 0x81,
		"session projects the equipped Bronze Shield's decoded block mask")
	_check(session._inventory != null and session._item_definitions.size() == 57 and
		session._spell_definitions.size() == 8 and session._equipment_definitions.size() == 46 and
		session._inventory.item_slots.count(0) == Inventory.ITEM_CAPACITY and
		session._inventory.magic_slots.count(0) == Inventory.MAGIC_CAPACITY and
		session._inventory.equipment_slots.count(0) == Inventory.EQUIPMENT_CAPACITY and
		session._inventory.equipped_weapon_id == 1 and session._inventory.equipped_helm_id == 39 and
		session._inventory.equipped_armor_id == 17 and session._inventory.equipped_shield_id == 28 and
		session._inventory.equipped_magic_id == 0 and session._inventory.equipped_item_id == 0,
		"session starts with FFA's empty carried inventories and canonical equipped loadout")
	_check(session._inventory.give_equipment(19).added,
		"production equipment fixture adds the decoded Silver armor")
	session._menu.page = session._menu.Page.EQUIPMENT
	var armor_selection: Dictionary = session._menu._select_current(session._menu.current_entries())
	_check(armor_selection.selected and session._inventory.equipped_armor_id == 19 and
		session._player_defense == 14 and session._player_elemental_resistances == 0x70,
		"production equipment selection refreshes DP and FFA's armor-only resistance mask")
	var resistance_rng := Vector2i(session._random_state.state0, session._random_state.state1)
	session._apply_enemy_projectile_damage({"power": 12, "element": 0x10, "status_effect": 0,
		"position": session._player.position + Vector3.FORWARD,
		"direction": Dispatcher.DIRECTION_SOUTH})
	_check(session._last_projectile_damage.element_resisted and
		session._last_projectile_damage.effective_power == 9,
		"production projectile damage consumes the refreshed Silver armor resistance")
	session._player_vitals.set_current_hp(session._player_vitals.max_hp)
	session._player_damage_timer = 0
	session._random_state.state0 = resistance_rng.x
	session._random_state.state1 = resistance_rng.y
	_check(session._inventory.install_equipped_loadout({"weapon_id": 1, "helm_id": 39,
		"armor_id": 17, "shield_id": 28}).ok and session._refresh_player_combat_totals().ok and
		session._player_defense == 6 and session._player_elemental_resistances == 0,
		"production combat projection returns to the canonical loadout without stale cache state")
	session._menu.page = session._menu.Page.ITEMS
	_check(session._player_stats == {"stamina": 2, "power": 2, "wisdom": 2, "will": 2} and
		session._progression.level == 1 and session._progression.experience == 0 and
		session._progression.money == 50,
		"session installs all four canonical stats and new-game progression")
	var level_tick_before: int = session._player.tick_count
	var xp_reward: Dictionary = session.apply_native_script_event({"op": "give_xp", "amount": 16})
	session._fixed_tick(0)
	_check(xp_reward.ok and session._level_up.active and session._progression.level == 2 and
		session.level_up_overlay.visible,
		"production fixed tick presents the ROM-thresholded level-up modal")
	session._fixed_tick(InputFrame.A)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	_check(not session._level_up.active and session._player.tick_count == level_tick_before and
		session._player_stats == {"stamina": 3, "power": 4, "wisdom": 2, "will": 3} and
		session._progression.level == 2 and session._level_up.next_experience() == 44 and
		session._player_vitals.current_hp == 19 and session._player_vitals.max_hp == 19 and
		session._player_mana.current_mana == 6 and session._player_mana.max_mana == 6 and
		session._player_defense == 7 and session._weapon_inputs.attack_power == 8,
		"production Power growth commits stats, indexed next XP, gauges, AP, and DP while paused")
	_check(session._random_state != null and session._random_state.is_valid() and
		session._random_state.state0 == 12 and session._random_state.state1 == 0,
		"session advances the explicit zero-pair new-game seed through twelve NPC spawn rolls")
	var event_flag: Dictionary = session.apply_native_script_event({"op": "set_flag", "index": 5})
	var event_condition: Dictionary = session.apply_native_script_event(
		{"op": "if_flags", "conditions": [0x85]})
	var event_item: Dictionary = session.apply_native_script_event(
		{"op": "give_item", "table_index": 0})
	_check(event_flag.ok and event_condition.ok and event_condition.matched and event_item.ok and
		event_item.added and (event_item.stored_id & 0x7F) == 9 and
		(event_item.stored_id & Inventory.MULTI_USE_MASK) != 0 and
		session._inventory.item_slots[0] == event_item.stored_id,
		"production session applies native FFA flag conditions and table-indexed item effects")
	_check(session._inventory.equip_item(9),
		"production item-effect fixture selects the Cure granted through the shipping event boundary")
	var authored_event: Dictionary = session.start_native_authored_event("session_fixture", [
		{"kind": "effect", "command": {"op": "set_flag", "index": 7}},
		{"kind": "wait", "ticks": 1},
	])
	_check(authored_event.ok and session._event_runner.is_running(),
		"production session starts an authored semantic event through its runner owner")
	session._fixed_tick(0)
	_check(session._event_runner.is_running() and session._progression.get_script_flag(7).set,
		"production session advances an authored event without running ROM code")
	session._fixed_tick(0)
	session._fixed_tick(0)
	_check(session.native_authored_event_state().state == "completed",
		"production session completes an authored event after its bounded wait")
	var tick_before_menu: int = session._player.tick_count
	var position_before_menu: Vector3 = session._player.position
	session._fixed_tick(InputFrame.MENU)
	_check(session._menu.open and session._player.tick_count == tick_before_menu and
		session._player.position == position_before_menu,
		"production menu opens without advancing native world state")
	session._fixed_tick(0)
	_check(session._menu.open and session._player.tick_count == tick_before_menu,
		"production menu pauses native simulation while open")
	session._fixed_tick(InputFrame.B)
	_check(not session._menu.open and session._player.tick_count == tick_before_menu,
		"production menu closes without advancing native world state")
	_check(session._player_vitals.set_current_hp(1), "item integration fixture can set bounded HP")
	if session._player != null:
		session._fixed_tick(InputFrame.ITEM)
		_check(session._last_item_use.ok and session._last_item_use.item_id == 9 and
			session._last_item_use.restored == 16 and session._last_item_use.remaining == 1 and
			session._last_item_use.mana_restored == 0 and
			session._player_vitals.current_hp == 17,
			"production item input consumes a Cure-family charge and restores native HP")
	_check(session._random_state != null and session._random_state.is_valid() and
		session._will_charge.charge == 1, "session retains valid native charge and RNG state")
	var rabite_stats: Dictionary = session._npc_stats_by_index[
		int(session._rabite_definition.stat_table_index)]
	_check(rabite_stats.ok and rabite_stats.stat_index == 0x11 and
		session._targets[0].physical_defense == 1, "session installs the FFA Rabite stat inputs")
	_check(session._npc_roster.actors.size() == 6 and session._targets.size() == 6 and
		session._targets[0].object_id == 7 and session._targets[2].object_id == 9 and
		session._npc_roster.records[3].entry.kind == "goblin" and
		session._npc_roster.records[4].entry.kind == "jellyfish" and
		session._npc_roster.records[5].entry.kind == "swampman" and
		session._npc_roster.markers.size() == 6,
		"session instantiates the checked-in roster through both high-action families")
	var jellyfish_actor: RefCounted = session._npc_roster.actors[4]
	var swampman_actor: RefCounted = session._npc_roster.actors[5]
	var jellyfish_record: Dictionary = session._npc_roster.records[4]
	var swampman_record: Dictionary = session._npc_roster.records[5]
	_check(jellyfish_record.definition.behavior_bytes ==
		PackedByteArray([0x12, 0x12, 0x0B, 0x0B]) and
		swampman_record.definition.behavior_bytes == PackedByteArray([0x16, 0x16, 0x16, 0x16]) and
		jellyfish_actor.target_state.movement_speed == 9 and
		swampman_actor.target_state.movement_speed == 10,
		"default representative actors retain their source selectors and stat-row speeds")
	var player_source: Vector2i = session.world.source_pixel_position(session._player.position)
	var jellyfish_source: Vector2i = session.world.source_pixel_position(jellyfish_actor.position)
	var swampman_source: Vector2i = session.world.source_pixel_position(swampman_actor.position)
	var jellyfish_behavior := NpcBehavior.tick({
		"delay_ticks": 1, "movement_speed": jellyfish_actor.target_state.movement_speed,
		"current_behavior": 0, "random_byte": 0, "selector_path_ready": true,
		"npc_x": jellyfish_source.x, "npc_y": jellyfish_source.y,
		"player_x": player_source.x, "player_y": player_source.y,
		"player_hp": session._player_vitals.current_hp,
		"npc_hp": jellyfish_actor.target_state.current_hp,
	}, jellyfish_record.definition.behavior_bytes, session._npc_behavior_table)
	var swampman_behavior := NpcBehavior.tick({
		"delay_ticks": 1, "movement_speed": swampman_actor.target_state.movement_speed,
		"current_behavior": 0, "random_byte": 0, "selector_path_ready": true,
		"npc_x": swampman_source.x, "npc_y": swampman_source.y,
		"player_x": player_source.x, "player_y": player_source.y,
		"player_hp": session._player_vitals.current_hp,
		"npc_hp": swampman_actor.target_state.current_hp,
	}, swampman_record.definition.behavior_bytes, session._npc_behavior_table)
	_check(jellyfish_source == Vector2i(80, 88) and jellyfish_behavior.ok and
		jellyfish_behavior.behavior_index == 0x12 and jellyfish_behavior.candidate_action == 0x90 and
		swampman_source == Vector2i(80, 80) and swampman_behavior.ok and
		swampman_behavior.behavior_index == 0x16 and swampman_behavior.candidate_action == 0xB0,
		"actual authored placements reach both high-family rows through the production selector")
	jellyfish_actor.current_behavior = 1
	jellyfish_actor.current_action = 0x90
	jellyfish_actor.action_phase = 0
	swampman_actor.current_behavior = 1
	swampman_actor.current_action = 0xB0
	swampman_actor.action_phase = 0
	_check(jellyfish_actor.target_state.set_behavior_delay(1) and
		swampman_actor.target_state.set_behavior_delay(1),
		"representative high-action integration fixture starts both ready ticks")
	session._fixed_tick(0)
	_check(jellyfish_actor.last_result.action.action == 0x90 and
		jellyfish_actor.last_result.collision_preflight.allowed and
		jellyfish_actor.last_result.collision_preflight.room_origin == Vector2i(90, 48) and
		jellyfish_actor.action_phase == 1 and jellyfish_actor.runtime_collision_flags == 0x90,
		"default Jellyfish enters the cadenced lifecycle through its authored room")
	_check(swampman_actor.last_result.action.action == 0xB0 and
		swampman_actor.last_result.collision_preflight.allowed and
		swampman_actor.last_result.collision_preflight.room_origin == Vector2i(110, 48) and
		swampman_actor.action_phase == 1 and swampman_actor.runtime_collision_flags == 0x90,
		"default Swampman enters the melee lifecycle through its authored room")
	var authored_jellyfish_source: Vector2i = session.world.source_pixel_position(jellyfish_actor.position)
	jellyfish_actor.coordinate_high_bits_toggled = true
	var toggled_presentation: Dictionary = jellyfish_actor.sync_presentation_source(
		authored_jellyfish_source)
	var topology_wrapped_source: Vector2i = session.world.source_pixel_position(
		jellyfish_actor.presentation_position)
	jellyfish_actor.current_behavior = 1
	jellyfish_actor.current_action = 0x90
	jellyfish_actor.action_phase = 1
	_check(jellyfish_actor.target_state.set_behavior_delay(1),
		"local-coordinate regression fixture starts one ready continuation tick")
	session._fixed_tick(0)
	var expected_runtime_source := Vector2i((authored_jellyfish_source.x + 0x80) & 0xFF,
		(authored_jellyfish_source.y + 0x80) & 0xFF)
	_check(toggled_presentation.ok and toggled_presentation.source_pixels == expected_runtime_source and
		topology_wrapped_source != expected_runtime_source and
		jellyfish_actor._npc_source == expected_runtime_source,
		"roster rebuilds toggled runtime bytes from gameplay position after a visual room crossing")
	var blocked_floor: Variant = session._floor_query.call(Vector3(79.0, 3.0, 43.5), Vector3(79.0, 3.0, 43.5))
	var open_floor: Variant = session._floor_query.call(Vector3(77.0, 3.0, 44.5), Vector3(77.0, 3.0, 44.5))
	_check(blocked_floor == null and open_floor == 3.0,
		"production session feeds authored voxel prop occupancy into the native floor query")
	_check(session._target_state != null and session._target_state.current_hp == 3 and
		session._target_state.behavior_delay >= 1 and session._target_state.behavior_delay <= 8 and
		session._target_state.damage_timer == 0,
		"session installs the randomized behavior delay with a separate zero damage timer")
	_check(session._npc_actor != null and session._npc_actor.target_state == session._target_state,
		"session composes the target state through the native NPC actor owner")
	_check(session._player != null and session._player.position == Vector3(77.0, 3.0, 44.5),
		"session starts from the hand-authored native spawn")
	_check(session._active_attack == null, "session begins without an active attack")
	_check(session._projectile_definition.ok and session._projectile_definition.projectile_type == 0 and
		session._projectile_definition.collision_flags == 0x62,
		"session decodes the Rabite's FFA enemy-cardinal projectile during initialization")
	var native_snapshot: Dictionary = session.native_snapshot()
	var encoded_snapshot: Dictionary = SaveStore.encode(native_snapshot)
	var decoded_snapshot: Dictionary = SaveStore.decode(encoded_snapshot.bytes)
	_check(not native_snapshot.has("random") and not native_snapshot.has("will") and
		not native_snapshot.has("main_game_state") and not native_snapshot.has("player_defense"),
		"native save schema excludes transient fields and derived combat projections")
	session._player_vitals.set_current_hp(1)
	session._progression.set_money(7)
	session._player_stats.wisdom = 9
	session._will_charge.charge = 12
	session._will_charge.subpoint = 34
	_check(session._player_effects.stat_buff.apply(
		session._player_stats, 0x0F, 0, session._will_charge.charge).applied,
		"load reconstruction fixture starts a transient stat buff")
	var load_mute: Dictionary = session._player_effects.npc_status_effects.apply(
		0x40, 0x80, 0x80, session._will_charge.charge, session._npc_roster.target_states())
	_check(load_mute.ok and load_mute.affected == 6,
		"load reconstruction fixture starts the global Mute transaction")
	session._random_state.state0 = 0
	session._random_state.state1 = 0
	var previous_actor: RefCounted = session._npc_actor
	var authored_actor_position: Vector3 = session._npc_roster.records[0].entry.position
	session._npc_actor.position += Vector3(1.0, 0.0, 1.0)
	session._npc_actor.active = false
	var projectile_spawn: Dictionary = session._projectile_roster.spawn(
		authored_actor_position, Dispatcher.DIRECTION_EAST, 7, 0)
	var restored_snapshot: Dictionary = session._restore_native_snapshot(decoded_snapshot.payload)
	_check(restored_snapshot.ok and session._player_vitals.current_hp == int(native_snapshot.vitals.current_hp) and
		session._progression.money == int(native_snapshot.progression.money) and
		session._player_stats.wisdom == int(native_snapshot.player_stats.wisdom) and
		session._will_charge.charge == 1 and session._will_charge.subpoint == 34 and
		not session._player_effects.stat_buff.active and
		session._player_effects.npc_status_effects.mute_remaining_ticks == 0 and
		session._player.position == Vector3(77.0, 3.0, 44.5),
		"production session restores durable state, resets Will charge, and retains the live subpoint")
	_check(projectile_spawn.ok and session._npc_actor != previous_actor and session._npc_actor.active and
		session._npc_actor.position == authored_actor_position and
		session._projectile_roster.projectiles.is_empty() and session._random_state.state0 == 12 and
		session._random_state.state1 == 0,
		"production load reconstructs room actors/projectiles through twelve current-RNG spawn rolls")
	var unsupported_location: Dictionary = native_snapshot.duplicate(true)
	unsupported_location.player.position = [999.0, 3.0, 999.0]
	_check(not session._restore_native_snapshot(unsupported_location).ok,
		"production session rejects a location outside the hand-authored world")
	_cleanup_menu_saves()
	session._save_controller = SaveController.new(Callable(session, "native_snapshot"),
		Callable(session, "_restore_native_snapshot"), MENU_SAVE_TEST_PATH,
		Callable(session, "_restore_native_rollback_snapshot"))
	var menu_save_tick: int = session._player.tick_count
	session._fixed_tick(InputFrame.MENU)
	for _page in 3:
		session._fixed_tick(0)
		session._fixed_tick(InputFrame.RIGHT)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	var saved_hp: int = session._player_vitals.current_hp
	session._player_vitals.set_current_hp(1)
	for _row in 2:
		session._fixed_tick(0)
		session._fixed_tick(InputFrame.DOWN)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	session._fixed_tick(0)
	session._fixed_tick(InputFrame.A)
	_check(session._menu.open and session._menu.message == "Loaded slot 1" and
		session._player_vitals.current_hp == saved_hp and session._player.tick_count == menu_save_tick,
		"production system menu confirms, saves, mutates, and loads slot 1 while simulation stays paused")
	session._fixed_tick(InputFrame.B)
	session._fixed_tick(InputFrame.B)
	_check(session._active_attack == null,
		"the held menu-close button is synchronized instead of leaking into gameplay as an attack")
	session._fixed_tick(0)
	_cleanup_menu_saves()
	if session._player != null:
		session._fixed_tick(InputFrame.A)
		_check(session._active_attack != null and session._active_attack.active,
			"new A input starts the production sword timeline")
		_check(session._last_hit_target == 7, "production session resolves the hand-authored Rabite first hit")
		_check(session._last_hit_damage >= 0 and session._targets[0].pending_damage ==
			(session._last_hit_damage | 0x8000) and
			session._target_state.pending_damage == (session._last_hit_damage | 0x8000),
			"production session queues the resolved FFA physical damage scalar with the FFA marker")
		_check(session._last_attack_charge == 1 and session._will_charge.charge == 0,
			"production weapon dispatch consumes the configured Will charge")
		_check(not session._last_attack_was_special,
			"non-full Will dispatch uses the normal sword stream family")
		while session._active_attack != null and session._active_attack.active:
			session._fixed_tick(0)
		session._will_charge.charge = session._will_charge.MAX_CHARGE
		session._fixed_tick(InputFrame.A)
		_check(session._last_attack_was_special and session._last_attack_charge == session._will_charge.MAX_CHARGE and
			session._will_charge.charge == 0,
			"full Will dispatch consumes the gauge and selects the special sword stream family")
		var ticks_until_damage := 0
		while session._target_state.pending_damage != 0 and ticks_until_damage < 16:
			session._fixed_tick(0)
			ticks_until_damage += 1
		_check(ticks_until_damage < 16 and session._target_state.current_hp == 0 and
			session._target_state.pending_damage == 0 and not session._targets[0].active and
			not session.rabite_marker.visible and session._progression.experience == 17 and
			session._progression.money == 52 and session._npc_roster.last_death_reward.xp_gained == 1 and
			session._npc_roster.last_death_reward.gold_gained == 2 and
			session._npc_roster.death_dispatch_counts.get(7, 0) == 1,
			"production death transition hides the actor and applies its decoded XP and gold once")
		for _tick in 64:
			session._fixed_tick(0)
		_check(session._npc_roster.death_dispatch_counts.get(7, 0) == 1,
			"inactive Rabite ticks cannot dispatch that runtime object's death reward a second time")
	_check(session._active_attack == null or not session._active_attack.active,
		"production sword timeline eventually completes")
	var shield_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(shield_game)
	await process_frame
	var shield_session: Node = shield_game.get_node("Session")
	var shield_attack := ActiveAttack.new()
	var shield_stream_index := ActiveAttack.normal_stream_index(0, false)
	_check(shield_attack.begin(shield_session._sword_attack_frame,
		shield_session._sword_streams[shield_stream_index], 0, shield_session._player.position),
		"shield integration fixture starts the decoded production sword stream")
	shield_session._active_attack = shield_attack
	shield_session._last_hit_target = -1
	shield_session._last_hit_damage = -1
	shield_session._last_random_byte = -1
	shield_session._targets[0]["position"] = shield_attack.current_source_position + \
		Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
	shield_session._targets[0]["direction"] = Dispatcher.DIRECTION_WEST
	shield_session._targets[0]["has_shield"] = true
	var shield_rng0: int = shield_session._random_state.state0
	var shield_rng1: int = shield_session._random_state.state1
	shield_session._resolve_active_attack_hit()
	_check(shield_session._last_hit_target == 7 and shield_session._last_hit_damage == 0 and
		shield_session._last_random_byte == -1 and shield_session._target_state.pending_damage == 0 and
		shield_session._random_state.state0 == shield_rng0 and shield_session._random_state.state1 == shield_rng1,
		"production directional shield clears pending damage and branches before native damage RNG")
	shield_game.queue_free()
	var spell_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(spell_game)
	await process_frame
	var spell_session: Node = spell_game.get_node("Session")
	_check(spell_session._inventory.give_magic(1).added and spell_session._inventory.equip_magic(1) and
		spell_session._player_mana.current_mana == 6,
		"production spell fixture grants and equips Cure through native inventory state")
	spell_session._player_vitals.set_current_hp(1)
	spell_session._fixed_tick(InputFrame.SPELL)
	_check(spell_session._last_spell_cast.ok and spell_session._last_spell_cast.spell_id == 1 and
		spell_session._last_spell_cast.mana_cost == 2 and
		spell_session._last_spell_cast.mana_remaining == 4 and
		spell_session._last_spell_cast.will_used == 1 and
		spell_session._player_vitals.current_hp > 1,
		"production spell input spends decoded mana/Will and restores native HP")
	spell_game.queue_free()
	var status_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(status_game)
	await process_frame
	var status_session: Node = status_game.get_node("Session")
	status_session._npc_actor.blocked_on_opaque_action = true
	var moogle_seed := _find_status_seed(status_session._random_state, PlayerStatus.MOOGLE)
	_check(moogle_seed.x >= 0 and moogle_seed.y >= 0,
		"real FFA random table exposes a positive Moogle infliction case")
	status_session._random_state.state0 = moogle_seed.x
	status_session._random_state.state1 = moogle_seed.y
	var moogle_hit: Dictionary = status_session._resolve_status_after_hit(PlayerStatus.MOOGLE, 1)
	status_session._update_presentation()
	_check(moogle_hit.ok and moogle_hit.inflicted == PlayerStatus.MOOGLE and
		status_session._player_status.has(PlayerStatus.MOOGLE) and
		status_session._weapon_inputs.base_dp == 6 and
		status_session._weapon_inputs.total_dp == 0 and status_session._player_defense == 0 and
		status_session.player_marker.current_animation == PlayerDecoder.animation_index(3, false, true),
		"production Moogle infliction exposes zero DP and selects the decoded Moogle pose")
	_check(status_session._inventory.give_equipment(19).added and
		status_session._inventory.install_equipped_loadout({"weapon_id": 1, "helm_id": 39,
			"armor_id": 19, "shield_id": 28}).ok and
		status_session._refresh_player_combat_totals().ok and
		status_session._weapon_inputs.base_dp == 14 and status_session._player_defense == 0,
		"equipment refresh updates Moogle's retained DP without exposing it")
	var moogle_snapshot: Dictionary = status_session.native_snapshot()
	_check(status_session._player_status.clear(PlayerStatus.MOOGLE).ok and
		status_session._refresh_player_combat_totals().ok and status_session._player_defense == 14,
		"Moogle restore fixture first exposes the updated equipment defense")
	var moogle_restore: Dictionary = status_session._restore_native_snapshot(moogle_snapshot)
	_check(moogle_restore.ok and status_session._player_status.has(PlayerStatus.MOOGLE) and
		status_session._weapon_inputs.base_dp == 14 and status_session._player_defense == 0,
		"production snapshot restore reconstructs Moogle's zero-defense projection")
	status_session._fixed_tick(InputFrame.A)
	_check(status_session._active_attack == null and
		not status_session._player.attack.last_dispatch_requested,
		"production Moogle status blocks the normal sword-action edge")
	status_session._fixed_tick(0)
	_check(status_session._inventory.give_item(17).added and status_session._inventory.equip_item(17),
		"production status fixture equips the decoded Moogle-curing potion")
	status_session._fixed_tick(InputFrame.ITEM)
	status_session._update_presentation()
	_check(status_session._last_item_use.ok and
		status_session._last_item_use.status_cleared == PlayerStatus.MOOGLE and
		not status_session._player_status.has(PlayerStatus.MOOGLE) and
		status_session._weapon_inputs.base_dp == 14 and status_session._player_defense == 14 and
		status_session.player_marker.current_animation == PlayerDecoder.animation_index(3, false),
		"production Moogle cure restores the latest equipment-derived DP and player pose")
	status_session._fixed_tick(0)
	_check(status_session._inventory.install_equipped_loadout({"weapon_id": 1, "helm_id": 39,
		"armor_id": 17, "shield_id": 28}).ok and
		status_session._refresh_player_combat_totals().ok and status_session._player_defense == 6,
		"status fixture restores the canonical loadout after the Moogle transaction")
	_check(status_session._player_status.inflict(PlayerStatus.MOOGLE).ok and
		status_session._refresh_player_combat_totals().ok and status_session._player_defense == 0,
		"production expiry fixture reinstalls Moogle through its authoritative owner")
	for _tick in PlayerStatus.STATUS_DURATION_FRAMES:
		status_session._tick_player_status()
	_check(not status_session._player_status.has(PlayerStatus.MOOGLE) and
		status_session._last_status_tick.expired == PlayerStatus.MOOGLE and
		status_session._weapon_inputs.base_dp == 6 and status_session._player_defense == 6,
		"natural Moogle expiry restores the current equipment-derived defense")
	var status_roll_state0: int = status_session._random_state.state0
	var status_roll_state1: int = status_session._random_state.state1
	var status_roll_sample: Dictionary = status_session._random_state.next_byte()
	var expected_status_roll: Dictionary = PlayerStatus.resolve_infliction(
		PlayerStatus.CLEARABLE_MASK, int(status_roll_sample.value))
	status_session._random_state.state0 = status_roll_state0
	status_session._random_state.state1 = status_roll_state1
	var resolved_status_roll: Dictionary = status_session._resolve_status_after_hit(
		PlayerStatus.CLEARABLE_MASK, 1)
	_check(resolved_status_roll.ok and resolved_status_roll.inflicted == expected_status_roll.inflicted,
		"production damage boundary applies the FFA second-roll status chance")
	_check(status_session._inventory.give_item(14).added and status_session._inventory.equip_item(14),
		"production session equips the decoded Pure status item")
	_check(status_session._player_status.apply(PlayerStatus.CLEARABLE_MASK | PlayerStatus.FUJI_ASK),
		"production status fixture installs all clearable flags and Fuji's ask")
	status_session._fixed_tick(InputFrame.ITEM)
	_check(status_session._last_item_use.ok and
		status_session._last_item_use.item_id == 14 and
		status_session._last_item_use.status_cleared == PlayerStatus.POISON and
		status_session._player_status.flags == (PlayerStatus.DARK | PlayerStatus.STONE |
			PlayerStatus.MOOGLE | PlayerStatus.FUJI_ASK),
		"production status-item input clears only the decoded Pure poison bit")
	status_session._fixed_tick(0)
	status_session._will_charge.charge = 7
	status_session._will_charge.subpoint = 23
	_check(status_session._inventory.give_item(0x32).added and
		status_session._inventory.equip_item(0x32), "production session equips the decoded Crystal item")
	status_session._fixed_tick(InputFrame.ITEM)
	_check(status_session._last_item_use.ok and status_session._last_item_use.item_id == 0x32 and
		status_session._last_item_use.will_filled and
		status_session._will_charge.charge == status_session._will_charge.MAX_CHARGE and
		status_session._will_charge.subpoint == 25,
		"production Crystal input fills Will to $40 after fixed-tick Will housekeeping")
	status_session._fixed_tick(0)
	_check(status_session._inventory.give_item(0x34).added and
		status_session._inventory.equip_item(0x34), "production session equips decoded Nectar")
	status_session._fixed_tick(InputFrame.ITEM)
	_check(status_session._last_item_use.ok and status_session._last_item_use.buff_applied and
		status_session._last_item_use.buff_remaining_ticks == 0x4D8 and
		status_session._player_stats.power == 17 and status_session._weapon_inputs.attack_power == 21,
		"production Nectar input applies the decoded Power nibble and full-Will timer")
	status_session._player_effects.stat_buff.remaining_ticks = 1
	status_session._fixed_tick(0)
	_check(status_session._player_stats.power == 2 and
		status_session._weapon_inputs.attack_power == 6 and
		not status_session._player_effects.stat_buff.active,
		"production fixed-tick expiry restores stats and their derived attack power")
	status_session._will_charge.charge = 7
	status_session._will_charge.subpoint = 0
	_check(status_session._inventory.give_item(0x13).added and
		status_session._inventory.equip_item(0x13), "production session equips decoded Silence")
	status_session._fixed_tick(InputFrame.ITEM)
	_check(status_session._last_item_use.ok and status_session._last_item_use.item_id == 0x13 and
		status_session._last_item_use.npc_status_affected == 6 and
		status_session._last_item_use.npc_status_remaining_ticks == 0xF0 and
		status_session._last_item_use.will_used == 7 and status_session._will_charge.charge == 0 and
		status_session._npc_roster.target_states().all(func(target: RefCounted) -> bool:
			return target.is_muted),
		"production Silence input applies Mute to all vulnerable authored NPCs and drains Will")
	status_session._fixed_tick(0)
	status_session._will_charge.charge = 5
	_check(status_session._inventory.give_magic(4).added and status_session._inventory.equip_magic(4),
		"production session equips the decoded Sleep spell")
	status_session._fixed_tick(InputFrame.SPELL)
	_check(status_session._last_spell_cast.ok and status_session._last_spell_cast.spell_id == 4 and
		status_session._last_spell_cast.npc_status_affected == 6 and
		status_session._last_spell_cast.npc_status_remaining_ticks == 0xD0 and
		status_session._last_spell_cast.will_used == 5 and status_session._will_charge.charge == 0 and
		status_session._npc_roster.target_states().all(func(target: RefCounted) -> bool:
			return target.is_sleeping),
		"production Sleep input spends mana, applies its independent timer, and drains Will")
	var sleep_ticks: int = status_session._player_effects.npc_status_effects.sleep_remaining_ticks
	status_session._fixed_tick(InputFrame.MENU)
	status_session._fixed_tick(0)
	_check(status_session._menu.open and
		status_session._player_effects.npc_status_effects.sleep_remaining_ticks == sleep_ticks,
		"production menu pauses global NPC status timers")
	status_session._fixed_tick(InputFrame.B)
	status_session._player_effects.npc_status_effects.mute_remaining_ticks = 1
	status_session._player_effects.npc_status_effects.sleep_remaining_ticks = 1
	status_session._fixed_tick(0)
	_check(status_session._player_effects.npc_status_effects.mute_remaining_ticks == 0 and
		status_session._player_effects.npc_status_effects.sleep_remaining_ticks == 0 and
		status_session._npc_roster.target_states().all(func(target: RefCounted) -> bool:
			return target.is_muted and target.is_sleeping),
		"normal gameplay expires both global gates while retaining the NPC runtime status bits")
	_check(status_session._inventory.give_magic(2).added and status_session._inventory.equip_magic(2),
		"production session equips the decoded Heal spell")
	_check(status_session._player_status.apply(PlayerStatus.CLEARABLE_MASK),
		"production Heal fixture reinstalls the clearable status flags")
	var heal_mana_before: int = status_session._player_mana.current_mana
	status_session._fixed_tick(InputFrame.SPELL)
	_check(status_session._last_spell_cast.ok and status_session._last_spell_cast.spell_id == 2,
		"production Heal dispatch resolves the decoded spell")
	_check(status_session._last_spell_cast.mana_cost > 0 and
		status_session._player_mana.current_mana == heal_mana_before -
			int(status_session._last_spell_cast.mana_cost),
		"production Heal input spends its decoded mana cost")
	_check(status_session._last_spell_cast.will_used == 0,
		"production Heal input preserves the Will charge")
	_check(status_session._last_spell_cast.status_cleared == PlayerStatus.CLEARABLE_MASK,
		"production Heal input reports the decoded clear mask")
	_check(status_session._player_status.flags == PlayerStatus.FUJI_ASK,
		"production Heal input clears native flags while preserving Fuji's ask")
	_check(status_session._player_status.clear(PlayerStatus.FUJI_ASK).ok and
		status_session._player_status.inflict(PlayerStatus.POISON).ok,
		"production status fixture can start the native poison timer")
	var poison_hp_before: int = status_session._player_vitals.current_hp
	status_session._fixed_tick(0)
	_check(status_session._last_status_tick.damage == 1 and
		status_session._player_vitals.current_hp == poison_hp_before - 1,
		"production fixed tick applies the native poison delta through player vitals")
	status_game.queue_free()
	var projectile_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(projectile_game)
	await process_frame
	var projectile_session: Node = projectile_game.get_node("Session")
	projectile_session._player.facing = PlayerState.Facing.SOUTH
	projectile_session._npc_actor.position = projectile_session._player.position + \
		Vector3(-8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
	projectile_session._npc_actor.direction = Dispatcher.DIRECTION_EAST
	projectile_session._npc_actor.current_behavior = 1
	projectile_session._npc_actor.current_action = 0x02
	_check(projectile_session._npc_actor.target_state.set_behavior_delay(1),
		"projectile integration fixture restores the NPC action timer")
	projectile_session._fixed_tick(0)
	_check(projectile_session._last_projectile_damage.damage > 0 and
		projectile_session._last_projectile_damage.status_effect == 0 and
		projectile_session._player_damage_timer == 0x3C and
		projectile_session._projectile_roster.projectiles.is_empty(),
		"native action $02 spawns, advances, and consumes the Rabite projectile on player hit")
	projectile_game.queue_free()

	var projectile_shield_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(projectile_shield_game)
	await process_frame
	var projectile_shield_session: Node = projectile_shield_game.get_node("Session")
	projectile_shield_session._player.facing = PlayerState.Facing.WEST
	var projectile_hp_before: int = projectile_shield_session._player_vitals.current_hp
	var projectile_rng_before := Vector2i(projectile_shield_session._random_state.state0,
		projectile_shield_session._random_state.state1)
	projectile_shield_session._apply_enemy_projectile_damage({"power": 10, "element": 0x01,
		"status_effect": 0, "position": projectile_shield_session._player.position + Vector3.LEFT,
		"direction": Dispatcher.DIRECTION_EAST})
	_check(projectile_shield_session._last_projectile_damage.shielded and
		projectile_shield_session._player_vitals.current_hp == projectile_hp_before and
		projectile_shield_session._random_state.state0 == projectile_rng_before.x and
		projectile_shield_session._random_state.state1 == projectile_rng_before.y,
		"production Bronze Shield consumes a frontal matching projectile before damage RNG")
	projectile_shield_game.queue_free()
	var contact_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(contact_game)
	await process_frame
	var contact_session: Node = contact_game.get_node("Session")
	contact_session._player.facing = PlayerState.Facing.EAST
	contact_session._player.position = contact_session._npc_actor.position + \
		Vector3(EnemyContactDamage.CONTACT_REACH, 0.0, 0.0)
	contact_session._fixed_tick(0)
	_check(contact_session._last_player_damage.damage > 0 and
		contact_session._player_vitals.current_hp < contact_session._player_vitals.max_hp and
		contact_session._player_damage_timer == 0x3C,
		"production session applies native FFA contact damage at the eight-pixel edge")
	var hp_after_contact: int = contact_session._player_vitals.current_hp
	contact_session._fixed_tick(0)
	_check(contact_session._player_vitals.current_hp == hp_after_contact and
		contact_session._player_damage_timer == 0x3B,
		"production session blocks repeated contact during the FFA damaged timer")
	_check(contact_session._player_vitals.set_current_hp(1), "contact fixture can set a bounded test HP")
	for _tick in 59:
		contact_session._player.position = contact_session._npc_actor.position + \
			Vector3(EnemyContactDamage.CONTACT_REACH, 0.0, 0.0)
		contact_session._fixed_tick(0)
		contact_session._player.position = contact_session._npc_actor.position + \
			Vector3(EnemyContactDamage.CONTACT_REACH, 0.0, 0.0)
		contact_session._fixed_tick(0)
	_check(contact_session._player_defeated and contact_session._player_vitals.is_defeated() and
		not contact_session.player_marker.visible,
		"production session enters native player defeat after contact damage reaches zero")
	contact_game.queue_free()
	var contact_shield_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(contact_shield_game)
	await process_frame
	var contact_shield_session: Node = contact_shield_game.get_node("Session")
	contact_shield_session._player.position = contact_shield_session._npc_actor.position + \
		Vector3(EnemyContactDamage.CONTACT_REACH, 0.0, 0.0)
	contact_shield_session._player.facing = PlayerState.Facing.WEST
	var contact_hp_before: int = contact_shield_session._player_vitals.current_hp
	var contact_rng_before := Vector2i(contact_shield_session._random_state.state0,
		contact_shield_session._random_state.state1)
	var shielded_actor: RefCounted = contact_shield_session._npc_actor
	var shielded_actor_before: Vector3 = shielded_actor.position
	contact_shield_session._apply_enemy_contact_damage(contact_shield_session._targets[0])
	_check(contact_shield_session._last_player_damage.shielded and
		contact_shield_session._player_vitals.current_hp == contact_hp_before and
		contact_shield_session._random_state.state0 == contact_rng_before.x and
		contact_shield_session._random_state.state1 == contact_rng_before.y and
		shielded_actor.position == shielded_actor_before + Vector3.LEFT * 6.0 * VoxelScale.VOXEL_SIZE and
		shielded_actor.target_state.behavior_delay == 1 and shielded_actor.target_state.damage_timer == 1 and
		shielded_actor.runtime_collision_flags == 0xB1 and shielded_actor.runtime_object_direction == 0x92 and
		(contact_shield_session._player.runtime_direction_byte & 0x40) != 0,
		("production Bronze Shield reaction: position=%s expected=%s delay=%d timer=%d collision=$%02x " +
		"target_direction=$%02x player_direction=$%02x") % [shielded_actor.position,
		shielded_actor_before + Vector3.LEFT * 6.0 * VoxelScale.VOXEL_SIZE,
		shielded_actor.target_state.behavior_delay, shielded_actor.target_state.damage_timer,
		shielded_actor.runtime_collision_flags, shielded_actor.runtime_object_direction,
		contact_shield_session._player.runtime_direction_byte])
	contact_shield_game.queue_free()
	for failure in _failures:
		push_error("FFA Godot session self-test: " + failure)
	if _failures.is_empty():
		print("FFA Godot session self-test: %d real-ROM checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)

func _find_status_seed(random_state: RefCounted, status_mask: int) -> Vector2i:
	var original := Vector2i(int(random_state.state0), int(random_state.state1))
	for state0 in 0x100:
		for state1 in 0x100:
			random_state.state0 = state0
			random_state.state1 = state1
			var sample: Dictionary = random_state.next_byte()
			var resolved: Dictionary = PlayerStatus.resolve_infliction(status_mask, int(sample.value))
			if resolved.ok and int(resolved.inflicted) == status_mask:
				random_state.state0 = original.x
				random_state.state1 = original.y
				return Vector2i(state0, state1)
	random_state.state0 = original.x
	random_state.state1 = original.y
	return Vector2i(-1, -1)

func _cleanup_menu_saves() -> void:
	for slot in [1, 2]:
		var resource_path := MENU_SAVE_TEST_PATH % slot
		if FileAccess.file_exists(resource_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(resource_path))

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
