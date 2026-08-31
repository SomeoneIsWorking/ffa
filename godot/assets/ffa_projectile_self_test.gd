extends SceneTree

const Decoder = preload("res://godot/assets/ffa_projectile_decoder.gd")
const Projectile = preload("res://godot/game/npc_projectile.gd")
const Dispatcher = preload("res://godot/game/npc_action_dispatcher.gd")
const Damage = preload("res://godot/game/enemy_projectile_damage.gd")
const Billboard = preload("res://godot/app/projectile_billboard.gd")
const VoxelScale = preload("res://godot/game/voxel_scale.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")

var _checks := 0
var _failures := 0

func _init() -> void:
	_test_decoder()
	_test_projectile_timing_and_directions()
	_test_free_direction()
	_test_melee_projectile()
	_test_damage()
	_test_real_rom_if_supplied()
	print("%d check(s) run, %d failed" % [_checks, _failures])
	quit(1 if _failures != 0 else 0)

func _test_decoder() -> void:
	var bytes := PackedByteArray()
	var graphics_offset := 0x09 * 0x4000 + (0x7000 - 0x4000)
	var tile_order_offset := 0x09 * 0x4000 + (0x46F9 - 0x4000)
	var pattern_offset := 0x09 * 0x4000 + (0x48C3 - 0x4000)
	bytes.resize(maxi(graphics_offset + 8 * Decoder.GRAPHICS_TILE_BYTES, pattern_offset + 4))
	for index in bytes.size():
		bytes[index] = 0
	var row := Decoder.TABLE_FILE_OFFSET
	bytes[row + 0] = 0x62
	bytes[row + 1] = 0x08
	bytes[row + 2] = 0x08
	bytes[row + 3] = 0x01
	bytes[row + 4] = 0x0A
	bytes[row + 6] = 0x30
	bytes[row + 7] = 0x04
	bytes[row + 8] = 0x00
	bytes[row + 9] = 0x70
	bytes[row + 10] = 0xF9
	bytes[row + 11] = 0x46
	bytes[row + 14] = 0xC3
	bytes[row + 15] = 0x48
	for index in 8:
		bytes[tile_order_offset + index] = index
	bytes[pattern_offset] = 0x11
	bytes[pattern_offset + 1] = 0x08
	bytes[pattern_offset + 2] = 0x00
	var decoded := Decoder.decode_definition(bytes, 0)
	_check(decoded.ok, "synthetic Rabite projectile definition is accepted")
	if not decoded.ok:
		return
	_check(decoded.record_bytes == PackedByteArray([0x62, 0x08, 0x08, 0x01, 0x0A, 0x00,
		0x30, 0x04, 0x00, 0x70, 0xF9, 0x46, 0x00, 0x00, 0xC3, 0x48]),
		"projectile decoder preserves the complete 16-byte source row")
	_check(decoded.graphics.bank == 9 and decoded.graphics.cpu_address == 0x7000 and
		decoded.graphics.tile_count == 8 and decoded.tile_order.entries.size() == 8,
		"projectile decoder resolves packed graphics and doubled tile-load count")
	_check(decoded.pattern.bytes == PackedByteArray([0x11, 0x08, 0x00, 0x00]),
		"projectile decoder preserves the bounded simple pattern")
	_check(decoded.pattern.records.size() == 1 and decoded.pattern.records[0].vector == Vector2i(8, 0),
		"projectile decoder exposes the simple pattern's source movement record")
	var tile := Decoder.decode_tile(decoded, 0)
	_check(tile.ok and tile.pixels.size() == 64, "projectile decoder exposes bounded 2bpp tiles")
	_check(not Decoder.decode_definition(bytes, Decoder.RECORD_COUNT).ok,
		"projectile decoder rejects a type outside the source table")

func _test_projectile_timing_and_directions() -> void:
	var definition := _synthetic_definition()
	var projectile_result := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_EAST, 7)
	_check(projectile_result.ok, "native projectile accepts the decoded cardinal definition")
	if not projectile_result.ok:
		return
	var projectile: RefCounted = projectile_result.projectile
	var first: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0))
	_check(first.ok and first.phase == "moved" and
		is_equal_approx(projectile.position.x, 8.0 * VoxelScale.VOXEL_SIZE),
		"projectile moves one source pattern vector on its initial delay")
	for _tick in 7:
		var waiting: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0))
		_check(waiting.ok and waiting.phase == "waiting", "projectile waits for its decoded speed cadence")
	var second: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0))
	_check(second.ok and second.phase == "moved" and
		is_equal_approx(projectile.position.x, 16.0 * VoxelScale.VOXEL_SIZE),
		"projectile moves again after exactly eight fixed ticks")
	var west_result := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_WEST)
	var west: RefCounted = west_result.projectile
	var west_tick: Dictionary = west.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0))
	_check(west_tick.ok and is_equal_approx(west.position.x, -8.0 * VoxelScale.VOXEL_SIZE),
		"projectile rotates the source vector for west-facing actors")
	var hit_result := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_EAST)
	var hit: RefCounted = hit_result.projectile
	var hit_tick: Dictionary = hit.tick(Callable(self, "_floor_query"), Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0))
	_check(hit_tick.ok and hit_tick.phase == "hit_player" and not hit.active and
		hit_tick.direction == Dispatcher.DIRECTION_EAST,
		"projectile consumes itself and reports its live direction on inclusive player collision")

func _test_damage() -> void:
	var normal := Damage.resolve(10, 1, 0, 1, 0, 0xFF)
	_check(normal.ok and normal.effective_power == 10 and normal.damage == 12,
		"enemy projectile uses shared playerHit power and defense arithmetic")
	var resisted := Damage.resolve(10, 1, 0, 1, 1, 0)
	_check(resisted.ok and resisted.effective_power == 8 and resisted.element_resisted and resisted.damage == 8,
		"projectile elemental resistance reduces power by one quarter before playerHit")
	var invalid := Damage.resolve(10, 1, 0, 0, 0, 0x100)
	_check(not invalid.ok, "projectile damage rejects values outside source byte widths")

func _test_free_direction() -> void:
	var definition := _synthetic_definition().duplicate(true)
	definition.collision_flags = 0x72
	var missing_target := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_EAST)
	_check(not missing_target.ok and "player position" in missing_target.error,
		"free-direction projectiles refuse an unbound aim target")
	var target := Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
	var result := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_EAST, 7, target)
	_check(result.ok, "native projectile accepts the decoded free-direction definition")
	if not result.ok:
		return
	var projectile: RefCounted = result.projectile
	var first: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0))
	_check(first.ok and first.phase == "moved" and projectile._free_vector != Vector2i.ZERO and
		projectile._movement_speed == 4 and
		is_equal_approx(projectile.position.x, 4.0 * VoxelScale.VOXEL_SIZE),
		"free-direction projectiles aim at the player and apply the source vector scale")
	var compact := definition.duplicate(true)
	compact.graphics.tile_count = 4
	compact.tile_order.entries = PackedByteArray([0, 1, 2, 3])
	var marker := Billboard.new()
	_check(marker.load_from_definition(compact) == OK,
		"projectile billboard accepts the source's four-tile free-direction art")
	marker.free()

func _test_melee_projectile() -> void:
	var definition := _synthetic_definition().duplicate(true)
	definition.collision_flags = 0x60
	definition.pattern.records = [
		{"direction": 0x11, "vector": Vector2i(8, 0), "unknown": 4},
		{"direction": 0x11, "vector": Vector2i(16, 0), "unknown": 4},
		{"direction": 0x11, "vector": Vector2i(8, 0), "unknown": 4},
	]
	definition.pattern.bytes = PackedByteArray([0x11, 0x08, 0x00, 0x04, 0x11, 0x10, 0x00,
		0x04, 0x11, 0x08, 0x00, 0x04, 0x00])
	var created := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_EAST, 7)
	_check(created.ok, "native projectile accepts a decoded enemy melee definition")
	if not created.ok:
		return
	var projectile: RefCounted = created.projectile
	var owner := {"ok": true, "active": true, "position": Vector3.ZERO,
		"direction": Dispatcher.DIRECTION_EAST}
	var first: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0), owner)
	_check(first.ok and first.phase == "melee_moved" and
		is_equal_approx(projectile.position.x, 8.0 * VoxelScale.VOXEL_SIZE),
		"enemy melee projectile follows its live NPC owner and first source attack offset")
	owner.position = Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0)
	var second: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0), owner)
	_check(second.ok and second.phase == "waiting", "enemy melee projectile preserves source speed cadence")
	for _tick in 6:
		projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0), owner)
	var moved: Dictionary = projectile.tick(Callable(self, "_floor_query"), Vector3(99.0, 0.0, 0.0), owner)
	_check(moved.ok and moved.phase == "melee_moved" and
		is_equal_approx(projectile.position.x, 24.0 * VoxelScale.VOXEL_SIZE),
		"enemy melee projectile applies the next owner-relative source attack offset")
	var hit_created := Projectile.create(definition, Vector3.ZERO, Dispatcher.DIRECTION_EAST, 7)
	owner.position = Vector3.ZERO
	var hit: Dictionary = hit_created.projectile.tick(Callable(self, "_floor_query"),
		Vector3(8.0 * VoxelScale.VOXEL_SIZE, 0.0, 0.0), owner)
	_check(hit.ok and hit.phase == "hit_player" and not hit_created.projectile.active,
		"enemy melee projectile reports player contact through the shared projectile hit path")

func _test_real_rom_if_supplied() -> void:
	if OS.get_environment(RomSource.ENV_KEY).strip_edges().is_empty():
		return
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "supplied real ROM passes provisioning for projectile decoding")
	if not loaded.ok:
		return
	var decoded := Decoder.decode_definition(loaded.bytes, 0)
	var all := Decoder.decode_definitions(loaded.bytes)
	_check(all.ok and all.definitions.size() == Decoder.RECORD_COUNT,
		"real ROM decodes every bounded projectile table row")
	_check(decoded.ok and decoded.source.rom_offset == 0x24479, "real Rabite projectile row is decoded")
	if not all.ok:
		return
	var cardinal_types := []
	for projectile_type in Decoder.RECORD_COUNT:
		if all.definitions[projectile_type].collision_flags == 0x62:
			cardinal_types.append(projectile_type)
	_check(cardinal_types == [0, 2, 3, 5, 9, 0x0D, 0x0E, 0x0F, 0x1F, 0x23, 0x24],
		"real ROM identifies every source-backed cardinal projectile type")
	if not decoded.ok:
		return
	_check(decoded.record_bytes == PackedByteArray([0x62, 0x08, 0x08, 0x01, 0x0A, 0x00,
		0x30, 0x04, 0x00, 0x70, 0xF9, 0x46, 0x71, 0x47, 0xC3, 0x48]),
		"real Rabite projectile row matches the rebuilt source bytes")
	_check(decoded.graphics.rom_offset == 0x27000 and decoded.graphics.tile_count == 8 and
		decoded.tile_order.entries == PackedByteArray([0, 2, 1, 3, 4, 6, 5, 7]) and
		decoded.pattern.bytes == PackedByteArray([0x11, 0x08, 0x00, 0x00]),
		"real Rabite projectile presentation and simple movement data are bounded")
	_check(all.definitions[0x10].collision_flags == 0x60 and
		all.definitions[0x10].pattern.records.size() == 3 and
		all.definitions[0x10].pattern.records[1].vector == Vector2i(16, 0),
		"real ROM exposes all three enemy melee attack offsets")

func _synthetic_definition() -> Dictionary:
	var bytes := PackedByteArray()
	var graphics_offset := 0x09 * 0x4000 + (0x7000 - 0x4000)
	var tile_order_offset := 0x09 * 0x4000 + (0x46F9 - 0x4000)
	var pattern_offset := 0x09 * 0x4000 + (0x48C3 - 0x4000)
	bytes.resize(maxi(graphics_offset + 8 * Decoder.GRAPHICS_TILE_BYTES, pattern_offset + 4))
	for index in bytes.size():
		bytes[index] = 0
	var row := Decoder.TABLE_FILE_OFFSET
	bytes[row] = 0x62
	bytes[row + 1] = 0x08
	bytes[row + 2] = 0x08
	bytes[row + 3] = 0x01
	bytes[row + 4] = 0x0A
	bytes[row + 6] = 0x30
	bytes[row + 7] = 0x04
	bytes[row + 8] = 0x00
	bytes[row + 9] = 0x70
	bytes[row + 10] = 0xF9
	bytes[row + 11] = 0x46
	bytes[row + 14] = 0xC3
	bytes[row + 15] = 0x48
	for index in 8:
		bytes[tile_order_offset + index] = index
	bytes[pattern_offset] = 0x11
	bytes[pattern_offset + 1] = 0x08
	bytes[pattern_offset + 2] = 0x00
	return Decoder.decode_definition(bytes, 0)

func _floor_query(_from: Vector3, destination: Vector3) -> Variant:
	return destination.y

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error("FAIL  " + description)
