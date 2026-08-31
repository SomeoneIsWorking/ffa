extends SceneTree

const MapScripts = preload("res://godot/assets/ffa_map00_room_script_decoder.gd")
const SpawnDecoder = preload("res://godot/assets/ffa_npc_spawn_decoder.gd")
const Context = preload("res://godot/game/native_room_npc_context.gd")
const Transaction = preload("res://godot/game/native_room_spawn_transaction.gd")
const Progression = preload("res://godot/game/progression_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_real_rom_if_supplied()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_real_rom_if_supplied() -> void:
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "configured real ROM passes provisioning before room NPC context activation")
	if not loaded.ok:
		return
	var scripts := MapScripts.decode(loaded.bytes)
	var spawn_table := SpawnDecoder.decode(loaded.bytes)
	_check(scripts.ok and spawn_table.ok, "real ROM decodes room scripts and spawn records for one context")
	if not scripts.ok or not spawn_table.ok:
		return
	var random_table := PackedByteArray()
	for value in 256:
		random_table.append(value)
	var progression: RefCounted = Progression.new()
	var random_state: RefCounted = RandomState.new(random_table, 0, 0)
	var context: RefCounted = Context.new(scripts, spawn_table, progression, random_state)
	_check(progression.set_script_flag(7, true).ok, "fixture sets the inverse source condition")
	var inactive: Dictionary = context.activate(Vector2i(7, 5))
	_check(inactive.ok and not inactive.active and not context.current_types().ok,
		"room 07,05 does not consume RNG or invent types while high-bit source condition $87 is false")
	_check(progression.set_script_flag(7, false).ok, "fixture clears the exact source condition")
	var active: Dictionary = context.activate(Vector2i(7, 5))
	_check(active.ok and active.active and active.table_index == 0 and active.conditions == PackedByteArray([0x87]) and
			active.spawn_types == PackedByteArray([0x10, 0x11, 0x5e]) and
			active.random_bytes == PackedByteArray([1, 2, 3]),
		"room 07,05 activates its source table only after flags match and consumes exactly three shared rolls")
	var selected: Dictionary = context.current_types()
	_check(selected.ok and selected.room == Vector2i(7, 5) and selected.spawn_types == active.spawn_types,
		"the selected room and source types remain bound after activation")
	var transaction: RefCounted = Transaction.new(spawn_table, random_state)
	var spawned: Dictionary = transaction.execute(active, Vector2i(10, 8),
		func(_type: int, _tile: Vector2i, _player: Vector2i) -> Dictionary: return {"ok": true, "allowed": true},
		func(_request: Dictionary) -> Dictionary: return {"ok": true})
	_check(spawned.ok,
		"room spawn transaction consumes the active source columns and emits actor-factory requests: %s" %
		String(spawned.get("error", "unknown failure")))
	_check(not context.activate(Vector2i(16, 5)).ok, "context rejects a room outside map $00")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
