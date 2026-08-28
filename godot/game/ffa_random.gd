class_name FfaRandomState
extends RefCounted

## Native owner for FFA's getRandomByte transition at bank00:$2b1e.
##
## The 256-byte rndDataTable is decoded from the supplied FFA ROM during setup and passed in;
## this class never embeds copyrighted table bytes or chooses a seed. Save/startup code owns the
## initial state bytes and must provide them explicitly.
const TABLE_SIZE: int = 0x100
const STATE0_ADDRESS: int = 0xC0B0
const STATE1_ADDRESS: int = 0xC0B1
const TABLE_OFFSET: int = 0x2A1E

var state0: int
var state1: int
var _table: PackedByteArray

func _init(table: PackedByteArray, initial_state0: int, initial_state1: int) -> void:
	_table = table.duplicate()
	state0 = initial_state0 if _is_u8(initial_state0) else -1
	state1 = initial_state1 if _is_u8(initial_state1) else -1

func is_valid() -> bool:
	return _table.size() == TABLE_SIZE and _is_u8(state0) and _is_u8(state1)

## Advance and return one byte with the exact increment/equality-avoidance/table-sum ordering.
func next_byte() -> Dictionary:
	if not is_valid():
		return {"ok": false, "error": "random state requires a 256-byte table and two byte states"}
	state0 = (state0 + 1) & 0xFF
	if state1 == state0:
		state1 = (state1 - 1) & 0xFF
	var value := (_table[state0] + _table[state1]) & 0xFF
	return {"ok": true, "value": value, "state0": state0, "state1": state1}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF
