class_name FfaNativeWindow
extends RefCounted

## Draws FFA's bank02 drawWindow frame from the exact `$77..$7f` source tiles.
## windowData stores inclusive width/height deltas, so a `$13,$07` record covers
## a 20x8-tile outer window.

const SCREEN_TILES := Vector2i(20, 18)
const TOP_LEFT := 0x77
const TOP := 0x78
const TOP_RIGHT := 0x79
const MIDDLE_LEFT := 0x7A
const BLANK := 0x7F
const MIDDLE_RIGHT := 0x7B
const BOTTOM_LEFT := 0x7C
const BOTTOM := 0x7D
const BOTTOM_RIGHT := 0x7E

static func outer_tile_rect(record: Rect2i) -> Rect2i:
	return Rect2i(record.position, record.size + Vector2i.ONE)

static func source_rect(viewport_size: Vector2, record: Rect2i) -> Rect2:
	var tile_size := viewport_size / Vector2(SCREEN_TILES)
	var outer := outer_tile_rect(record)
	return Rect2(Vector2(outer.position) * tile_size, Vector2(outer.size) * tile_size)

static func content_origin(viewport_size: Vector2, record: Rect2i) -> Vector2:
	var tile_size := viewport_size / Vector2(SCREEN_TILES)
	return Vector2(outer_tile_rect(record).position + Vector2i.ONE) * tile_size

## drawWindowStart moves dialog types `$06` and `$21` from their authored lower-screen Y to
## source tile row zero when getPlayerY's unsigned pixel coordinate is on or below that Y.
static func dialog_record_away_from_player(record: Rect2i, player_source_y: int) -> Rect2i:
	var placed := record
	if (player_source_y >> 3) >= record.position.y:
		placed.position = Vector2i(record.position.x, 0)
	return placed

static func source_tile_rows(record: Rect2i, visible_rows: int = -1,
		first_visible_row: int = 0) -> Dictionary:
	var outer := outer_tile_rect(record)
	if record.position.x < 0 or record.position.y < 0 or record.size.x < 2 or record.size.y < 2 or \
			outer.end.x > SCREEN_TILES.x or outer.end.y > SCREEN_TILES.y:
		return {"ok": false, "error": "FFA window record is outside the 20x18 tile screen"}
	var row_count := outer.size.y if visible_rows < 0 else visible_rows
	if first_visible_row < 0 or row_count < 0 or first_visible_row + row_count > outer.size.y:
		return {"ok": false, "error": "FFA window visible row range is outside its outer height"}
	var rows: Array[PackedInt32Array] = []
	for row_index in range(first_visible_row, first_visible_row + row_count):
		var left := MIDDLE_LEFT
		var center := BLANK
		var right := MIDDLE_RIGHT
		if row_index == 0:
			left = TOP_LEFT
			center = TOP
			right = TOP_RIGHT
		elif row_index == outer.size.y - 1:
			left = BOTTOM_LEFT
			center = BOTTOM
			right = BOTTOM_RIGHT
		var row := PackedInt32Array([left])
		for column in range(1, outer.size.x - 1):
			row.append(center)
		row.append(right)
		rows.append(row)
	return {"ok": true, "outer": outer, "first_visible_row": first_visible_row, "rows": rows}

## FFA text rows occupy every second source tile row inside a window. Return only the lines whose
## source rows have not yet been restored during a top-to-bottom close.
static func visible_text_line_indices(line_count: int, outer_rows: int, first_visible_row: int,
		visible_rows: int, first_text_row: int = 1, row_stride: int = 2) -> Dictionary:
	if line_count < 0 or outer_rows <= 0 or first_visible_row < 0 or visible_rows < 0 or \
			first_visible_row + visible_rows > outer_rows or first_text_row < 0 or row_stride <= 0 or \
			(line_count > 0 and first_text_row + (line_count - 1) * row_stride >= outer_rows):
		return {"ok": false, "error": "FFA window text row range is invalid"}
	var visible_end_row := first_visible_row + visible_rows
	var indices := PackedInt32Array()
	for line_index in line_count:
		var source_row := first_text_row + line_index * row_stride
		if source_row >= first_visible_row and source_row < visible_end_row:
			indices.append(line_index)
	return {"ok": true, "indices": indices}

static func draw(canvas: CanvasItem, font: RefCounted, viewport_size: Vector2,
		record: Rect2i, visible_rows: int = -1, first_visible_row: int = 0,
		fill: Color = Color(0.025, 0.04, 0.08, 0.97), tint: Color = Color.WHITE) -> bool:
	var source := source_tile_rows(record, visible_rows, first_visible_row)
	if not source.ok or font == null or not font.has_method("draw_tile"):
		return false
	var tile_size := viewport_size / Vector2(SCREEN_TILES)
	var outer: Rect2i = source.outer
	if not source.rows.is_empty():
		canvas.draw_rect(Rect2(Vector2(outer.position + Vector2i(0, source.first_visible_row)) * tile_size,
			Vector2(outer.size.x, source.rows.size()) * tile_size), fill, true)
	for row_index in source.rows.size():
		var row: PackedInt32Array = source.rows[row_index]
		for column_index in row.size():
			if not font.draw_tile(canvas, row[column_index], Rect2(
				(Vector2(outer.position) + Vector2(column_index,
					row_index + int(source.first_visible_row))) * tile_size,
				tile_size), tint):
				return false
	return true
