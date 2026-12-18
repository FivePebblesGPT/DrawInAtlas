class_name DrawingFileIO
extends RefCounted
## Binary .drawing files for standalone documents and Object revisions.
## Canonical RGBA8 blobs preserve hidden RGB and enable portable single files.

const IMAGE_FRAME: Script = preload("res://addons/drawing/image_frame.gd")
const MAX_FILE_BYTES: int = 134217728
const MAX_BLOBS: int = 4096
const BINARY_SCHEMA: String = "drawing-standalone-v2"
const BINARY_MAGIC: String = "DIADRAW2"
const BINARY_VERSION: int = 1
const HEADER_BYTES: int = 56
const MAX_DECODED_BYTES: int = 134217728


static func _digest(bytes: PackedByteArray) -> PackedByteArray:
	var hash: HashingContext = HashingContext.new()
	hash.start(HashingContext.HASH_SHA256)
	hash.update(bytes)
	return hash.finish()


static func _is_typed_payload(payload: Dictionary) -> bool:
	return payload.get("standalone_schema") == BINARY_SCHEMA and payload.get("blob_encoding") == "raw-rgba8"


static func encode(document: DrawingDocument) -> DrawingResult:
	if document == null:
		return DrawingResult.failure("DOCUMENT", "Missing document")
	var exported: DrawingResult = document.export_manifest()
	if not exported.ok:
		return exported
	var manifest: Dictionary = exported.value
	if manifest["layers"].size() > 4096:
		return DrawingResult.failure("FILE_LIMIT", "Too many layers for standalone file")
	var blobs: Dictionary = {}
	var count: int = 0
	for record: Dictionary in manifest["layers"]:
		var layer_id: String = record["id"]
		for chunk: Dictionary in record["chunks"]:
			count += 1
			if count > MAX_BLOBS or count * document.tile_stride * document.tile_stride * 4 > MAX_DECODED_BYTES:
				return DrawingResult.failure("FILE_LIMIT", "Too many chunks for standalone file")
			var coords: Array = chunk["coord"]
			var loaded: DrawingResult = document.request_chunk_at(layer_id, coords[0], coords[1])
			if not loaded.ok:
				return loaded
			var tile: DrawingRasterTile = loaded.value as DrawingRasterTile
			if tile == null:
				return DrawingResult.failure("MISSING_TILE", "Referenced chunk has no pixels")
			var bytes: PackedByteArray = tile.to_rgba8()
			var fingerprint: String = DrawingRasterTile.digest_rgba8(bytes, document.tile_stride)
			if fingerprint != chunk["sha256"]:
				return DrawingResult.failure("CORRUPT_TILE", "Chunk changed during serialization")
			blobs[fingerprint] = bytes
			chunk["ref"] = fingerprint
	# A portable file carries its licensed known font bytes with a stable identity.
	var fonts: Dictionary = {}
	for record: Dictionary in manifest["layers"]:
		var element: Variant = record.get("text_element")
		if element == null:
			continue
		var font_id: String = element["font_id"]
		var supported: DrawingResult = DrawingTextRaster.font_status(font_id)
		if not supported.ok:
			return supported
		if not fonts.has(font_id):
			# A packaged Godot app contains .fontdata, not the original .ttf path.
			var source: PackedByteArray = (supported.value as FontFile).get_data()
			if source.is_empty():
				return DrawingResult.failure("FONT_MISSING", "Known bundled font disappeared")
			fonts[font_id] = {"sha256": _digest(source).hex_encode(), "bytes": source,
				"license": FileAccess.get_file_as_string("res://addons/drawing/fonts/OFL-1.1.txt")}
	return DrawingResult.success({"standalone_schema": BINARY_SCHEMA,
		"document": manifest, "blobs": blobs, "font_assets": fonts,
		"blob_encoding": "raw-rgba8"})


static func decode(payload: Dictionary) -> DrawingResult:
	if not _is_typed_payload(payload):
		return DrawingResult.failure("SCHEMA", "Unsupported standalone Drawing file")
	if not _portable_value(payload):
		return DrawingResult.failure("SEMANTIC_LIMIT", "Nonportable binary Drawing metadata")
	# Optional extent affects only standalone presentation. Reject corruption
	# before accepting any associated canonical pixel data.
	if payload.has("image_frame"):
		var checked_frame: DrawingResult = IMAGE_FRAME.decode(payload["image_frame"])
		if not checked_frame.ok:
			return checked_frame
	var manifest_value: Variant = payload.get("document")
	var blob_value: Variant = payload.get("blobs")
	if not manifest_value is Dictionary or not blob_value is Dictionary or blob_value.size() > MAX_BLOBS:
		return DrawingResult.failure("FILE", "Malformed Drawing file")
	var manifest: Dictionary = manifest_value.duplicate(true)
	var blobs: Dictionary = blob_value
	var assets: Variant = payload.get("font_assets", {})
	if not assets is Dictionary or assets.size() > 8:
		return DrawingResult.failure("FONT_RECORD", "Malformed font bundle")
	for font_id: Variant in assets:
		if not font_id is String or not assets[font_id] is Dictionary:
			return DrawingResult.failure("FONT_RECORD", "Malformed font identity")
		var font_data: Dictionary = assets[font_id]
		var content: Variant = font_data.get("bytes")
		if not font_data.get("sha256") is String or \
				not content is PackedByteArray or content.size() > MAX_FILE_BYTES:
			return DrawingResult.failure("FONT_RECORD", "Malformed font payload")
		var license_text: String = FileAccess.get_file_as_string("res://addons/drawing/fonts/OFL-1.1.txt")
		if not font_data.get("license") is String or license_text.is_empty() or font_data["license"] != license_text:
			return DrawingResult.failure("FONT_LICENSE", "Portable font requires its bundled OFL license")
		if _digest(content).hex_encode() != font_data["sha256"]:
			return DrawingResult.failure("FONT_CORRUPT", "Bundled font digest mismatch")
		var supported: DrawingResult = DrawingTextRaster.font_status(font_id)
		if not supported.ok:
			return supported
		if (supported.value as FontFile).get_data() != content:
			return DrawingResult.failure("FONT_VERSION", "Document font differs from licensed bundled font")
	for field: String in ["tile_stride", "revision"]:
		if not _integer_in_range(manifest.get(field), 0, 2147483647):
			return DrawingResult.failure("FILE", "Invalid numeric manifest field: " + field)
	var density: Variant = manifest.get("density")
	if not density is Array or density.size() != 2:
		return DrawingResult.failure("FILE", "Invalid density")
	for component: Variant in density:
		if not _integer_in_range(component, 1, 2147483647):
			return DrawingResult.failure("FILE", "Invalid density fraction")
	var records: Variant = manifest.get("layers")
	if not records is Array or records.size() > 4096:
		return DrawingResult.failure("FILE", "Invalid layer metadata")
	var expanded: DrawingResult = expanded_raster_bytes(payload)
	if not expanded.ok:
		return expanded
	var stride: int = manifest["tile_stride"]
	for record: Variant in records:
		if not record is Dictionary:
			return DrawingResult.failure("FILE", "Malformed layer metadata")
		if record.has("objects_variant64") or record.has("objects_sha256"):
			return DrawingResult.failure("FILE", "Unexpected legacy semantic payload")
		var element: Variant = record.get("text_element")
		if element != null:
			if not element is Dictionary:
				return DrawingResult.failure("TEXT_RECORD", "Malformed text record")
			for field: String in ["font_size", "rgba"]:
				if not _integer_in_range(element.get(field), 0, 4294967295):
					return DrawingResult.failure("TEXT_RECORD", "Invalid text number")
			if not assets.has(element.get("font_id", "")):
				return DrawingResult.failure("FONT_MISSING", "Portable file lacks referenced font")
		var chunks: Variant = record.get("chunks", [])
		if not chunks is Array:
			return DrawingResult.failure("FILE", "Malformed chunk metadata")
		for chunk: Variant in chunks:
			if not chunk is Dictionary:
				return DrawingResult.failure("FILE", "Malformed chunk record")
			var coords: Variant = chunk.get("coord")
			if not coords is Array or coords.size() != 2:
				return DrawingResult.failure("FILE", "Missing signed tile coordinates")
			if not coords[0] is int or not coords[1] is int:
				return DrawingResult.failure("FILE", "Invalid binary signed coordinate")
	if blobs.size() * stride * stride * 4 > MAX_DECODED_BYTES:
		return DrawingResult.failure("FILE_LIMIT", "Unique chunk budget exceeded")
	var canonical: Dictionary[String, PackedByteArray] = {}
	for key: Variant in blobs:
		if not key is String or key.length() != 64 or not key.is_valid_hex_number(false) or key != key.to_lower():
			return DrawingResult.failure("FILE", "Invalid blob identity")
		var bytes: Variant = blobs[key]
		if not bytes is PackedByteArray:
			return DrawingResult.failure("FILE", "Invalid blob data")
		if bytes.size() != stride * stride * 4 or DrawingRasterTile.digest_rgba8(bytes, stride) != key:
			return DrawingResult.failure("CORRUPT_TILE", "Invalid or missing canonical chunk bytes")
		canonical[key] = bytes
	# The in-memory loader retains validated bytes; no filesystem dependency after open.
	var loader: Callable = func(ref: String) -> Variant:
		return canonical.get(ref, null)
	var opened: DrawingResult = DrawingDocument.open_manifest(manifest, loader)
	if not opened.ok:
		return opened
	var document: DrawingDocument = opened.value as DrawingDocument
	# Verify every referenced chunk eagerly, including chunks outside today's viewport.
	for record: Dictionary in manifest["layers"]:
		for chunk: Dictionary in record["chunks"]:
			var ref: String = chunk["ref"]
			if not canonical.has(ref):
				return DrawingResult.failure("MISSING_TILE", "File lacks referenced blob")
			var coords: Array = chunk["coord"]
			var checked: DrawingResult = document.request_chunk_at(record["id"], coords[0], coords[1])
			if not checked.ok:
				return checked
	var adopted: DrawingResult = document._adopt_opened_raster_sources()
	if not adopted.ok:
		return adopted
	return DrawingResult.success(document, document.revision)


static func _integer_in_range(value: Variant, minimum: int, maximum: int) -> bool:
	return value is int and value >= minimum and value <= maximum


static func save(document: DrawingDocument, path: String, extra: Dictionary = {}) -> DrawingResult:
	if path.is_empty() or not path.is_absolute_path():
		return DrawingResult.failure("PATH", "Choose an absolute file path")
	var encoded: DrawingResult = encode(document)
	if not encoded.ok:
		return encoded
	if not extra.is_empty():
		for key: Variant in extra:
			if key == "object_source" and extra[key] is Dictionary:
				(encoded.value as Dictionary)["object_source"] = (extra[key] as Dictionary).duplicate(true)
			elif key == "image_frame":
				var checked: DrawingResult = IMAGE_FRAME.decode(extra[key])
				if not checked.ok:
					return checked
				(encoded.value as Dictionary)["image_frame"] = IMAGE_FRAME.encode(checked.value as Rect2i)
			else:
				return DrawingResult.failure("METADATA", "Unrecognized standalone document metadata")
	var packed: DrawingResult = pack_binary(encoded.value)
	if not packed.ok:
		return packed
	var file_bytes: PackedByteArray = packed.value
	var temporary: String = path + ".pending-" + DrawingDocument.new_id()
	var file: FileAccess = FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return DrawingResult.failure("WRITE", "Unable to create temporary Drawing file")
	file.store_buffer(file_bytes)
	file.flush()
	var write_error: Error = file.get_error()
	file.close()
	if write_error != OK:
		DirAccess.remove_absolute(temporary)
		return DrawingResult.failure("WRITE", "Unable to flush Drawing file")
	var rename_error: Error = DirAccess.rename_absolute(temporary, path)
	if rename_error != OK:
		DirAccess.remove_absolute(temporary)
		return DrawingResult.failure("WRITE", "Unable to publish Drawing file")
	var refs: Dictionary[String, String] = {}
	for record: Dictionary in (encoded.value as Dictionary)["document"]["layers"]:
		for chunk: Dictionary in record["chunks"]:
			var coords: Array = chunk["coord"]
			refs[record["id"] + ":" + str(coords[0]) + "," + str(coords[1])] = chunk["ref"]
	var published: DrawingResult = document.mark_published(document.revision, refs)
	return published


static func _portable_value(value: Variant, depth: int = 0) -> bool:
	# Do not let Variant serialization silently turn Objects/Callables/RIDs
	# into meaningless identifiers or nulls. Bound recursion for nested metadata.
	if depth > 64 or typeof(value) in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]:
		return false
	if value is Dictionary:
		if value.get_typed_key_builtin() in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID] or \
				value.get_typed_value_builtin() in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]:
			return false
		for key: Variant in value:
			if not _portable_value(key, depth + 1) or not _portable_value(value[key], depth + 1):
				return false
	elif value is Array:
		if value.get_typed_builtin() in [TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID]:
			return false
		for entry: Variant in value:
			if not _portable_value(entry, depth + 1):
				return false
	return true


## Versioned little-endian envelope: magic, version, compression, raw length,
## stored length, SHA-256 of stored bytes, then one object-free Variant buffer.
## Compress sparse/deduplicated data together; incompressible data stays raw.
static func pack_binary(payload: Dictionary) -> DrawingResult:
	if not _is_typed_payload(payload):
		return DrawingResult.failure("SCHEMA", "Expected typed binary payload")
	if not _portable_value(payload):
		return DrawingResult.failure("SEMANTIC_LIMIT", "Nonportable or excessively nested metadata")
	var raw: PackedByteArray = var_to_bytes(payload)
	if raw.is_empty() or raw.size() > MAX_DECODED_BYTES:
		return DrawingResult.failure("FILE_LIMIT", "Binary Drawing payload exceeds decoded limit")
	var stored: PackedByteArray = raw.compress(FileAccess.COMPRESSION_ZSTD)
	var compressed: bool = not stored.is_empty() and stored.size() < raw.size()
	if not compressed:
		stored = raw
	if stored.size() + HEADER_BYTES > MAX_FILE_BYTES:
		return DrawingResult.failure("FILE_LIMIT", "Binary Drawing file exceeds limit")
	var header: PackedByteArray = BINARY_MAGIC.to_ascii_buffer()
	header.resize(HEADER_BYTES)
	header.encode_u32(8, BINARY_VERSION)
	header.encode_u32(12, 1 if compressed else 0)
	header.encode_u32(16, raw.size())
	header.encode_u32(20, stored.size())
	var digest: PackedByteArray = _digest(stored)
	for index: int in range(32):
		header[24 + index] = digest[index]
	header.append_array(stored)
	return DrawingResult.success(header)


## Decode the same bounded bytes used by filesystem and authenticated Object
## consumers. Reject unsupported formats without attempting text decoding.
static func parse_payload(bytes: PackedByteArray, decoded_limit: int = MAX_DECODED_BYTES) -> DrawingResult:
	if bytes.is_empty() or bytes.size() > mini(MAX_FILE_BYTES, decoded_limit):
		return DrawingResult.failure("FILE_LIMIT", "Drawing file is empty or exceeds limit")
	if bytes.slice(0, 8) != BINARY_MAGIC.to_ascii_buffer():
		return DrawingResult.failure("FORMAT", "Expected a binary .drawing file (DIADRAW2)")
	if bytes.size() < HEADER_BYTES:
		return DrawingResult.failure("FILE", "Truncated binary Drawing header")
	if bytes.decode_u32(8) != BINARY_VERSION:
		return DrawingResult.failure("SCHEMA", "Unsupported binary Drawing version")
	var compression: int = bytes.decode_u32(12)
	var raw_size: int = bytes.decode_u32(16)
	var stored_size: int = bytes.decode_u32(20)
	if compression not in [0, 1] or raw_size <= 0 or raw_size > mini(MAX_DECODED_BYTES, decoded_limit) or \
			stored_size <= 0 or stored_size != bytes.size() - HEADER_BYTES or \
			(compression == 0 and stored_size != raw_size):
		return DrawingResult.failure("FILE_LIMIT", "Invalid binary Drawing lengths or compression")
	var stored: PackedByteArray = bytes.slice(HEADER_BYTES)
	if _digest(stored) != bytes.slice(24, HEADER_BYTES):
		return DrawingResult.failure("CORRUPT_FILE", "Binary Drawing checksum mismatch")
	var raw: PackedByteArray = stored.decompress(raw_size, FileAccess.COMPRESSION_ZSTD) if compression == 1 else stored
	if raw.size() != raw_size:
		return DrawingResult.failure("CORRUPT_FILE", "Binary Drawing decompression failed")
	# Godot's Variant decoder can consume one value and ignore a suffix.
	# The envelope represents exactly one value, never concatenated records.
	if raw.decode_var_size(0) != raw.size():
		return DrawingResult.failure("CORRUPT_FILE", "Invalid or trailing binary Variant bytes")
	var payload: Variant = bytes_to_var(raw)
	if not payload is Dictionary or not _is_typed_payload(payload) or not _portable_value(payload):
		return DrawingResult.failure("SCHEMA", "Invalid binary Drawing payload")
	return DrawingResult.success(payload)


## Cost of a validated envelope, including repeated tile references that can
## expand into separate resident raster tiles. Linked source graphs must not
## use compressed file length alone as their aggregate admission budget.
static func expanded_raster_bytes(payload: Dictionary) -> DrawingResult:
	var manifest: Variant = payload.get("document")
	if not manifest is Dictionary or not _integer_in_range(manifest.get("tile_stride"), 1, 2048) or \
			not manifest.get("layers") is Array or manifest["layers"].size() > 4096:
		return DrawingResult.failure("FILE", "Invalid raster budget metadata")
	var stride: int = int(manifest["tile_stride"])
	var count: int = 0
	for layer: Variant in manifest["layers"]:
		if not layer is Dictionary or not layer.get("chunks", []) is Array:
			return DrawingResult.failure("FILE", "Malformed chunk metadata")
		count += layer.get("chunks", []).size()
		if count > MAX_BLOBS or count * stride * stride * 4 > MAX_DECODED_BYTES:
			return DrawingResult.failure("FILE_LIMIT", "Expanded chunk budget exceeded")
	return DrawingResult.success(count * stride * stride * 4)


## Call only after parse_payload succeeds.
static func decoded_payload_size(bytes: PackedByteArray) -> int:
	return bytes.decode_u32(16)


## If supplied, the authorized digest must match the captured bytes themselves.
static func read_payload(path: String, expected_sha256: String = "") -> DrawingResult:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return DrawingResult.failure("OPEN", "Unable to read Drawing file")
	var length: int = file.get_length()
	if length <= 0 or length > MAX_FILE_BYTES:
		file.close()
		return DrawingResult.failure("FILE_LIMIT", "Drawing file is empty or exceeds limit")
	var bytes: PackedByteArray = file.get_buffer(length)
	file.close()
	if bytes.size() != length:
		return DrawingResult.failure("FILE", "Truncated Drawing file")
	if not expected_sha256.is_empty() and _digest(bytes).hex_encode() != expected_sha256:
		return DrawingResult.failure("STALE_SOURCE", "Drawing bytes differ from the authorized source")
	return parse_payload(bytes)


static func open_with_frame(path: String) -> DrawingResult:
	var payload: DrawingResult = read_payload(path)
	if not payload.ok:
		return payload
	var opened: DrawingResult = decode(payload.value)
	if not opened.ok:
		return opened
	var document: DrawingDocument = opened.value as DrawingDocument
	var bounds: Rect2i = IMAGE_FRAME.infer_legacy(document)
	if (payload.value as Dictionary).has("image_frame"):
		var decoded: DrawingResult = IMAGE_FRAME.decode(payload.value["image_frame"])
		if not decoded.ok:
			return decoded
		bounds = decoded.value as Rect2i
	return DrawingResult.success({"document": document, "image_frame": bounds}, document.revision)


static func open(path: String, expected_sha256: String = "") -> DrawingResult:
	# Keep generic and Object Asset consumers on the original document-only
	# path: legacy frame inference belongs to the standalone workspace UI.
	var payload: DrawingResult = read_payload(path, expected_sha256)
	if not payload.ok:
		return payload
	return decode(payload.value)
