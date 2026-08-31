class_name FfaNativeLevelUpOverlay
extends Control

var _level_up: RefCounted
var _stats: Dictionary = {}

func present(level_up: RefCounted, stats: Dictionary) -> void:
	_level_up = level_up
	_stats = stats.duplicate(true)
	visible = _level_up != null and _level_up.active
	queue_redraw()

func _draw() -> void:
	if _level_up == null or not _level_up.active:
		return
	var panel := Rect2(42.0, 40.0, 310.0, 280.0)
	draw_rect(panel, Color(0.025, 0.04, 0.08, 0.97), true)
	draw_rect(panel, Color(0.76, 0.72, 0.36, 0.98), false, 2.0)
	var font := ThemeDB.fallback_font
	var fanfare: bool = _level_up.phase == _level_up.Phase.FANFARE
	draw_string(font, Vector2(62.0, 72.0), "LEVEL %d  ·  %s" % [_level_up.current_level(),
		"LEVEL UP!" if fanfare else "SELECT GROWTH"],
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, 19, Color(1.0, 0.95, 0.72))
	if fanfare:
		draw_string(font, Vector2(62.0, 124.0), "HP/MP recovered!", HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, 18, Color(0.94, 0.96, 0.82))
		draw_string(font, Vector2(62.0, 292.0), "Level-up fanfare", HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, 12, Color(0.7, 0.78, 0.88))
		return
	for index in _level_up.CHOICE_NAMES.size():
		var y := 110.0 + float(index) * 32.0
		var selected: bool = index == _level_up.cursor
		if selected:
			draw_rect(Rect2(56.0, y - 22.0, 278.0, 28.0), Color(0.28, 0.31, 0.18, 0.95), true)
		draw_string(font, Vector2(70.0, y), ("> " if selected else "  ") + _level_up.CHOICE_NAMES[index],
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18, Color(0.94, 0.96, 0.82))
	var preview: Dictionary = _level_up.preview(_stats)
	if not preview.is_empty():
		var values: Dictionary = preview.stats
		draw_string(font, Vector2(62.0, 248.0), "STA %d  POW %d  WIS %d  WILL %d" % [
			int(values.stamina), int(values.power), int(values.wisdom), int(values.will)],
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, Color(0.82, 0.9, 1.0))
		draw_string(font, Vector2(62.0, 272.0), "HP %d  MP %d" % [preview.max_hp, preview.max_mana],
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, Color(0.82, 0.9, 1.0))
	var footer := "Arrows choose · Z select"
	if _level_up.phase == _level_up.Phase.CONFIRM:
		footer = "Apply %s?  %s   ·   Arrows toggle · Z confirm · X back" % [
			_level_up.CHOICE_NAMES[_level_up.cursor], "YES" if _level_up.confirm_yes else "NO"]
	draw_string(font, Vector2(62.0, 302.0), footer, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 12,
		Color(0.7, 0.78, 0.88))
