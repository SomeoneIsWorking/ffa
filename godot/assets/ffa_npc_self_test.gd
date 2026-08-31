extends SceneTree

const Decoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const CadencedMotion = preload("res://godot/game/npc_cadenced_motion.gd")
const MeleeMotion = preload("res://godot/game/npc_melee_motion.gd")

var _failures: Array[String] = []

func _init() -> void:
	_check(Decoder._actor_name(0x39) == "NPC_GARGOYLE",
		"decoder names the source Gargoyle actor used by shield-bearing rooms")
	_test_synthetic_rabite_definition()
	_test_noncontiguous_tile_order_span()
	_test_bounds_and_target_rejection()
	_test_real_rom_if_supplied()
	if _failures.is_empty():
		print("FFA Godot NPC self-test: immutable Rabite definition cases passed")
		if OS.get_environment(RomSource.ENV_KEY).strip_edges().is_empty():
			print("FFA Godot NPC self-test: real ROM decode not attempted; provide a validated base ROM for that")
		else:
			print("FFA Godot NPC self-test: supplied real ROM Rabite case passed")
		quit(0)
		return
	for failure in _failures:
		push_error("FFA Godot NPC self-test: " + failure)
	quit(1)

func _test_synthetic_rabite_definition() -> void:
	var graphics_offset := 0x0A * 0x4000 + (0x5000 - 0x4000)
	var graphics_bytes := 12 * Decoder.GRAPHICS_TILE_BYTES
	var tile_order_offset := Decoder.TILE_ORDER_BANK * 0x4000 + (Decoder.TILE_ORDER_CPU_ADDRESS - 0x4000)
	var metasprite_offset := Decoder.METASPRITE_BANK * 0x4000 + (Decoder.METASPRITE_CPU_ADDRESS - 0x4000)
	var required_size := maxi(graphics_offset + graphics_bytes, metasprite_offset +
		Decoder.METASPRITE_ENTRY_BYTES * Decoder.METASPRITE_ENTRY_COUNT)
	required_size = maxi(required_size, tile_order_offset + 12)
	required_size = maxi(required_size, Decoder.TARGET_RECORD_FILE_OFFSET + Decoder.NPC_DATA_RECORD_BYTES)
	var bytes := PackedByteArray()
	bytes.resize(required_size)
	for index in bytes.size():
		bytes[index] = 0

	var record := Decoder.TARGET_RECORD_FILE_OFFSET
	bytes[record + 0x00] = 0x91
	bytes[record + 0x01] = 0x11
	bytes[record + 0x02] = 0x50
	bytes[record + 0x03] = 0x06
	bytes[record + 0x04] = 0x00
	bytes[record + 0x05] = 0x90
	bytes[record + 0x06] = Decoder.TILE_ORDER_CPU_ADDRESS & 0xFF
	bytes[record + 0x07] = Decoder.TILE_ORDER_CPU_ADDRESS >> 8
	bytes[record + 0x08] = Decoder.METASPRITE_CPU_ADDRESS & 0xFF
	bytes[record + 0x09] = Decoder.METASPRITE_CPU_ADDRESS >> 8
	for index in Decoder.UNKNOWN_BYTES_COUNT:
		bytes[record + Decoder.UNKNOWN_BYTES_OFFSET + index] = 0xA0 + index
	for index in Decoder.BEHAVIOR_BYTES_COUNT:
		bytes[record + Decoder.BEHAVIOR_BYTES_OFFSET + index] = 0x0F + index
	bytes[record + Decoder.SCRIPT_INDEX_OFFSET] = 0x3D
	bytes[record + Decoder.SCRIPT_INDEX_OFFSET + 1] = 0x00
	bytes[record + Decoder.CHEST_SCRIPT_INDEX_OFFSET] = 0x00
	bytes[record + Decoder.CHEST_SCRIPT_INDEX_OFFSET + 1] = 0x00

	for index in graphics_bytes:
		bytes[graphics_offset + index] = (0x20 + index) & 0xFF
	var tile_order := PackedByteArray([0, 2, 1, 3, 4, 6, 5, 7, 8, 10, 9, 11])
	for index in tile_order.size():
		bytes[tile_order_offset + index] = tile_order[index]
	for index in Decoder.METASPRITE_ENTRY_BYTES * Decoder.METASPRITE_ENTRY_COUNT:
		bytes[metasprite_offset + index] = (0x80 + index) & 0xFF
	bytes[metasprite_offset] = 0x30
	bytes[metasprite_offset + 1] = 0x52
	bytes[metasprite_offset + 2] = 0x50

	var decoded := Decoder.decode_rabite_definition(bytes)
	_check(decoded.ok, "synthetic Rabite actor record is accepted")
	if not decoded.ok:
		return
	_check(decoded.actor_id == Decoder.TARGET_ACTOR_ID and decoded.actor_name == "NPC_RABBITE",
		"decoder preserves the target actor ID and source name")
	_check(decoded.source.bank == 3 and decoded.source.cpu_address == 0x60F2 and
		decoded.source.rom_offset == Decoder.TARGET_RECORD_FILE_OFFSET,
		"decoder preserves the bank-qualified NPC_DATA source location")
	_check(decoded.record_bytes.size() == Decoder.NPC_DATA_RECORD_BYTES and decoded.record_bytes[0] == 0x91,
		"decoder preserves the complete 24-byte immutable record")
	_check(decoded.unknown_bytes == PackedByteArray([0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5]) and
		decoded.behavior_bytes == PackedByteArray([0x0F, 0x10, 0x11, 0x12]),
		"decoder retains opaque and behavior bytes without reinterpreting them")
	_check(decoded.graphics.bank == 0x0A and decoded.graphics.cpu_address == 0x5000 and
		decoded.graphics.rom_offset == graphics_offset and decoded.graphics.tile_count == 12,
		"decoder resolves the packed graphics pointer and source tile count")
	_check(decoded.graphics.bytes.size() == graphics_bytes and decoded.graphics.bytes[0] == 0x20 and
		decoded.graphics.bytes[graphics_bytes - 1] == ((0x20 + graphics_bytes - 1) & 0xFF),
		"decoder extracts exactly the bounded Rabite graphics block")
	_check(decoded.tile_order.entries == tile_order and decoded.tile_order.rom_offset == tile_order_offset,
		"decoder extracts the bounded tile-order entries with their source offset")
	_check(decoded.metasprites.bytes.size() == Decoder.METASPRITE_ENTRY_BYTES * Decoder.METASPRITE_ENTRY_COUNT and
		decoded.metasprites.bytes[0] == 0x30 and decoded.metasprites.bytes[35] == 0xA3,
		"decoder extracts the bounded raw metasprite block")
	_check(decoded.vram_tile_base == 0x50, "decoder preserves the NPC_DATA VRAM tile destination")
	var pose := Decoder.decode_pose(decoded, 0, 0)
	_check(pose.ok and pose.source_tiles == [1, 0] and pose.tiles.size() == 2,
		"decoder resolves one Rabite metasprite row through the bounded tile order")

func _test_noncontiguous_tile_order_span() -> void:
	var graphics_offset := 0x08 * 0x4000
	var tile_order_offset := Decoder.TILE_ORDER_BANK * 0x4000 + \
		(Decoder.TILE_ORDER_CPU_ADDRESS - 0x4000)
	var metasprite_offset := Decoder.METASPRITE_BANK * 0x4000 + \
		(Decoder.METASPRITE_CPU_ADDRESS - 0x4000)
	var bytes := PackedByteArray()
	bytes.resize(maxi(graphics_offset + 6 * Decoder.GRAPHICS_TILE_BYTES,
		maxi(tile_order_offset + 4, metasprite_offset + Decoder.METASPRITE_ENTRY_BYTES)))
	var record := Decoder.TARGET_RECORD_FILE_OFFSET
	bytes[record + 0x02] = 0x7C
	bytes[record + 0x03] = 0x02
	bytes[record + 0x06] = Decoder.TILE_ORDER_CPU_ADDRESS & 0xFF
	bytes[record + 0x07] = Decoder.TILE_ORDER_CPU_ADDRESS >> 8
	bytes[record + 0x08] = Decoder.METASPRITE_CPU_ADDRESS & 0xFF
	bytes[record + 0x09] = Decoder.METASPRITE_CPU_ADDRESS >> 8
	bytes[tile_order_offset] = 4
	bytes[tile_order_offset + 1] = 2
	bytes[tile_order_offset + 2] = 5
	bytes[tile_order_offset + 3] = 3
	bytes[metasprite_offset + 1] = 0x7C
	bytes[metasprite_offset + 2] = 0x7E
	var decoded := Decoder.decode_rabite_definition(bytes)
	var pose := Decoder.decode_pose(decoded, 0) if decoded.ok else {"ok": false}
	_check(decoded.ok and decoded.tile_load_count == 4 and decoded.graphics.tile_count == 6,
		"NPC decoder bounds graphics by the maximum source tile selected by its tile-order load")
	_check(pose.ok and pose.source_tiles == [4, 5],
		"NPC decoder resolves a noncontiguous loaded pair through the shipping pose path")

func _test_bounds_and_target_rejection() -> void:
	var empty := PackedByteArray()
	var empty_result := Decoder.decode_rabite_definition(empty)
	_check(not empty_result.ok, "decoder rejects a ROM too short for the NPC table")
	var table_only := PackedByteArray()
	var table_end := Decoder.NPC_TABLE_FILE_OFFSET + Decoder.NPC_DATA_RECORD_COUNT * Decoder.NPC_DATA_RECORD_BYTES
	table_only.resize(table_end)
	var record := Decoder.TARGET_RECORD_FILE_OFFSET
	table_only[record + 0x03] = 0x06
	table_only[record + 0x04] = 0x00
	table_only[record + 0x05] = 0x90
	table_only[record + 0x06] = Decoder.TILE_ORDER_CPU_ADDRESS & 0xFF
	table_only[record + 0x07] = Decoder.TILE_ORDER_CPU_ADDRESS >> 8
	table_only[record + 0x08] = Decoder.METASPRITE_CPU_ADDRESS & 0xFF
	table_only[record + 0x09] = Decoder.METASPRITE_CPU_ADDRESS >> 8
	var truncated_assets := Decoder.decode_rabite_definition(table_only)
	_check(not truncated_assets.ok, "decoder rejects a complete table whose graphics block is truncated")
	var wrong_target := Decoder.decode_actor_definition(empty, 0x12)
	_check(not wrong_target.ok, "decoder rejects an actor outside its single-target contract")

func _test_real_rom_if_supplied() -> void:
	if OS.get_environment(RomSource.ENV_KEY).strip_edges().is_empty():
		return
	var loaded := RomSource.load_base_rom()
	_check(loaded.ok, "supplied real ROM passes provisioning before NPC decoding")
	if not loaded.ok:
		return
	var decoded := Decoder.decode_rabite_definition(loaded.bytes)
	_check(decoded.ok, "rebuilt FFA ROM contains the complete Rabite definition")
	if not decoded.ok:
		return
	_check(decoded.actor_id == 0x11 and decoded.source.rom_offset == 0xE0F2 and
		decoded.record_bytes == PackedByteArray([
			0x91, 0x11, 0x50, 0x06, 0x00, 0x90, 0x5A, 0x7B, 0x96, 0x7B,
			0x00, 0x01, 0x02, 0x00, 0x00, 0x00, 0x0F, 0x10, 0x10, 0x10,
			0x3D, 0x00, 0x00, 0x00,
		]), "real Rabite record matches the rebuilt source bytes")
	_check(decoded.graphics.bank == 0x0A and decoded.graphics.cpu_address == 0x5000 and
		decoded.graphics.rom_offset == 0x29000 and decoded.graphics.bytes.size() == 192,
		"real Rabite graphics preserve bank, CPU address, file offset, and size")
	_check(decoded.tile_order.rom_offset == 0xFB5A and decoded.tile_order.entries ==
		PackedByteArray([0x00, 0x02, 0x01, 0x03, 0x04, 0x06, 0x05, 0x07, 0x08, 0x0A, 0x09, 0x0B]),
		"real Rabite tile order matches the rebuilt tileorderNpc bytes")
	_check(decoded.metasprites.rom_offset == 0xFB96 and decoded.metasprites.bytes.size() == 36,
		"real Rabite metasprite block is bounded at its evidenced 12 three-byte entries")
	var pose := Decoder.decode_pose(decoded, 0, 0)
	_check(pose.ok and pose.tiles.size() == 2, "real Rabite presentation pose decodes from supplied assets")
	var stats := Decoder.decode_stats(loaded.bytes, int(decoded.stat_table_index))
	_check(stats.ok and stats.source.rom_offset == 0xDAEC and stats.record_bytes == PackedByteArray([
		0x06, 0x01, 0x02, 0x04, 0x00, 0x80, 0x0A, 0x01, 0xFF, 0x00, 0x00, 0x00, 0x01, 0x02,
		]), "real Rabite stat row is decoded from its bounded FFA table")
	if stats.ok:
		_check(stats.base_hp == 1 and stats.physical_defense == 1 and stats.weakness_mask == 4 and
			stats.immunity_mask == 0 and stats.projectile_type == 0 and stats.experience == 1 and
			stats.gold == 2,
			"real Rabite combat, projectile, XP, and gold inputs preserve the source fields")
	var goblin := Decoder.decode_actor_definition(loaded.bytes, 0x12)
	_check(goblin.ok and goblin.actor_name == "NPC_GOBLIN" and goblin.source.rom_offset == 0xE10A,
		"real Goblin NPC_DATA row is decoded from its source-table address")
	if goblin.ok:
		_check(goblin.behavior_bytes == PackedByteArray([0x02, 0x02, 0x03, 0x03]) and
			goblin.metasprite_pointer == 0x7CB6 and goblin.graphics.tile_count == 16,
			"real Goblin keeps its selector bytes, metasprite pointer, and tile count")
	var empty_chest := Decoder.decode_actor_definition(loaded.bytes, 0x0F)
	_check(empty_chest.ok and empty_chest.actor_name == "NPC_0F" and
		empty_chest.metasprite_pointer == 0x2CAB and empty_chest.metasprites.bank == 0 and
		empty_chest.metasprites.cpu_address == 0x2CAB and empty_chest.metasprites.rom_offset == 0x2CAB,
		"real empty-chest NPC_DATA resolves its fixed-bank metasprite table")
	if empty_chest.ok:
		var empty_chest_pose := Decoder.decode_pose(empty_chest, 0)
		_check(empty_chest.tile_load_count == 4 and empty_chest.graphics.tile_count == 6 and
			empty_chest_pose.ok and empty_chest_pose.source_tiles == [4, 5],
			"real empty chest retains its noncontiguous source-tile presentation span")
	var jellyfish := Decoder.decode_actor_definition(loaded.bytes, 0x14)
	var swampman := Decoder.decode_actor_definition(loaded.bytes, 0x15)
	var gargoyle := Decoder.decode_actor_definition(loaded.bytes, 0x39)
	_check(jellyfish.ok and jellyfish.actor_name == "NPC_JELLYFISH" and
		jellyfish.collision_byte == 0x93 and jellyfish.stat_table_index == 0x14 and
		jellyfish.unknown_bytes == PackedByteArray([0, 1, 1, 0, 0, 0]) and
		jellyfish.behavior_bytes == PackedByteArray([0x12, 0x12, 0x0B, 0x0B]),
		"real Jellyfish preserves its name, collision, pose, and high-family selectors")
	_check(swampman.ok and swampman.actor_name == "NPC_SWAMPMAN" and
		swampman.collision_byte == 0x91 and swampman.stat_table_index == 0x15 and
		swampman.unknown_bytes == PackedByteArray([1, 1, 0, 0, 0, 0]) and
		swampman.behavior_bytes == PackedByteArray([0x16, 0x16, 0x16, 0x16]),
		"real Swampman preserves its name, collision, pose, and high-family selectors")
	_check(gargoyle.ok and gargoyle.actor_name == "NPC_GARGOYLE" and
		gargoyle.source.rom_offset == 0xE4B2 and gargoyle.stat_table_index == 0x36 and
		gargoyle.collision_byte == 0x91 and gargoyle.behavior_bytes == PackedByteArray([0x00, 0x00, 0x07, 0x08]),
		"real Gargoyle preserves its source identity and shield-bearing enemy definition")
	if jellyfish.ok and swampman.ok:
		var jellyfish_stats := Decoder.decode_stats(loaded.bytes, int(jellyfish.stat_table_index))
		var swampman_stats := Decoder.decode_stats(loaded.bytes, int(swampman.stat_table_index))
		_check(jellyfish_stats.ok and jellyfish_stats.speed == 9 and
			swampman_stats.ok and swampman_stats.speed == 10,
			"representative high-family movement speeds come from their real stat rows")
	if gargoyle.ok:
		var gargoyle_stats := Decoder.decode_stats(loaded.bytes, int(gargoyle.stat_table_index))
		_check(gargoyle_stats.ok and gargoyle_stats.source.rom_offset == 0xDCF2 and
			gargoyle_stats.touch_damage_elements == 0xD0 and
			(gargoyle_stats.touch_damage_elements & 0x40) != 0,
			"Gargoyle's real stat row retains the FFA directional-shield bit")
	var behavior_table := Decoder.decode_behavior_table(loaded.bytes)
	_check(behavior_table.ok and behavior_table.rows.size() == 30 and
		behavior_table.rows[0x02] == PackedByteArray([
			0x07, 0x06, 0x07, 0x06, 0x07, 0x08, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04,
			0x04, 0x04, 0x0F, 0x0F, 0x09, 0x09, 0x09, 0x09, 0x10, 0x10, 0x10, 0x10,
			0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10,
		]), "real shared NPC behavior table preserves its bounded source rows")
	if behavior_table.ok:
		var total := 0
		var unique: Dictionary = {}
		var cadenced_count := 0
		var melee_count := 0
		var unsupported_high: Array[int] = []
		for row in behavior_table.rows.values():
			for value in row:
				total += 1
				var action := int(value)
				unique[action] = true
				if action >= 0x90 and action <= 0x9F:
					cadenced_count += 1
					if not CadencedMotion.is_action(action):
						unsupported_high.append(action)
				elif action >= 0xB0 and action <= 0xBF:
					melee_count += 1
					if not MeleeMotion.is_action(action):
						unsupported_high.append(action)
		_check(total == 960 and unique.size() == 85 and cadenced_count == 32 and
			melee_count == 36 and unsupported_high.is_empty(),
			"all 960 real behavior entries retain their 85-action denominator and both live high families route")
		var cadenced_selectors := 0
		var melee_selectors := 0
		for actor_id in Decoder.NPC_DATA_RECORD_COUNT:
			var offset := Decoder.NPC_TABLE_FILE_OFFSET + actor_id * Decoder.NPC_DATA_RECORD_BYTES + \
				Decoder.BEHAVIOR_BYTES_OFFSET
			for selector in loaded.bytes.slice(offset, offset + Decoder.BEHAVIOR_BYTES_COUNT):
				if int(selector) in [0x12, 0x13]:
					cadenced_selectors += 1
				elif int(selector) in [0x16, 0x17]:
					melee_selectors += 1
		_check(cadenced_selectors == 24 and melee_selectors == 17,
			"all 191 NPC_DATA rows retain the exact 24 cadenced and 17 melee selector references")

func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures.append(description)
