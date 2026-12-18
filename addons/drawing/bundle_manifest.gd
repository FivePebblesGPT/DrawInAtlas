class_name DrawingBundleManifest
extends RefCounted
## Typed sparse metadata. Tile bytes remain in the physical chunk store.

const SCHEMA: String = "drawing-sparse-manifest-v2"
const MAGIC: String = "DIASPRS2"
const MAX_MANIFEST_BYTES: int = 16777216
const MAX_LAYERS: int = 4096
const MAX_CHUNKS: int = 1000000


## Capture the logical document before the campaign writer assigns durable refs.
static func describe(document: DrawingDocument) -> DrawingResult:
	if document == null:
		return DrawingResult.failure("DOCUMENT", "Missing document")
	var exported: DrawingResult = document.export_manifest()
	if not exported.ok:
		return exported
	var manifest: Dictionary = exported.value
	manifest["physical_schema"] = SCHEMA
	return _check_shape(manifest)


static func pack(manifest: Dictionary) -> DrawingResult:
	return DrawingBinaryRecord.pack(manifest, MAGIC, MAX_MANIFEST_BYTES)


static func encode(document: DrawingDocument) -> DrawingResult:
	var described: DrawingResult = describe(document)
	if not described.ok:
		return described
	var encoded: DrawingResult = pack(described.value)
	if not encoded.ok:
		return encoded
	return DrawingResult.success({"bytes": encoded.value, "manifest": described.value})


static func parse(bytes: PackedByteArray) -> DrawingResult:
	var parsed: DrawingResult = DrawingBinaryRecord.unpack(bytes, MAGIC, MAX_MANIFEST_BYTES)
	return _check_shape(parsed.value) if parsed.ok else parsed


static func decode(bytes: PackedByteArray, loader: Callable) -> DrawingResult:
	var parsed: DrawingResult = parse(bytes)
	return open_record(parsed.value, loader) if parsed.ok else parsed


## Call after parse succeeds. Opening the logical graph leaves all tiles lazy.
static func open_record(manifest: Dictionary, loader: Callable) -> DrawingResult:
	var opened: DrawingResult = DrawingDocument.open_manifest(manifest, loader)
	if opened.ok:
		var document: DrawingDocument = opened.value
		document._native_lazy_admission = true
	return opened


static func _check_shape(manifest: Dictionary) -> DrawingResult:
	if manifest.get("physical_schema") != SCHEMA:
		return DrawingResult.failure("SCHEMA", "Invalid sparse document schema")
	var density: Variant = manifest.get("density")
	var layers: Variant = manifest.get("layers")
	if not density is Array or density.size() != 2 or not layers is Array or layers.size() > MAX_LAYERS:
		return DrawingResult.failure("MANIFEST", "Invalid density or layer count")
	var revision: Variant = manifest.get("revision")
	var stride: Variant = manifest.get("tile_stride")
	if not revision is int or revision < 0 or revision > 2147483647 or \
			not stride is int or stride <= 0 or stride > 2048:
		return DrawingResult.failure("MANIFEST", "Invalid revision or tile stride")
	for factor: Variant in density:
		if not factor is int or factor <= 0 or factor > 2147483647:
			return DrawingResult.failure("MANIFEST", "Invalid density fraction")
	var count: int = 0
	for record: Variant in layers:
		if not record is Dictionary or not record.get("chunks") is Array:
			return DrawingResult.failure("MANIFEST", "Invalid layer or chunk records")
		if record.has("objects_variant64") or record.has("objects_sha256"):
			return DrawingResult.failure("SEMANTIC", "Unexpected legacy semantic payload")
		count += record["chunks"].size()
		if count > MAX_CHUNKS:
			return DrawingResult.failure("CHUNK_LIMIT", "Too many sparse chunks")
		var text: Variant = record.get("text_element")
		if text != null and (not text is Dictionary or not text.get("font_size") is int or not text.get("rgba") is int):
			return DrawingResult.failure("TEXT", "Invalid editable text metadata")
	return DrawingResult.success(manifest)
