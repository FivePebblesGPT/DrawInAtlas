class_name DrawingPreferenceFile
extends RefCounted
## App preferences use typed binary records and recover only validated backups.


static func _read_bytes(path: String, limit: int) -> PackedByteArray:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return PackedByteArray()
	var length: int = file.get_length()
	var bytes: PackedByteArray = file.get_buffer(length) if length > 0 and length <= limit else PackedByteArray()
	file.close()
	return bytes if bytes.size() == length else PackedByteArray()


static func _decode(bytes: PackedByteArray, magic: String, limit: int, validate: Callable) -> Dictionary:
	var record: DrawingResult = DrawingBinaryRecord.unpack(bytes, magic, limit)
	return validate.call(record.value) if record.ok else {}


static func read_file(path: String, magic: String, limit: int, validate: Callable) -> Dictionary:
	# Retry the primary if a writer completed publication during backup lookup.
	for candidate: String in [path, path + ".bak", path]:
		var decoded: Dictionary = _decode(_read_bytes(candidate, limit), magic, limit, validate)
		if not decoded.is_empty():
			return decoded
	return {}


static func save_file(path: String, state: Dictionary, magic: String, limit: int,
		validate: Callable) -> bool:
	var validated: Dictionary = validate.call(state)
	if validated.is_empty():
		return false
	var packed: DrawingResult = DrawingBinaryRecord.pack(state, magic, limit)
	if not packed.ok:
		return false
	var bytes: PackedByteArray = packed.value
	var full: String = ProjectSettings.globalize_path(path)
	var parent: String = full.get_base_dir()
	if not ClassDB.class_exists("DrawingFileLease") or DirAccess.make_dir_recursive_absolute(parent) != OK:
		return false
	var directory: DirAccess = DirAccess.open(parent)
	var name: String = full.get_file()
	if directory == null or directory.dir_exists(name) or directory.is_link(name) \
			or directory.is_link(name + ".lock") or directory.is_link(name + ".tmp") \
			or directory.is_link(name + ".bak"):
		return false
	var lease: RefCounted = ClassDB.instantiate("DrawingFileLease") as RefCounted
	if lease.call("try_acquire", full + ".lock") != OK:
		return false
	var current: PackedByteArray = _read_bytes(full, limit)
	if current == bytes:
		return true
	var temporary: String = full + ".tmp"
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return false
	var written: bool = file.store_buffer(bytes)
	file.flush()
	written = written and file.get_error() == OK
	file.close()
	if not written or _read_bytes(temporary, limit) != bytes:
		DirAccess.remove_absolute(temporary)
		return false
	var backup: String = full + ".bak"
	# Keep the validated record available across rename (including on Windows).
	# A broken primary must not replace an intact recovery file.
	var preserve_current: bool = not _decode(current, magic, limit, validate).is_empty()
	if preserve_current and DirAccess.rename_absolute(full, backup) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	if DirAccess.rename_absolute(temporary, full) != OK:
		if preserve_current:
			DirAccess.rename_absolute(backup, full)
		DirAccess.remove_absolute(temporary)
		return false
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	return true
