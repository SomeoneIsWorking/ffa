class_name FfaNativeNpcProjectileRoster
extends RefCounted

const Billboard = preload("res://godot/app/projectile_billboard.gd")
const Projectile = preload("res://godot/game/npc_projectile.gd")

const RUNTIME_SLOT_COUNT: int = 3

## Owns the native adaptation of FFA's three projectile runtime records. NPC actors only emit
## source-backed spawn requests; this owner controls slots, movement, presentation, and hit events.

var projectiles: Array[RefCounted] = []
var markers: Array[Sprite3D] = []
var _definitions: Dictionary
var _floor_query: Callable
var _marker_parent: Node3D

static func create(definitions: Dictionary, floor_query: Callable, marker_parent: Node3D) -> Dictionary:
	if definitions.is_empty():
		return _failure("projectile roster requires decoded projectile definitions")
	if not floor_query.is_valid() or marker_parent == null:
		return _failure("projectile roster requires the authored floor query and marker parent")
	var roster := new()
	roster._definitions = definitions
	roster._floor_query = floor_query
	roster._marker_parent = marker_parent
	return {"ok": true, "roster": roster}

func spawn(position: Vector3, direction: int, owner_object_id: int, projectile_type: int,
		target_position: Variant = null) -> Dictionary:
	if projectiles.size() >= RUNTIME_SLOT_COUNT:
		return {"ok": true, "spawned": false, "phase": "full"}
	if not _definitions.has(projectile_type):
		return _failure("projectile type $%02x is not present in the decoded table" % projectile_type)
	var definition: Dictionary = _definitions[projectile_type]
	if not definition.get("ok", false):
		return _failure("projectile type $%02x has an invalid decoded definition" % projectile_type)
	var projectile_result := Projectile.create(definition, position, direction, owner_object_id,
		target_position)
	if not projectile_result.ok:
		return _failure(projectile_result.error)
	var marker := Billboard.new()
	marker.name = "Projectile_%d" % projectiles.size()
	var marker_error: Error = marker.load_from_definition(definition)
	if marker_error != OK:
		marker.free()
		return _failure("projectile presentation failed: %s" % error_string(marker_error))
	_marker_parent.add_child(marker)
	marker.visible = true
	projectiles.append(projectile_result.projectile)
	markers.append(marker)
	return {"ok": true, "spawned": true, "projectile": projectile_result.projectile}

func tick(player_position: Vector3, owner_state_query: Callable = Callable()) -> Dictionary:
	var results: Array[Dictionary] = []
	var hits: Array[Dictionary] = []
	var index := 0
	while index < projectiles.size():
		var projectile: RefCounted = projectiles[index]
		var owner_state: Variant = null
		if int(projectile.definition.collision_flags) == 0x60:
			if not owner_state_query.is_valid():
				return _failure("melee projectile tick requires its NPC owner query")
			owner_state = owner_state_query.call(projectile.owner_object_id)
		var result: Dictionary = projectile.tick(_floor_query, player_position, owner_state)
		if not result.ok:
			return _failure("projectile slot %d failed: %s" % [index, result.error])
		results.append(result)
		var marker: Sprite3D = markers[index]
		marker.position = projectile.position + Vector3(0.0, 0.75, 0.0)
		if result.phase == "hit_player":
			hits.append(result)
		if not projectile.active:
			marker.visible = false
			projectiles.remove_at(index)
			markers.remove_at(index)
			marker.queue_free()
			continue
		index += 1
	return {"ok": true, "results": results, "hits": hits}

func clear() -> void:
	for marker in markers:
		marker.queue_free()
	projectiles.clear()
	markers.clear()

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
