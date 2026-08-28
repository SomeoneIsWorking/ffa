extends Camera3D

@export var focus := Vector3(77.0, 5.0, 44.0)

func _ready() -> void:
	look_at(focus, Vector3.UP)
