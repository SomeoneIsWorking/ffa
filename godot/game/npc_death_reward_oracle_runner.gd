extends SceneTree

const CollisionAdapter = preload("res://godot/game/npc_collision_adapter.gd")

const SCHEMA := "ffa.npc-death-reward/v1"
const CASE_COUNT := 4

var _output: FileAccess

func _init() -> void:
	var options := _parse_args(OS.get_cmdline_user_args())
	if not options.ok:
		_fail(options.error)
		return
	var loaded := _load_cases(options.guest)
	if not loaded.ok:
		_fail(loaded.error)
		return
	_output = FileAccess.open(options.out, FileAccess.WRITE)
	if _output == null:
		_fail("cannot write native death-reward trace %s" % options.out)
		return
	_write({"record": "metadata", "schema": SCHEMA,
		"producer": "godot-native-death-reward", "declared_cases": CASE_COUNT})
	for test_case: Dictionary in loaded.cases:
		var result: Dictionary = await _run_case(test_case)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		_write(result.observation)
	_output.close()
	print("native death reward oracle: %d/%d reward/drop cases" % [loaded.cases.size(), CASE_COUNT])
	quit(0)

func _run_case(test_case: Dictionary) -> Dictionary:
	var game: Node = load("res://godot/game.tscn").instantiate()
	root.add_child(game)
	await process_frame
	var session: Node = game.get_node("Session")
	var startup: Dictionary = session.startup_status()
	if not startup.ok:
		game.queue_free()
		return _failure("production session startup failed: %s" % startup.get("error", "unknown"))
	if not session._progression.set_script_flag(7, false).ok:
		game.queue_free()
		return _failure("could not prepare the source-room activation flag")
	var activated: Dictionary = session._activate_room_npcs(true)
	if not activated.ok or session._npc_roster == null:
		game.queue_free()
		return _failure("source room activation failed: %s" % activated.get("error", "no roster"))
	var roster: RefCounted = session._npc_roster
	var actor_index := _find_actor(roster, int(test_case.actor_id))
	if actor_index < 0:
		game.queue_free()
		return _failure("scanned %d source actors but found 0 actor $%02x" %
			[roster.records.size(), int(test_case.actor_id)])
	var death: Dictionary = roster._death_record(actor_index)
	var native_chest_script_index := int(roster.records[actor_index].definition.chest_script_index)
	if native_chest_script_index != int(test_case.chest_script_index):
		game.queue_free()
		return _failure("production chest script index=%d, guest source=%d" %
			[native_chest_script_index, int(test_case.chest_script_index)])
	for key_pair: Array in [["actor_id", "actor_id"], ["collision_flags", "collision_flags"],
			["experience", "base_xp"], ["gold", "base_gold"]]:
		var death_key: String = key_pair[0]
		var expected_key: String = key_pair[1]
		if int(death[death_key]) != int(test_case[expected_key]):
			game.queue_free()
			return _failure("production death record %s=%d, guest source=%d" %
				[death_key, int(death[death_key]), int(test_case[expected_key])])
	for index in range(roster.actors.size()):
		if index != actor_index:
			roster.actors[index].active = false
	roster._room_spawn_types = PackedByteArray(test_case.spawn_types)
	if not session._progression.set_experience(int(test_case.initial_xp)) or \
			not session._progression.set_money(int(test_case.initial_money)):
		game.queue_free()
		return _failure("could not prepare production progression state")
	session._random_state.state0 = int(test_case.initial_state0)
	session._random_state.state1 = int(test_case.initial_state1)
	var actor: RefCounted = roster.actors[actor_index]
	var target: RefCounted = roster.records[actor_index].target
	var source_position: Variant = session.world.source_pixel_position(actor.position)
	if not source_position is Vector2i:
		game.queue_free()
		return _failure("production actor has no source position")
	var nearest_tile: Vector2i = CollisionAdapter.nearest_tile_8px(source_position)
	if not target.set_current_hp(1) or not target.set_behavior_delay(1) or not target.queue_damage(1):
		game.queue_free()
		return _failure("could not arm the production death transition")
	# The guest starts at processNpcDeath, not hit entry. Prepare the native damage-application
	# boundary explicitly; pending damage alone no longer bypasses the source recovery timer.
	var reaction: Dictionary = actor.begin_damage_reaction(actor.direction, source_position)
	if not reaction.ok or not target.set_damage_timer(target.movement_speed):
		game.queue_free()
		return _failure("could not prepare recovery expiry before production death")
	var tick: Dictionary = roster.tick(Callable(session.world, "source_pixel_position"),
		session.world.source_pixel_position(session._player.position), session._player_vitals.current_hp,
		session._player_effects.npc_status_effects)
	if not tick.ok:
		game.queue_free()
		return _failure("production roster death tick failed: %s" % tick.error)
	var death_result := _find_death_result(tick.results, int(test_case.actor_id))
	if death_result.is_empty():
		game.queue_free()
		return _failure("scanned %d actor results but observed 0 deaths for actor $%02x" %
			[tick.results.size(), int(test_case.actor_id)])
	death = death_result.death
	var reward: Dictionary = death_result.death_reward
	var chest_present: bool = not roster.death_chests.is_empty()
	if chest_present and roster.death_chests.size() != 1:
		game.queue_free()
		return _failure("production death created %d chests instead of one" % roster.death_chests.size())
	var chest: Variant = roster.death_chests[0] if chest_present else null
	var observation := {
		"record": "case", "case_id": str(test_case.case_id),
		"actor_id": int(death.actor_id), "collision_flags": int(death.collision_flags),
		"base_xp": int(death.experience), "base_gold": int(death.gold),
		"chest_script_index": native_chest_script_index,
		"initial_state0": int(test_case.initial_state0), "initial_state1": int(test_case.initial_state1),
		"initial_xp": int(test_case.initial_xp), "initial_money": int(test_case.initial_money),
		"spawn_types": test_case.spawn_types,
		"reward_random": [int(reward.xp_random), int(reward.gold_random), int(reward.drop_random)],
		"xp_award": int(reward.xp_award), "gold_award": int(reward.gold_award),
		"xp_gained": int(reward.xp_gained), "gold_gained": int(reward.gold_gained),
		"final_xp": session._progression.experience, "final_money": session._progression.money,
		"drop_hit": bool(reward.drop_roll_hit),
		"final_state0": session._random_state.state0, "final_state1": session._random_state.state1,
		"actor_removed": roster.target_index(int(death.object_id)) < 0,
		"chest_present": chest_present,
		"chest_actor_id": int(chest.actor_id) if chest_present else -1,
		"chest_object_id": int(chest.object_id) if chest_present else -1,
		"chest_runtime_slot": int(chest.runtime_slot) if chest_present else -1,
		"chest_collision_flags": int(chest.collision_flags) if chest_present else -1,
		"chest_behavior_delay": int(chest.spawn_state.behavior_delay) if chest_present else -1,
		"chest_hp": int(chest.spawn_state.current_hp) if chest_present else -1,
		"chest_timer_random": int(chest.spawn_state.random_delay_byte) if chest_present else -1,
		"chest_hp_random": int(chest.spawn_state.random_hp_byte) if chest_present else -1,
		"open_script_slot": int(chest.actor_id) - 0x0C if chest_present else -1,
		"open_script_index": int(chest.open_script_index) if chest_present else -1,
		"spawn_y": nearest_tile.y if chest_present else -1,
		"spawn_x": nearest_tile.x if chest_present else -1,
	}
	game.queue_free()
	await process_frame
	return {"ok": true, "observation": observation}

func _find_actor(roster: RefCounted, actor_id: int) -> int:
	for index in range(roster.records.size()):
		if int(roster.records[index].actor_id) == actor_id:
			return index
	return -1

func _find_death_result(results: Array, actor_id: int) -> Dictionary:
	for result: Dictionary in results:
		if result.has("death") and int(result.death.actor_id) == actor_id:
			return result
	return {}

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("cannot read guest death-reward trace %s" % path)
	var cases: Array[Dictionary] = []
	var metadata_count := 0
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		if not record is Dictionary:
			return _failure("guest death-reward trace contains malformed JSON")
		if record.get("record", "") == "metadata":
			if record.get("schema", "") != SCHEMA or \
					record.get("producer", "") != "sameboy-byte-identical-guest":
				return _failure("guest death-reward trace has the wrong schema or producer")
			metadata_count += 1
			continue
		if record.get("record", "") != "case":
			return _failure("guest death-reward trace contains an unknown record")
		var case_id := str(record.get("case_id", ""))
		if case_id.is_empty() or ids.has(case_id):
			return _failure("guest trace has a missing or duplicate case ID")
		ids[case_id] = true
		cases.append(record)
	if metadata_count != 1 or cases.size() != CASE_COUNT:
		return _failure("guest trace contains %d metadata and %d/%d cases" %
			[metadata_count, cases.size(), CASE_COUNT])
	return {"ok": true, "cases": cases}

func _parse_args(arguments: PackedStringArray) -> Dictionary:
	var guest := ""
	var out := ""
	var index := 0
	while index < arguments.size():
		var argument := arguments[index]
		if argument not in ["--guest", "--out"] or index + 1 >= arguments.size():
			return _failure("usage: --guest <jsonl> --out <jsonl>")
		if argument == "--guest":
			guest = arguments[index + 1]
		else:
			out = arguments[index + 1]
		index += 2
	if guest.is_empty() or out.is_empty():
		return _failure("usage: --guest <jsonl> --out <jsonl>")
	return {"ok": true, "guest": guest, "out": out}

func _write(record: Dictionary) -> void:
	_output.store_line(JSON.stringify(record))

func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

func _fail(message: String) -> void:
	push_error(message)
	if _output != null:
		_output.close()
	quit(1)
