class_name FfaRabiteBehavior
extends RefCounted

## Compatibility facade for the original Rabite tests and callers. The selector and tick logic
## live in FfaNpcBehavior; this facade supplies the Rabite selector bytes and table rows.

const GenericBehavior = preload("res://godot/game/npc_behavior.gd")

const RABITE_NPC_TYPE: int = 0x11
const RABITE_DATA_ADDRESS: int = 0x60F2
const RABITE_STAT_INDEX: int = 0x11
const RABITE_SPEED_FROM_STATS: int = 0x06
const NPC_RUN_BEHAVIOR_ADDRESS: int = 0x404A
const BEHAVIOR_SELECTOR_ADDRESS: int = 0x41FC
const BEHAVIOR_TABLE_ADDRESS: int = 0x563E
const ACTION_JUMPTABLE_ADDRESS: int = 0x4C55

const _RABITE_BEHAVIOR_ROWS: Dictionary = {}  # taken out of the history: it was the ROM's

static func select_behavior(npc_x: int, npc_y: int, player_x: int, player_y: int,
		player_hp: int, npc_hp: int) -> Dictionary:
	return GenericBehavior.select_behavior(npc_x, npc_y, player_x, player_y, player_hp, npc_hp,
		_rabite_behavior_bytes())

static func tick(input: Dictionary) -> Dictionary:
	return GenericBehavior.tick(input, _rabite_behavior_bytes(), _RABITE_BEHAVIOR_ROWS)

static func _rabite_behavior_bytes() -> PackedByteArray:
	return PackedByteArray([0x0F, 0x10, 0x10, 0x10])
