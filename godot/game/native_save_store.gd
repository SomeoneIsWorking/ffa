class_name FfaNativeSaveStore
extends RefCounted

## Versioned native save envelope. This is deliberately separate from FFA SRAM:
## native saves contain adapted state and never emulate MBC2 writes or retain ROM bytes.

const MAGIC: String = "FFA_NATIVE_SAVE"
const VERSION: int = 4
const SLOT_COUNT: int = 2
const DEFAULT_PATH_FORMAT: String = "user://ffa-native-slot-%d.save"

static func save_slot(slot: int, payload: Dictionary, path_format: String = DEFAULT_PATH_FORMAT) -> Dictionary:
	if not _valid_slot(slot):
		return {"ok": false, "error": "native save slot must be in the range 1..2"}
	var encoded := encode(payload)
	if not encoded.ok:
		return encoded
	var path := path_format % slot
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "native save could not be opened: %s" % path}
	file.store_buffer(encoded.bytes)
	return {"ok": true, "slot": slot, "path": path, "bytes": encoded.bytes.size()}

static func load_slot(slot: int, path_format: String = DEFAULT_PATH_FORMAT) -> Dictionary:
	if not _valid_slot(slot):
		return {"ok": false, "error": "native save slot must be in the range 1..2"}
	var path := path_format % slot
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "native save slot %d is empty" % slot}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"ok": false, "error": "native save could not be opened: %s" % path}
	return decode(file.get_buffer(file.get_length()))

static func inspect_slot(slot: int, path_format: String = DEFAULT_PATH_FORMAT) -> Dictionary:
	if not _valid_slot(slot):
		return {"ok": false, "available": false, "state": "invalid", "slot": slot,
			"message": "native save slot must be in the range 1..2"}
	var path := path_format % slot
	if not FileAccess.file_exists(path):
		return {"ok": true, "available": false, "state": "empty", "slot": slot,
			"message": "Native save slot %d is empty" % slot}
	var loaded := load_slot(slot, path_format)
	if not loaded.ok:
		return {"ok": false, "available": false, "state": "invalid", "slot": slot,
			"message": String(loaded.error)}
	var progression: Variant = loaded.payload.get("progression", null)
	var vitals: Variant = loaded.payload.get("vitals", null)
	if not progression is Dictionary or not vitals is Dictionary or \
			not progression.has("level") or not vitals.has("current_hp") or not vitals.has("max_hp"):
		return {"ok": false, "available": false, "state": "invalid", "slot": slot,
			"message": "native save slot %d has no startup summary" % slot}
	return {"ok": true, "available": true, "state": "available", "slot": slot,
		"level": int(progression.level), "current_hp": int(vitals.current_hp),
		"max_hp": int(vitals.max_hp), "message": "Load native save slot %d" % slot}

static func encode(payload: Dictionary) -> Dictionary:
	if payload.is_empty():
		return {"ok": false, "error": "native save payload must not be empty"}
	var payload_json := _canonical_json(payload)
	var envelope := {"magic": MAGIC, "version": VERSION, "payload": payload,
		"checksum": _checksum(payload_json)}
	return {"ok": true, "bytes": JSON.stringify(envelope).to_utf8_buffer()}

static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.is_empty():
		return {"ok": false, "error": "native save is empty"}
	var parsed = JSON.parse_string(bytes.get_string_from_utf8())
	if not parsed is Dictionary:
		return {"ok": false, "error": "native save is not a JSON object"}
	if parsed.get("magic", "") != MAGIC or int(parsed.get("version", -1)) != VERSION:
		return {"ok": false, "error": "native save schema is unsupported"}
	var payload = parsed.get("payload", null)
	if not payload is Dictionary or payload.is_empty():
		return {"ok": false, "error": "native save payload is missing"}
	var expected := _checksum(_canonical_json(payload))
	if String(parsed.get("checksum", "")) != expected:
		return {"ok": false, "error": "native save checksum mismatch"}
	return {"ok": true, "payload": payload}

static func _valid_slot(slot: int) -> bool:
	return slot >= 1 and slot <= SLOT_COUNT

static func _checksum(value: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(value.to_utf8_buffer())
	return context.finish().hex_encode()

static func _canonical_json(value: Variant) -> String:
	if value is Dictionary:
		var keys: Array[String] = []
		for key in value.keys():
			keys.append(String(key))
		keys.sort()
		var fields: Array[String] = []
		for key in keys:
			fields.append(JSON.stringify(key) + ":" + _canonical_json(value[key]))
		return "{" + ",".join(fields) + "}"
	if value is Array:
		var entries: Array[String] = []
		for entry in value:
			entries.append(_canonical_json(entry))
		return "[" + ",".join(entries) + "]"
	if typeof(value) == TYPE_FLOAT and is_equal_approx(value, round(value)):
		return JSON.stringify(int(value))
	return JSON.stringify(value)
