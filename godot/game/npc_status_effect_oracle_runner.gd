extends SceneTree

const Effects = preload("res://godot/game/native_player_effects.gd")
const Inventory = preload("res://godot/game/inventory.gd")
const ItemDecoder = preload("res://godot/assets/ffa_item_decoder.gd")
const Mana = preload("res://godot/game/player_mana.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const Status = preload("res://godot/game/player_status.gd")
const TargetState = preload("res://godot/game/target_state.gd")
const Vitals = preload("res://godot/game/player_vitals.gd")
const Will = preload("res://godot/game/will_charge.gd")

const SCHEMA := "ffa.npc-status-effect/v1"
const CASE_COUNT := 4
const ACTIONS := [1, 2, 3, 4, 0xFF]
const INITIAL_STATUS := 0x20

var _output: FileAccess

func _init() -> void:
	var options := _parse_args(OS.get_cmdline_user_args())
	if not options.ok:
		_fail(options.error)
		return
	var loaded_cases := _load_cases(options.guest)
	if not loaded_cases.ok:
		_fail(loaded_cases.error)
		return
	var rom := RomSource.load_base_rom()
	if not rom.ok:
		_fail(rom.error)
		return
	var tables := ItemDecoder.decode_tables(rom.bytes)
	if not tables.ok:
		_fail(tables.error)
		return
	_output = FileAccess.open(options.out, FileAccess.WRITE)
	if _output == null:
		_fail("cannot write native NPC status trace %s" % options.out)
		return
	_write({"record": "metadata", "schema": SCHEMA,
		"producer": "godot-native-npc-status", "declared_cases": CASE_COUNT})
	for test_case: Dictionary in loaded_cases.cases:
		var result := _run_case(test_case, tables)
		if not result.ok:
			_fail("%s: %s" % [test_case.case_id, result.error])
			return
		_write(result.observation)
	_output.close()
	print("native NPC status oracle: %d/%d effect cases" %
		[loaded_cases.cases.size(), CASE_COUNT])
	quit(0)

func _run_case(test_case: Dictionary, tables: Dictionary) -> Dictionary:
	var context := _create_context(test_case, tables)
	if not context.ok:
		return context
	var first := _apply(test_case, context)
	if not first.ok:
		return _failure("first effect failed: %s" % first.get("error", "unknown"))
	var timer_property := _timer_property(str(test_case.effect_kind))
	var first_statuses := _target_statuses(context.targets)
	var first_consumed: bool = context.inventory.equipped_item_id == Inventory.EMPTY_ID \
		if test_case.source_kind == "item" else false

	context.will.charge = int(test_case.recast_will)
	if test_case.source_kind == "item":
		var prepared := _prepare_selection(test_case, context.inventory)
		if not prepared.ok:
			return prepared
	var recast := _apply(test_case, context)
	if not recast.ok:
		return _failure("recast failed: %s" % recast.get("error", "unknown"))
	var recast_statuses := _target_statuses(context.targets)
	var recast_consumed: bool = context.inventory.equipped_item_id == Inventory.EMPTY_ID \
		if test_case.source_kind == "item" else false
	var vulnerable_suppressed := _suppression(context.effects.npc_status_effects,
		context.targets[0])
	var immune_suppressed := _suppression(context.effects.npc_status_effects,
		context.targets[1])

	context.effects.npc_status_effects.set(timer_property, 1)
	var expired: Dictionary = context.effects.npc_status_effects.advance()
	if not expired.ok:
		return _failure("status expiry failed")
	var expired_action := 2 if test_case.effect_kind == "mute" else 4
	var expired_resolution: Dictionary = context.effects.npc_status_effects.resolve_action(
		context.targets[0], expired_action)
	if not expired_resolution.ok:
		return _failure("expired action resolution failed")

	var definition: Dictionary = tables.spells[int(test_case.unified_id)] \
		if test_case.source_kind == "spell" else tables.items[int(test_case.unified_id)]
	return {"ok": true, "observation": {
		"record": "case", "case_id": str(test_case.case_id),
		"source_kind": str(test_case.source_kind), "effect_kind": str(test_case.effect_kind),
		"unified_id": int(test_case.unified_id), "status_mask": int(test_case.status_mask),
		"element_mask": int(definition.element_mask), "initial_will": int(test_case.initial_will),
		"initial_subpoint": int(test_case.initial_subpoint), "initial_mana": int(test_case.initial_mana),
		"mana_cost": int(definition.mana_cost) if test_case.source_kind == "spell" else 0,
		"duration": int(first.npc_status_remaining_ticks), "affected": int(first.npc_status_affected),
		"final_will": context.will.charge, "final_subpoint": context.will.subpoint,
		"final_mana": context.mana.current_mana,
		"target_immunities": _target_immunities(context.targets),
		"target_statuses": first_statuses, "actions": ACTIONS,
		"vulnerable_suppressed": vulnerable_suppressed,
		"immune_suppressed": immune_suppressed,
		"recast_will": int(test_case.recast_will),
		"recast_duration": int(recast.npc_status_remaining_ticks),
		"recast_target_statuses": recast_statuses,
		"expired_timer_active": int(context.effects.npc_status_effects.get(timer_property)) > 0,
		"expired_action_suppressed": bool(expired_resolution.suppressed),
		"expired_target_statuses": _target_statuses(context.targets),
		"source_record_bytes": Array(definition.record_bytes),
		"native_first_item_consumed": first_consumed,
		"native_recast_item_consumed": recast_consumed,
	}}

func _create_context(test_case: Dictionary, tables: Dictionary) -> Dictionary:
	var inventory_result := Inventory.create(tables.items, tables.spells, tables.equipment)
	if not inventory_result.ok:
		return _failure(inventory_result.error)
	var inventory: RefCounted = inventory_result.inventory
	var prepared := _prepare_selection(test_case, inventory)
	if not prepared.ok:
		return prepared
	var targets_result := _targets(test_case.target_immunities)
	if not targets_result.ok:
		return targets_result
	var will := Will.new(int(test_case.initial_will), int(test_case.initial_subpoint))
	var mana := Mana.new(int(test_case.initial_mana), int(test_case.initial_mana))
	var random_table := PackedByteArray()
	random_table.resize(RandomState.TABLE_SIZE)
	var effects := Effects.new(inventory, tables.items, tables.spells, Vitals.new(1, 1), mana,
		Status.new(), RandomState.new(random_table, 0, 0), will)
	return {"ok": true, "inventory": inventory, "targets": targets_result.targets,
		"will": will, "mana": mana, "effects": effects}

func _prepare_selection(test_case: Dictionary, inventory: RefCounted) -> Dictionary:
	var unified_id := int(test_case.unified_id)
	if test_case.source_kind == "spell":
		var magic: Dictionary = inventory.give_magic(unified_id)
		if not magic.ok or not magic.added or not inventory.equip_magic(unified_id):
			return _failure("could not equip spell $%02x" % unified_id)
	else:
		var item: Dictionary = inventory.give_item(unified_id)
		if not item.ok or not item.added or not inventory.equip_item(unified_id):
			return _failure("could not equip item $%02x" % unified_id)
	return {"ok": true}

func _apply(test_case: Dictionary, context: Dictionary) -> Dictionary:
	var stats := {"stamina": 2, "power": 2, "wisdom": 2, "will": 2}
	if test_case.source_kind == "spell":
		return context.effects.cast_equipped_spell(stats, context.targets)
	return context.effects.use_equipped_item(stats, Callable(), context.targets)

func _targets(immunity_values: Array) -> Dictionary:
	if immunity_values.size() != TargetState.NPC_RUNTIME_RECORD_COUNT:
		return _failure("NPC status oracle requires all eight target immunities")
	var targets: Array = []
	for slot in immunity_values.size():
		var stats := PackedByteArray()
		stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
		stats[TargetState.STATS_IMMUNITY_MASK_OFFSET] = int(immunity_values[slot])
		var stats_pointer := TargetState.NPC_STATS_TABLE_BASE + \
			(slot % 2) * TargetState.NPC_STATS_RECORD_SIZE
		var decoded: Dictionary = TargetState.from_native_values(slot, 7 + slot, 10, 1, 1,
			INITIAL_STATUS, stats_pointer, 0x6000, stats)
		if not decoded.ok:
			return _failure(decoded.error)
		targets.append(decoded.state)
	return {"ok": true, "targets": targets}

func _suppression(effects: RefCounted, target: RefCounted) -> Array:
	var result: Array = []
	for action in ACTIONS:
		var resolved: Dictionary = effects.resolve_action(target, action)
		result.append(bool(resolved.ok and resolved.suppressed))
	return result

func _target_immunities(targets: Array) -> Array:
	return targets.map(func(target: RefCounted): return int(target.immunity_mask))

func _target_statuses(targets: Array) -> Array:
	return targets.map(func(target: RefCounted): return int(target.status_flags))

func _timer_property(effect_kind: String) -> String:
	return "mute_remaining_ticks" if effect_kind == "mute" else "sleep_remaining_ticks"

func _load_cases(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("cannot read guest NPC status trace %s" % path)
	var cases: Array[Dictionary] = []
	var metadata_count := 0
	var ids: Dictionary = {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		if not record is Dictionary:
			return _failure("guest NPC status trace contains malformed JSON")
		if record.get("record", "") == "metadata":
			if record.get("schema", "") != SCHEMA or \
					record.get("producer", "") != "sameboy-byte-identical-guest":
				return _failure("guest NPC status trace has the wrong schema or producer")
			metadata_count += 1
			continue
		if record.get("record", "") != "case":
			return _failure("guest NPC status trace contains an unknown record")
		var case_id := str(record.get("case_id", ""))
		if case_id.is_empty() or ids.has(case_id):
			return _failure("guest NPC status trace has a missing or duplicate case ID")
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
