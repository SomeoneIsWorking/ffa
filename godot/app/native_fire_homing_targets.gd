class_name FfaNativeFireHomingTargets
extends RefCounted

## Adapts live native NPC actors to Fire's raw source-object target snapshot. It owns neither
## selection nor NPC state; callers retain the roster and report a failed source-coordinate seam.
static func collect(world: Variant, roster: Variant, targets: Array[Dictionary]) -> Dictionary:
	if world == null or not world.has_method("source_pixel_position"):
		return _failure("Fire homing target snapshot requires the world source-position query")
	if roster == null:
		return {"ok": true, "targets": []}
	if not "actors" in roster:
		return _failure("Fire homing target snapshot requires the native NPC roster")
	var snapshots: Array[Dictionary] = []
	for index in range(targets.size()):
		var target := targets[index].duplicate(true)
		if not bool(target.get("active", false)):
			target["direction"] = 0xff
			snapshots.append(target)
			continue
		if index >= roster.actors.size():
			return _failure("Fire homing target snapshot has no matching native actor")
		var runtime_position: Variant = world.source_pixel_position(roster.actors[index].position)
		if not runtime_position is Vector2i:
			return _failure("Fire homing target source coordinate conversion failed")
		target["runtime_position"] = runtime_position
		target["position"] = roster.actors[index].position
		snapshots.append(target)
	return {"ok": true, "targets": snapshots}

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
