class_name FfaAssetCache
extends RefCounted

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const PrivateFileStore = preload("res://godot/assets/ffa_private_file_store.gd")
const PlayerDecoder = preload("res://godot/assets/ffa_player_decoder.gd")
const AttackFrameDecoder = preload("res://godot/assets/ffa_attack_frame_decoder.gd")
const NpcDecoder = preload("res://godot/assets/ffa_npc_decoder.gd")
const NpcChestScriptDecoder = preload("res://godot/assets/ffa_npc_chest_script_decoder.gd")
const NpcSpawnDecoder = preload("res://godot/assets/ffa_npc_spawn_decoder.gd")
const Map00RoomScriptDecoder = preload("res://godot/assets/ffa_map00_room_script_decoder.gd")
const Map00CollisionDecoder = preload("res://godot/assets/ffa_map00_collision_decoder.gd")
const ProjectileDecoder = preload("res://godot/assets/ffa_projectile_decoder.gd")
const FontDecoder = preload("res://godot/assets/ffa_font_decoder.gd")
const ItemDecoder = preload("res://godot/assets/ffa_item_decoder.gd")
const ProgressionDecoder = preload("res://godot/assets/ffa_progression_decoder.gd")
const ApuSfxDecoder = preload("res://godot/audio/ffa_apu_sfx_decoder.gd")
const ApuMusicDecoder = preload("res://godot/audio/ffa_apu_music_decoder.gd")
const RandomState = preload("res://godot/game/ffa_random.gd")
const DeathChestConversion = preload("res://godot/game/death_chest_conversion.gd")

const DEFAULT_CACHE_PATH := "user://ffa-install/assets-v1.bin"
const CACHE_FORMAT := "ffa-native-assets"
const CACHE_VERSION := 19
const CACHE_MAX_BYTES := 8 * 1024 * 1024
const CACHE_MAGIC_HEX := "4646414341434845"
const DIGEST_HEX_BYTES := 64
const CACHE_HEADER_BYTES := 8 + DIGEST_HEX_BYTES

## Load a validated private bundle or rebuild it through the production decoders.
static func load_or_build(rom: PackedByteArray, actor_ids: Array,
		cache_path: String = DEFAULT_CACHE_PATH) -> Dictionary:
	var validation := RomSource.validate_base_rom(rom)
	if not validation.ok:
		return _failure("asset cache requires the exact FFA base ROM: %s" % validation.error)
	var normalized := _normalize_actor_ids(actor_ids)
	if not normalized.ok:
		return normalized
	var cached := _load_cache(cache_path, normalized.ids)
	if cached.ok:
		cached.cache_hit = true
		return cached
	var provisioned := _provision_validated(rom, normalized.ids, cache_path)
	if provisioned.ok:
		provisioned.cache_hit = false
		provisioned.rebuilt_because = cached.error
	return provisioned

## Read the durable cache without retaining or reopening source ROM bytes.
static func load_cache(actor_ids: Array, cache_path: String = DEFAULT_CACHE_PATH) -> Dictionary:
	var normalized := _normalize_actor_ids(actor_ids)
	if not normalized.ok:
		return normalized
	return _load_cache(cache_path, normalized.ids)

## Force a deterministic rebuild for the non-launching provisioning command.
static func provision(rom: PackedByteArray, actor_ids: Array,
		cache_path: String = DEFAULT_CACHE_PATH) -> Dictionary:
	var validation := RomSource.validate_base_rom(rom)
	if not validation.ok:
		return _failure("asset cache requires the exact FFA base ROM: %s" % validation.error)
	var normalized := _normalize_actor_ids(actor_ids)
	if not normalized.ok:
		return normalized
	var result := _provision_validated(rom, normalized.ids, cache_path)
	if result.ok:
		result.cache_hit = false
	return result

static func _provision_validated(rom: PackedByteArray, actor_ids: Array[int],
		cache_path: String) -> Dictionary:
	var built := _build_bundle(rom, actor_ids)
	if not built.ok:
		return built
	var payload_bytes := var_to_bytes(built.bundle)
	var payload_digest := _sha256(payload_bytes)
	if payload_digest.length() != DIGEST_HEX_BYTES:
		return _failure("could not checksum the encoded asset payload")
	var envelope := {
		"format": CACHE_FORMAT,
		"version": CACHE_VERSION,
		"source_sha1": RomSource.BASE_ROM_SHA1,
		"authored_actor_ids": actor_ids,
		"npc_definition_ids": built.npc_definition_ids,
		"payload_sha256": payload_digest,
		"payload_bytes": payload_bytes,
	}
	var cache_bytes := _frame_envelope(envelope)
	if cache_bytes.is_empty() or cache_bytes.size() > CACHE_MAX_BYTES:
		return _failure("encoded asset cache has %d bytes; expected 1..%d" %
			[cache_bytes.size(), CACHE_MAX_BYTES])
	var stored := PrivateFileStore.replace_bytes(cache_path, cache_bytes)
	if not stored.ok:
		return _failure("could not store the private asset cache: %s" % stored.error)
	var verified := _load_cache(cache_path, actor_ids)
	if not verified.ok:
		return _failure("stored asset cache did not verify: %s" % verified.error)
	return verified

static func _load_cache(cache_path: String, actor_ids: Array[int]) -> Dictionary:
	if not FileAccess.file_exists(cache_path):
		return _failure("private asset cache is missing: %s" % cache_path)
	var size := FileAccess.get_size(cache_path)
	if size < CACHE_HEADER_BYTES + 4 or size > CACHE_MAX_BYTES:
		return _failure("private asset cache is malformed: %d bytes is outside %d..%d" %
			[size, CACHE_HEADER_BYTES + 4, CACHE_MAX_BYTES])
	var file := FileAccess.open(cache_path, FileAccess.READ)
	if file == null:
		return _failure("could not open the private asset cache: %s" %
			error_string(FileAccess.get_open_error()))
	var bytes := file.get_buffer(size)
	if bytes.size() != size:
		return _failure("private asset cache read %d of %d bytes" % [bytes.size(), size])
	var magic := _magic_bytes()
	if bytes.slice(0, magic.size()) != magic:
		return _failure("private asset cache magic does not match")
	var stored_digest := bytes.slice(magic.size(), CACHE_HEADER_BYTES).get_string_from_utf8()
	var envelope_bytes := bytes.slice(CACHE_HEADER_BYTES)
	if stored_digest.length() != DIGEST_HEX_BYTES or stored_digest != _sha256(envelope_bytes):
		return _failure("private asset cache file checksum does not match")
	var decoded: Variant = bytes_to_var(envelope_bytes)
	if not decoded is Dictionary:
		return _failure("private asset cache envelope is malformed")
	var envelope: Dictionary = decoded
	if String(envelope.get("format", "")) != CACHE_FORMAT or \
			int(envelope.get("version", -1)) != CACHE_VERSION:
		return _failure("private asset cache format or version is unsupported")
	if String(envelope.get("source_sha1", "")) != RomSource.BASE_ROM_SHA1:
		return _failure("private asset cache was built from a different ROM identity")
	var cached_authored_ids: Variant = envelope.get("authored_actor_ids", [])
	if not cached_authored_ids is Array or Array(cached_authored_ids) != actor_ids:
		return _failure("private asset cache actor set does not match the authored roster")
	var definition_ids: Variant = envelope.get("npc_definition_ids", [])
	if not definition_ids is Array:
		return _failure("private asset cache source NPC definition set is missing")
	var normalized_definitions := _normalize_actor_ids(definition_ids)
	if not normalized_definitions.ok or normalized_definitions.ids != definition_ids:
		return _failure("private asset cache source NPC definition set is invalid")
	var payload_bytes: Variant = envelope.get("payload_bytes", PackedByteArray())
	if not payload_bytes is PackedByteArray or payload_bytes.is_empty():
		return _failure("private asset cache payload is missing")
	var payload_digest := String(envelope.get("payload_sha256", ""))
	if payload_digest.length() != DIGEST_HEX_BYTES or payload_digest != _sha256(payload_bytes):
		return _failure("private asset cache payload checksum does not match")
	var payload_variant: Variant = bytes_to_var(payload_bytes)
	if not payload_variant is Dictionary:
		return _failure("private asset cache payload is malformed")
	var payload: Dictionary = payload_variant
	var payload_error := _validate_bundle(payload, normalized_definitions.ids)
	if not payload_error.is_empty():
		return _failure("private asset cache payload is invalid: %s" % payload_error)
	return {"ok": true, "bundle": payload, "path": cache_path,
		"source_sha1": RomSource.BASE_ROM_SHA1, "actor_ids": normalized_definitions.ids,
		"authored_actor_ids": actor_ids}

static func _build_bundle(rom: PackedByteArray, authored_actor_ids: Array[int]) -> Dictionary:
	var player_poses := PlayerDecoder.decode_pose_set(rom)
	if not player_poses.ok:
		return _decode_failure("player pose set", player_poses)
	var sword_frame := AttackFrameDecoder.decode_sword_frame(rom)
	if not sword_frame.ok:
		return _decode_failure("sword attack frame", sword_frame)
	var sword_attack_programs: Array = []
	for stream_offset in sword_frame.stream_offsets:
		var program := AttackFrameDecoder.decode_program(rom, stream_offset)
		if not program.ok:
			return _decode_failure("sword attack program", program)
		sword_attack_programs.append(program)
	var item_attack_frames := AttackFrameDecoder.decode_item_animation_set(rom)
	if not item_attack_frames.ok:
		return _decode_failure("item/spell attack frames", item_attack_frames)
	var fire_homing_patterns := AttackFrameDecoder.decode_fire_homing_patterns(rom)
	if not fire_homing_patterns.ok:
		return _decode_failure("Fire homing patterns", fire_homing_patterns)
	var npc_spawn_table := NpcSpawnDecoder.decode(rom)
	if not npc_spawn_table.ok:
		return _decode_failure("NPC spawn table", npc_spawn_table)
	var map00_room_scripts := Map00RoomScriptDecoder.decode(rom)
	if not map00_room_scripts.ok:
		return _decode_failure("map $00 room scripts", map00_room_scripts)
	var map00_collision := Map00CollisionDecoder.decode(rom)
	if not map00_collision.ok:
		return _decode_failure("map $00 collision", map00_collision)
	var definition_ids := _definition_ids(authored_actor_ids, npc_spawn_table, map00_room_scripts)
	if not definition_ids.ok:
		return definition_ids
	var definitions: Dictionary = {}
	var stats_by_index: Dictionary = {}
	for actor_id in definition_ids.ids:
		var definition := NpcDecoder.decode_actor_definition(rom, actor_id)
		if not definition.ok:
			return _decode_failure("NPC $%02x definition" % actor_id, definition)
		definitions[actor_id] = definition
		var stat_index := int(definition.stat_table_index)
		if stats_by_index.has(stat_index):
			continue
		var stats := NpcDecoder.decode_stats(rom, stat_index)
		if not stats.ok:
			return _decode_failure("NPC stat row $%02x" % stat_index, stats)
		stats_by_index[stat_index] = stats
	var chest_indices := NpcDecoder.decode_chest_script_indices(rom)
	if not chest_indices.ok:
		return _decode_failure("NPC death-chest script indexes", chest_indices)
	var chest_programs := NpcChestScriptDecoder.decode(rom, chest_indices.script_indices)
	if not chest_programs.ok:
		return _decode_failure("NPC death-chest scripts", chest_programs)
	var behavior_table := NpcDecoder.decode_behavior_table(rom)
	if not behavior_table.ok:
		return _decode_failure("NPC behavior table", behavior_table)
	var projectiles := ProjectileDecoder.decode_definitions(rom)
	if not projectiles.ok:
		return _decode_failure("projectile definitions", projectiles)
	var font := FontDecoder.decode(rom)
	if not font.ok:
		return _decode_failure("HUD font", font)
	var item_tables := ItemDecoder.decode_tables(rom)
	if not item_tables.ok:
		return _decode_failure("item tables", item_tables)
	var progression := ProgressionDecoder.decode(rom)
	if not progression.ok:
		return _decode_failure("progression tables", progression)
	var sound_effects := ApuSfxDecoder.decode(rom)
	if not sound_effects.ok:
		return _decode_failure("APU sound-effect programs", sound_effects)
	var music := ApuMusicDecoder.decode(rom)
	if not music.ok:
		return _decode_failure("APU music programs", music)
	var random_table := rom.slice(RandomState.TABLE_OFFSET,
		RandomState.TABLE_OFFSET + RandomState.TABLE_SIZE)
	var bundle := {
		"player_poses": player_poses,
		"sword_attack_frame": sword_frame,
		"sword_attack_programs": sword_attack_programs,
		"item_attack_frames": item_attack_frames,
		"fire_homing_patterns": fire_homing_patterns,
		"npc_definitions": definitions,
		"npc_definition_ids": definition_ids.ids,
		"npc_chest_programs": chest_programs,
		"npc_stats_by_index": stats_by_index,
		"npc_behavior_table": behavior_table.rows,
		"npc_spawn_table": npc_spawn_table,
		"map00_room_scripts": map00_room_scripts,
		"map00_collision": map00_collision,
		"projectile_definitions": projectiles.definitions,
		"font": font,
		"item_definitions": item_tables.items,
		"spell_definitions": item_tables.spells,
		"equipment_definitions": item_tables.equipment,
		"progression_tables": progression,
		"sound_effect_programs": sound_effects,
		"music_programs": music,
		"random_table": random_table,
	}
	var bundle_error := _validate_bundle(bundle, definition_ids.ids)
	if not bundle_error.is_empty():
		return _failure("decoded asset bundle is invalid: %s" % bundle_error)
	return {"ok": true, "bundle": bundle, "npc_definition_ids": definition_ids.ids}

static func _validate_bundle(bundle: Dictionary, definition_ids: Array[int]) -> String:
	var player_poses: Variant = bundle.get("player_poses", {})
	if not player_poses is Dictionary:
		return "player pose set is missing"
	var player_pose_error := PlayerDecoder.validate_pose_set(player_poses)
	if not player_pose_error.is_empty():
		return player_pose_error
	var sword_frame: Variant = bundle.get("sword_attack_frame", {})
	if not sword_frame is Dictionary or not sword_frame.get("ok", false):
		return "sword attack frame is missing"
	var sword_attack_programs: Variant = bundle.get("sword_attack_programs", [])
	if not sword_attack_programs is Array or sword_attack_programs.size() != AttackFrameDecoder.DIRECTIONAL_STREAM_COUNT:
		return "sword attack program count is not %d" % AttackFrameDecoder.DIRECTIONAL_STREAM_COUNT
	for program in sword_attack_programs:
		var program_error := AttackFrameDecoder.validate_program(program)
		if not program_error.is_empty():
			return "sword attack %s" % program_error
	var item_attack_frames: Variant = bundle.get("item_attack_frames", {})
	if not item_attack_frames is Dictionary or not item_attack_frames.get("ok", false):
		return "item/spell attack frame set is missing"
	var animation_types: Variant = item_attack_frames.get("animation_types", {})
	if not animation_types is Dictionary or animation_types.size() != AttackFrameDecoder.PUBLIC_ITEM_OR_SPELL_COUNT:
		return "item/spell animation selection count is not %d" % AttackFrameDecoder.PUBLIC_ITEM_OR_SPELL_COUNT
	var item_frames: Variant = item_attack_frames.get("frames", {})
	if not item_frames is Dictionary or item_frames.is_empty():
		return "item/spell attack frame definitions are missing"
	for public_id in animation_types:
		var animation_type := int(animation_types[public_id])
		if animation_type == 0:
			continue
		if not item_frames.has(animation_type) or not item_frames[animation_type].get("ok", false):
			return "item/spell ID $%02x has no decoded attack frame" % int(public_id)
	for animation_type in item_frames:
		var programs: Variant = item_frames[animation_type].get("programs", [])
		if not programs is Array or programs.size() != AttackFrameDecoder.DIRECTIONAL_STREAM_COUNT:
			return "item/spell attack frame $%02x has an incomplete program set" % int(animation_type)
		for program in programs:
			var program_error := AttackFrameDecoder.validate_program(program)
			if not program_error.is_empty():
				return "item/spell attack frame $%02x %s" % [int(animation_type), program_error]
	var fire_homing_patterns: Variant = bundle.get("fire_homing_patterns", {})
	var fire_homing_error := AttackFrameDecoder.validate_fire_homing_patterns(fire_homing_patterns)
	if not fire_homing_error.is_empty():
		return fire_homing_error
	var definitions: Variant = bundle.get("npc_definitions", {})
	if not definitions is Dictionary or definitions.size() != definition_ids.size():
		return "NPC definition set does not match source-required actor set"
	var bundle_definition_ids: Variant = bundle.get("npc_definition_ids", [])
	if not bundle_definition_ids is Array or Array(bundle_definition_ids) != definition_ids:
		return "NPC definition identity list does not match the source-required set"
	var stats: Variant = bundle.get("npc_stats_by_index", {})
	if not stats is Dictionary or stats.is_empty():
		return "NPC stat rows are missing"
	for actor_id in definition_ids:
		if not definitions.has(actor_id) or not definitions[actor_id].get("ok", false):
			return "NPC definition $%02x is missing" % actor_id
		var stat_index := int(definitions[actor_id].get("stat_table_index", -1))
		if not stats.has(stat_index) or not stats[stat_index].get("ok", false):
			return "NPC stat row $%02x is missing" % stat_index
	var chest_programs: Variant = bundle.get("npc_chest_programs", {})
	var chest_program_error := NpcChestScriptDecoder.validate(chest_programs)
	if not chest_program_error.is_empty():
		return chest_program_error
	var behavior: Variant = bundle.get("npc_behavior_table", {})
	if not behavior is Dictionary or behavior.size() != NpcDecoder.BEHAVIOR_TABLE_ROW_COUNT:
		return "NPC behavior table row count is not %d" % NpcDecoder.BEHAVIOR_TABLE_ROW_COUNT
	var npc_spawn_table: Variant = bundle.get("npc_spawn_table", {})
	var spawn_table_error := NpcSpawnDecoder.validate(npc_spawn_table)
	if not spawn_table_error.is_empty():
		return spawn_table_error
	var map00_room_scripts: Variant = bundle.get("map00_room_scripts", {})
	var room_script_error := Map00RoomScriptDecoder.validate(map00_room_scripts)
	if not room_script_error.is_empty():
		return room_script_error
	var map00_collision: Variant = bundle.get("map00_collision", {})
	var collision_error := Map00CollisionDecoder.validate(map00_collision)
	if not collision_error.is_empty():
		return collision_error
	var projectiles: Variant = bundle.get("projectile_definitions", {})
	if not projectiles is Dictionary or projectiles.size() != ProjectileDecoder.RECORD_COUNT:
		return "projectile definition count is not %d" % ProjectileDecoder.RECORD_COUNT
	for projectile_type in ProjectileDecoder.RECORD_COUNT:
		var definition: Variant = projectiles.get(projectile_type, {})
		if not definition is Dictionary or not definition.get("ok", false):
			return "projectile definition $%02x is missing" % projectile_type
		var pattern: Variant = definition.get("pattern", {})
		var pattern_records: Variant = []
		if pattern is Dictionary:
			pattern_records = pattern.get("records", [])
		if not pattern_records is Array or pattern_records.is_empty():
			return "projectile definition $%02x has no decoded pattern records" % projectile_type
		for record in pattern_records:
			if not record is Dictionary or not record.get("vector", null) is Vector2i:
				return "projectile definition $%02x has an invalid pattern record" % projectile_type
	var font: Variant = bundle.get("font", {})
	var font_error := FontDecoder.validate(font)
	if not font_error.is_empty():
		return font_error
	for entry in [["item_definitions", ItemDecoder.ITEM_RECORD_COUNT],
			["spell_definitions", ItemDecoder.SPELL_RECORD_COUNT],
			["equipment_definitions", ItemDecoder.EQUIPMENT_RECORD_COUNT]]:
		var records: Variant = bundle.get(entry[0], {})
		if not records is Dictionary or records.size() != entry[1]:
			return "%s count is not %d" % [entry[0], entry[1]]
	var progression: Variant = bundle.get("progression_tables", {})
	if not progression is Dictionary or not progression.get("ok", false) or \
			progression.get("thresholds", []).size() != ProgressionDecoder.XP_THRESHOLD_COUNT or \
			progression.get("choices", []).size() != ProgressionDecoder.CHOICE_COUNT:
		return "progression tables are incomplete"
	var random_table: Variant = bundle.get("random_table", PackedByteArray())
	if not random_table is PackedByteArray or random_table.size() != RandomState.TABLE_SIZE:
		return "random table is not %d bytes" % RandomState.TABLE_SIZE
	var sound_effects: Variant = bundle.get("sound_effect_programs", {})
	if not sound_effects is Dictionary:
		return "sound-effect programs are missing"
	var sound_effect_error := ApuSfxDecoder.validate(sound_effects)
	if not sound_effect_error.is_empty():
		return sound_effect_error
	var music: Variant = bundle.get("music_programs", {})
	if not music is Dictionary:
		return "music programs are missing"
	var music_error := ApuMusicDecoder.validate(music)
	if not music_error.is_empty():
		return music_error
	return ""

static func _normalize_actor_ids(actor_ids: Array) -> Dictionary:
	var unique: Dictionary = {NpcDecoder.TARGET_ACTOR_ID: true}
	for value in actor_ids:
		if typeof(value) != TYPE_INT:
			return _failure("asset cache actor IDs must be integers")
		var actor_id := int(value)
		if actor_id < 0 or actor_id >= NpcDecoder.NPC_DATA_RECORD_COUNT:
			return _failure("asset cache actor ID $%02x is outside the NPC table" % actor_id)
		unique[actor_id] = true
	var ids: Array[int] = []
	for actor_id in unique:
		ids.append(int(actor_id))
	ids.sort()
	return {"ok": true, "ids": ids}

static func _definition_ids(authored_actor_ids: Array[int], npc_spawn_table: Dictionary,
		map00_room_scripts: Dictionary) -> Dictionary:
	var spawn_error := NpcSpawnDecoder.validate(npc_spawn_table)
	if not spawn_error.is_empty():
		return _failure("source NPC spawn table is invalid: %s" % spawn_error)
	var script_error := Map00RoomScriptDecoder.validate(map00_room_scripts)
	if not script_error.is_empty():
		return _failure("map $00 room scripts are invalid: %s" % script_error)
	var required: Dictionary = {}
	for actor_id in DeathChestConversion.required_actor_ids():
		required[actor_id] = true
	for actor_id in authored_actor_ids:
		required[actor_id] = true
	for room in map00_room_scripts.rooms:
		for candidate in room.npc_type_candidates:
			var table_index := int(candidate.table_index)
			for column_index in candidate.spawn_columns:
				var choices: PackedByteArray = npc_spawn_table.rows[table_index][int(column_index)].choices
				for actor_id in choices:
					required[int(actor_id)] = true
	var ids: Array[int] = []
	for actor_id in required:
		ids.append(int(actor_id))
	ids.sort()
	return _normalize_actor_ids(ids)

static func _sha256(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	if context.start(HashingContext.HASH_SHA256) != OK:
		return ""
	context.update(bytes)
	return context.finish().hex_encode()

static func _frame_envelope(envelope: Dictionary) -> PackedByteArray:
	var envelope_bytes := var_to_bytes(envelope)
	var digest := _sha256(envelope_bytes)
	if digest.length() != DIGEST_HEX_BYTES:
		return PackedByteArray()
	var framed := _magic_bytes()
	framed.append_array(digest.to_utf8_buffer())
	framed.append_array(envelope_bytes)
	return framed

static func _magic_bytes() -> PackedByteArray:
	return CACHE_MAGIC_HEX.hex_decode()

static func _decode_failure(label: String, result: Dictionary) -> Dictionary:
	return _failure("%s failed: %s" % [label, result.get("error", "unknown decoder error")])

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
