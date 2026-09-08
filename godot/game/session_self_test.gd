extends SceneTree
const InputFrame = preload("res://godot/game/input_frame.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const EnemyContactDamage = preload("res://godot/game/enemy_contact_damage.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const StatusTestSupport = preload("res://godot/game/status_test_support.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")
const SessionSaveAdapter = preload("res://godot/game/native_session_save_adapter.gd")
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
	_check(session.status_overlay.is_font_ready() and session.status_overlay.is_status_bar_ready() and
		session.will_bar.is_tile_art_ready(),
		"session configures the live status HUD and Will meter with decoded FFA art")
	_check(session.status_overlay.status_values() == {"hp": session._player_vitals.current_hp,
		"mana": session._player_mana.current_mana, "money": session._progression.money},
		"session projects canonical HP, mana, and money into the source status-bar fields")
	_check(not session.status_overlay.set_status_values(-1, 0, 0) and
		session.status_overlay.status_values() == {"hp": session._player_vitals.current_hp,
		"mana": session._player_mana.current_mana, "money": session._progression.money},
		"status-bar value projection rejects out-of-range source fields without mutation")
	_check(session._sword_attack_programs.size() == 16,
		"session prepares every directional attack program during initialization")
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
	_check(session._random_state != null and session._random_state.is_valid() and
		session._progression.get_script_flag(7).ok and not session._progression.get_script_flag(7).set,
		"new-game state retains the source-cleared room condition after source roster activation")
	var event_clear_condition: Dictionary = session.apply_native_script_event(
		{"op": "if_flags", "conditions": [0x85]})
	var event_flag: Dictionary = session.apply_native_script_event({"op": "set_flag", "index": 5})
	var event_set_condition: Dictionary = session.apply_native_script_event(
		{"op": "if_flags", "conditions": [0x85]})
	var event_item: Dictionary = session.apply_native_script_event(
		{"op": "give_item", "table_index": 0})
	_check(event_clear_condition.ok and event_clear_condition.matched and event_flag.ok and
		event_set_condition.ok and not event_set_condition.matched and event_item.ok and
		event_item.added and (event_item.stored_id & 0x7F) == 9 and
		(event_item.stored_id & Inventory.MULTI_USE_MASK) != 0 and
		session._inventory.item_slots[0] == event_item.stored_id,
		"production session applies native FFA high-bit-clear conditions and table-indexed item effects")
	_check(session._inventory.equip_item(9),
		"production item-effect fixture selects the Cure granted through the shipping event boundary")
	var authored_event: Dictionary = session.start_native_authored_event("session_fixture", [
		{"kind": "effect", "command": {"op": "set_flag", "index": 8}},
		{"kind": "wait", "ticks": 1},
	])
	_check(authored_event.ok and session._event_runner.is_running(),
		"production session starts an authored semantic event through its runner owner")
	session._fixed_tick(0)
	_check(session._event_runner.is_running() and session._progression.get_script_flag(8).set,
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
	_check(session.will_bar.displayed_charge == session._will_charge.charge,
		"production session presents the authoritative Will charge through the source-tile HUD owner")
	_check(session._npc_roster != null and not session._npc_roster.actors.is_empty() and
		session._npc_roster.room == Vector2i(7, 5) and session._targets.size() == session._npc_roster.actors.size(),
		"new-game room 07,05 activates through its source-cleared high-bit condition")
	var blocked_floor: Variant = session._floor_query.call(Vector3(79.0, 3.0, 43.5), Vector3(79.0, 3.0, 43.5))
	var open_floor: Variant = session._floor_query.call(Vector3(77.0, 3.0, 44.5), Vector3(77.0, 3.0, 44.5))
	_check(blocked_floor == null and open_floor == 3.0,
		"production session feeds authored voxel prop occupancy into the native floor query")
	var source_target: RefCounted = _first_target(session)
	_check(source_target != null and source_target.current_hp > 0 and
		source_target.behavior_delay >= 1 and source_target.behavior_delay <= 8 and
		source_target.damage_timer == 0,
		"session installs source-selected NPC behavior state with a separate zero damage timer")
	_check(session._npc_actor != null and session._npc_actor.target_state == source_target,
		"session composes the target state through the native NPC actor owner")
	_check(session._player != null and session._player.position == Vector3(77.0, 3.0, 44.5),
		"session starts from the hand-authored native spawn")
	_check(session._attack_runtime.active_attack == null, "session begins without an active attack")
	_check(session._projectile_definitions.size() == 40 and
		session._projectile_definitions[0].ok and session._projectile_definitions[0].collision_flags == 0x62,
		"session decodes the complete FFA projectile table during initialization")
	var alternate_projectile: Dictionary = session._projectile_roster.spawn(session._player.position,
		Dispatcher.DIRECTION_SOUTH, 7, 2)
	_check(alternate_projectile.ok and alternate_projectile.spawned and
		session._projectile_roster.projectiles.size() == 1,
		"projectile roster selects and presents a second source-backed cardinal type")
	session._projectile_roster.clear()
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
	var buff_save_snapshot: Dictionary = session.native_snapshot()
	var buff_rollback_snapshot: Dictionary = session._native_rollback_snapshot()
	_check(buff_save_snapshot.ok and buff_save_snapshot.player_stats.power == 2 and
		buff_save_snapshot.player_stats.wisdom == 9 and session._player_stats.power == 17 and
		buff_rollback_snapshot.player_stats.power == 17 and
		session._player_effects.stat_buff.active,
		"save snapshots project base stats while rollback snapshots preserve the live buffed state")
	var load_mute: Dictionary = session._player_effects.npc_status_effects.apply(
		0x40, 0x80, 0x80, session._will_charge.charge, session._npc_roster.target_states())
	_check(load_mute.ok and load_mute.affected >= 0 and
		load_mute.affected <= session._npc_roster.target_states().size(),
		"load reconstruction fixture starts a bounded source-roster Mute transaction")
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
		session._npc_roster.room == Vector2i(7, 5) and session._projectile_roster.projectiles.is_empty() and
		session._random_state.is_valid(),
		"production load rebuilds the current source room and clears transient projectiles")
	var unsupported_location: Dictionary = native_snapshot.duplicate(true)
	unsupported_location.player.position = [999.0, 3.0, 999.0]
	_check(not session._restore_native_snapshot(unsupported_location).ok,
		"production session rejects a location outside the hand-authored world")
	_cleanup_menu_saves()
	session._save_controller = SessionSaveAdapter.create(session, MENU_SAVE_TEST_PATH)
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
	_check(session._attack_runtime.active_attack == null,
		"the held menu-close button is synchronized instead of leaking into gameplay as an attack")
	session._fixed_tick(0)
	_cleanup_menu_saves()
	if session._player != null:
		source_target = _first_target(session)
		var source_object_id: int = int(session._targets[0].object_id)
		_check(source_target.set_current_hp(1), "source-room combat fixture can bound selected NPC HP")
		session._fixed_tick(InputFrame.A)
		_check(session._has_active_player_attack(),
			"new A input starts the source-selected production sword behavior")
		_check(session._attack_runtime.attack_objects.slots[5].speed_timer == 4,
			"a sword launch publishes its first record without consuming a second update in the same frame")
		var attack_probe: Dictionary = session._attack_runtime.active_attack.attack_probe() if \
			session._attack_runtime.active_attack != null and session._attack_runtime.active_attack.active else \
			session._attack_runtime.attack_objects.attack_probes()[0]
		var source_hit_position: Vector3 = attack_probe.position + \
			Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
		session._npc_actor.position = source_hit_position
		session._targets[0]["position"] = source_hit_position
		session._resolve_active_attack_hit(attack_probe)
		_check(session._attack_runtime.last_hit_target == source_object_id,
			"production session resolves a first hit against the source-selected room actor")
		_check(session._attack_runtime.last_hit_damage >= 0 and session._targets[0].pending_damage ==
			(session._attack_runtime.last_hit_damage | 0x8000) and
			source_target.pending_damage == (session._attack_runtime.last_hit_damage | 0x8000),
			"production session queues the resolved FFA physical damage scalar with the FFA marker")
		_check(session._attack_runtime.last_attack_charge == 1 and session._will_charge.charge == 0,
			"production weapon dispatch consumes the configured Will charge")
		_check(not session._attack_runtime.last_attack_was_special,
			"non-full Will dispatch uses the normal sword stream family")
		while session._has_active_player_attack():
			session._fixed_tick(0)
		session._will_charge.charge = session._will_charge.MAX_CHARGE
		session._fixed_tick(InputFrame.A | InputFrame.RIGHT)
		_check(session._attack_runtime.last_attack_was_special and session._attack_runtime.last_attack_charge == session._will_charge.MAX_CHARGE and
			session._will_charge.charge == 0 and session._attack_runtime.flying_sword != null and
			session._attack_runtime.flying_sword.phase == session._attack_runtime.flying_sword.Phase.OUTBOUND,
			"full Will with held direction consumes the gauge and selects the flying sword stream family")
		var ticks_until_damage := 0
		while source_target.pending_damage != 0 and ticks_until_damage < 16:
			session._fixed_tick(0)
			ticks_until_damage += 1
		_check(ticks_until_damage < 16 and source_target.current_hp == 0 and
			source_target.pending_damage == 0 and
			session._npc_roster.target_index(source_object_id) < 0 and
			session._npc_roster._room_object_slots.runtime_slot_for_object(source_object_id) < 0 and
			not session.rabite_marker.visible and session._npc_roster.last_death_reward.ok and
			session._npc_roster.death_dispatch_counts.get(source_object_id, 0) == 1,
			"production death transition frees the source actor and applies its decoded reward once")
		for _tick in 64:
			session._fixed_tick(0)
		_check(session._npc_roster.death_dispatch_counts.get(source_object_id, 0) == 1,
			"inactive source actor ticks cannot dispatch that runtime object's death reward a second time")
		_check(session._attack_runtime.flying_sword.phase == session._attack_runtime.flying_sword.Phase.COMPLETE,
			"full-Will sword dispatch completes the outbound, return, and saved-origin lifecycle")
		session._will_charge.charge = session._will_charge.MAX_CHARGE
		session._player_damage_timer = 5
		session._fixed_tick(InputFrame.A)
		_check(session._attack_runtime.standing_sword != null and session._attack_runtime.flying_sword == null and
			session._player_damage_timer == 0 and session._attack_runtime.standing_sword.remaining_ticks == 480,
			"stationary full-Will enters its distinct lifetime and clears damage even when placement collides")
		session._fixed_tick(InputFrame.A)
		_check(session._attack_runtime.standing_sword.active and session._attack_runtime.standing_sword.remaining_ticks == 479,
			"standing sword lifetime advances once on its next gameplay frame")
		session._fixed_tick(0)
		_check(not session._attack_runtime.is_active() and session.native_audio.last_sfx_request == 0x22 and
			session._player.attack.main_state == 0,
			"release retires the standing sword, restores normal dispatch, and requests source completion audio")
	_check(session._attack_runtime.active_attack == null or not session._attack_runtime.active_attack.active,
		"production sword timeline eventually completes")
	game.queue_free()
	var chest_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(chest_game)
	await process_frame
	var chest_session: Node = chest_game.get_node("Session")
	_check(_activate_source_room_fixture(chest_session), "chest fixture activates the source room roster")
	var chest_program_indices: Array = chest_session._chest_script_runner._programs.keys()
	chest_program_indices.sort()
	var chest_program_index := -1
	for candidate in chest_program_indices:
		var program: Dictionary = chest_session._chest_script_runner._programs[candidate]
		if (program.instructions as Array).any(func(instruction: Dictionary) -> bool:
			return String(instruction.op) == "change_into_empty_chest"):
			chest_program_index = int(candidate)
			break
	_check(chest_program_index >= 0, "decoded chest program family contains a source empty-chest conversion")
	var chest_position: Vector3 = chest_session._player.position
	var chest_spawn: Dictionary = chest_session._npc_roster._spawn_static_death_chest(0x0c,
		chest_position, chest_program_index)
	_check(chest_spawn.ok, "production fixture creates a decoded dynamic chest through the roster owner")
	if chest_spawn.ok:
		_check(chest_session._try_script_on_touch() and chest_session._chest_script_runner.is_active() and
			chest_session._active_chest_object_id == int(chest_spawn.chest.object_id),
			"generic source collision starts the selected chest runner after applying script-on-touch")
		var ticks := 0
		while chest_session._chest_script_runner.is_active() and ticks < 256:
			var held := InputFrame.A if chest_session._modal_presentation.message_is_active() else 0
			chest_session._fixed_tick(held)
			ticks += 1
		_check(ticks < 256 and chest_session._npc_roster.death_chests.size() == 1 and
			not chest_session._npc_roster.death_chests[0].is_dynamic() and
			not chest_session.message_overlay.visible and chest_session._active_chest_object_id == -1,
			"production chest path acknowledges message and replaces the dynamic actor with empty chest")
	chest_game.queue_free()
	var shield_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(shield_game)
	await process_frame
	var shield_session: Node = shield_game.get_node("Session")
	_check(_activate_source_room_fixture(shield_session), "shield fixture activates the source room roster")
	var shield_attack := ActiveAttack.new()
	var shield_stream_index := ActiveAttack.normal_stream_index(0, false)
	_check(shield_attack.begin(shield_session._sword_attack_frame,
		shield_session._sword_attack_programs[shield_stream_index], 0, shield_session._player.position),
		"shield integration fixture starts the decoded production sword program")
	shield_session._attack_runtime.active_attack = shield_attack
	shield_session._attack_runtime.last_hit_target = -1
	shield_session._attack_runtime.last_hit_damage = -1
	shield_session._attack_runtime.last_random_byte = -1
	shield_session._targets[0]["position"] = shield_attack.current_source_position + \
		Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
	shield_session._targets[0]["direction"] = Dispatcher.DIRECTION_WEST
	shield_session._targets[0]["has_shield"] = true
	var shield_rng0: int = shield_session._random_state.state0
	var shield_rng1: int = shield_session._random_state.state1
	shield_session._resolve_active_attack_hit()
	_check(shield_session._attack_runtime.last_hit_target == int(shield_session._targets[0].object_id) and
		shield_session._attack_runtime.last_hit_damage == 0 and shield_session._attack_runtime.last_random_byte == -1 and
		_first_target(shield_session).pending_damage == 0 and
		shield_session._random_state.state0 == shield_rng0 and shield_session._random_state.state1 == shield_rng1,
		"production directional shield clears pending damage and branches before native damage RNG")
	shield_game.queue_free()
	var spell_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(spell_game)
	await process_frame
	var spell_session: Node = spell_game.get_node("Session")
	_check(_activate_source_room_fixture(spell_session), "spell fixture activates the source room roster")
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
	_check(spell_session._inventory.give_magic(5).added and spell_session._inventory.equip_magic(5),
		"production spell fixture grants and equips Fire through native inventory state")
	var fire_cost := int(spell_session._spell_definitions[5].mana_cost)
	var mana_before_fire: int = spell_session._player_mana.current_mana
	var will_before_fire: int = spell_session._will_charge.charge
	spell_session._fixed_tick(0)
	spell_session._fixed_tick(InputFrame.SPELL)
	_check(spell_session._last_spell_cast.ok and spell_session._last_spell_cast.spell_id == 5 and
		bool(spell_session._last_spell_cast.attack_started) and
		spell_session._player_mana.current_mana == mana_before_fire - fire_cost and
		int(spell_session._last_spell_cast.will_used) == will_before_fire and
		spell_session._will_charge.charge == 0 and
		spell_session._attack_runtime.is_active(),
		"production Fire input retains then clears Will, spends mana, and starts the native attack-object runtime")
	spell_game.queue_free()
	var status_game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(status_game)
	await process_frame
	var status_session: Node = status_game.get_node("Session")
	_check(_activate_source_room_fixture(status_session), "status fixture activates the source room roster")
	status_session._npc_actor.blocked_on_opaque_action = true
	var moogle_seed := StatusTestSupport.find_infliction_seed(
		status_session._random_state, PlayerStatus.MOOGLE)
	_check(moogle_seed.x >= 0 and moogle_seed.y >= 0,
		"real FFA random table exposes a positive Moogle infliction case")
	status_session._random_state.state0 = moogle_seed.x
	status_session._random_state.state1 = moogle_seed.y
	var moogle_hit: Dictionary = status_session._resolve_status_after_hit(PlayerStatus.MOOGLE, 1)
	_dismiss_status_infliction(status_session)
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
	_check(status_session._attack_runtime.active_attack == null and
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
	status_session._update_presentation()
	_check(status_session._last_item_use.ok and status_session._last_item_use.item_id == 0x32 and
		status_session._last_item_use.will_filled and
		status_session._will_charge.charge == status_session._will_charge.MAX_CHARGE and
		status_session._will_charge.subpoint == 25 and
		status_session.will_bar.displayed_charge == status_session._will_charge.MAX_CHARGE,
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
		status_session._last_item_use.npc_status_affected >= 0 and
		status_session._last_item_use.npc_status_remaining_ticks == 0xF0 and
		status_session._last_item_use.will_used == 7 and status_session._will_charge.charge == 0,
		"production Silence input applies its source-selected Mute transaction and drains Will")
	status_session._fixed_tick(0)
	status_session._will_charge.charge = 5
	_check(status_session._inventory.give_magic(4).added and status_session._inventory.equip_magic(4),
		"production session equips the decoded Sleep spell")
	status_session._fixed_tick(InputFrame.SPELL)
	_check(status_session._last_spell_cast.ok and status_session._last_spell_cast.spell_id == 4 and
		status_session._last_spell_cast.npc_status_affected >= 0 and
		status_session._last_spell_cast.npc_status_remaining_ticks == 0xD0 and
		status_session._last_spell_cast.will_used == 5 and status_session._will_charge.charge == 0,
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
	_check(_activate_source_room_fixture(projectile_session), "projectile fixture activates the source room roster")
	projectile_session._player.facing = PlayerState.Facing.SOUTH
	projectile_session._npc_actor.position = projectile_session._player.position + \
		Vector3(-8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
	projectile_session._npc_actor.direction = Dispatcher.DIRECTION_EAST
	projectile_session._npc_actor.projectile_type = 0
	projectile_session._npc_actor.selected_behavior_index = 1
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
	_check(_activate_source_room_fixture(projectile_shield_session), "projectile-shield fixture activates the source room roster")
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
	_check(_activate_source_room_fixture(contact_session), "contact fixture activates the source room roster")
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
	_check(_activate_source_room_fixture(contact_shield_session), "contact-shield fixture activates the source room roster")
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
		shielded_actor.position == shielded_actor_before + Vector3.LEFT * \
			float(shielded_actor.target_state.movement_speed) * VoxelScale.VOXEL_SIZE and
		shielded_actor.target_state.behavior_delay == 1 and shielded_actor.target_state.damage_timer == 1 and
		shielded_actor.runtime_collision_flags == 0xB1 and shielded_actor.runtime_object_direction == 0x92 and
		(contact_shield_session._player.runtime_direction_byte & 0x40) != 0,
		("production Bronze Shield reaction: position=%s expected=%s delay=%d timer=%d collision=$%02x " +
		"target_direction=$%02x player_direction=$%02x") % [shielded_actor.position,
		shielded_actor_before + Vector3.LEFT * float(shielded_actor.target_state.movement_speed) * VoxelScale.VOXEL_SIZE,
		shielded_actor.target_state.behavior_delay, shielded_actor.target_state.damage_timer,
		shielded_actor.runtime_collision_flags, shielded_actor.runtime_object_direction,
		contact_shield_session._player.runtime_direction_byte])
	contact_shield_game.queue_free()
	for failure in _failures:
		push_error("FFA Godot session self-test: " + failure)
	if _failures.is_empty():
		print("FFA Godot session self-test: %d real-ROM checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)
func _dismiss_status_infliction(session: Node) -> void:
	var ticks: int = 0
	while session._status_infliction.is_active() and ticks < 64:
		var held: int = InputFrame.A if session._status_infliction.view().waiting else 0
		session._fixed_tick(held)
		ticks += 1
	_check(not session._status_infliction.is_active(),
		"production status-infliction modal completes within its bounded source timing")
func _cleanup_menu_saves() -> void:
	for slot in [1, 2]:
		var resource_path := MENU_SAVE_TEST_PATH % slot
		if FileAccess.file_exists(resource_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(resource_path))
func _activate_source_room_fixture(session: Node) -> bool:
	if session == null or session._progression == null:
		return false
	if not session._progression.set_script_flag(7, false).ok:
		return false
	var activated: Dictionary = session._activate_room_npcs(true)
	return activated.ok and session._npc_roster != null and not session._npc_roster.actors.is_empty()

func _first_target(session: Node) -> RefCounted:
	if session == null or session._npc_roster == null or session._npc_roster.records.is_empty():
		return null
	return session._npc_roster.records[0].target
func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)
