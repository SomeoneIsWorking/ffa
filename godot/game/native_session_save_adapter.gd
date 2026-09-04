class_name FfaNativeSessionSaveAdapter
extends RefCounted

const SaveController = preload("res://godot/game/native_save_controller.gd")

## Binds the generic transactional controller to the session's distinct durable, live rollback,
## reconstructing restore, and non-reconstructing rollback seams.
static func create(session: Object, path_format: String) -> RefCounted:
	return SaveController.new(Callable(session, "native_snapshot"),
		Callable(session, "_restore_native_snapshot"), path_format,
		Callable(session, "_restore_native_rollback_snapshot"),
		Callable(session, "_native_rollback_snapshot"))
