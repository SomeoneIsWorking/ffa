extends SceneTree

const Overlay = preload("res://godot/app/native_level_up_overlay.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	var viewport := Vector2(400.0, 360.0)
	_check(Overlay.source_window_rect(viewport, Overlay.GROWTH_CHOICES_WINDOW) == Rect2(0.0, 0.0, 400.0, 120.0),
		"source level-up choice window expands windowData $18's inclusive delta to 20x6 tiles")
	_check(Overlay.source_window_rect(viewport, Overlay.STATUS_STATS_WINDOW) == Rect2(180.0, 80.0, 220.0, 240.0),
		"source level-up stats window expands windowData $12 to the right screen edge")
	_check(Overlay.source_window_rect(viewport, Overlay.STATUS_HP_MP_WINDOW) == Rect2(0.0, 80.0, 200.0, 280.0),
		"source level-up HP/MP window expands windowData $14's inclusive dimensions")
	_check(Overlay.source_window_rect(viewport, Overlay.FANFARE_MESSAGE_WINDOW) == Rect2(0.0, 200.0, 400.0, 160.0),
		"source fanfare message expands windowData $21 to the 20x18 screen edges")
	_check(Overlay.NativeWindow.dialog_record_away_from_player(Overlay.FANFARE_MESSAGE_WINDOW, 80) ==
			Rect2i(0, 0, 19, 7),
		"source level-up fanfare uses dialog type $21's player-overlap relocation")
	print("native level-up overlay self-test: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
