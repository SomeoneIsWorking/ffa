class_name FfaNativeSessionSnapshot
extends RefCounted

## Validates and applies the durable portion of a native session save.
##
## Transient room objects, attacks, timers, and UI state stay with the session composer; this
## owner handles only the persisted player/progression/inventory/vital state contract.

const PlayerState = preload("res://godot/game/player_state.gd")

static func capture(version: int, player: RefCounted, progression: RefCounted, inventory: RefCounted,
		vitals: RefCounted, mana: RefCounted, status: RefCounted, audio: Object,
		player_stats: Dictionary,
		stat_buff: RefCounted = null) -> Dictionary:
	if player == null or inventory == null or progression == null or audio == null:
		return {"ok": false, "error": "native session is not initialized"}
	var durable_stats := player_stats
	if stat_buff != null:
		var projection: Dictionary = stat_buff.stats_for_save(player_stats)
		if not projection.ok:
			return projection
		durable_stats = projection.stats
	return {"ok": true, "version": version, "progression": progression.snapshot(),
		"player": {"position": [player.position.x, player.position.y, player.position.z], "facing": player.facing},
		"vitals": {"current_hp": vitals.current_hp, "max_hp": vitals.max_hp},
		"mana": {"current_mana": mana.current_mana, "max_mana": mana.max_mana},
		"status": status.snapshot(), "music": audio.snapshot(), "inventory": inventory.snapshot(),
		"player_stats": durable_stats.duplicate()}

static func restore(snapshot_data: Dictionary, version: int, floor_query: Callable, player: RefCounted,
		progression: RefCounted, inventory: RefCounted, vitals: RefCounted, mana: RefCounted,
		status: RefCounted, audio: Object) -> Dictionary:
	if int(snapshot_data.get("version", -1)) != version:
		return _failure("native snapshot version is unsupported")
	for key in ["progression", "player", "vitals", "mana", "status", "music", "inventory", "player_stats"]:
		if not snapshot_data.has(key):
			return _failure("native snapshot is missing '%s'" % key)
	var music_data: Variant = snapshot_data.music
	if not music_data is Dictionary:
		return _failure("native snapshot music state must be a dictionary")
	var music_error: String = audio.validate_snapshot(music_data)
	if not music_error.is_empty():
		return _failure(music_error)
	var player_data: Dictionary = snapshot_data.player
	var position_data: Array = player_data.get("position", [])
	if position_data.size() != 3:
		return _failure("native snapshot position must have three values")
	var position := Vector3(float(position_data[0]), float(position_data[1]), float(position_data[2]))
	if not position.is_finite() or floor_query.call(position, position) == null:
		return _failure("native snapshot location is outside authored world")
	var facing := int(player_data.get("facing", -1))
	if facing < PlayerState.Facing.EAST or facing > PlayerState.Facing.SOUTH:
		return _failure("native snapshot facing is invalid")
	var progression_result: Dictionary = progression.restore(snapshot_data.progression)
	if not progression_result.ok:
		return progression_result
	var inventory_result: Dictionary = inventory.restore(snapshot_data.inventory)
	if not inventory_result.ok:
		return inventory_result
	var vitals_data: Dictionary = snapshot_data.vitals
	if not vitals.set_max_hp(int(vitals_data.max_hp)) or not vitals.set_current_hp(int(vitals_data.current_hp)):
		return _failure("native snapshot vitals are invalid")
	var mana_data: Dictionary = snapshot_data.mana
	if not mana.set_max_mana(int(mana_data.max_mana)) or not mana.set_current_mana(int(mana_data.current_mana)):
		return _failure("native snapshot mana is invalid")
	var status_result: Dictionary = status.restore(snapshot_data.status)
	if not status_result.ok:
		return status_result
	var music_result: Dictionary = audio.restore(snapshot_data.music)
	if not music_result.ok:
		return music_result
	var stats_data: Dictionary = snapshot_data.player_stats
	for key in ["stamina", "power", "wisdom", "will"]:
		if not stats_data.has(key) or not _is_u8(int(stats_data[key])):
			return _failure("native snapshot player stats are invalid")
	player.position = position
	player.set_facing(facing)
	return {"ok": true, "player_stats": stats_data.duplicate()}

static func _is_u8(value: int) -> bool:
	return value >= 0 and value <= 0xff

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
