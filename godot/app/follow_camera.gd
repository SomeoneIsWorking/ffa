extends Camera3D

@export var target_path: NodePath
@export var offset := Vector3(9.0, 10.0, 13.0)

func _process(_delta: float) -> void:
	var target := get_node_or_null(target_path) as Node3D
	if target == null:
		return
	global_position = target.global_position + offset
	look_at(target.global_position + Vector3(0.0, 0.6, 0.0), Vector3.UP)
