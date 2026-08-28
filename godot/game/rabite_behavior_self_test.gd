extends SceneTree

const RabiteBehavior = preload("res://godot/game/rabite_behavior.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_test_constants()
	_test_behavior_selector()
	_test_tick_boundary()
	_test_invalid_inputs()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_constants() -> void:
	_check(RabiteBehavior.RABITE_NPC_TYPE == 0x11, "Rabite is NPC type $11")
	_check(RabiteBehavior.RABITE_DATA_ADDRESS == 0x60F2, "Rabite data starts at bank 03:$60f2")
	_check(RabiteBehavior.RABITE_STAT_INDEX == 0x11 and
		RabiteBehavior.RABITE_SPEED_FROM_STATS == 0x06,
		"Rabite stat index and speed retain the decoded stat row")
	_check(RabiteBehavior.NPC_RUN_BEHAVIOR_ADDRESS == 0x404A and
		RabiteBehavior.BEHAVIOR_SELECTOR_ADDRESS == 0x41FC,
		"behavior tick and selector addresses are bank-qualified bank 03 anchors")
	_check(RabiteBehavior.BEHAVIOR_TABLE_ADDRESS == 0x563E and
		RabiteBehavior.ACTION_JUMPTABLE_ADDRESS == 0x4C55,
		"opaque behavior/action table anchors are retained")

func _test_behavior_selector() -> void:
	var x_first := RabiteBehavior.select_behavior(100, 100, 108, 108, 1, 99)
	_check(x_first.ok and x_first.selector_offset == 0x12 and
		x_first.behavior_index == 0x10 and x_first.selection_source == "x_proximity",
		"X proximity wins when both axes are within eight source pixels")

	var y_close := RabiteBehavior.select_behavior(100, 100, 120, 108, 1, 99)
	_check(y_close.ok and y_close.selector_offset == 0x13 and y_close.behavior_index == 0x10,
		"Y proximity selects Rabite behavior byte $10")

	var player_not_weaker := RabiteBehavior.select_behavior(0, 0, 20, 20, 50, 50)
	_check(player_not_weaker.ok and player_not_weaker.selector_offset == 0x10 and
		player_not_weaker.behavior_index == 0x0F,
		"far equal-HP selection uses Rabite behavior byte $0f")

	var player_weaker := RabiteBehavior.select_behavior(0, 0, 20, 20, 49, 50)
	_check(player_weaker.ok and player_weaker.selector_offset == 0x11 and
		player_weaker.behavior_index == 0x10,
		"far lower-HP selection uses Rabite behavior byte $10")

func _test_tick_boundary() -> void:
	var waiting := RabiteBehavior.tick(_tick_input(3, 6, 0, 0x10, 0x10))
	_check(waiting.ok and waiting.phase == "waiting" and waiting.next_delay_ticks == 2 and
		waiting.behavior_index == -1 and waiting.candidate_action == -1,
		"npcRunBehavior decrements a nonzero delay and does not select behavior")

	var wrapped := RabiteBehavior.tick(_tick_input(0, 6, 0, 0x10, 0x10))
	_check(wrapped.ok and wrapped.phase == "waiting" and wrapped.next_delay_ticks == 0xFF and
		wrapped.behavior_index == -1,
		"zero delay wraps to $ff before npcRunBehavior tests for expiry")

	var expired := RabiteBehavior.tick(_tick_input(1, 6, 0, 0x10, 0x10))
	_check(expired.ok and expired.phase == "behavior_candidate" and
		expired.next_delay_ticks == 6 and expired.behavior_index == 0x0F and
		expired.selector_offset == 0x10,
		"expired idle Rabite tick reloads speed and selects the health behavior byte")
	_check(expired.candidate_action == 0x6C and expired.behavior_table_column == 0 and
		expired.behavior_table_address == 0x581E and expired.action_is_opaque,
		"explicit random byte selects the evidenced opaque row-0f action")

	var rare_input := _tick_input(1, 6, 0, 0x10, 0x00)
	rare_input.random_byte = 0
	var rare := RabiteBehavior.tick(rare_input)
	_check(rare.ok and rare.behavior_index == 0x0F and rare.behavior_table_column == 16 and
		rare.candidate_action == 0x6C,
		"low random-byte nibble selects the rare half of the same row deterministically")

	var close := _tick_input(1, 6, 0, 0x10, 0xFF)
	close.npc_x = 100
	close.npc_y = 100
	close.player_x = 108
	close.player_y = 100
	var close_result := RabiteBehavior.tick(close)
	_check(close_result.ok and close_result.selector_offset == 0x12 and
		close_result.behavior_index == 0x10,
		"expired tick uses the same X-priority selector boundary")

	var upstream := _tick_input(1, 6, 0, 0x10, 0x10)
	upstream.selector_path_ready = false
	var upstream_result := RabiteBehavior.tick(upstream)
	_check(upstream_result.ok and upstream_result.phase == "upstream_boundary" and
		upstream_result.timer_reload_value == 6 and upstream_result.behavior_index == -1,
		"opaque upstream damage/death/sliding result stops selection without guessing")

func _test_invalid_inputs() -> void:
	var bad_coordinate := RabiteBehavior.select_behavior(-1, 0, 0, 0, 1, 1)
	_check(not bad_coordinate.ok and "coordinates" in bad_coordinate.error,
		"negative source coordinates are rejected explicitly")
	var bad_hp := RabiteBehavior.select_behavior(0, 0, 20, 20, 0x10000, 1)
	_check(not bad_hp.ok and "HP" in bad_hp.error,
		"overflowing HP is rejected explicitly")
	var missing := RabiteBehavior.tick({"delay_ticks": 0})
	_check(not missing.ok and "missing" in missing.error,
		"incomplete tick input is rejected explicitly")
	var active := RabiteBehavior.tick(_tick_input(1, 6, 1, 0x10, 0x10))
	_check(not active.ok and "outside this owner" in active.error,
		"already-active behavior dispatch is rejected at the owner boundary")
	var bad_random := _tick_input(0, 6, 0, 0x10, 0x10)
	bad_random.random_byte = 0x100
	var bad_random_result := RabiteBehavior.tick(bad_random)
	_check(not bad_random_result.ok and "random_byte" in bad_random_result.error,
		"random input outside one byte is rejected explicitly")
	var bad_type := _tick_input(2, 6, 0, 0x10, 0x10)
	bad_type.random_byte = "not-a-byte"
	var bad_type_result := RabiteBehavior.tick(bad_type)
	_check(not bad_type_result.ok and "integer" in bad_type_result.error,
		"non-integer raw input is rejected instead of being coerced")
	var bad_coordinate_type := _tick_input(2, 6, 0, 0x10, 0x10)
	bad_coordinate_type.player_x = "not-a-coordinate"
	var bad_coordinate_type_result := RabiteBehavior.tick(bad_coordinate_type)
	_check(not bad_coordinate_type_result.ok and "player_x" in bad_coordinate_type_result.error,
		"non-integer source coordinates are rejected explicitly")

func _tick_input(delay_ticks: int, movement_speed: int, current_behavior: int,
		player_hp: int, npc_hp: int) -> Dictionary:
	return {
		"delay_ticks": delay_ticks,
		"movement_speed": movement_speed,
		"current_behavior": current_behavior,
		"random_byte": 0x10,
		"selector_path_ready": true,
		"npc_x": 0,
		"npc_y": 0,
		"player_x": 20,
		"player_y": 20,
		"player_hp": player_hp,
		"npc_hp": npc_hp,
	}

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
