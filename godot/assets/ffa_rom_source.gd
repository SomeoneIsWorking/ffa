class_name FfaRomSource
extends RefCounted

## Runtime provisioning for the user-supplied Final Fantasy Adventure base image.
##
## This file owns path discovery and image identity. It never accepts a file merely because it
## looks like a Game Boy ROM: the supported size and SHA-1 are both required before bytes leave
## this boundary. No ROM is bundled with the project.

const BASE_ROM_NAME := "Final Fantasy Adventure (USA)"
const BASE_ROM_SIZE := 0x40000
const BASE_ROM_SHA1 := "8b93c55ee2660c60cf86dd70058f96ace98782c8"

const ENV_KEY := "GODOT_FFA_ROM"
const LEGACY_ENV_KEY := "FFA_ROM"
const DOTENV_NAME := ".env"
const DROP_IN_NAMES := ["ffa.gb", "rom.gb", "Final Fantasy Adventure (USA).gb"]
const ROM_SUFFIXES := [".gb", ".gbc", ".sgb"]

static func load_base_rom(project_root: String = "") -> Dictionary:
	var root := _project_root(project_root)
	var selection := _select_path(root)
	if not selection.ok:
		return selection

	var path: String = selection.path
	if not FileAccess.file_exists(path):
		return _failure("FFA base ROM selected by %s does not exist: %s" % [selection.source, path])
	var bytes := FileAccess.get_file_as_bytes(path)
	var validation := validate_base_rom(bytes)
	if not validation.ok:
		return _failure("FFA base ROM at %s is not recognized: %s" % [path, validation.error])

	return {
		"ok": true,
		"bytes": bytes,
		"path": path,
		"source": selection.source,
		"sha1": validation.sha1,
		"name": BASE_ROM_NAME,
	}

static func validate_base_rom(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() != BASE_ROM_SIZE:
		return _failure("expected exactly %d bytes, got %d" % [BASE_ROM_SIZE, bytes.size()])
	var digest := _sha1(bytes)
	if digest != BASE_ROM_SHA1:
		return _failure("expected SHA-1 %s, got %s" % [BASE_ROM_SHA1, digest])
	return {"ok": true, "sha1": digest, "size": bytes.size()}

static func _select_path(root: String) -> Dictionary:
	var process_value := OS.get_environment(ENV_KEY).strip_edges()
	if not process_value.is_empty():
		return {"ok": true, "path": _user_path(root, process_value), "source": ENV_KEY}

	var dotenv := _read_dotenv(root)
	if not dotenv.ok:
		return dotenv
	var values: Dictionary = dotenv.values
	var dotenv_key := ""
	var dotenv_value := ""
	if values.has(ENV_KEY):
		dotenv_key = ENV_KEY
		dotenv_value = String(values[ENV_KEY]).strip_edges()
	elif values.has(LEGACY_ENV_KEY):
		dotenv_key = LEGACY_ENV_KEY
		dotenv_value = String(values[LEGACY_ENV_KEY]).strip_edges()
	if not dotenv_key.is_empty():
		if dotenv_value.is_empty():
			return _failure("%s is present in %s but empty" % [dotenv_key, root.path_join(DOTENV_NAME)])
		return {"ok": true, "path": _user_path(root, dotenv_value), "source": "%s:%s" % [DOTENV_NAME, dotenv_key]}

	var candidates := _drop_in_candidates(root)
	if candidates.size() == 1:
		return {"ok": true, "path": candidates[0], "source": "repo-local drop-in"}
	if candidates.size() > 1:
		return _failure("multiple repo-local FFA ROM drop-ins found; select one with %s: %s" %
			[ENV_KEY, ", ".join(candidates)])

	var unknown := _unknown_rom_files(root)
	if not unknown.is_empty():
		return _failure("no supported drop-in name found; unknown ROM file(s) are present: %s. Set %s explicitly" %
			[", ".join(unknown), ENV_KEY])
	return _failure("FFA base ROM is missing. Set %s, add it to %s, or drop in one of: %s" %
		[ENV_KEY, DOTENV_NAME, ", ".join(DROP_IN_NAMES)])

static func _read_dotenv(root: String) -> Dictionary:
	var path := root.path_join(DOTENV_NAME)
	if not FileAccess.file_exists(path):
		return {"ok": true, "values": {}}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("could not open %s: %s" % [path, error_string(FileAccess.get_open_error())])
	var values: Dictionary = {}
	var line_number := 0
	while not file.eof_reached():
		line_number += 1
		var line := file.get_line().strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		if line.begins_with("export "):
			line = line.trim_prefix("export ").strip_edges()
		var separator := line.find("=")
		if separator <= 0:
			return _failure("malformed %s line %d: expected KEY=value" % [path, line_number])
		var key := line.substr(0, separator).strip_edges()
		var value := line.substr(separator + 1).strip_edges()
		if not _valid_env_key(key):
			return _failure("malformed %s line %d: invalid key '%s'" % [path, line_number, key])
		values[key] = _dotenv_value(value)
	return {"ok": true, "values": values}

static func _drop_in_candidates(root: String) -> Array[String]:
	var candidates: Array[String] = []
	for filename in DROP_IN_NAMES:
		var path := root.path_join(filename)
		if FileAccess.file_exists(path):
			candidates.append(path)
	return candidates

static func _unknown_rom_files(root: String) -> Array[String]:
	var names: Array[String] = []
	var directory := DirAccess.open(root)
	if directory == null:
		return names
	for filename in directory.get_files():
		var lower := filename.to_lower()
		if not _has_rom_suffix(lower) or filename in DROP_IN_NAMES:
			continue
		names.append(filename)
	names.sort()
	return names

static func _has_rom_suffix(filename: String) -> bool:
	for suffix in ROM_SUFFIXES:
		if filename.ends_with(suffix):
			return true
	return false

static func _valid_env_key(key: String) -> bool:
	if key.is_empty():
		return false
	for character in key:
		if not (character == "_" or character.to_upper() != character.to_lower() or character.is_valid_int()):
			return false
	return true

static func _dotenv_value(value: String) -> String:
	if value.length() >= 2:
		var first := value.substr(0, 1)
		var last := value.substr(value.length() - 1, 1)
		if (first == "\"" and last == "\"") or (first == "'" and last == "'"):
			return value.substr(1, value.length() - 2)
	return value

static func _user_path(root: String, value: String) -> String:
	if value.begins_with("res://") or value.begins_with("user://"):
		return ProjectSettings.globalize_path(value).simplify_path()
	if value.begins_with("/"):
		return value.simplify_path()
	return root.path_join(value).simplify_path()

static func _project_root(explicit_root: String) -> String:
	if not explicit_root.is_empty():
		return explicit_root.simplify_path()
	return ProjectSettings.globalize_path("res://").simplify_path()

static func _sha1(bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	var start_error := context.start(HashingContext.HASH_SHA1)
	if start_error != OK:
		return "<sha1 unavailable: %s>" % error_string(start_error)
	context.update(bytes)
	return context.finish().hex_encode()

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
