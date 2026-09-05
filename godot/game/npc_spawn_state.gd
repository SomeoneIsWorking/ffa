class_name FfaNpcSpawnState
extends RefCounted

const TargetState = preload("res://godot/game/target_state.gd")

## Native adaptation of the bounded spawnNPC initialization at bank03:$42bd.
##
## The caller supplies the decoded NPC_DATA/stat row and the shared FFA random owner. This keeps
## the two spawn rolls and the fixed-point HP calculation in one place without executing ROM code.

const NPC_DATA_COLLISION_OFFSET: int = 0x00
const NPC_DATA_STAT_INDEX_OFFSET: int = 0x01
const NPC_DATA_RECORD_BYTES: int = 0x18

var object_type: int = -1
var collision_flags: int = 0
var stat_index: int = -1
var movement_speed: int = 0
var behavior_delay: int = 0
var current_hp: int = 0
var random_delay_byte: int = 0
var random_hp_byte: int = 0

## `npc_data_record` is the exact 24-byte NPC_DATA row. `stats_record` is the exact 14-byte row.
## `random_state` is advanced twice, matching spawnNPC's two getRandomByte calls. The first roll
## initializes the behavior delay byte (+1), not the separate damage/knockback byte (+8).
static func create(npc_type: int, npc_data_record: PackedByteArray, stats_record: PackedByteArray,
		random_state: RefCounted) -> Dictionary:
	if npc_type < 0 or npc_type > 0xFF:
		return _failure("NPC type must be an unsigned 8-bit value")
	if npc_data_record.size() != NPC_DATA_RECORD_BYTES:
		return _failure("NPC_DATA record must be exactly 24 bytes")
	if stats_record.size() != 0x0E:
		return _failure("NPC stat record must be exactly 14 bytes")
	if random_state == null or not random_state.has_method("next_byte"):
		return _failure("NPC spawn requires the native FFA random owner")
	var timer_roll: Dictionary = random_state.next_byte()
	if not timer_roll.ok:
		return _failure("NPC timer roll failed: %s" % timer_roll.error)
	var hp_roll: Dictionary = random_state.next_byte()
	if not hp_roll.ok:
		return _failure("NPC HP roll failed: %s" % hp_roll.error)

	var state := new()
	state.object_type = npc_type
	state.collision_flags = int(npc_data_record[NPC_DATA_COLLISION_OFFSET])
	state.stat_index = int(npc_data_record[NPC_DATA_STAT_INDEX_OFFSET])
	state.movement_speed = int(stats_record[TargetState.STATS_MOVEMENT_SPEED_OFFSET])
	state.random_delay_byte = int(timer_roll.value)
	state.random_hp_byte = int(hp_roll.value)
	state.behavior_delay = (state.random_delay_byte & 0x07) + 1
	state.current_hp = _spawn_hp(int(stats_record[0x01]), state.random_hp_byte)
	return {"ok": true, "state": state}

## The instruction sequence at 03:$4325..$4340 multiplies base HP by the two's-complement
## random high nibble, then shifts the 24-bit product left twice and stores its high 16 bits. A
## zero high nibble takes the explicit no-multiply path, which is base HP * 4.
static func _spawn_hp(base_hp: int, random_byte: int) -> int:
	var random_quanta := random_byte >> 4
	if random_quanta == 0:
		return base_hp * 4
	var signed_factor := (256 - random_quanta) & 0xFF
	return (base_hp * signed_factor * 4) >> 8

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
