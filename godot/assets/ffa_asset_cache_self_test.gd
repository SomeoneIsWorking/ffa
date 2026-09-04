extends SceneTree

const RomSource = preload("res://godot/assets/ffa_rom_source.gd")
const AssetCache = preload("res://godot/assets/ffa_asset_cache.gd")
const PrivateFileStore = preload("res://godot/assets/ffa_private_file_store.gd")

const CACHE_PATH := "user://ffa-asset-cache-selftest/assets.bin"
const ACTOR_IDS := [0x11, 0x12, 0x14, 0x15]

var _checks := 0
var _failures: Array[String] = []

func _init() -> void:
	call_deferred("_run")

func _run() -> void:
	_cleanup()
	var source := RomSource.load_base_rom()
	if not source.ok:
		_failures.append("the configured real FFA ROM is required for cache integration: %s" %
			source.error)
		_finish()
		return
	var provisioned := AssetCache.provision(source.bytes, ACTOR_IDS, CACHE_PATH)
	_check(provisioned.ok and not provisioned.cache_hit and FileAccess.file_exists(CACHE_PATH) and
			not FileAccess.file_exists(CACHE_PATH + ".preparing") and
			not FileAccess.file_exists(CACHE_PATH + ".previous"),
		"provisioning transactionally writes one private cache without residue: %s" %
		String(provisioned.get("error", "unknown failure")))
	if not provisioned.ok:
		_finish()
		return
	var bundle: Dictionary = provisioned.bundle
	var moogle_sources_ok := true
	for pose in bundle.player_poses.poses:
		if not bool(pose.moogle):
			continue
		for source_tile in pose.source_tiles:
			moogle_sources_ok = moogle_sources_ok and \
				int(source_tile) >= 0x9C and int(source_tile) <= 0xB3
	_check(bundle.player_poses.poses.size() == 16 and moogle_sources_ok and
			bundle.sword_attack_programs.size() == 16 and
		bundle.item_attack_frames.animation_types.size() == 65 and
		bundle.item_attack_frames.animation_types[1] == 0x08 and
		bundle.item_attack_frames.frames.has(0x0f) and
		bundle.fire_homing_patterns.patterns.size() == 16 and
		bundle.fire_homing_patterns.patterns[0].steps == [Vector2i(6, 0)] and
		bundle.fire_homing_patterns.patterns[1].steps == [Vector2i(6, 2), Vector2i(2, 6)] and
		bundle.font.glyphs.size() == 96 and bundle.font.glyphs[0].size() == 64 and
		bundle.font.status_bar.tiles.size() == 48 and bundle.font.status_bar.tiles[0].size() == 64 and
		bundle.npc_definition_ids.size() > ACTOR_IDS.size() and bundle.npc_definitions.has(0x10) and
		bundle.npc_definitions.has(0x0C) and bundle.npc_definitions.has(0x0D) and
		bundle.npc_definitions.has(0x0E) and bundle.npc_definitions.has(0x0F) and
		bundle.npc_definitions[0x0F].metasprites.bank == 0 and
		bundle.npc_definitions.size() == bundle.npc_definition_ids.size() and
		bundle.npc_behavior_table.size() == 30 and bundle.npc_spawn_table.rows.size() == 109 and
		bundle.npc_spawn_table.rows[0][2].choices == PackedByteArray([0x5e, 0x5e, 0x5e, 0x5e]) and
		bundle.map00_room_scripts.rooms.size() == 256 and
		bundle.map00_room_scripts.rooms[5 * 16 + 7].npc_type_candidates[0].table_index == 0 and
		bundle.map00_room_scripts.rooms[5 * 16 + 7].npc_type_candidates[0].spawn_columns == PackedByteArray([0, 1]) and
		bundle.item_definitions.size() == 57 and
			bundle.spell_definitions.size() == 8 and bundle.equipment_definitions.size() == 46 and
			bundle.progression_tables.thresholds.size() == 101 and bundle.random_table.size() == 256 and
			bundle.sound_effect_programs.request_count == 37 and
			bundle.sound_effect_programs.programs.size() == 37 and
			bundle.music_programs.request_count == 30 and
			bundle.music_programs.tracks.size() == 3,
		"the durable bundle preserves decoder denominators, source-spawn definitions, guarded room setup, and Moogle's source range")
	var without_rom := AssetCache.load_cache(ACTOR_IDS, CACHE_PATH)
	_check(without_rom.ok and without_rom.bundle == bundle,
		"the exact provisioned bundle reloads without source ROM bytes")
	var cache_hit := AssetCache.load_or_build(source.bytes, ACTOR_IDS, CACHE_PATH)
	_check(cache_hit.ok and cache_hit.cache_hit and cache_hit.bundle == bundle,
		"normal initialization reuses a valid source-identified cache")
	var semantic_envelope: Dictionary = bytes_to_var(FileAccess.get_file_as_bytes(CACHE_PATH).slice(
		AssetCache.CACHE_HEADER_BYTES))
	var altered_bundle: Dictionary = bundle.duplicate(true)
	altered_bundle.player_poses.poses[8].source_tiles[0] = 0
	semantic_envelope.payload_bytes = var_to_bytes(altered_bundle)
	semantic_envelope.payload_sha256 = AssetCache._sha256(semantic_envelope.payload_bytes)
	PrivateFileStore.replace_bytes(CACHE_PATH, AssetCache._frame_envelope(semantic_envelope))
	var invalid_pose_set := AssetCache.load_cache(ACTOR_IDS, CACHE_PATH)
	_check(not invalid_pose_set.ok and "Moogle pose" in String(invalid_pose_set.error),
		"a checksum-valid cache with an out-of-range Moogle source tile is rejected")
	var semantic_restore := AssetCache.provision(source.bytes, ACTOR_IDS, CACHE_PATH)
	_check(semantic_restore.ok and semantic_restore.bundle == bundle,
		"provisioning restores the canonical pose set after semantic rejection")
	var wrong_actor_set := AssetCache.load_cache([0x11, 0x12], CACHE_PATH)
	_check(not wrong_actor_set.ok and "actor set" in String(wrong_actor_set.error),
		"a cache built for a different authored actor set is rejected")
	var invalid_ids := AssetCache.load_cache(["rabite"], CACHE_PATH)
	_check(not invalid_ids.ok and "integers" in String(invalid_ids.error),
		"non-numeric actor identities are rejected before cache access")

	var framed := FileAccess.get_file_as_bytes(CACHE_PATH)
	framed[framed.size() - 1] = framed[framed.size() - 1] ^ 0xFF
	PrivateFileStore.replace_bytes(CACHE_PATH, framed)
	var corrupt_file := AssetCache.load_cache(ACTOR_IDS, CACHE_PATH)
	_check(not corrupt_file.ok and "file checksum" in String(corrupt_file.error),
		"a one-byte envelope corruption is rejected before variant decoding")
	var restored := AssetCache.provision(source.bytes, ACTOR_IDS, CACHE_PATH)
	var envelope: Dictionary = bytes_to_var(FileAccess.get_file_as_bytes(CACHE_PATH).slice(
		AssetCache.CACHE_HEADER_BYTES))
	var supported_version: int = int(envelope.version)
	envelope.version = supported_version + 1
	PrivateFileStore.replace_bytes(CACHE_PATH, AssetCache._frame_envelope(envelope))
	var stale_schema := AssetCache.load_cache(ACTOR_IDS, CACHE_PATH)
	_check(restored.ok and not stale_schema.ok and "version" in String(stale_schema.error),
		"an unsupported cache schema is rejected")
	envelope.version = supported_version
	var payload: PackedByteArray = envelope.payload_bytes
	payload[0] = payload[0] ^ 0xFF
	envelope.payload_bytes = payload
	PrivateFileStore.replace_bytes(CACHE_PATH, AssetCache._frame_envelope(envelope))
	var corrupt_payload := AssetCache.load_cache(ACTOR_IDS, CACHE_PATH)
	_check(not corrupt_payload.ok and "checksum" in String(corrupt_payload.error),
		"a one-byte payload corruption is rejected by the stored checksum")
	var rebuilt := AssetCache.load_or_build(source.bytes, ACTOR_IDS, CACHE_PATH)
	_check(rebuilt.ok and not rebuilt.cache_hit and "checksum" in String(rebuilt.rebuilt_because) and
			rebuilt.bundle == bundle,
		"normal initialization rebuilds a rejected cache through the production decoders")
	PrivateFileStore.replace_bytes(CACHE_PATH, PackedByteArray([0x01, 0x02, 0x03]))
	var malformed := AssetCache.load_cache(ACTOR_IDS, CACHE_PATH)
	_check(not malformed.ok and "malformed" in String(malformed.error),
		"a malformed cache envelope is rejected instead of producing empty assets")
	_cleanup()
	_finish()

func _cleanup() -> void:
	for path in [CACHE_PATH, CACHE_PATH + ".preparing", CACHE_PATH + ".previous"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(description)

func _finish() -> void:
	for failure in _failures:
		push_error("FFA asset-cache self-test: " + failure)
	if _failures.is_empty():
		print("FFA asset-cache self-test: %d checks passed" % _checks)
	quit(1 if not _failures.is_empty() else 0)
