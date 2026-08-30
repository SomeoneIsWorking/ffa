class_name FfaPrivateFileStore
extends RefCounted

## Transactionally replaces one app-private file while preserving the last accepted value.

static func replace_bytes(path: String, bytes: PackedByteArray) -> Dictionary:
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
		return _failure("could not prepare %s: %s" %
			[destination, error_string(FileAccess.get_open_error())])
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
			return _failure("could not clean the previous backup: %s" %
				error_string(old_backup_error))
	var moved_previous := false
	if FileAccess.file_exists(destination):
		var preserve_error := DirAccess.rename_absolute(destination, previous)
		if preserve_error != OK:
			DirAccess.remove_absolute(preparing)
			return _failure("could not preserve the previous accepted file: %s" %
				error_string(preserve_error))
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

static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
