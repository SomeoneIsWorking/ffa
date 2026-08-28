class_name FfaRabiteBehavior
extends RefCounted

## Narrow, evidence-backed slice of FFA's bank-03 NPC tick.
##
## This owner stops at the behavior-table candidate boundary.  The values returned as
## `candidate_action` are opaque action-jumptable indices; this class deliberately does not
## label them as approach, attack, or idle actions.  Those meanings require the remaining
## status, object, and action-function contracts.

const RABITE_NPC_TYPE: int = 0x11
const RABITE_DATA_ADDRESS: int = 0x60F2
const RABITE_STAT_INDEX: int = 0x11
const RABITE_SPEED_FROM_STATS: int = 0x06

const NPC_RUN_BEHAVIOR_ADDRESS: int = 0x404A
const BEHAVIOR_SELECTOR_ADDRESS: int = 0x41FC
const BEHAVIOR_TABLE_ADDRESS: int = 0x563E
const ACTION_JUMPTABLE_ADDRESS: int = 0x4C55

const RUNTIME_DELAY_OFFSET: int = 0x01
const RUNTIME_SPEED_OFFSET: int = 0x02
const RUNTIME_CURRENT_BEHAVIOR_OFFSET: int = 0x04

const PROXIMITY_LIMIT: int = 0x08
const BEHAVIOR_WHEN_PLAYER_HP_AT_LEAST_NPC: int = 0x0F
const BEHAVIOR_WHEN_PLAYER_HP_BELOW_NPC: int = 0x10
const SELECTOR_OFFSET_HEALTHY_PLAYER: int = 0x10
const SELECTOR_OFFSET_WEAKER_PLAYER: int = 0x11
const SELECTOR_OFFSET_X_PROXIMITY: int = 0x12
const SELECTOR_OFFSET_Y_PROXIMITY: int = 0x13
const BEHAVIOR_ROW_SIZE: int = 0x20

const _RABITE_BEHAVIOR_ROWS: Dictionary = {}  # taken out of the history: it was the ROM's

## Reproduces the selector at bank 03:$41fc and the four Rabite bytes at bank 03:$60f2.
## Coordinates are the game's unsigned one-byte source coordinates; HP values are unsigned
## little-endian 16-bit values.  X proximity has precedence over Y proximity in the ROM.
static func select_behavior(npc_x: int, npc_y: int, player_x: int, player_y: int,
		player_hp: int, npc_hp: int) -> Dictionary:
	var invalid := _validate_selector_inputs(npc_x, npc_y, player_x, player_y, player_hp, npc_hp)
	if not invalid.is_empty():
		return _failure(invalid)

	var distance_x: int = abs(player_x - npc_x)
	var distance_y: int = abs(player_y - npc_y)
	if distance_x <= PROXIMITY_LIMIT:
		return _selection(SELECTOR_OFFSET_X_PROXIMITY, BEHAVIOR_WHEN_PLAYER_HP_BELOW_NPC,
			distance_x, distance_y, "x_proximity")
	if distance_y <= PROXIMITY_LIMIT:
		return _selection(SELECTOR_OFFSET_Y_PROXIMITY, BEHAVIOR_WHEN_PLAYER_HP_BELOW_NPC,
			distance_x, distance_y, "y_proximity")
	if player_hp >= npc_hp:
		return _selection(SELECTOR_OFFSET_HEALTHY_PLAYER, BEHAVIOR_WHEN_PLAYER_HP_AT_LEAST_NPC,
			distance_x, distance_y, "player_hp_at_least_npc_hp")
	return _selection(SELECTOR_OFFSET_WEAKER_PLAYER, BEHAVIOR_WHEN_PLAYER_HP_BELOW_NPC,
		distance_x, distance_y, "player_hp_below_npc_hp")

## Advances only the proven `npcRunBehavior` timer/selection boundary.
##
## Required input keys are raw values corresponding to the runtime record and the registers
## consumed by the selector.  On an expired timer, `current_behavior` must be zero: the other
## branch dispatches an already-active action and is intentionally not implemented here.  The
## `selector_path_ready` value is supplied by the upstream damage/death/sliding checks; this
## owner does not infer their undocumented combined result.  The random byte is explicit input,
## so this owner is deterministic without inventing an RNG.
## `candidate_action` is not installed or interpreted; the ROM still runs status filtering and
## the action jumptable after this boundary.
static func tick(input: Dictionary) -> Dictionary:
	var invalid := _validate_tick_input(input)
	if not invalid.is_empty():
		return _failure(invalid)

	var delay_ticks: int = int(input["delay_ticks"])
	if delay_ticks != 1:
		var next_delay: int = 0xFF if delay_ticks == 0 else delay_ticks - 1
		return {
			"ok": true,
			"phase": "waiting",
			"next_delay_ticks": next_delay,
			"behavior_index": -1,
			"candidate_action": -1,
		}

	var current_behavior: int = int(input["current_behavior"])
	if current_behavior != 0:
		return _failure("expired Rabite tick with current_behavior $%02x is outside this owner" %
			current_behavior)
	if not bool(input["selector_path_ready"]):
		return {
			"ok": true,
			"phase": "upstream_boundary",
			"timer_reload_value": int(input["movement_speed"]),
			"behavior_index": -1,
			"candidate_action": -1,
		}

	var selection := select_behavior(
		int(input["npc_x"]),
		int(input["npc_y"]),
		int(input["player_x"]),
		int(input["player_y"]),
		int(input["player_hp"]),
		int(input["npc_hp"]))
	if not selection.ok:
		return selection
	var action := _select_opaque_action(selection.behavior_index, int(input["random_byte"]))
	if not action.ok:
		return action
	return {
		"ok": true,
		"phase": "behavior_candidate",
		"next_delay_ticks": int(input["movement_speed"]),
		"behavior_index": selection.behavior_index,
		"selector_offset": selection.selector_offset,
		"selection_source": selection.selection_source,
		"distance_x": selection.distance_x,
		"distance_y": selection.distance_y,
		"candidate_action": action.action_code,
		"behavior_table_column": action.column,
		"behavior_table_address": action.table_address,
		"action_is_opaque": true,
	}

static func _select_opaque_action(behavior_index: int, random_byte: int) -> Dictionary:
	if not _is_u8(random_byte):
		return _failure("random_byte must be an unsigned 8-bit value")
	if not _RABITE_BEHAVIOR_ROWS.has(behavior_index):
		return _failure("behavior index $%02x is not in the evidenced Rabite slice" % behavior_index)
	var row: Array = _RABITE_BEHAVIOR_ROWS[behavior_index]
	var column := random_byte & 0x0F
	if random_byte == column:
		column += 0x10
	if column < 0 or column >= row.size():
		return _failure("behavior-table column %d is outside the 32-byte row" % column)
	return {
		"ok": true,
		"action_code": int(row[column]),
		"column": column,
		"table_address": BEHAVIOR_TABLE_ADDRESS + behavior_index * BEHAVIOR_ROW_SIZE + column,
	}

static func _selection(selector_offset: int, behavior_index: int, distance_x: int, distance_y: int,
		selection_source: String) -> Dictionary:
	return {
		"ok": true,
		"selector_offset": selector_offset,
		"behavior_index": behavior_index,
		"distance_x": distance_x,
		"distance_y": distance_y,
		"selection_source": selection_source,
	}

static func _validate_selector_inputs(npc_x: int, npc_y: int, player_x: int, player_y: int,
		player_hp: int, npc_hp: int) -> String:
	for value in [npc_x, npc_y, player_x, player_y]:
		if not _is_u8(value):
			return "NPC/player coordinates must be unsigned 8-bit values"
	for value in [player_hp, npc_hp]:
		if not _is_u16(value):
			return "NPC/player HP values must be unsigned 16-bit values"
	return ""

static func _validate_tick_input(input: Dictionary) -> String:
	var required := [
		"delay_ticks", "movement_speed", "current_behavior", "random_byte",
		"selector_path_ready", "npc_x", "npc_y", "player_x", "player_y", "player_hp", "npc_hp",
	]
	for key in required:
		if not input.has(key):
			return "tick input is missing '%s'" % key
	if typeof(input["selector_path_ready"]) != TYPE_BOOL:
		return "selector_path_ready must be a boolean upstream result"
	for key in ["delay_ticks", "movement_speed", "current_behavior", "random_byte"]:
		if typeof(input[key]) != TYPE_INT:
			return "%s must be an integer" % key
		if not _is_u8(int(input[key])):
			return "%s must be an unsigned 8-bit value" % key
	for key in ["npc_x", "npc_y", "player_x", "player_y", "player_hp", "npc_hp"]:
		if typeof(input[key]) != TYPE_INT:
			return "%s must be an integer" % key
	return _validate_selector_inputs(
		int(input["npc_x"]), int(input["npc_y"]), int(input["player_x"]), int(input["player_y"]),
		int(input["player_hp"]), int(input["npc_hp"]))

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF
