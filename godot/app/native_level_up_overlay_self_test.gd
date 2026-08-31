extends SceneTree

const Overlay = preload("res://godot/app/native_level_up_overlay.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var viewport := Vector2(400.0, 360.0)
	_check(Overlay.source_window_rect(viewport, Overlay.GROWTH_CHOICES_WINDOW) == Rect2(0.0, 0.0, 380.0, 100.0),
		"source level-up choice window preserves bank02 windowData $18's 19x5-tile geometry")
	_check(Overlay.source_window_rect(viewport, Overlay.STATUS_STATS_WINDOW) == Rect2(180.0, 80.0, 200.0, 220.0),
		"source level-up stats window preserves bank02 windowData $12's right-hand 10x11-tile geometry")
	_check(Overlay.source_window_rect(viewport, Overlay.STATUS_HP_MP_WINDOW) == Rect2(0.0, 80.0, 180.0, 260.0),
		"source level-up HP/MP window preserves bank02 windowData $14's left-hand 9x13-tile geometry")
	_check(Overlay.source_window_rect(viewport, Overlay.FANFARE_MESSAGE_WINDOW) == Rect2(0.0, 200.0, 380.0, 140.0),
		"source fanfare message preserves bank02 windowData $21's lower 19x7-tile geometry")
	print("native level-up overlay self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
