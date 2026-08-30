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
const DEFAULT_SELECTION_PATH := "user://ffa-rom-selection.json"
const DEFAULT_IMPORT_PATH := "user://ffa-install/rom.gb"
const SELECTION_VERSION := 1
const ZIP_MAX_BYTES := 64 * 1024 * 1024
const ZIP_MAX_ENTRIES := 4096

static func load_base_rom(project_root: String = "",
		selection_path: String = DEFAULT_SELECTION_PATH) -> Dictionary:
	var root := _project_root(project_root)
	var selection := _select_path(root, selection_path)
	if not selection.ok:
		return selection
	return _load_selected_path(String(selection.path), String(selection.source))

static func accept_selection(path: String, selection_path: String = DEFAULT_SELECTION_PATH,
		import_path: String = DEFAULT_IMPORT_PATH) -> Dictionary:
	var selected := path.strip_edges()
	if selected.is_empty():
		return _failure("no FFA ROM or ZIP was selected")
	selected = _user_path(_project_root(""), selected)
	var accepted: Dictionary
	if selected.get_extension().to_lower() == "zip":
		accepted = _accept_zip(selected, import_path)
	else:
		accepted = _load_selected_path(selected, "file picker")
	if not accepted.ok:
		return accepted
	var persisted := _persist_selection(String(accepted.path), selection_path)
	if not persisted.ok:
		return persisted
	accepted.source = "saved selection"
	return accepted

static func forget_selection(selection_path: String = DEFAULT_SELECTION_PATH) -> Dictionary:
	var absolute := ProjectSettings.globalize_path(selection_path)
	if not FileAccess.file_exists(absolute):
		return {"ok": true, "removed": false}
	var error := DirAccess.remove_absolute(absolute)
	if error != OK:
		return _failure("could not remove the saved FFA ROM selection: %s" % error_string(error))
	return {"ok": true, "removed": true}

static func _load_selected_path(path: String, source: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("FFA base ROM selected by %s does not exist: %s" % [source, path])
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _failure("could not open FFA base ROM selected by %s: %s" %
			[source, error_string(FileAccess.get_open_error())])
	var bytes := file.get_buffer(file.get_length())
	var validation := validate_base_rom(bytes)
	if not validation.ok:
		return _failure("FFA base ROM at %s is not recognized: %s" % [path, validation.error])

	return {
		"ok": true,
		"bytes": bytes,
		"path": path,
		"source": source,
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

static func _select_path(root: String, selection_path: String) -> Dictionary:
	for process_key in [ENV_KEY, LEGACY_ENV_KEY]:
		var process_value := OS.get_environment(process_key).strip_edges()
		if not process_value.is_empty():
			return {"ok": true, "path": _user_path(root, process_value), "source": process_key}

	# An explicit in-product selection must outrank a repository .env/drop-in; otherwise the
	# Change ROM action validates and persists a replacement only to reload the old configured path.
	var persisted := _read_selection(selection_path)
	if not persisted.ok:
		return persisted
	if not String(persisted.get("path", "")).is_empty():
		return {"ok": true, "path": String(persisted.path), "source": "saved selection"}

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

static func _accept_zip(path: String, import_path: String) -> Dictionary:
	var archive_size := FileAccess.get_size(path)
	if archive_size < 0:
		return _failure("could not inspect selected ZIP: %s" % path)
	if archive_size > ZIP_MAX_BYTES:
		return _failure("selected ZIP is %d bytes; the limit is %d" % [archive_size, ZIP_MAX_BYTES])
	var archive := ZIPReader.new()
	var open_error := archive.open(path)
	if open_error != OK:
		return _failure("could not open selected ZIP: %s" % error_string(open_error))
	var entries := archive.get_files()
	if entries.size() > ZIP_MAX_ENTRIES:
		archive.close()
		return _failure("selected ZIP has %d entries; the limit is %d" % [entries.size(), ZIP_MAX_ENTRIES])
	var matches: Array[Dictionary] = []
	var candidates := 0
	var rejected: Array[String] = []
	for entry in entries:
		var member := String(entry)
		if not _safe_zip_member(member):
			archive.close()
			return _failure("selected ZIP contains an unsafe member path: %s" % member)
		if not _has_rom_suffix(member.to_lower()):
			continue
		candidates += 1
		var bytes := archive.read_file(member)
		var validation := validate_base_rom(bytes)
		if validation.ok:
			matches.append({"member": member, "bytes": bytes, "sha1": validation.sha1})
		elif rejected.size() < 3:
			rejected.append("%s: %s" % [member, validation.error])
	archive.close()
	if matches.size() != 1:
		var detail := ""
		if not rejected.is_empty():
			detail = " Rejected candidates: %s" % "; ".join(rejected)
		return _failure("selected ZIP scanned %d entries and %d ROM candidate(s), but found %d exact %s image(s).%s" %
			[entries.size(), candidates, matches.size(), BASE_ROM_NAME, detail])
	var match: Dictionary = matches[0]
	var stored := _atomic_replace_bytes(import_path, match.bytes)
	if not stored.ok:
		return stored
	return {"ok": true, "bytes": match.bytes, "path": import_path, "source": "ZIP:%s" % match.member,
		"sha1": match.sha1, "name": BASE_ROM_NAME}

static func _safe_zip_member(path: String) -> bool:
	if path.is_empty() or path.begins_with("/") or path.begins_with("\\"):
		return false
	var normalized := path.replace("\\", "/")
	if normalized.length() >= 2 and normalized.substr(1, 1) == ":":
		return false
	for component in normalized.split("/", false):
		if component == "..":
			return false
	return true

static func _read_selection(selection_path: String) -> Dictionary:
	if not FileAccess.file_exists(selection_path):
		return {"ok": true, "path": ""}
	var file := FileAccess.open(selection_path, FileAccess.READ)
	if file == null:
		return _failure("could not open the saved FFA ROM selection: %s" %
			error_string(FileAccess.get_open_error()))
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not parsed is Dictionary or int(parsed.get("version", -1)) != SELECTION_VERSION:
		return _failure("the saved FFA ROM selection is malformed or unsupported")
	var path := String(parsed.get("path", "")).strip_edges()
	if path.is_empty():
		return _failure("the saved FFA ROM selection has no path")
	return {"ok": true, "path": path}

static func _persist_selection(path: String, selection_path: String) -> Dictionary:
	var payload := JSON.stringify({"version": SELECTION_VERSION, "path": path}).to_utf8_buffer()
	var written := _atomic_replace_bytes(selection_path, payload)
	if not written.ok:
		return _failure("could not save the FFA ROM selection: %s" % written.error)
	return {"ok": true}

static func _atomic_replace_bytes(path: String, bytes: PackedByteArray) -> Dictionary:
	var destination := ProjectSettings.globalize_path(path)
	var parent := destination.get_base_dir()
	var directory_error := DirAccess.make_dir_recursive_absolute(parent)
	if directory_error != OK:
		return _failure("could not create %s: %s" % [parent, error_string(directory_error)])
	var preparing := destination + ".preparing"
	var previous := destination + ".previous"
	if FileAccess.file_exists(preparing):
		var stale_error := DirAccess.remove_absolute(preparing)
		if stale_error != OK:
			return _failure("could not clean stale preparation: %s" % error_string(stale_error))
	var file := FileAccess.open(preparing, FileAccess.WRITE)
	if file == null:
		return _failure("could not prepare %s: %s" % [destination, error_string(FileAccess.get_open_error())])
	file.store_buffer(bytes)
	file.flush()
	file.close()
	if FileAccess.get_size(preparing) != bytes.size():
		DirAccess.remove_absolute(preparing)
		return _failure("prepared file size does not match the accepted bytes")
	if FileAccess.file_exists(previous):
		var old_backup_error := DirAccess.remove_absolute(previous)
		if old_backup_error != OK:
			DirAccess.remove_absolute(preparing)
			return _failure("could not clean the previous backup: %s" % error_string(old_backup_error))
	var moved_previous := false
	if FileAccess.file_exists(destination):
		var preserve_error := DirAccess.rename_absolute(destination, previous)
		if preserve_error != OK:
			DirAccess.remove_absolute(preparing)
			return _failure("could not preserve the previous accepted file: %s" % error_string(preserve_error))
		moved_previous = true
	var accept_error := DirAccess.rename_absolute(preparing, destination)
	if accept_error != OK:
		if moved_previous:
			DirAccess.rename_absolute(previous, destination)
		return _failure("could not accept the prepared file: %s" % error_string(accept_error))
	if moved_previous:
		var cleanup_error := DirAccess.remove_absolute(previous)
		if cleanup_error != OK:
			return _failure("accepted the new file but could not remove its backup: %s" %
				error_string(cleanup_error))
	return {"ok": true, "path": path}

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
	if value.is_absolute_path():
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
