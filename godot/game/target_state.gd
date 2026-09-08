class_name FfaTargetState
extends RefCounted

## FFA's NPC runtime records live in WRAM.  The stat record is supplied separately because its
## banked pointer needs an asset/memory owner; this class only models the decoded target state.
const NPC_RUNTIME_BASE: int = 0xC4E0
const NPC_RUNTIME_RECORD_SIZE: int = 0x18
const NPC_RUNTIME_RECORD_COUNT: int = 8

const RUNTIME_OBJECT_ID_OFFSET: int = 0x00
const RUNTIME_DELAY_OFFSET: int = 0x01
const RUNTIME_SPEED_OFFSET: int = 0x02
const RUNTIME_PENDING_POSE_OFFSET: int = 0x03
const RUNTIME_ACTION_COUNTER_OFFSET: int = 0x07
const RUNTIME_DAMAGE_TIMER_OFFSET: int = 0x08
const RUNTIME_SAVED_SPEED_OFFSET: int = 0x09
const RUNTIME_STATUS_FLAGS_OFFSET: int = 0x0A
const RUNTIME_CURRENT_HP_OFFSET: int = 0x0C
const RUNTIME_PENDING_DAMAGE_OFFSET: int = 0x0E
const RUNTIME_STATS_POINTER_OFFSET: int = 0x10
const RUNTIME_DATA_POINTER_OFFSET: int = 0x12

const NPC_STATS_TABLE_BASE: int = 0x59FE
const NPC_STATS_RECORD_SIZE: int = 0x0E
const STATS_MOVEMENT_SPEED_OFFSET: int = 0x00
const STATS_WEAKNESS_MASK_OFFSET: int = 0x03
const STATS_IMMUNITY_MASK_OFFSET: int = 0x04
const STATS_TOUCH_DAMAGE_ELEMENTS_OFFSET: int = 0x05
const STATS_TOUCH_DAMAGE_OFFSET: int = 0x06
const STATS_PHYSICAL_DEFENSE_OFFSET: int = 0x07
const STATS_MAGICAL_DEFENSE_OFFSET: int = 0x08
const STATS_TOUCH_STATUS_OFFSET: int = 0x0B
const TOUCH_SHIELD_BIT: int = 6
const STATUS_MUTE_BIT: int = 6
const STATUS_SLEEP_BIT: int = 7

var runtime_slot: int:
	get:
		return _runtime_slot

var runtime_address: int:
	get:
		return _runtime_address

var object_id: int:
	get:
		return _object_id

var current_hp: int:
	get:
		return _current_hp

var pending_damage: int:
	get:
		return _pending_damage

var physical_defense: int:
	get:
		return _physical_defense

var magical_defense: int:
	get:
		return _magical_defense

var weakness_mask: int:
	get:
		return _weakness_mask

var immunity_mask: int:
	get:
		return _immunity_mask

var touch_damage_elements: int:
	get:
		return _touch_damage_elements

var touch_damage: int:
	get:
		return _touch_damage

var touch_status_effect: int:
	get:
		return _touch_status_effect

var has_shield: bool:
	get:
		return _has_shield

var damage_timer: int:
	get:
		return _damage_timer

var saved_speed: int:
	get:
		return _saved_speed

var behavior_delay: int:
	get:
		return _behavior_delay

var movement_speed: int:
	get:
		return _movement_speed

var default_movement_speed: int:
	get:
		return _default_movement_speed

var pending_pose_selector: int:
	get:
		return _pending_pose_selector

var action_counter: int:
	get:
		return _action_counter

var status_flags: int:
	get:
		return _status_flags

var is_muted: bool:
	get:
		return (_status_flags & (1 << STATUS_MUTE_BIT)) != 0

var is_sleeping: bool:
	get:
		return (_status_flags & (1 << STATUS_SLEEP_BIT)) != 0

var stats_table_pointer: int:
	get:
		return _stats_table_pointer

var npc_data_pointer: int:
	get:
		return _npc_data_pointer

var is_valid: bool:
	get:
		return _is_valid

var validation_error: String:
	get:
		return _validation_error

var _runtime_slot: int = -1
var _runtime_address: int = 0
var _object_id: int = 0
var _current_hp: int = 0
var _pending_damage: int = 0
var _physical_defense: int = 0
var _magical_defense: int = 0
var _weakness_mask: int = 0
var _immunity_mask: int = 0
var _touch_damage_elements: int = 0
var _touch_damage: int = 0
var _touch_status_effect: int = 0
var _has_shield: bool = false
var _damage_timer: int = 0
var _saved_speed: int = 0
var _behavior_delay: int = 0
var _movement_speed: int = 0
var _default_movement_speed: int = 0
var _pending_pose_selector: int = 0xFF
var _action_counter: int = 0
var _status_flags: int = 0
var _stats_table_pointer: int = 0
var _npc_data_pointer: int = 0
var _is_valid: bool = false
var _validation_error: String = "not decoded from an FFA NPC runtime record"

## Decode one NPC runtime slot plus the stat record selected by its banked pointer.
##
## `wram` is indexed by Game Boy CPU address. `stats_record` is exactly one 14-byte entry from
## npcStatsTable; resolving the banked pointer is intentionally outside this state owner.
static func from_wram(wram: PackedByteArray, slot: int, stats_record: PackedByteArray) -> Dictionary:
	var state := new()
	if slot < 0 or slot >= NPC_RUNTIME_RECORD_COUNT:
		return _failure("runtime slot %d is outside 0..%d" % [slot, NPC_RUNTIME_RECORD_COUNT - 1])
	if wram.size() < NPC_RUNTIME_BASE + NPC_RUNTIME_RECORD_COUNT * NPC_RUNTIME_RECORD_SIZE:
		return _failure("WRAM image is shorter than the complete NPC runtime table")
	if stats_record.size() != NPC_STATS_RECORD_SIZE:
		return _failure("NPC stat record must be exactly its 14-byte stride")

	var address := NPC_RUNTIME_BASE + slot * NPC_RUNTIME_RECORD_SIZE
	var object_id_value := int(wram[address + RUNTIME_OBJECT_ID_OFFSET])
	if object_id_value == 0xFF:
		return _failure("runtime slot %d is empty (object ID $ff)" % slot)

	state._install(
		slot,
		address,
		object_id_value,
		_read_u16_le(wram, address + RUNTIME_CURRENT_HP_OFFSET),
		_read_u16_le(wram, address + RUNTIME_PENDING_DAMAGE_OFFSET),
		int(stats_record[STATS_PHYSICAL_DEFENSE_OFFSET]),
		int(stats_record[STATS_MAGICAL_DEFENSE_OFFSET]),
		int(stats_record[STATS_WEAKNESS_MASK_OFFSET]),
		int(stats_record[STATS_IMMUNITY_MASK_OFFSET]),
		int(stats_record[STATS_TOUCH_DAMAGE_ELEMENTS_OFFSET]),
		int(stats_record[STATS_TOUCH_DAMAGE_OFFSET]),
		int(stats_record[STATS_TOUCH_STATUS_OFFSET]),
		int(wram[address + RUNTIME_DAMAGE_TIMER_OFFSET]),
		int(wram[address + RUNTIME_DELAY_OFFSET]),
		int(wram[address + RUNTIME_SPEED_OFFSET]),
		int(stats_record[STATS_MOVEMENT_SPEED_OFFSET]),
		int(wram[address + RUNTIME_PENDING_POSE_OFFSET]),
		int(wram[address + RUNTIME_ACTION_COUNTER_OFFSET]),
		int(wram[address + RUNTIME_STATUS_FLAGS_OFFSET]),
		_read_u16_le(wram, address + RUNTIME_STATS_POINTER_OFFSET),
		_read_u16_le(wram, address + RUNTIME_DATA_POINTER_OFFSET),
		int(wram[address + RUNTIME_SAVED_SPEED_OFFSET]))
	return {"ok": true, "state": state}

## Construct a native target after setup has decoded the same fields that spawnNPC writes. This is
## the non-ROM counterpart to from_wram; it keeps the WRAM-shaped owner while avoiding a fake WRAM
## image in the shipping session.
static func from_native_values(slot: int, object_id_value: int, current_hp_value: int,
		behavior_delay_value: int, movement_speed_value: int, status_flags_value: int, stats_pointer_value: int,
		data_pointer_value: int, stats_record: PackedByteArray, damage_timer_value: int = 0,
		pending_pose_value: int = 0xFF, action_counter_value: int = 0, saved_speed_value: int = 0) -> Dictionary:
	var state := new()
	if slot < 0 or slot >= NPC_RUNTIME_RECORD_COUNT:
		return _failure("runtime slot %d is outside 0..%d" % [slot, NPC_RUNTIME_RECORD_COUNT - 1])
	if not _is_u8(object_id_value) or object_id_value == 0xFF:
		return _failure("native object ID must be an unsigned byte other than $ff")
	if (not _is_u16(current_hp_value) or not _is_u8(behavior_delay_value) or
		not _is_u8(movement_speed_value) or not _is_u8(status_flags_value)):
		return _failure("native target runtime values are outside their byte widths")
	if not _is_u8(damage_timer_value) or not _is_u8(pending_pose_value) or \
		not _is_u8(action_counter_value) or not _is_u8(saved_speed_value):
		return _failure("native damage timer, saved speed, pending pose selector, and action counter must be unsigned bytes")
	if not _is_u16(stats_pointer_value) or not _is_u16(data_pointer_value):
		return _failure("native target pointers must be unsigned 16-bit values")
	if stats_record.size() != NPC_STATS_RECORD_SIZE:
		return _failure("NPC stat record must be exactly its 14-byte stride")
	var address := NPC_RUNTIME_BASE + slot * NPC_RUNTIME_RECORD_SIZE
	state._install(slot, address, object_id_value, current_hp_value, 0,
		int(stats_record[STATS_PHYSICAL_DEFENSE_OFFSET]), int(stats_record[STATS_MAGICAL_DEFENSE_OFFSET]),
		int(stats_record[STATS_WEAKNESS_MASK_OFFSET]), int(stats_record[STATS_IMMUNITY_MASK_OFFSET]),
		int(stats_record[STATS_TOUCH_DAMAGE_ELEMENTS_OFFSET]), int(stats_record[STATS_TOUCH_DAMAGE_OFFSET]),
		int(stats_record[STATS_TOUCH_STATUS_OFFSET]), damage_timer_value, behavior_delay_value,
		movement_speed_value, int(stats_record[STATS_MOVEMENT_SPEED_OFFSET]), pending_pose_value, action_counter_value,
		status_flags_value,
		stats_pointer_value, data_pointer_value, saved_speed_value)
	return {"ok": true, "state": state}

## HP, deferred damage, and the damage timer are mutable runtime values. No damage formula or
## application policy belongs here; callers provide already-decoded values from the FFA state.
func set_current_hp(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u16(value):
		return _reject("current_hp must be an unsigned 16-bit value")
	_current_hp = value
	return true

func set_pending_damage(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u16(value):
		return _reject("pending_damage must be an unsigned 16-bit value")
	_pending_damage = value
	return true

## Queue one hit exactly as processHitNpc does: bit 15 marks the runtime value for damageNpc.
## The scalar itself remains limited to the lower 15 bits because damageNpc clears that marker
## before calling subHPNpc.
func queue_damage(value: int) -> bool:
	if not _can_mutate():
		return false
	if value < 0 or value > 0x7FFF:
		return _reject("queued damage must fit the lower 15 bits")
	_pending_damage = value | 0x8000
	return true

func set_damage_timer(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u8(value):
		return _reject("damage_timer must be an unsigned 8-bit value")
	_damage_timer = value
	return true

func set_saved_speed(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u8(value):
		return _reject("saved_speed must be an unsigned 8-bit value")
	_saved_speed = value
	return true

func set_behavior_delay(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u8(value):
		return _reject("behavior_delay must be an unsigned 8-bit value")
	_behavior_delay = value
	return true

func set_movement_speed(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u8(value):
		return _reject("movement_speed must be an unsigned 8-bit value")
	_movement_speed = value
	return true

func set_pending_pose_selector(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u8(value):
		return _reject("pending_pose_selector must be an unsigned 8-bit value")
	_pending_pose_selector = value
	return true

## call_03_425b consumes the transient runtime +3 override once, before dispatching the next
## ready behavior tick. The returned byte indexes NPC_DATA's six pose-selector bytes.
func consume_pending_pose_selector() -> int:
	if not _can_mutate():
		return 0xFF
	var value := _pending_pose_selector
	if value != 0xFF:
		_pending_pose_selector = 0xFF
	return value

func set_action_counter(value: int) -> bool:
	if not _can_mutate():
		return false
	if not _is_u8(value):
		return _reject("action_counter must be an unsigned 8-bit value")
	_action_counter = value
	return true

func add_status_flags(mask: int) -> Dictionary:
	if not _can_mutate():
		return _failure(_validation_error)
	if not _is_u8(mask):
		return _failure("NPC status mask must be an unsigned byte")
	var previous := _status_flags
	_status_flags |= mask
	return {"ok": true, "previous": previous, "added": _status_flags & ~previous,
		"status_flags": _status_flags}

## Advance the delay byte used by npcRunBehavior at bank03:$404a. At one, the ROM decrements to
## zero and reloads movement speed. The actor's damage-recovery phase separately consumes +8
## and decides when marked damage applies; a due behavior tick alone does not apply damage.
func tick_behavior_timer() -> Dictionary:
	if not _can_mutate():
		return {"ok": false, "error": _validation_error}
	if _behavior_delay != 1:
		_behavior_delay = (_behavior_delay - 1) & 0xFF
		return {"ok": true, "phase": "waiting", "damage_applied": false, "behavior_delay": _behavior_delay}
	_behavior_delay = _movement_speed
	return {"ok": true, "phase": "ready", "damage_applied": false, "behavior_delay": _behavior_delay}

## Apply the already-decoded deferred damage exactly as damageNpc does at bank03:$48d7.
## Damage calculation, shields, and elemental policy belong to the caller; this only clears the
## pending field and performs the saturating HP subtraction in subHPNpc at bank03:$4a0b.
func apply_pending_damage() -> Dictionary:
	if not _can_mutate():
		return {"ok": false, "error": _validation_error}
	var damage := _pending_damage & 0x7FFF
	_pending_damage = 0
	if damage == 0:
		return {"ok": true, "applied": 0, "killed": false}
	_current_hp = maxi(_current_hp - damage, 0)
	return {"ok": true, "applied": damage, "killed": _current_hp == 0}

func _install(slot: int, address: int, object_id_value: int, hp: int, deferred_damage: int,
		physical: int, magical: int, weaknesses: int, immunities: int, touch_elements: int,
		touch_value: int, touch_status: int, damage_timer: int, behavior_delay: int, movement_speed: int,
		default_speed: int, pending_pose: int, action_counter_value: int, status: int, stats_pointer: int,
		data_pointer: int, saved_speed_value: int) -> void:
	_runtime_slot = slot
	_runtime_address = address
	_object_id = object_id_value
	_current_hp = hp
	_pending_damage = deferred_damage
	_physical_defense = physical
	_magical_defense = magical
	_weakness_mask = weaknesses
	_immunity_mask = immunities
	_touch_damage_elements = touch_elements
	_touch_damage = touch_value
	_touch_status_effect = touch_status
	_has_shield = (touch_elements & (1 << TOUCH_SHIELD_BIT)) != 0
	_damage_timer = damage_timer
	_saved_speed = saved_speed_value
	_behavior_delay = behavior_delay
	_movement_speed = movement_speed
	_default_movement_speed = default_speed
	_pending_pose_selector = pending_pose
	_action_counter = action_counter_value
	_status_flags = status
	_stats_table_pointer = stats_pointer
	_npc_data_pointer = data_pointer
	_is_valid = true
	_validation_error = ""

func _can_mutate() -> bool:
	if _is_valid:
		return true
	_validation_error = "cannot mutate an invalid target state"
	return false

func _reject(message: String) -> bool:
	_validation_error = message
	return false

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _read_u16_le(bytes: PackedByteArray, offset: int) -> int:
	return int(bytes[offset]) | (int(bytes[offset + 1]) << 8)

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF
