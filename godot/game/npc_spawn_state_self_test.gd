extends SceneTree

const Spawn = preload("res://godot/game/npc_spawn_state.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var table := PackedByteArray()
	for index in 256:
		table.append(index)
	var random := RandomState.new(table, 0, 200)
	var npc_data := PackedByteArray()
	npc_data.resize(24)
	npc_data[0] = 0x91
	npc_data[1] = 0x11
	# NPC_DATA +8 is the metasprite pointer low byte consumed by createObject, not movement speed.
	npc_data[8] = 0xA5
	var stats := PackedByteArray()
	stats.resize(14)
	stats[0] = 6
	stats[1] = 1
	var result := Spawn.create(0x11, npc_data, stats, random)
	_check(result.ok, "spawn state accepts complete native NPC inputs")
	if result.ok:
		var state: RefCounted = result.state
		_check(state.movement_speed == 6,
			"spawn movement speed comes from NPC stats +0, not poisoned NPC_DATA +8")
		_check(state.behavior_delay == ((201 & 7) + 1), "spawn behavior delay uses the first FFA random roll")
		_check(state.current_hp == ((1 * (256 - (202 >> 4)) * 4) >> 8),
			"spawn HP uses the second roll's fixed-point FFA calculation")
		_check(state.random_delay_byte == 201 and state.random_hp_byte == 202,
			"spawn consumes exactly two random bytes in order")
	var zero_random := RandomState.new(table, 0, 0)
	var zero_roll := Spawn.create(0x11, npc_data, stats, zero_random)
	_check(zero_roll.ok and zero_roll.state.current_hp == 4,
		"zero random high nibble takes the explicit base-HP times-four path")
	var bad := Spawn.create(0x11, PackedByteArray(), stats, random)
	_check(not bad.ok and "24 bytes" in bad.error, "short NPC_DATA is rejected")
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
