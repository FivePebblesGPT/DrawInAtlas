class_name DrawingBinaryRecord
extends RefCounted
## Bounded, object-free Godot Variant records shared by physical Drawing codecs.

const HEADER_BYTES: int = 56
const VERSION: int = 1
const MAX_DEPTH: int = 64


static func digest(bytes: PackedByteArray) -> PackedByteArray:
	var hash: HashingContext = HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	if not bytes.is_empty():
		hash.update(bytes)
	return hash.finish()


static func _unsupported(type: int) -> bool:
	return type in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]


static func is_portable(value: Variant, depth: int = 0) -> bool:
	if depth > MAX_DEPTH or _unsupported(typeof(value)):
		return false
	if value is Dictionary:
		if _unsupported(value.get_typed_key_builtin()) or _unsupported(value.get_typed_value_builtin()):
			return false
		for key: Variant in value:
			if not is_portable(key, depth + 1) or not is_portable(value[key], depth + 1):
				return false
	elif value is Array:
		if _unsupported(value.get_typed_builtin()):
			return false
		for entry: Variant in value:
			if not is_portable(entry, depth + 1):
				return false
	return true


static func _canonical(value: Variant) -> Variant:
	if value is Array:
		var array: Array = value.duplicate()
		for index: int in range(array.size()):
			array[index] = _canonical(array[index])
		return array
	if not value is Dictionary:
		return value
	# Preserve container types and sequence order; only dictionary insertion order
	# is irrelevant to identity. Non-string semantic keys sort by wire encoding.
	var ordered: Dictionary = value.duplicate()
	ordered.clear()
	var keys: Array = value.keys()
	var string_keys: bool = true
	for key: Variant in keys:
		if not key is String:
			string_keys = false
			break
	if string_keys:
		keys.sort()
		for key: String in keys:
			ordered[key] = _canonical(value[key])
	else:
		var entries: Array[Array] = []
		for key: Variant in keys:
			var normalized: Variant = _canonical(key)
			entries.append([var_to_bytes(normalized).hex_encode(), normalized, value[key]])
		entries.sort_custom(func(left: Array, right: Array) -> bool: return left[0] < right[0])
		for entry: Array in entries:
			ordered[entry[1]] = _canonical(entry[2])
	return ordered


## Little-endian magic/version/compression/raw size/stored size/SHA-256, then
## one Variant buffer. Keep the existing DIADRAW2 writer's insertion order.
static func pack(payload: Dictionary, magic: String, limit: int, canonical: bool = true) -> DrawingResult:
	if not is_portable(payload):
		return DrawingResult.failure("SEMANTIC_LIMIT", "Nonportable or excessively nested binary metadata")
	var raw: PackedByteArray = var_to_bytes(_canonical(payload) if canonical else payload)
	if raw.is_empty() or raw.size() > limit:
		return DrawingResult.failure("FILE_LIMIT", "Binary payload exceeds decoded limit")
	var stored: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var compressed: bool = not stored.is_empty() and stored.size() < raw.size()
	if not compressed:
		stored = raw
	if stored.size() + HEADER_BYTES > limit:
		return DrawingResult.failure("FILE_LIMIT", "Binary file exceeds stored limit")
	var header: PackedByteArray = magic.to_ascii_buffer()
	header.resize(HEADER_BYTES)
	header.encode_u32(8, VERSION)
	header.encode_u32(12, 1 if compressed else 0)
	header.encode_u32(16, raw.size())
	header.encode_u32(20, stored.size())
	var checksum: PackedByteArray = digest(stored)
	for index: int in range(32):
		header[24 + index] = checksum[index]
	header.append_array(stored)
	return DrawingResult.success(header)


static func unpack(bytes: PackedByteArray, magic: String, limit: int) -> DrawingResult:
	if bytes.is_empty() or bytes.size() > limit:
		return DrawingResult.failure("FILE_LIMIT", "Binary record is empty or exceeds limit")
	if bytes.slice(0, 8) != magic.to_ascii_buffer():
		return DrawingResult.failure("FORMAT", "Expected a binary %s record" % magic)
	if bytes.size() < HEADER_BYTES:
		return DrawingResult.failure("FILE", "Truncated binary record header")
	if bytes.decode_u32(8) != VERSION:
		return DrawingResult.failure("SCHEMA", "Unsupported binary record version")
	var compression: int = bytes.decode_u32(12)
	var raw_size: int = bytes.decode_u32(16)
	var stored_size: int = bytes.decode_u32(20)
	if compression not in [0, 1] or raw_size < 4 or raw_size > limit or \
			stored_size <= 0 or stored_size != bytes.size() - HEADER_BYTES or \
			(compression == 0 and stored_size != raw_size):
		return DrawingResult.failure("FILE_LIMIT", "Invalid binary record lengths or compression")
	var stored: PackedByteArray = bytes.slice(HEADER_BYTES)
	if digest(stored) != bytes.slice(24, HEADER_BYTES):
		return DrawingResult.failure("CORRUPT_FILE", "Binary record checksum mismatch")
	var raw: PackedByteArray = stored.decompress(raw_size, FileAccess.COMPRESSION_ZSTD) if compression == 1 else stored
	if raw.size() != raw_size:
		return DrawingResult.failure("CORRUPT_FILE", "Binary record decompression failed")
	# The Variant decoder can consume a single value and ignore a suffix.
	if raw.decode_var_size(0) != raw.size():
		return DrawingResult.failure("CORRUPT_FILE", "Invalid or trailing binary Variant bytes")
	var payload: Variant = bytes_to_var(raw)
	if not payload is Dictionary or not is_portable(payload):
		return DrawingResult.failure("SCHEMA", "Invalid binary record payload")
	return DrawingResult.success(payload)
