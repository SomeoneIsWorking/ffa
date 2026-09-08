extends SceneTree

const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const InputFrame = preload("res://godot/game/input_frame.gd")
const InputTracker = preload("res://godot/game/input_tracker.gd")
const AttackState = preload("res://godot/game/attack_state.gd")
const ActiveAttack = preload("res://godot/game/active_attack.gd")
const CombatResolver = preload("res://godot/game/combat_resolver.gd")
const PlayerState = preload("res://godot/game/player_state.gd")
const PlayerStatus = preload("res://godot/game/player_status.gd")
const FixedStepDriver = preload("res://godot/game/fixed_step_driver.gd")

var _checks: int = 0
var _failures: int = 0

class TestNavigation extends RefCounted:
	var floor_value: Variant = 0.0
	var requests: int = 0

	func floor_for_step(_from: Vector3, _destination: Vector3) -> Variant:
		requests += 1
		return floor_value

class TestTicker extends RefCounted:
	var calls: int = 0

	func tick() -> void:
		calls += 1

func _init() -> void:
	_test_shared_voxel_scale()
	_test_input_edges()
	_test_player_tick_and_direction_priority()
	_test_attack_gates_and_completion()
	_test_active_attack_timeline()
	_test_first_attack_hit()
	_test_fixed_step_driver()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)

func _test_shared_voxel_scale() -> void:
	_check(VoxelScale.VOXELS_PER_CELL == 16, "world density remains sixteen voxels per cell")
	_check(is_equal_approx(VoxelScale.VOXEL_SIZE, 1.0 / 16.0), "player scale is one sixteenth of a world cell")
	_check(VoxelScale.is_aligned(2.0 + 3.0 / 16.0), "the shared alignment predicate accepts a voxel coordinate")
	_check(is_equal_approx(VoxelScale.snap(0.3), 5.0 / 16.0), "shared snapping rounds to the same voxel lattice")

func _test_input_edges() -> void:
	var tracker: RefCounted = InputTracker.new()
	var first: RefCounted = tracker.sample(InputFrame.A)
	var held: RefCounted = tracker.sample(InputFrame.A)
	var released: RefCounted = tracker.sample(0)
	var pressed_again: RefCounted = tracker.sample(InputFrame.A)
	var item: RefCounted = tracker.sample(InputFrame.ITEM)
	var spell: RefCounted = tracker.sample(InputFrame.SPELL)
	_check(first.has_attack_edge(), "first A sample produces an attack edge")
	_check(held.newly_pressed_buttons == 0 and not held.has_attack_edge(), "held A does not repeat its edge")
	_check(released.newly_pressed_buttons == 0, "release carries no newly pressed button")
	_check(pressed_again.has_attack_edge(), "A produces a new edge after release")
	_check(item.newly_pressed_buttons == InputFrame.ITEM and not item.has_attack_edge(),
		"the native item action has its own edge without entering the attack path")
	_check(spell.newly_pressed_buttons == InputFrame.SPELL and not spell.has_attack_edge(),
		"the native spell action has its own edge without entering the attack path")

func _test_player_tick_and_direction_priority() -> void:
	var navigation := TestNavigation.new()
	navigation.floor_value = 2.0
	var player: RefCounted = PlayerState.new(Vector3(1.0, 0.0, 1.0))
	var query := Callable(navigation, "floor_for_step")
	player.tick(InputFrame.RIGHT | InputFrame.DOWN, query)
	_check(is_equal_approx(player.position.x, 1.0 + VoxelScale.VOXEL_SIZE), "right wins over down on one fixed tick")
	_check(is_equal_approx(player.position.z, 1.0), "the losing diagonal axis is unchanged")
	_check(player.position.y == 2.0 and player.facing == PlayerState.Facing.EAST, "successful step applies floor and facing")
	_check(player.walking and player.tick_count == 1 and navigation.requests == 1 and
		player.runtime_direction_byte == 0x91, "successful tick reports movement, direction byte, and one query")

	navigation.floor_value = null
	player.tick(InputFrame.UP, query)
	_check(player.facing == PlayerState.Facing.NORTH and player.runtime_direction_byte == 0x14,
		"blocked movement still changes facing and clears the direction request bit")
	_check(not player.walking and is_equal_approx(player.position.z, 1.0), "blocked movement changes neither position nor walking")
	_check(player.apply_shield_contact_direction(0x54) and player.runtime_direction_byte == 0x54 and
		not player.apply_shield_contact_direction(0x51),
		"shield contact can set bit $40 only on the player's live facing direction")
	_check(player.set_facing(PlayerState.Facing.WEST) and player.facing == PlayerState.Facing.WEST and
		player.runtime_direction_byte == 0x02 and not player.set_facing(4),
		"restoring a facing resets the transient runtime direction byte")
	_check(player.apply_script_touch(Vector3(2.0, 3.0, 4.0), 0x08) and
		player.position == Vector3(2.0, 3.0, 4.0) and player.facing == PlayerState.Facing.SOUTH and
		player.runtime_direction_byte == 0x08 and not player.apply_script_touch(Vector3.ZERO, 0x03),
		"source script-touch projection updates position and accepts only cardinal FFA direction bytes")
	navigation.floor_value = 5.0
	_check(player.apply_gridless_position(Vector3(3.0, 0.0, 4.0), 0x65, query) and
		player.position == Vector3(3.0, 5.0, 4.0) and player.facing == PlayerState.Facing.EAST and
		player.runtime_direction_byte == 0x65,
		"gridless source motion preserves diagonal direction bits while presenting the source-priority facing")
	player.tick(0, query)
	_check(not player.walking and navigation.requests == 3, "idle movement does not query geometry")

func _test_attack_gates_and_completion() -> void:
	var navigation := TestNavigation.new()
	var player: RefCounted = PlayerState.new()
	var query := Callable(navigation, "floor_for_step")
	_check(player.tick(InputFrame.A, query), "new A edge requests the weapon/item dispatch")
	_check(player.attack.main_state == AttackState.State.ATTACK, "new A edge enters attack state")
	_check(not player.tick(InputFrame.A, query), "held A does not dispatch repeatedly")
	player.finish_attack_dispatch(false)
	_check(player.attack.main_state == AttackState.State.NORMAL, "zero dispatcher return restores normal state")
	player.tick(0, query)
	_check(not player.tick(InputFrame.A, query, true), "active attack objects suppress a new edge")
	player.tick(0, query)
	_check(not player.tick(InputFrame.A, query, false, PlayerStatus.MOOGLE),
		"Moogle's projected special flag suppresses a new action edge")

func _test_fixed_step_driver() -> void:
	var driver: RefCounted = FixedStepDriver.new()
	var ticker := TestTicker.new()
	var callback := Callable(ticker, "tick")
	var ticks: int = driver.advance(FixedStepDriver.STEP_SECONDS * 2.25, callback)
	_check(ticks == 2, "driver reports exactly two due fixed ticks")
	_check(ticker.calls == 2, "driver invokes the tick callback once per due fixed tick")
	_check(driver.tick_count == 2 and driver.accumulator > FixedStepDriver.STEP_SECONDS * 0.2,
			"driver preserves the fractional remainder")

func _test_active_attack_timeline() -> void:
	_check(ActiveAttack.normal_stream_index(0, true) == 0 and
		ActiveAttack.normal_stream_index(3, true) == 3 and
		ActiveAttack.normal_stream_index(0, false) == 4 and
		ActiveAttack.normal_stream_index(3, false) == 7,
		"normal FFA attack selection maps holding and standing streams by facing")
	_check(ActiveAttack.special_stream_index(0, true) == 8 and
		ActiveAttack.special_stream_index(3, true) == 11 and
		ActiveAttack.special_stream_index(0, false) == 12 and
		ActiveAttack.special_stream_index(3, false) == 15,
		"full-Will FFA attack selection maps special holding and standing streams by facing")
	var attack: RefCounted = ActiveAttack.new()
	var definition := {"ok": true, "speed_ticks": 4}
	var program := {"records": [
		{"source_x_offset": 16, "source_y_offset": 3, "control": 0x91},
		{"source_x_offset": -10, "source_y_offset": -2, "control": 0x50},
	]}
	_check(attack.begin(definition, program, 3, Vector3(2.0, 1.0, 4.0)),
			"attack timeline installs the first stream record immediately")
	_check(attack.current_step == 0 and is_equal_approx(attack.current_source_position.x, 3.0),
			"attack timeline maps source X offsets onto the shared voxel scale")
	for _tick in 3:
		_check(not attack.tick(), "attack frame waits for its four-tick speed period")
	_check(attack.tick() and attack.current_step == 1, "attack frame advances on the fourth logic tick")
	for _tick in 4:
		attack.tick()
	_check(not attack.active and attack.current_record.is_empty(), "attack timeline ends at stream completion")

func _test_first_attack_hit() -> void:
	var attack := {
		"object_id": 0,
		"collision_flags": 0x48,
		"range_pixels": 10,
		"position": Vector3(8.0, 4.0, 6.0),
		"direction": 0x04,
	}
	var targets: Array[Dictionary] = [
		{"object_id": 8, "collision_flags": 0x91, "position": Vector3(8.5, 4.0, 6.0)},
		{"object_id": 7, "collision_flags": 0x91, "position": Vector3(8.5, 4.0, 6.0)},
	]
	var hit := CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.hit and hit.target_id == 7, "Godot attack resolver preserves FFA object-ID scan order")
	targets[1].position = Vector3(9.0, 4.0, 6.0)
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.hit and hit.target_id == 8, "Godot attack resolver skips an out-of-range earlier target")
	targets[0].collision_flags = 0x30
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(not hit.hit, "Godot attack resolver rejects non-attackable target classes")
	targets[0].collision_flags = 0x91
	targets[0]["active"] = false
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(not hit.hit, "Godot attack resolver skips a target after native death")
	targets = [{"object_id": 7, "collision_flags": 0x91,
		"position": Vector3(8.5, 4.0, 6.0), "has_shield": true, "direction": 0x02}]
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.hit and hit.shielded and hit.collision_direction == 0x02,
		"FFA shield blocks when target facing overlaps the dominant target-to-attack direction")
	targets[0]["direction"] = 0x01
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.hit and not hit.shielded,
		"FFA shield does not block when the shielded target faces away from that direction")
	targets[0]["position"] = Vector3(8.5, 4.0, 6.5)
	targets[0]["direction"] = 0x04
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.shielded and hit.collision_direction == 0x06,
		"a cardinal target facing can overlap one axis of the target-to-attack diagonal")
	targets[0]["direction"] = 0x96
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.hit and hit.shielded and hit.collision_direction == 0x06,
		"npcTestShield intersects the complete object direction byte, including a recovered diagonal")
	targets[0]["position"] = attack.position
	targets[0]["direction"] = 0x08
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.shielded and hit.collision_direction == 0x08,
		"same-position shield checks use the target object's facing direction")
	targets[0]["has_shield"] = false
	hit = CombatResolver.first_player_attack_hit(attack, targets)
	_check(hit.hit and not hit.shielded, "a target without stat-row shield bit $40 never blocks")
