extends SceneTree

const Reaction = preload("res://godot/game/npc_damage_reaction.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_entry()
	_test_timer_edges()
	_test_validation()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _state(overrides: Dictionary = {}) -> Dictionary:
	var state := {"collision_flags": 0x97, "default_collision_flags": 0x99,
		"current_behavior": 0, "action_phase": 3, "movement_speed": 2, "saved_speed": 0,
		"damage_timer": 0, "direction": 0x91, "pending_damage": 0x800A}
	state.merge(overrides, true)
	return state

func _test_entry() -> void:
	var original := _state({"current_behavior": 0x1F})
	var result := Reaction.begin(original, 5)
	_check(result.ok and result.state.collision_flags == 0x17 and result.state.damage_timer == 60 and
		result.state.current_behavior == 0 and result.state.action_phase == 0 and
		result.state.saved_speed == 2 and result.state.movement_speed == 1 and result.state.direction == 5 and
		result.snap_to_grid and not result.apply_pending_damage and result.play_sfx == 0x0D,
		"behavior below $20 starts the full snapping/speed/knockback reaction")
	_check(original == _state({"current_behavior": 0x1F}) and result.state.pending_damage == 0x800A,
		"entry leaves input and marked pending damage untouched")
	result = Reaction.begin(_state({"current_behavior": 0x20, "saved_speed": 7}), 8)
	_check(result.ok and not result.snap_to_grid and result.state.current_behavior == 0x20 and
		result.state.action_phase == 3 and result.state.saved_speed == 7 and result.state.movement_speed == 2 and
		result.state.direction == 0x91 and result.state.damage_timer == 60 and result.state.collision_flags == 0x17,
		"behavior at $20 retains its action, speed and direction")
	for flags in [0xA8, 0xA9, 0xAA]:
		result = Reaction.begin(_state({"collision_flags": flags}), 2)
		_check(result.ok and result.state.collision_flags == (0xA9 if flags == 0xA9 else (flags & 15) | 0x10),
			"only exact collision byte $a9 avoids recovering-class replacement: $%02x" % flags)

func _test_timer_edges() -> void:
	var result := Reaction.tick(_state({"damage_timer": 60, "movement_speed": 1}))
	_check(result.ok and result.state.damage_timer == 59 and result.state.current_behavior == 5 and
		not result.apply_pending_damage and result.play_sfx == -1 and not result.snap_to_grid,
		"timer above threshold starts behavior5 without applying damage")
	result = Reaction.tick(_state({"damage_timer": 60, "current_behavior": 6}))
	_check(result.state.current_behavior == 6 and result.state.damage_timer == 58,
		"recovery preserves an already selected behavior")
	result = Reaction.tick(_state({"damage_timer": 45, "movement_speed": 1, "saved_speed": 7}))
	_check(result.state.damage_timer == 44 and result.state.saved_speed == 7 and result.state.direction == 0x91 and
		not result.apply_pending_damage, "landing exactly on $2c waits until the next due tick")
	result = Reaction.tick(result.state)
	_check(result.state.damage_timer == 43 and result.state.movement_speed == 7 and result.state.saved_speed == 0 and
		result.state.direction == 2 and result.apply_pending_damage,
		"equal-threshold restore uses captured speed and reverses after clearing high direction bits")
	result = Reaction.tick(_state({"damage_timer": 45, "movement_speed": 3, "saved_speed": 9, "direction": 0x95}))
	_check(result.state.damage_timer == 42 and result.state.movement_speed == 9 and result.state.direction == 10 and
		result.apply_pending_damage, "crossing below threshold reverses a diagonal and applies marked damage")
	result = Reaction.tick(_state({"damage_timer": 44, "movement_speed": 3, "saved_speed": 0}))
	_check(result.state.movement_speed == 3 and result.state.saved_speed == 0 and result.state.direction == 2,
		"zero saved speed skips only the speed restore, not reversal")
	for timer in [1, 2]:
		result = Reaction.tick(_state({"damage_timer": timer, "collision_flags": 0x13, "movement_speed": 2}))
		_check(result.state.damage_timer == 0 and result.state.collision_flags == 0x93 and result.apply_pending_damage,
			"zero/underflow restores source collision high bits and preserves live low bits: %d" % timer)
	result = Reaction.tick(_state({"damage_timer": 43, "movement_speed": 2}))
	_check(result.state.damage_timer == 41 and not result.apply_pending_damage,
		"below-threshold countdown does not apply pending damage early")
	result = Reaction.tick(_state({"damage_timer": 0}))
	_check(result.state == _state() and not result.apply_pending_damage,
		"zero timer follows the caller's inactive knockback branch")
	result = Reaction.tick(_state({"damage_timer": 45, "movement_speed": 255}))
	_check(result.state.damage_timer == 0 and result.state.direction == 0x91 and result.state.collision_flags == 0x97,
		"unsigned threshold comparison preserves the underflow-to-expiry branch")
	result = Reaction.tick(_state({"damage_timer": 45, "movement_speed": 45, "collision_flags": 0x17}))
	_check(result.state.damage_timer == 0 and result.state.direction == 2 and result.state.collision_flags == 0x17 and
		result.apply_pending_damage, "threshold path reaching zero does not run the distinct collision restore")
	result = Reaction.tick(_state({"damage_timer": 44, "movement_speed": 255, "pending_damage": 10}))
	_check(result.state.damage_timer == 45 and result.state.direction == 2 and not result.apply_pending_damage,
		"equal-threshold subtraction wraps and unmarked damage is not applied")
	result = Reaction.tick(_state({"damage_timer": 60, "movement_speed": 0}))
	_check(result.state.damage_timer == 60, "zero source speed does not invent elapsed recovery time")

func _test_validation() -> void:
	for field in ["collision_flags", "default_collision_flags", "current_behavior", "action_phase",
			"movement_speed", "saved_speed", "damage_timer", "direction", "pending_damage"]:
		var state := _state()
		state.erase(field)
		_check(not Reaction.begin(state, 1).ok and not Reaction.tick(state).ok,
			"missing required field is refused before any mutation: " + field)
	for bad_value in [-1, 256, 1.0, true, "1"]:
		var state := _state({"saved_speed": bad_value})
		var original := state.duplicate(true)
		_check(not Reaction.begin(state, 1).ok and not Reaction.tick(state).ok and state == original,
			"invalid byte is refused transactionally: %s" % str(bad_value))
	_check(not Reaction.tick(_state({"pending_damage": 65536})).ok,
		"pending damage must fit the source word")
	_check(not Reaction.begin(_state(), 1.0).ok, "collision direction rejects lossy numeric conversion")
	var state := _state({"damage_timer": 44})
	var original := state.duplicate(true)
	Reaction.tick(state)
	_check(state == original, "successful timer updates do not mutate their input")

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
