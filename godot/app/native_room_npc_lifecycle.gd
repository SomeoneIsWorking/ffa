class_name FfaNativeRoomNpcLifecycle
extends RefCounted

const Context = preload("res://godot/game/native_room_npc_context.gd")
const Placement = preload("res://godot/game/native_room_spawn_placement.gd")
const Roster = preload("res://godot/app/native_npc_roster.gd")
const CollisionAdapter = preload("res://godot/game/npc_collision_adapter.gd")

var roster: RefCounted
var active_room := Vector2i(-1, -1)
var _context: RefCounted
var _spawn_table: Dictionary
var _collision_data: Dictionary
var _definitions: Dictionary
var _stats: Dictionary
var _behavior: Dictionary
var _random: RefCounted
var _progression: RefCounted
var _floor_query: Callable
var _marker_parent: Node3D
var _primary_marker: Sprite3D

func _init(room_scripts: Dictionary, spawn_table: Dictionary, collision_data: Dictionary,
		definitions: Dictionary, stats: Dictionary, behavior: Dictionary, progression: RefCounted,
		random: RefCounted, floor_query: Callable, marker_parent: Node3D, primary_marker: Sprite3D) -> void:
	_context = Context.new(room_scripts, spawn_table, progression, random)
	_spawn_table = spawn_table
	_collision_data = collision_data
	_definitions = definitions
	_stats = stats
	_behavior = behavior
	_progression = progression
	_random = random
	_floor_query = floor_query
	_marker_parent = marker_parent
	_primary_marker = primary_marker

func activate(room_value: Vector2i, player_source_pixels: Vector2i) -> Dictionary:
	if room_value == active_room:
		return {"ok": true, "changed": false, "active": roster != null, "room": active_room}
	var activation: Dictionary = _context.activate(room_value)
	if not activation.ok:
		return activation
	_clear_current()
	active_room = room_value
	if not activation.active:
		return {"ok": true, "changed": true, "active": false, "room": active_room}
	var placement := Placement.new(_collision_data, _definitions, active_room)
	var player_tile := CollisionAdapter.nearest_tile_8px(player_source_pixels)
	var created := Roster.create_room(activation, _spawn_table, player_tile,
		Callable(placement, "allow"), _definitions, _stats, _behavior, _random, _progression,
		_floor_query, _marker_parent, _primary_marker)
	if not created.ok:
		return created
	roster = created.roster
	return {"ok": true, "changed": true, "active": true, "room": active_room,
		"requests": created.requests, "roster": roster}

func activate_at(player_position: Vector3, room_query: Callable, source_pixel_query: Callable,
		force: bool) -> Dictionary:
	if not player_position.is_finite() or not room_query.is_valid() or not source_pixel_query.is_valid():
		return {"ok": false, "error": "native room activation requires valid player coordinates and world queries"}
	var room_value: Variant = room_query.call(player_position)
	var source_pixels: Variant = source_pixel_query.call(player_position)
	if not room_value is Vector2i or not source_pixels is Vector2i:
		return {"ok": false, "error": "native player room/source coordinate conversion failed"}
	return force_rebuild(room_value, source_pixels) if force else activate(room_value, source_pixels)

func force_rebuild(room_value: Vector2i, player_source_pixels: Vector2i) -> Dictionary:
	active_room = Vector2i(-1, -1)
	return activate(room_value, player_source_pixels)

func current_targets() -> Array[Dictionary]:
	var empty: Array[Dictionary] = []
	return empty if roster == null else roster.targets

func _clear_current() -> void:
	if roster != null:
		roster.clear()
		roster = null
