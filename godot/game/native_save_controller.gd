class_name FfaNativeSaveController
extends RefCounted

const SaveStore = preload("res://godot/game/native_save_store.gd")

## User-facing save/load command owner. The session supplies snapshot and restore seams; this
## controller owns slot I/O, transactional rollback, and stable result messages.

var _snapshot_provider: Callable
var _rollback_snapshot_provider: Callable
var _restore_consumer: Callable
var _rollback_consumer: Callable
var _path_format: String

func _init(snapshot_provider: Callable, restore_consumer: Callable,
		path_format: String = SaveStore.DEFAULT_PATH_FORMAT,
		rollback_consumer: Callable = Callable(),
		rollback_snapshot_provider: Callable = Callable()) -> void:
	_snapshot_provider = snapshot_provider
	_rollback_snapshot_provider = rollback_snapshot_provider if rollback_snapshot_provider.is_valid() \
		else snapshot_provider
	_restore_consumer = restore_consumer
	_rollback_consumer = rollback_consumer if rollback_consumer.is_valid() else restore_consumer
	_path_format = path_format

func execute(command: Dictionary) -> Dictionary:
	if not _snapshot_provider.is_valid() or not _restore_consumer.is_valid():
		return _failure("native save controller has no session state boundary")
	var operation := String(command.get("operation", ""))
	var slot := int(command.get("slot", 0))
	if operation not in ["save", "load"]:
		return _failure("native save command operation must be 'save' or 'load'", operation, slot)
	if slot < 1 or slot > SaveStore.SLOT_COUNT:
		return _failure("native save slot must be in the range 1..2", operation, slot)
	if operation == "save":
		return _save(slot)
	return _load(slot)

func _save(slot: int) -> Dictionary:
	var snapshot: Dictionary = _snapshot_provider.call()
	if not bool(snapshot.get("ok", false)):
		return _failure(String(snapshot.get("error", "native snapshot failed")), "save", slot)
	var saved: Dictionary = SaveStore.save_slot(slot, snapshot, _path_format)
	if not saved.ok:
		return _failure(String(saved.error), "save", slot)
	return {"ok": true, "operation": "save", "slot": slot,
		"path": saved.path, "bytes": saved.bytes, "message": "Saved slot %d" % slot}

func _load(slot: int) -> Dictionary:
	var rollback_snapshot: Dictionary = _rollback_snapshot_provider.call()
	if not bool(rollback_snapshot.get("ok", false)):
		return _failure(String(rollback_snapshot.get("error", "rollback snapshot failed")), "load", slot)
	var loaded: Dictionary = SaveStore.load_slot(slot, _path_format)
	if not loaded.ok:
		return _failure(String(loaded.error), "load", slot)
	var restored: Dictionary = _restore_consumer.call(loaded.payload)
	if not bool(restored.get("ok", false)):
		var rollback: Dictionary = _rollback_consumer.call(rollback_snapshot)
		if not bool(rollback.get("ok", false)):
			return _failure("load failed (%s) and rollback failed (%s)" % [
				String(restored.get("error", "unknown")),
				String(rollback.get("error", "unknown"))], "load", slot)
		return _failure(String(restored.get("error", "native restore failed")), "load", slot)
	return {"ok": true, "operation": "load", "slot": slot,
		"message": "Loaded slot %d" % slot, "snapshot": restored.get("snapshot", {})}

static func _failure(error: String, operation: String = "", slot: int = 0) -> Dictionary:
	return {"ok": false, "operation": operation, "slot": slot,
		"error": error, "message": error}
