extends SceneTree

const Collision = preload("res://godot/world/authored_voxel_prop_collision.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	var collision := Collision.new()
	root.add_child(collision)
	await process_frame
	_check(collision.occupied_footprint_count() > 0,
		"authored prop collision indexes the real voxel model footprints")
	_check(collision.blocks_step(Vector3(75.0, 3.0, 44.0), 3.0),
		"a solid authored broadleaf voxel blocks a step at its base")
	_check(not collision.blocks_step(Vector3(77.0, 3.0, 44.5), 3.0),
		"an open authored floor position remains traversable beside the prop")
	_check(collision.blocks_step(Vector3(79.0, 3.0, 43.5), 3.0),
		"the authored boulder footprint also blocks its own base")
	_check(VoxelScale.is_aligned(1.0 / 16.0),
		"prop collision uses the shared 1/16 voxel lattice")
	collision.queue_free()
	print("authored_voxel_prop_collision_self_test: %d checks run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
