class_name FfaNativeWillBar
extends Control

# bank02:$65fa-$6655: 20 tiles total, with 16 fill cells beginning at tile 2.
const MAX_CHARGE := 0x40
const BAR_TILE_COUNT := 20
const FILL_TILE_OFFSET := 2
const FILL_TILE_COUNT := 16
const CHARGE_PER_FILL_TILE := 4

var displayed_charge := 0

static func source_fill_state(charge: int) -> Dictionary:
	if charge < 0 or charge > MAX_CHARGE:
		return {"ok": false, "error": "Will charge must be in the range 0..$40"}
	return {
		"ok": true,
		"full_tiles": charge / CHARGE_PER_FILL_TILE,
		"partial_steps": charge % CHARGE_PER_FILL_TILE,
	}

func present(charge: int) -> void:
	var state := source_fill_state(charge)
	if not state.ok:
		push_error("native Will bar: %s" % state.error)
		return
	displayed_charge = charge
	queue_redraw()

func _draw() -> void:
	var state := source_fill_state(displayed_charge)
	if not state.ok:
		return
	var tile_width := size.x / float(BAR_TILE_COUNT)
	var outer_rect := Rect2(Vector2.ZERO, Vector2(tile_width * BAR_TILE_COUNT, size.y))
	var fill_rect := Rect2(Vector2(tile_width * FILL_TILE_OFFSET, 2.0),
		Vector2(tile_width * FILL_TILE_COUNT, size.y - 4.0))
	draw_rect(outer_rect, Color(0.74, 0.72, 0.38, 0.98), true)
	draw_rect(fill_rect, Color(0.055, 0.08, 0.13, 1.0), true)
	var full_width := tile_width * float(state.full_tiles)
	if full_width > 0.0:
		draw_rect(Rect2(fill_rect.position, Vector2(full_width, fill_rect.size.y)),
			Color(0.9, 0.74, 0.2, 1.0), true)
	if int(state.partial_steps) > 0:
		var partial_width := tile_width * float(state.partial_steps) / float(CHARGE_PER_FILL_TILE)
		draw_rect(Rect2(fill_rect.position + Vector2(full_width, 0.0),
			Vector2(partial_width, fill_rect.size.y)), Color(0.9, 0.74, 0.2, 0.78), true)
	draw_rect(outer_rect, Color(0.93, 0.9, 0.62, 1.0), false, 1.0)
