extends SceneTree

const TargetState = preload("res://godot/game/target_state.gd")

var _checks: int = 0
var _failures: int = 0

func _init() -> void:
	_test_constants()
	_test_decode_and_mutation()
	_test_invalid_inputs()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_constants() -> void:
	_check(TargetState.NPC_RUNTIME_BASE == 0xC4E0, "runtime table uses WRAM base $c4e0")
	_check(TargetState.NPC_RUNTIME_RECORD_SIZE == 0x18, "runtime records use the evidenced $18 stride")
	_check(TargetState.NPC_RUNTIME_RECORD_COUNT == 8, "runtime table has eight records")
	_check(TargetState.NPC_STATS_TABLE_BASE == 0x59FE, "stat table keeps the evidenced bank address")
	_check(TargetState.NPC_STATS_RECORD_SIZE == 0x0E, "stat records use the evidenced 14-byte stride")
	_check(TargetState.RUNTIME_CURRENT_HP_OFFSET == 0x0C and
		TargetState.RUNTIME_PENDING_DAMAGE_OFFSET == 0x0E,
		"HP and deferred damage retain their WRAM offsets")
	_check(TargetState.RUNTIME_DELAY_OFFSET == 0x01 and TargetState.RUNTIME_DAMAGE_TIMER_OFFSET == 0x08,
		"behavior delay and damage/knockback timer retain separate WRAM offsets")

func _test_decode_and_mutation() -> void:
	var slot := 3
	var wram := PackedByteArray()
	wram.resize(TargetState.NPC_RUNTIME_BASE + TargetState.NPC_RUNTIME_RECORD_COUNT *
		TargetState.NPC_RUNTIME_RECORD_SIZE)
	var address := TargetState.NPC_RUNTIME_BASE + slot * TargetState.NPC_RUNTIME_RECORD_SIZE
	wram[address + TargetState.RUNTIME_OBJECT_ID_OFFSET] = 0x0B
	wram[address + TargetState.RUNTIME_DELAY_OFFSET] = 0x02
	wram[address + TargetState.RUNTIME_DAMAGE_TIMER_OFFSET] = 0x3C
	wram[address + TargetState.RUNTIME_SAVED_SPEED_OFFSET] = 11
	wram[address + TargetState.RUNTIME_SPEED_OFFSET] = 0x07
	wram[address + TargetState.RUNTIME_PENDING_POSE_OFFSET] = 0x03
	wram[address + TargetState.RUNTIME_ACTION_COUNTER_OFFSET] = 0x06
	wram[address + TargetState.RUNTIME_STATUS_FLAGS_OFFSET] = 0xC0
	_write_u16_le(wram, address + TargetState.RUNTIME_CURRENT_HP_OFFSET, 0x1234)
	_write_u16_le(wram, address + TargetState.RUNTIME_PENDING_DAMAGE_OFFSET, 0x0056)
	_write_u16_le(wram, address + TargetState.RUNTIME_STATS_POINTER_OFFSET, 0x5B24)
	_write_u16_le(wram, address + TargetState.RUNTIME_DATA_POINTER_OFFSET, 0x6120)

	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	stats[TargetState.STATS_MOVEMENT_SPEED_OFFSET] = 9
	stats[TargetState.STATS_WEAKNESS_MASK_OFFSET] = 0xA5
	stats[TargetState.STATS_IMMUNITY_MASK_OFFSET] = 0x12
	stats[TargetState.STATS_TOUCH_DAMAGE_ELEMENTS_OFFSET] = 0x43
	stats[TargetState.STATS_TOUCH_DAMAGE_OFFSET] = 0x17
	stats[TargetState.STATS_PHYSICAL_DEFENSE_OFFSET] = 0x2A
	stats[TargetState.STATS_MAGICAL_DEFENSE_OFFSET] = 0x39
	stats[TargetState.STATS_TOUCH_STATUS_OFFSET] = 0x09

	var decoded: Dictionary = TargetState.from_wram(wram, slot, stats)
	_check(decoded.ok, "valid runtime and stat records decode")
	if not decoded.ok:
		return
	var target: RefCounted = decoded.state
	_check(target.is_valid, "decoded target is explicitly valid")
	_check(target.runtime_slot == slot and target.runtime_address == address,
		"runtime slot resolves with the exact WRAM stride")
	_check(target.object_id == 0x0B and target.current_hp == 0x1234 and
		target.pending_damage == 0x0056 and target.damage_timer == 0x3C and target.behavior_delay == 0x02 and
		target.movement_speed == 0x07 and target.pending_pose_selector == 0x03 and
		target.action_counter == 0x06 and target.saved_speed == 11 and
		target.status_flags == 0xC0 and target.is_muted and target.is_sleeping,
		"runtime fields remain separate and little-endian")
	_check(target.physical_defense == 0x2A and target.magical_defense == 0x39,
		"physical and magical defense remain separate stat fields")
	_check(target.weakness_mask == 0xA5 and target.immunity_mask == 0x12,
		"weakness and immunity masks remain separate")
	_check(target.touch_damage_elements == 0x43 and target.touch_damage == 0x17 and
		target.touch_status_effect == 0x09 and target.has_shield,
		"touch metadata preserves the raw mask, damage, status, and shield bit")
	_check(target.stats_table_pointer == 0x5B24 and target.npc_data_pointer == 0x6120,
		"runtime stat/data pointers are retained without resolving them here")

	_check(target.set_current_hp(0x4321) and target.current_hp == 0x4321,
		"current HP accepts an unsigned 16-bit runtime update")
	_check(target.set_pending_damage(0x0042) and target.pending_damage == 0x0042,
		"pending damage accepts an unsigned 16-bit runtime update")
	_check(target.set_damage_timer(0x20) and target.damage_timer == 0x20,
		"damage timer accepts an unsigned 8-bit runtime update")
	_check(target.set_saved_speed(3) and target.saved_speed == 3 and not target.set_saved_speed(256) and
		target.saved_speed == 3, "saved recovery speed has independent bounded storage")
	_check(target.set_behavior_delay(0x20) and target.behavior_delay == 0x20,
		"behavior delay accepts an unsigned 8-bit runtime update")
	_check(target.set_movement_speed(0x04) and target.movement_speed == 0x04,
		"movement speed accepts an unsigned 8-bit runtime update")
	_check(target.default_movement_speed == 9,
		"decoded stat speed survives runtime speed changes independently")
	_check(target.set_pending_pose_selector(0x01) and target.pending_pose_selector == 0x01 and
		target.consume_pending_pose_selector() == 0x01 and target.pending_pose_selector == 0xFF,
		"pending pose selector is consumed once like call_03_425b")
	_check(target.set_action_counter(0x22) and target.action_counter == 0x22,
		"cadenced actions retain their independent unsigned runtime counter")
	var status_added: Dictionary = target.add_status_flags(0xC0)
	_check(status_added.ok and status_added.added == 0 and target.status_flags == 0xC0 and
		not target.add_status_flags(0x100).ok,
		"NPC status mutation is bounded and preserves already-set runtime bits")
	_check(target.set_movement_speed(0x07), "movement speed fixture restores the decoded value")
	_check(not target.set_current_hp(-1) and target.validation_error != "" and
		target.current_hp == 0x4321, "invalid HP is rejected without corrupting state")
	_check(not target.set_pending_damage(0x10000) and target.pending_damage == 0x0042,
		"invalid deferred damage is rejected without corrupting state")
	_check(not target.set_damage_timer(0x100) and target.damage_timer == 0x20,
		"invalid damage timer is rejected without corrupting state")
	_check(target.set_current_hp(5) and target.set_pending_damage(8),
		"damage application fixture accepts a pending value")
	var applied: Dictionary = target.apply_pending_damage()
	_check(applied.ok and applied.applied == 8 and applied.killed and target.current_hp == 0 and
		target.pending_damage == 0, "deferred damage clears and saturates HP at zero")
	var empty_application: Dictionary = target.apply_pending_damage()
	_check(empty_application.ok and empty_application.applied == 0 and not empty_application.killed,
		"an empty deferred-damage field is a no-op")
	_check(target.set_current_hp(5) and target.set_behavior_delay(1) and target.queue_damage(8) and
		target.pending_damage == 0x8008,
		"queue_damage installs the FFA pending-damage marker")
	var timer_application: Dictionary = target.tick_behavior_timer()
	_check(timer_application.ok and not timer_application.damage_applied and
		target.current_hp == 5 and target.pending_damage == 0x8008 and timer_application.behavior_delay == 7,
		"behavior timer only reloads cadence; damage recovery owns the HP-application event")

func _test_invalid_inputs() -> void:
	var stats := PackedByteArray()
	stats.resize(TargetState.NPC_STATS_RECORD_SIZE)
	var minimum_wram := PackedByteArray()
	minimum_wram.resize(TargetState.NPC_RUNTIME_BASE + TargetState.NPC_RUNTIME_RECORD_COUNT *
		TargetState.NPC_RUNTIME_RECORD_SIZE)
	var bad_slot: Dictionary = TargetState.from_wram(minimum_wram, -1, stats)
	_check(not bad_slot.ok and "runtime slot" in bad_slot.error, "negative runtime slot fails explicitly")
	var bad_stats := PackedByteArray()
	var short_stats: Dictionary = TargetState.from_wram(minimum_wram, 0, bad_stats)
	_check(not short_stats.ok and "14-byte" in short_stats.error,
		"short stat record fails explicitly")
	var oversized_stats := PackedByteArray()
	oversized_stats.resize(TargetState.NPC_STATS_RECORD_SIZE + 1)
	var wrong_stride: Dictionary = TargetState.from_wram(minimum_wram, 0, oversized_stats)
	_check(not wrong_stride.ok and "exactly" in wrong_stride.error,
		"stat records with the wrong stride fail explicitly")
	var short_wram := PackedByteArray()
	short_wram.resize(TargetState.NPC_RUNTIME_BASE + TargetState.NPC_RUNTIME_RECORD_SIZE - 1)
	var truncated: Dictionary = TargetState.from_wram(short_wram, 0, stats)
	_check(not truncated.ok and "WRAM image" in truncated.error,
		"truncated runtime table fails explicitly")
	minimum_wram[TargetState.NPC_RUNTIME_BASE + TargetState.RUNTIME_OBJECT_ID_OFFSET] = 0xFF
	var empty: Dictionary = TargetState.from_wram(minimum_wram, 0, stats)
	_check(not empty.ok and "empty" in empty.error, "the FFA empty object sentinel is rejected")
	var uninitialized: RefCounted = TargetState.new()
	_check(not uninitialized.is_valid and uninitialized.validation_error != "",
		"an uninitialized target cannot masquerade as valid state")
	_check(not uninitialized.set_behavior_delay(1), "invalid state mutation fails explicitly")
	var invalid_application: Dictionary = uninitialized.apply_pending_damage()
	_check(not invalid_application.ok and "invalid" in invalid_application.error,
		"invalid target state cannot apply deferred damage")

func _write_u16_le(bytes: PackedByteArray, offset: int, value: int) -> void:
	bytes[offset] = value & 0xFF
	bytes[offset + 1] = (value >> 8) & 0xFF

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
