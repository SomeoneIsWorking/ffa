class_name FfaNativeWillBar
extends Control

const HudTiles = preload("res://godot/app/native_ffa_hud_tiles.gd")

# bank02:$65fa-$6655: 20 tiles total, with 16 fill cells beginning at tile 2.
const MAX_CHARGE := 0x40
const BAR_TILE_COUNT := 20
const FILL_TILE_COUNT := 16
const CHARGE_PER_FILL_TILE := 4
const BLANK_TILE := 0x7F
const LEFT_CAP_TILE := 0xF8
const FULL_TILE := 0xF9
const EMPTY_TILE := 0xFA
const RIGHT_CAP_TILE := 0xFE

var displayed_charge := 0
var _hud_tiles: RefCounted = HudTiles.new()

func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func set_font_data(font_data: Dictionary) -> String:
	var error: String = _hud_tiles.configure(font_data.get("status_bar", {}))
	if error.is_empty():
		queue_redraw()
	return error

func is_tile_art_ready() -> bool:
	return _hud_tiles.is_ready()

static func source_fill_state(charge: int) -> Dictionary:
	if charge < 0 or charge > MAX_CHARGE:
		return {"ok": false, "error": "Will charge must be in the range 0..$40"}
	return {
		"ok": true,
		"full_tiles": charge / CHARGE_PER_FILL_TILE,
		"partial_steps": charge % CHARGE_PER_FILL_TILE,
	}

static func source_tile_ids(charge: int) -> Dictionary:
	var state := source_fill_state(charge)
	if not state.ok:
		return state
	var tiles: Array[int] = [BLANK_TILE, LEFT_CAP_TILE]
	for fill_index in FILL_TILE_COUNT:
		if fill_index < int(state.full_tiles):
			tiles.append(FULL_TILE)
		elif fill_index == int(state.full_tiles) and int(state.partial_steps) > 0:
			tiles.append(EMPTY_TILE + int(state.partial_steps))
		else:
			tiles.append(EMPTY_TILE)
	tiles.append(RIGHT_CAP_TILE)
	tiles.append(BLANK_TILE)
	return {"ok": true, "tiles": tiles}

func present(charge: int) -> void:
	var state := source_fill_state(charge)
	if not state.ok:
		push_error("native Will bar: %s" % state.error)
		return
	displayed_charge = charge
	queue_redraw()

func _draw() -> void:
	var source := source_tile_ids(displayed_charge)
	if not source.ok or not _hud_tiles.is_ready():
		return
	var tile_width := size.x / float(BAR_TILE_COUNT)
	for tile_index in BAR_TILE_COUNT:
		var tile_id := int(source.tiles[tile_index])
		if tile_id != BLANK_TILE:
			_hud_tiles.draw_tile(self, tile_id,
				Rect2(tile_index * tile_width, 0.0, tile_width, size.y))
