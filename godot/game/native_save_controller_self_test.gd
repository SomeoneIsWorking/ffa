extends SceneTree

const Controller = preload("res://godot/game/native_save_controller.gd")
const SaveStore = preload("res://godot/game/native_save_store.gd")

const TEST_PATH_FORMAT := "user://ffa-native-save-controller-selftest-%d.save"

var _checks := 0
var _failures := 0
var _state := {"ok": true, "version": SaveStore.VERSION, "value": 7}
var _durable_value := 7
var _refuse_value := -1
var _rollback_calls := 0

func _init() -> void:
	_cleanup()
	var controller := Controller.new(Callable(self, "_snapshot"), Callable(self, "_restore"),
		TEST_PATH_FORMAT, Callable(self, "_rollback_restore"), Callable(self, "_rollback_snapshot"))
	_check(not controller.execute({"operation": "erase", "slot": 1}).ok,
		"save controller refuses an unknown operation")
	_check(not controller.execute({"operation": "save", "slot": 0}).ok,
		"save controller refuses an out-of-range slot")
	var saved: Dictionary = controller.execute({"operation": "save", "slot": 1})
	_state.value = 19
	var loaded: Dictionary = controller.execute({"operation": "load", "slot": 1})
	_check(saved.ok and saved.message == "Saved slot 1" and loaded.ok and
		loaded.message == "Loaded slot 1" and _state.value == 7,
		"save controller round-trips one native slot through the supplied state seams")
	_check(not controller.execute({"operation": "load", "slot": 2}).ok,
		"save controller reports an empty slot")

	_state.value = 23
	_durable_value = 23
	controller.execute({"operation": "save", "slot": 1})
	_state.value = 41
	_refuse_value = 23
	var refused: Dictionary = controller.execute({"operation": "load", "slot": 1})
	_check(not refused.ok and _state.value == 41 and _rollback_calls == 1,
		"a refused restore uses the dedicated rollback seam and recovers the pre-load snapshot")
	_cleanup()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _snapshot() -> Dictionary:
	return {"ok": true, "version": SaveStore.VERSION, "value": _durable_value}

func _rollback_snapshot() -> Dictionary:
	return _state.duplicate(true)

func _restore(snapshot: Dictionary) -> Dictionary:
	_state = snapshot.duplicate(true)
	if int(snapshot.get("value", -1)) == _refuse_value:
		return {"ok": false, "error": "fixture refusal after mutation"}
	return {"ok": true, "snapshot": _snapshot()}

func _rollback_restore(snapshot: Dictionary) -> Dictionary:
	_rollback_calls += 1
	_state = snapshot.duplicate(true)
	return {"ok": true, "snapshot": _snapshot()}

func _cleanup() -> void:
	for slot in [1, 2]:
		var path := ProjectSettings.globalize_path(TEST_PATH_FORMAT % slot)
		if FileAccess.file_exists(TEST_PATH_FORMAT % slot):
			DirAccess.remove_absolute(path)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
