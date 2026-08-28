class_name FfaNpcBehavior
extends RefCounted

## Native owner for the shared NPC behavior selector at bank03:$41fc and its behavior table.
## The selector bytes come from each NPC_DATA row; the table is decoded once during setup and
## then passed as immutable native data to actors.

const PROXIMITY_LIMIT: int = 0x08
const SELECTOR_OFFSET_HEALTHY_PLAYER: int = 0x10
const SELECTOR_OFFSET_WEAKER_PLAYER: int = 0x11
const SELECTOR_OFFSET_X_PROXIMITY: int = 0x12
const SELECTOR_OFFSET_Y_PROXIMITY: int = 0x13
const BEHAVIOR_ROW_SIZE: int = 0x20

static func select_behavior(npc_x: int, npc_y: int, player_x: int, player_y: int,
		player_hp: int, npc_hp: int, behavior_bytes: PackedByteArray) -> Dictionary:
	var invalid := _validate_selector_inputs(npc_x, npc_y, player_x, player_y, player_hp, npc_hp,
		behavior_bytes)
	if not invalid.is_empty():
		return _failure(invalid)
	var distance_x: int = abs(player_x - npc_x)
	var distance_y: int = abs(player_y - npc_y)
	if distance_x <= PROXIMITY_LIMIT:
		return _selection(behavior_bytes[2], SELECTOR_OFFSET_X_PROXIMITY, distance_x, distance_y,
			"x_proximity")
	if distance_y <= PROXIMITY_LIMIT:
		return _selection(behavior_bytes[3], SELECTOR_OFFSET_Y_PROXIMITY, distance_x, distance_y,
			"y_proximity")
	if player_hp >= npc_hp:
		return _selection(behavior_bytes[0], SELECTOR_OFFSET_HEALTHY_PLAYER, distance_x, distance_y,
			"player_hp_at_least_npc_hp")
	return _selection(behavior_bytes[1], SELECTOR_OFFSET_WEAKER_PLAYER, distance_x, distance_y,
		"player_hp_below_npc_hp")

static func tick(input: Dictionary, behavior_bytes: PackedByteArray,
		behavior_table: Dictionary) -> Dictionary:
	var invalid := _validate_tick_input(input, behavior_bytes, behavior_table)
	if not invalid.is_empty():
		return _failure(invalid)
	var delay_ticks: int = int(input["delay_ticks"])
	if delay_ticks != 1:
		var next_delay: int = 0xFF if delay_ticks == 0 else delay_ticks - 1
		return {"ok": true, "phase": "waiting", "next_delay_ticks": next_delay,
			"behavior_index": -1, "candidate_action": -1}
	var current_behavior: int = int(input["current_behavior"])
	if current_behavior != 0:
		return _failure("expired NPC tick with current_behavior $%02x is outside this owner" %
			current_behavior)
	if not bool(input["selector_path_ready"]):
		return {"ok": true, "phase": "upstream_boundary",
			"timer_reload_value": int(input["movement_speed"]), "behavior_index": -1,
			"candidate_action": -1}
	var selection := select_behavior(int(input["npc_x"]), int(input["npc_y"]),
		int(input["player_x"]), int(input["player_y"]), int(input["player_hp"]),
		int(input["npc_hp"]), behavior_bytes)
	if not selection.ok:
		return selection
	var action := _select_action(int(selection.behavior_index), int(input["random_byte"]), behavior_table)
	if not action.ok:
		return action
	return {"ok": true, "phase": "behavior_candidate",
		"next_delay_ticks": int(input["movement_speed"]), "behavior_index": selection.behavior_index,
		"selector_offset": selection.selector_offset, "selection_source": selection.selection_source,
		"distance_x": selection.distance_x, "distance_y": selection.distance_y,
		"candidate_action": action.action_code, "behavior_table_column": action.column,
		"behavior_table_address": action.table_address, "action_is_opaque": true}

static func _select_action(behavior_index: int, random_byte: int, behavior_table: Dictionary) -> Dictionary:
	if not _is_u8(random_byte):
		return _failure("random_byte must be an unsigned 8-bit value")
	if not behavior_table.has(behavior_index):
		return _failure("behavior index $%02x is outside the decoded FFA behavior table" % behavior_index)
	var row: PackedByteArray = behavior_table[behavior_index]
	if row.size() != BEHAVIOR_ROW_SIZE:
		return _failure("behavior row $%02x must contain exactly 32 actions" % behavior_index)
	var column := random_byte & 0x0F
	if random_byte == column:
		column += 0x10
	return {"ok": true, "action_code": int(row[column]), "column": column,
		"table_address": 0x563E + behavior_index * BEHAVIOR_ROW_SIZE + column}

static func _selection(behavior_index: int, selector_offset: int, distance_x: int, distance_y: int,
		selection_source: String) -> Dictionary:
	return {"ok": true, "selector_offset": selector_offset, "behavior_index": behavior_index,
		"distance_x": distance_x, "distance_y": distance_y, "selection_source": selection_source}

static func _validate_selector_inputs(npc_x: int, npc_y: int, player_x: int, player_y: int,
		player_hp: int, npc_hp: int, behavior_bytes: PackedByteArray) -> String:
	if behavior_bytes.size() != 4:
		return "NPC behavior selector requires exactly four bytes"
	for value in [npc_x, npc_y, player_x, player_y]:
		if not _is_u8(value):
			return "NPC/player coordinates must be unsigned 8-bit values"
	for value in [player_hp, npc_hp]:
		if not _is_u16(value):
			return "NPC/player HP values must be unsigned 16-bit values"
	return ""

static func _validate_tick_input(input: Dictionary, behavior_bytes: PackedByteArray,
		behavior_table: Dictionary) -> String:
	for key in ["delay_ticks", "movement_speed", "current_behavior", "random_byte",
			"selector_path_ready", "npc_x", "npc_y", "player_x", "player_y", "player_hp", "npc_hp"]:
		if not input.has(key):
			return "tick input is missing '%s'" % key
	if typeof(input["selector_path_ready"]) != TYPE_BOOL:
		return "selector_path_ready must be a boolean upstream result"
	for key in ["delay_ticks", "movement_speed", "current_behavior", "random_byte"]:
		if typeof(input[key]) != TYPE_INT or not _is_u8(int(input[key])):
			return "%s must be an unsigned 8-bit integer" % key
	for key in ["npc_x", "npc_y", "player_x", "player_y", "player_hp", "npc_hp"]:
		if typeof(input[key]) != TYPE_INT:
			return "%s must be an integer" % key
	var selector_error := _validate_selector_inputs(int(input["npc_x"]), int(input["npc_y"]),
		int(input["player_x"]), int(input["player_y"]), int(input["player_hp"]),
		int(input["npc_hp"]), behavior_bytes)
	if not selector_error.is_empty():
		return selector_error
	if behavior_table.is_empty():
		return "NPC behavior table must not be empty"
	return ""

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xFF

static func _is_u16(value: int) -> bool:
	return value >= 0 and value <= 0xFFFF
