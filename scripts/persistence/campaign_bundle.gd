class_name AtlasCampaignBundle
extends RefCounted
## T-066/T-330: one authoritative binary root per campaign. Immutable generations
## contain the existing validated metadata scene and sparse Drawing manifests.
## No cross-file rename is treated as an atomic transaction.

const ROOT_SCHEMA: String = "atlas-campaign-root-v3"
const GENERATION_SCHEMA: String = "atlas-campaign-generation-v3"
const MAGIC: String = "DIACAMP2"
const MAX_ROOT_BYTES: int = 4096
const MAX_INDEX_BYTES: int = 16777216
const MAX_SCENE_BYTES: int = 134217728
const MAX_DOCUMENTS: int = 100000
const MAX_ASSETS: int = 10000


static func root_path(path: String) -> String:
	return path.trim_suffix(".scn") + ".atlas"


static func backup_path(path: String) -> String:
	return path.trim_suffix(".scn") + ".atlas.bak"


static func _base(path: String) -> String:
	return path.get_base_dir()


static func _hash(data: PackedByteArray) -> String:
	return DrawingBinaryRecord.digest(data).hex_encode()


static func _hex(value: Variant) -> bool:
	return value is String and DrawingChunkStore.valid_digest(value)


static func _safe(root: String, relative: String) -> bool:
	if not root.is_absolute_path() or relative.is_empty() or relative.begins_with("/") or relative.contains("\\"):
		return false
	var components: PackedStringArray = relative.split("/")
	var current: String = root
	var ancestor: String = root
	while ancestor != ancestor.get_base_dir():
		var directory: DirAccess = DirAccess.open(ancestor.get_base_dir())
		if directory != null and directory.is_link(ancestor.get_file()):
			return false
		ancestor = ancestor.get_base_dir()
	for part: String in components:
		if part.is_empty() or part == "." or part == ".." or part.contains(":"):
			return false
		var parent: DirAccess = DirAccess.open(current)
		if parent != null and parent.is_link(part):
			return false
		current = current.path_join(part)
	return true


static func _has_retired_root(path: String) -> bool:
	var directory: DirAccess = DirAccess.open(_base(path))
	if directory == null:
		return false
	for name: String in [root_path(path).get_file() + ".json", backup_path(path).get_file() + ".json"]:
		if directory.file_exists(name) or directory.is_link(name) or directory.dir_exists(name):
			return true
	return false


## Capture once. An empty filename slot grants the empty lease; a damaged
## bounded file has its own digest and can be superseded after backup recovery.
static func _read_pointer(path: String) -> DrawingResult:
	var directory: String = _base(path)
	if not _safe(directory, path.get_file()) or DirAccess.dir_exists_absolute(path):
		return DrawingResult.failure("PATH", "Unsafe campaign pointer: " + path)
	if not FileAccess.file_exists(path):
		return DrawingResult.success({"present": false, "bytes": PackedByteArray(), "digest": ""})
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return DrawingResult.failure("ROOT", "Unreadable campaign pointer: " + path)
	var length: int = file.get_length()
	if length < 0 or length > MAX_ROOT_BYTES:
		file.close()
		return DrawingResult.failure("FILE_LIMIT", "Campaign pointer exceeds size limit")
	var data: PackedByteArray = file.get_buffer(length)
	file.close()
	if data.size() != length:
		return DrawingResult.failure("ROOT", "Campaign pointer changed during read")
	return DrawingResult.success({"present": true, "bytes": data, "digest": _hash(data)})


static func _stage(relative: String, bytes: PackedByteArray, directory: String, io: AtlasStoreIO) -> DrawingResult:
	if not _safe(directory, relative):
		return DrawingResult.failure("PATH", "Unsafe project-relative path: " + relative)
	var destination: String = directory.path_join(relative)
	if FileAccess.file_exists(destination):
		return DrawingResult.success() if FileAccess.get_file_as_bytes(destination) == bytes else DrawingResult.failure("COLLISION", "Immutable file has changed: " + relative)
	var error: Error = io.make_dir(destination.get_base_dir())
	if error != OK:
		return DrawingResult.failure("WRITE", "Cannot create directory for " + relative)
	var pending: String = destination + ".pending-" + DrawingDocument.new_id()
	error = io.write_bytes(pending, bytes)
	if error != OK:
		return DrawingResult.failure("WRITE", "Could not write " + relative)
	if io.read_bytes(pending) != bytes:
		return DrawingResult.failure("VERIFY", "Staged bytes changed for " + relative)
	if FileAccess.file_exists(destination):
		return DrawingResult.success() if FileAccess.get_file_as_bytes(destination) == bytes else DrawingResult.failure("COLLISION", "Concurrent immutable-file conflict")
	error = io.rename(pending, destination)
	if error != OK:
		return DrawingResult.failure("WRITE", "Could not publish " + relative)
	return DrawingResult.success() if FileAccess.get_file_as_bytes(destination) == bytes else DrawingResult.failure("VERIFY", "Published file changed")


static func _read_ref(directory: String, record: Variant, prefix: String, limit: int) -> DrawingResult:
	if not record is Dictionary or not record.get("path") is String or not _hex(record.get("sha256")):
		return DrawingResult.failure("MANIFEST", "Malformed generation file reference")
	var path: String = record["path"]
	if not path.begins_with(prefix) or not _safe(directory, path):
		return DrawingResult.failure("PATH", "Unsafe generation file reference")
	var full: String = directory.path_join(path)
	var file: FileAccess = FileAccess.open(full, FileAccess.READ)
	if file == null:
		return DrawingResult.failure("MISSING", "Missing or oversized file: " + path)
	var length: int = file.get_length()
	if length <= 0 or length > limit:
		file.close()
		return DrawingResult.failure("MISSING", "Missing or oversized file: " + path)
	var content: PackedByteArray = file.get_buffer(length)
	file.close()
	if content.size() != length or _hash(content) != record["sha256"]:
		return DrawingResult.failure("CORRUPT", "Changed file: " + path)
	return DrawingResult.success(content)


static func _ref(relative: String, bytes: PackedByteArray) -> Dictionary:
	return {"path": relative, "sha256": _hash(bytes)}


static func _verify_objects(index: Dictionary, directory: String) -> DrawingResult:
	if index.get("schema") != AtlasObjectLibrary.SCHEMA or not index.get("assets") is Array \
			or not index.get("instances") is Array or index["assets"].size() > MAX_ASSETS:
		return DrawingResult.failure("OBJECTS", "Malformed Object Asset index")
	var required_fonts: Dictionary = {}
	for record: Variant in index["assets"]:
		if not record is Dictionary or not AtlasObjectLibrary._id(record.get("id")) \
				or not AtlasObjectLibrary._integer(record.get("revision")) \
				or record["revision"] < 1 or not _hex(record.get("sha256")):
			return DrawingResult.failure("OBJECTS", "Malformed asset record")
		var relative: String = "Objects/%s/v%06d.drawing" % [record["id"], record["revision"]]
		if record.get("path") != relative:
			return DrawingResult.failure("OBJECTS", "Object Asset path is not canonical")
		var checked: DrawingResult = _read_ref(directory, record, "Objects/", DrawingFileIO.MAX_FILE_BYTES)
		if not checked.ok:
			return checked
		# Inspect the same bytes whose registry digest was verified. Keep Object
		# documents and their native tile stores unloaded during this pass.
		var payload: DrawingResult = DrawingFileIO.parse_payload(checked.value)
		if not payload.ok:
			return payload
		var font_assets: Variant = payload.value.get("font_assets", {})
		if not font_assets is Dictionary or font_assets.size() > 8:
			return DrawingResult.failure("FONT", "Invalid Object source font data")
		for font_id: Variant in font_assets:
			if not font_id is String or not DrawingDocument.valid_identifier(font_id):
				return DrawingResult.failure("FONT", "Invalid Object source font identity")
			required_fonts[font_id] = true
	return DrawingResult.success(required_fonts)


static func _fonts_for_documents(documents: Dictionary, required: Dictionary,
		directory: String, io: AtlasStoreIO) -> DrawingResult:
	# Include fonts already discovered in the verified Object revision files.
	for manifest: Dictionary in documents.values():
		for record: Dictionary in manifest.get("layers", []):
			var element: Variant = record.get("text_element")
			if element is Dictionary:
				required[str(element.get("font_id", ""))] = true
	var references: Dictionary = {}
	if required.is_empty():
		return DrawingResult.success(references)
	var license: PackedByteArray = FileAccess.get_file_as_bytes("res://addons/drawing/fonts/OFL-1.1.txt")
	if license.is_empty():
		return DrawingResult.failure("FONT_LICENSE", "Missing redistributable font license")
	var license_path: String = "Fonts/OFL-1.1.txt"
	var saved_license: DrawingResult = _stage(license_path, license, directory, io)
	if not saved_license.ok:
		return saved_license
	references["license"] = _ref(license_path, license)
	for id: String in required:
		if not DrawingDocument.valid_identifier(id):
			return DrawingResult.failure("FONT", "Invalid font name")
		var status: DrawingResult = DrawingTextRaster.font_status(id)
		if not status.ok:
			return status
		var data: PackedByteArray = (status.value as FontFile).get_data()
		if data.is_empty():
			return DrawingResult.failure("FONT", "Bundled font has no bytes")
		var path: String = "Fonts/%s.ttf" % id
		var written: DrawingResult = _stage(path, data, directory, io)
		if not written.ok:
			return written
		references[id] = _ref(path, data)
	return DrawingResult.success(references)


static func save(campaign: AtlasCampaign, registry: AtlasDrawingRegistry,
		library: AtlasObjectLibrary, path: String, injection: AtlasStoreIO = null) -> DrawingResult:
	if campaign == null or registry == null or not path.ends_with(".scn") or \
			not path.is_absolute_path() or path.simplify_path() != path:
		return DrawingResult.failure("PATH", "An absolute .scn campaign path is required")
	var directory: String = _base(path)
	var head: DrawingResult = _read_pointer(root_path(path))
	if not head.ok:
		return head
	var observed: String = head.value["digest"]
	if observed != registry._loaded_root_digest:
		return DrawingResult.failure("STALE_ROOT", "Campaign root was changed by another editor; reopen it")
	if not head.value["present"] and not FileAccess.file_exists(backup_path(path)) and _has_retired_root(path):
		return DrawingResult.failure("FORMAT", "Legacy JSON campaign pointers are unsupported")
	var io: AtlasStoreIO = injection if injection != null else AtlasStoreIO.new()
	if not _safe(directory, "Drawings/generations") or not _safe(directory, "Objects") or not _safe(directory, "Fonts"):
		return DrawingResult.failure("PATH", "Unsafe project directory")
	var object_lease: String = ""
	if library != null:
		if library.campaign_path != path or not library._index_unchanged():
			return DrawingResult.failure("STALE_INDEX", "Object registry changed; reload before saving the campaign")
		object_lease = library._index_hash
	var objects: Dictionary = library.export_index() if library != null else {"schema": AtlasObjectLibrary.SCHEMA, "assets": [], "instances": []}
	var valid_objects: DrawingResult = _verify_objects(objects, directory)
	if not valid_objects.ok:
		return valid_objects
	var aligned: DrawingResult = registry.attach_campaign(campaign)
	if not aligned.ok:
		return aligned
	var native: PackedScene = AtlasNativeScene.pack_campaign(campaign)
	if native == null:
		return DrawingResult.failure("CAMPAIGN", "Campaign metadata cannot be encoded")
	var scene: PackedByteArray = io.encode_scene(native)
	if scene.is_empty() or scene.size() > MAX_SCENE_BYTES \
			or AtlasCampaignStore._validate_bytes(scene, path, io).error != OK:
		return DrawingResult.failure("CAMPAIGN", "Campaign scene cannot be verified")
	var generation: String = DrawingDocument.new_id()
	var prefix: String = "Drawings/generations/%s/" % generation
	var chunk_store: DrawingChunkStore = DrawingChunkStore.new(directory.path_join("Drawings"))
	var live_refs: Dictionary = {}
	var docs: Dictionary = {}
	var seen: Dictionary = {}
	var registry_index: Dictionary = registry.export_index()
	for saved_map: Dictionary in registry_index["maps"]:
		for floor: Dictionary in saved_map["floors"]:
			for detail: Dictionary in floor["details"]:
				seen[detail["document_id"]] = true
	# Retain references to never-opened documents; do not allocate their pixels.
	for id: String in registry._persistent_refs:
		if seen.has(id):
			docs[id] = registry._persistent_refs[id].duplicate(true)
	var checked_manifests: Dictionary = {}
	for document: DrawingDocument in registry._documents.values():
		if not seen.has(document.id):
			continue
		if not document.is_dirty() and docs.has(document.id):
			continue
		var exported: DrawingResult = DrawingBundleManifest.describe(document)
		if not exported.ok:
			return exported
		var manifest: Dictionary = exported.value
		var published: Dictionary[String, String] = {}
		for record: Dictionary in manifest["layers"]:
			for chunk: Dictionary in record["chunks"]:
				var ref: String = chunk["ref"]
				if ref.is_empty():
					var coords: Array = chunk["coord"]
					var fetched: DrawingResult = document.request_chunk_at(record["id"], int(coords[0]), int(coords[1]))
					if not fetched.ok or fetched.value == null:
						return DrawingResult.failure("MISSING_TILE", "Edited tile has no pixels")
					var committed: DrawingResult = chunk_store.stage((fetched.value as DrawingRasterTile).to_rgba8(), document.tile_stride, io)
					if not committed.ok:
						return committed
					ref = committed.value
					chunk["ref"] = ref
					published["%s:%d,%d" % [record["id"], coords[0], coords[1]]] = ref
				if ref != chunk["sha256"]:
					return DrawingResult.failure("DIGEST", "Canonical chunk digest mismatch")
		var encoded: DrawingResult = DrawingBundleManifest.pack(manifest)
		if not encoded.ok:
			return encoded
		var bytes: PackedByteArray = encoded.value
		var digest: String = _hash(bytes)
		var manifest_path: String = _manifest_path(document.id, digest)
		var written: DrawingResult = _stage(manifest_path, bytes, directory, io)
		if not written.ok:
			return written
		docs[document.id] = _ref(manifest_path, bytes)
		checked_manifests[document.id] = manifest
		live_refs[document.id] = {"document": document, "revision": manifest["revision"], "refs": published}
	if docs.size() > MAX_DOCUMENTS:
		return DrawingResult.failure("DOC_LIMIT", "Too many Drawing documents")
	# Carry font resources even when all text documents stayed unloaded/clean.
	for saved_id: String in docs:
		if checked_manifests.has(saved_id):
			continue
		var saved_doc: DrawingResult = _read_ref(directory, docs[saved_id], "Drawings/manifests/", DrawingBundleManifest.MAX_MANIFEST_BYTES)
		if not saved_doc.ok:
			return saved_doc
		var existing: DrawingResult = DrawingBundleManifest.parse(saved_doc.value)
		if not existing.ok:
			return existing
		checked_manifests[saved_id] = existing.value
	var fonts: DrawingResult = _fonts_for_documents(checked_manifests, valid_objects.value, directory, io)
	if not fonts.ok:
		return fonts
	# Record physical compressed-blob checksums so startup can validate the
	# complete generation without decoding or allocating every raster tile.
	var blobs: Dictionary = {}
	for saved_id: String in checked_manifests:
		docs[saved_id]["blank"] = _document_is_blank(checked_manifests[saved_id])
	for metadata: Dictionary in checked_manifests.values():
		var stride: int = int(metadata.get("tile_stride", 0))
		if stride <= 0 or stride > DrawingChunkStore.MAX_STRIDE:
			return DrawingResult.failure("STRIDE", "Invalid saved document tile size")
		for record: Dictionary in metadata.get("layers", []):
			for chunk: Dictionary in record.get("chunks", []):
				var ref: String = chunk.get("ref", "")
				if not _hex(ref) or ref != chunk.get("sha256"):
					return DrawingResult.failure("DIGEST", "Saved chunk digest mismatch")
				if blobs.has(ref):
					if blobs[ref]["stride"] != stride:
						return DrawingResult.failure("STRIDE", "Digest reused with different geometry")
					continue
				var relative: String = chunk_store.relative_path(ref)
				if not _safe(directory, relative) or not FileAccess.file_exists(directory.path_join(relative)):
					return DrawingResult.failure("MISSING_TILE", "Referenced compressed chunk is missing")
				# Carry the original physical identity of untouched files, rather
				# than blessing newly observed bytes or inflating all clean tiles.
				var retained: Dictionary = registry._persistent_blobs.get(ref, {})
				if not retained.is_empty():
					if retained["stride"] != stride:
						return DrawingResult.failure("STRIDE", "Retained blob stride changed")
					blobs[ref] = retained
					continue
				if not chunk_store.read(ref, stride) is PackedByteArray:
					return DrawingResult.failure("CORRUPT_TILE", "New referenced chunk failed canonical validation")
				var compressed_sha: String = FileAccess.get_sha256(directory.path_join(relative))
				if not _hex(compressed_sha):
					return DrawingResult.failure("CORRUPT_TILE", "Cannot checksum referenced chunk")
				blobs[ref] = {"path": relative, "sha256": compressed_sha, "stride": stride}
	var index: Dictionary = {"schema": GENERATION_SCHEMA, "generation": generation,
		"campaign": {}, "registry": {}, "objects": {}, "documents": docs,
		"blobs": blobs, "fonts": fonts.value}
	for named: String in ["campaign", "registry", "objects"]:
		var content: PackedByteArray = scene
		var relative: String = prefix + "campaign.scn"
		if named != "campaign":
			var encoded: DrawingResult = AtlasObjectLibrary.pack_index(objects) if named == "objects" \
				else DrawingBinaryRecord.pack(registry_index, MAGIC, MAX_INDEX_BYTES)
			if not encoded.ok:
				return encoded
			content = encoded.value
			relative = prefix + named + ".bin"
		var staged: DrawingResult = _stage(relative, content, directory, io)
		if not staged.ok:
			return staged
		index[named] = _ref(relative, content)
	var encoded_index: DrawingResult = DrawingBinaryRecord.pack(index, MAGIC, MAX_INDEX_BYTES)
	if not encoded_index.ok:
		return encoded_index
	var generation_bytes: PackedByteArray = encoded_index.value
	var generation_path: String = prefix + "generation.bin"
	var staged_index: DrawingResult = _stage(generation_path, generation_bytes, directory, io)
	if not staged_index.ok:
		return staged_index
	# Verify *all* references before a new authoritative root can reference them.
	var examined: DrawingResult = _verify_generation(directory, _ref(generation_path, generation_bytes), io)
	if not examined.ok:
		return examined
	var encoded_root: DrawingResult = DrawingBinaryRecord.pack({"schema": ROOT_SCHEMA,
		"generation": generation, "index": _ref(generation_path, generation_bytes)}, MAGIC, MAX_ROOT_BYTES)
	if not encoded_root.ok:
		return encoded_root
	var new_root: PackedByteArray = encoded_root.value
	var published: DrawingResult = _publish_root(path, observed, new_root, live_refs, library, object_lease, io)
	if not published.ok:
		return published
	# The pointer commit is the only publication point; only now mark savepoints.
	registry._persistent_refs = docs.duplicate(true)
	registry._persistent_blobs = blobs.duplicate(true)
	registry._loaded_root_digest = _hash(new_root)
	for record: Dictionary in live_refs.values():
		var published_doc: DrawingDocument = record["document"]
		var completed: DrawingResult = published_doc.mark_published(record["revision"], record["refs"])
		if not completed.ok:
			return DrawingResult.failure("SAVEPOINT", "Committed bytes, but local edit revision changed")
	return DrawingResult.success({"generation": generation, "document_count": docs.size(),
		"new_manifests": live_refs.size()})


static func _manifest_path(id: String, digest: String) -> String:
	return "Drawings/manifests/%s/%s.bin" % [id, digest]


static func _document_is_blank(manifest: Dictionary) -> bool:
	for node: Dictionary in manifest["layers"]:
		if not node["chunks"].is_empty() or node.get("text_element") != null or not node.get("objects", {}).is_empty():
			return false
	return true


static func _replace_pointer(path: String, bytes: PackedByteArray, io: AtlasStoreIO) -> DrawingResult:
	var pending: String = path + ".pending-" + DrawingDocument.new_id()
	var written: Error = io.write_bytes(pending, bytes)
	if written == OK and io.read_bytes(pending) == bytes and io.rename(pending, path) == OK:
		return DrawingResult.success()
	DirAccess.remove_absolute(pending)
	return DrawingResult.failure("WRITE", "Could not atomically publish campaign pointer: " + path.get_file())


static func _publish_root(path: String, observed: String, bytes: PackedByteArray,
		live_refs: Dictionary, library: AtlasObjectLibrary, object_lease: String, io: AtlasStoreIO) -> DrawingResult:
	var head_path: String = root_path(path)
	var backup: String = backup_path(path)
	var lock_path: String = head_path + ".lock"
	if not _safe(_base(path), lock_path.get_file()) or not _safe(_base(path), backup.get_file()):
		return DrawingResult.failure("PATH", "Unsafe campaign lock or recovery pointer")
	if not ClassDB.class_exists("DrawingFileLease"):
		return DrawingResult.failure("LOCK", "Native campaign publication lease is unavailable")
	# Held across both renames. The OS releases the lease when the handle closes.
	var lease: RefCounted = ClassDB.instantiate("DrawingFileLease") as RefCounted
	var locked: int = lease.call("try_acquire", lock_path)
	if locked != OK:
		return DrawingResult.failure("BUSY" if locked == ERR_BUSY else "LOCK", "Cannot acquire campaign publication lease")
	var head: DrawingResult = _read_pointer(head_path)
	if not head.ok:
		return head
	if head.value["digest"] != observed:
		return DrawingResult.failure("STALE_ROOT", "Campaign root changed during generation staging")
	var backup_exists: bool = FileAccess.file_exists(backup)
	var verified_head: AtlasStoreResult = _load_pointer(path, head_path, head, io)
	if verified_head.error != OK and (head.value["present"] or backup_exists) and _load_one(path, backup, io).error != OK:
		return DrawingResult.failure("ROOT", "Existing root is corrupt and cannot be safely replaced")
	# Checkpoint the exact working registry observed before staging. Keep this
	# lease through root publication so Source Save cannot race the checkpoint.
	var locked_objects: DrawingResult
	if library != null:
		locked_objects = library._acquire_index_lease()
		if not locked_objects.ok:
			return locked_objects
		if library._index_hash != object_lease or not library._index_unchanged():
			return DrawingResult.failure("STALE_INDEX", "Object registry changed during campaign staging")
	for record: Dictionary in live_refs.values():
		var document: DrawingDocument = record["document"]
		if document.revision != record["revision"] or not document._native_save_projection_matches():
			return DrawingResult.failure("STALE_SOURCE", "Drawing changed during campaign staging")
	if verified_head.error == OK:
		var backed_up: DrawingResult = _replace_pointer(backup, head.value["bytes"], io)
		if not backed_up.ok:
			return backed_up
	var current: DrawingResult = _read_pointer(head_path)
	if not current.ok or current.value["digest"] != observed:
		return DrawingResult.failure("STALE_ROOT", "Campaign root changed during publication")
	return _replace_pointer(head_path, bytes, io)


static func _verify_generation(directory: String, pointer: Dictionary, io: AtlasStoreIO) -> DrawingResult:
	var found: DrawingResult = _read_ref(directory, pointer, "Drawings/generations/", MAX_INDEX_BYTES)
	if not found.ok:
		return found
	var parsed: DrawingResult = DrawingBinaryRecord.unpack(found.value, MAGIC, MAX_INDEX_BYTES)
	if not parsed.ok:
		return parsed
	var index: Dictionary = parsed.value
	var generation: Variant = index.get("generation")
	if index.get("schema") != GENERATION_SCHEMA or not generation is String or \
			not DrawingDocument.valid_identifier(generation) or \
			not index.get("documents") is Dictionary or index["documents"].size() > MAX_DOCUMENTS:
		return DrawingResult.failure("INDEX", "Invalid generation index")
	var generation_dir: String = "Drawings/generations/%s/" % generation
	if pointer["path"] != generation_dir + "generation.bin":
		return DrawingResult.failure("INDEX", "Generation pointer mismatch")
	for name: String in ["campaign", "registry", "objects"]:
		var reference: Variant = index.get(name)
		var suffix: String = ".scn" if name == "campaign" else ".bin"
		if not reference is Dictionary or reference.get("path") != generation_dir + name + suffix:
			return DrawingResult.failure("PATH", "Noncanonical generation member: " + name)
	var scene: DrawingResult = _read_ref(directory, index.get("campaign"), generation_dir, MAX_SCENE_BYTES)
	if not scene.ok:
		return scene
	var campaign_result: AtlasStoreResult = AtlasCampaignStore._validate_bytes(scene.value, "bundle.scn", io)
	if campaign_result.error != OK:
		return DrawingResult.failure("CAMPAIGN", "Invalid campaign scene in generation")
	var meta: DrawingResult = _read_ref(directory, index.get("registry"), generation_dir, MAX_INDEX_BYTES)
	if not meta.ok:
		return meta
	var registry_record: DrawingResult = DrawingBinaryRecord.unpack(meta.value, MAGIC, MAX_INDEX_BYTES)
	if not registry_record.ok:
		return registry_record
	var registry_index: Dictionary = registry_record.value
	var restored: DrawingResult = AtlasDrawingRegistry.from_index(registry_index, campaign_result.campaign)
	if not restored.ok:
		return restored
	var object_bytes: DrawingResult = _read_ref(directory, index.get("objects"), generation_dir, MAX_INDEX_BYTES)
	if not object_bytes.ok:
		return object_bytes
	var object_record: DrawingResult = DrawingBinaryRecord.unpack(object_bytes.value,
		AtlasObjectLibrary.INDEX_MAGIC, AtlasObjectLibrary.INDEX_LIMIT)
	if not object_record.ok:
		return object_record
	var objects: Dictionary = object_record.value
	var object_files: DrawingResult = _verify_objects(objects, directory)
	if not object_files.ok:
		return object_files
	var documents: Dictionary = index["documents"]
	var physical: Variant = index.get("blobs")
	if not physical is Dictionary or physical.size() > DrawingBundleManifest.MAX_CHUNKS:
		return DrawingResult.failure("BLOBS", "Invalid compressed chunk index")
	var chunk_store: DrawingChunkStore = DrawingChunkStore.new(directory.path_join("Drawings"))
	# Physical hash verification avoids decoding chunk pixels on project open.
	for ref: Variant in physical:
		var blob: Variant = physical[ref]
		if not _hex(ref) or not blob is Dictionary or blob.get("path") != chunk_store.relative_path(ref):
			return DrawingResult.failure("BLOBS", "Invalid physical chunk descriptor")
		var stride: Variant = blob.get("stride")
		if not stride is int or stride < 1 or stride > DrawingChunkStore.MAX_STRIDE:
			return DrawingResult.failure("BLOBS", "Invalid physical tile stride")
		if not _read_ref(directory, blob, "Drawings/chunks/", stride * stride * 4 + 65536).ok:
			return DrawingResult.failure("CORRUPT_TILE", "Missing/corrupt compressed chunk: " + ref)
	var ids: Dictionary = {}
	for saved_map: Dictionary in registry_index["maps"]:
		for floor: Dictionary in saved_map["floors"]:
			for detail: Dictionary in floor["details"]:
				ids[detail["document_id"]] = detail
	var required_fonts: Dictionary = object_files.value
	for doc_id: Variant in documents:
		if not doc_id is String or not ids.has(doc_id):
			return DrawingResult.failure("DOCUMENT", "Orphan document manifest")
		var entry: Variant = documents[doc_id]
		if not entry is Dictionary or not _hex(entry.get("sha256")) or \
				not entry.get("blank") is bool or entry.get("path") != _manifest_path(doc_id, entry["sha256"]):
			return DrawingResult.failure("DOCUMENT", "Noncanonical document path")
		var encoded: DrawingResult = _read_ref(directory, entry, "Drawings/manifests/", DrawingBundleManifest.MAX_MANIFEST_BYTES)
		if not encoded.ok:
			return encoded
		var manifest: DrawingResult = DrawingBundleManifest.parse(encoded.value)
		if not manifest.ok:
			return manifest
		var stride: int = ids[doc_id]["stride"]
		var loader: Callable = func(ref: String) -> Variant: return chunk_store.read(ref, stride)
		var opened: DrawingResult = DrawingBundleManifest.open_record(manifest.value, loader)
		if not opened.ok:
			return opened
		var document: DrawingDocument = opened.value
		if document.id != doc_id or document.tile_stride != stride \
				or document.density_numerator != ids[doc_id]["num"] or document.density_denominator != ids[doc_id]["den"]:
			return DrawingResult.failure("DOCUMENT", "Document metadata conflicts with map/detail identity")
		if entry["blank"] != _document_is_blank(manifest.value):
			return DrawingResult.failure("DOCUMENT", "Document blank flag conflicts with manifest contents")
		for record: Dictionary in manifest.value["layers"]:
			var element: Variant = record.get("text_element")
			if element != null:
				required_fonts[element["font_id"]] = true
			for chunk: Dictionary in record["chunks"]:
				var ref: String = chunk["ref"]
				if not _hex(ref) or ref != chunk["sha256"] or not physical.has(ref) \
						or physical[ref]["stride"] != stride:
					return DrawingResult.failure("CORRUPT_TILE", "Generation references an unverified chunk")
	# The license and font payload digests are part of the same root generation.
	var fonts: Variant = index.get("fonts", {})
	if not fonts is Dictionary or fonts.size() > 9:
		return DrawingResult.failure("FONTS", "Invalid font references")
	if not required_fonts.is_empty() and not fonts.has("license"):
		return DrawingResult.failure("FONTS", "Generation lacks the required font license")
	for required_font: String in required_fonts:
		if not fonts.has(required_font):
			return DrawingResult.failure("FONTS", "Generation lacks required font: " + required_font)
	for name: Variant in fonts:
		if not name is String or (name != "license" and not DrawingDocument.valid_identifier(name)):
			return DrawingResult.failure("FONTS", "Invalid portable font name")
		var suffix: String = "Fonts/OFL-1.1.txt" if name == "license" else "Fonts/%s.ttf" % name
		if not fonts[name] is Dictionary or fonts[name].get("path") != suffix:
			return DrawingResult.failure("FONTS", "Invalid portable font record")
		var file_check: DrawingResult = _read_ref(directory, fonts[name], "Fonts/", 16777216)
		if not file_check.ok:
			return file_check
		var expected: PackedByteArray = PackedByteArray()
		if name == "license":
			expected = FileAccess.get_file_as_bytes("res://addons/drawing/fonts/OFL-1.1.txt")
		else:
			var font: DrawingResult = DrawingTextRaster.font_status(name)
			if not font.ok:
				return font
			expected = (font.value as FontFile).get_data()
		if file_check.value != expected:
			return DrawingResult.failure("FONT_VERSION", "Portable font/license changed from bundled source")
	return DrawingResult.success({"campaign": campaign_result.campaign,
		"registry": restored.value, "objects": objects,
		"documents": documents, "blobs": physical, "chunk_store": chunk_store,
		"generation": index["generation"]})


static func load(path: String, injection: AtlasStoreIO = null) -> AtlasStoreResult:
	if not path.ends_with(".scn") or not path.is_absolute_path() or path.simplify_path() != path:
		return AtlasStoreResult.failure(ERR_INVALID_PARAMETER, "Expected absolute .scn path", path)
	var io: AtlasStoreIO = injection if injection != null else AtlasStoreIO.new()
	var captured: DrawingResult = _read_pointer(root_path(path))
	var working: DrawingResult = AtlasObjectLibrary.new(path).capture_working_index()
	var head: AtlasStoreResult = _load_pointer(path, root_path(path), captured, io)
	if head.error == OK:
		head.registry._loaded_root_digest = captured.value["digest"]
		head.library.bind_working_lease(working)
		return head
	var backup: AtlasStoreResult = _load_one(path, backup_path(path), io)
	if backup.error == OK:
		backup.recovered = true
		backup.library.bind_working_lease(working)
		# Lease the captured head, even when the document was restored from a
		# different root. Do not silently adopt a later writer's generation.
		backup.registry._loaded_root_digest = captured.value["digest"] if captured.ok else "unreadable"
		backup.message = "Recovered previous complete generation; head: " + head.message
		return backup
	if head.error == ERR_FILE_NOT_FOUND and backup.error == ERR_FILE_NOT_FOUND and _has_retired_root(path):
		return AtlasStoreResult.failure(ERR_FILE_UNRECOGNIZED, "Legacy JSON campaign pointers are unsupported", path)
	return AtlasStoreResult.failure(head.error, "Head: %s; backup: %s" % [head.message, backup.message], path)


static func _load_one(path: String, pointer_file: String, io: AtlasStoreIO) -> AtlasStoreResult:
	return _load_pointer(path, pointer_file, _read_pointer(pointer_file), io)


static func _load_pointer(path: String, pointer_file: String, captured: DrawingResult,
		io: AtlasStoreIO) -> AtlasStoreResult:
	if not captured.ok:
		return AtlasStoreResult.failure(ERR_FILE_CORRUPT, captured.message, path)
	if not captured.value["present"]:
		return AtlasStoreResult.failure(ERR_FILE_NOT_FOUND, "Missing " + pointer_file, path)
	var record: DrawingResult = DrawingBinaryRecord.unpack(captured.value["bytes"], MAGIC, MAX_ROOT_BYTES)
	if not record.ok:
		return AtlasStoreResult.failure(ERR_FILE_CORRUPT, record.message, path)
	var parsed: Dictionary = record.value
	var generation: Variant = parsed.get("generation")
	var index: Variant = parsed.get("index")
	if parsed.get("schema") != ROOT_SCHEMA or not generation is String or \
			not DrawingDocument.valid_identifier(generation) or not index is Dictionary or \
			index.get("path") != "Drawings/generations/%s/generation.bin" % generation:
		return AtlasStoreResult.failure(ERR_FILE_CORRUPT, "Invalid root pointer", path)
	var verified: DrawingResult = _verify_generation(_base(path), index, io)
	if not verified.ok or verified.value["generation"] != generation:
		return AtlasStoreResult.failure(ERR_FILE_CORRUPT,
			verified.message if not verified.ok else "Generation identity changed", path)
	var data: Dictionary = verified.value
	var registry: AtlasDrawingRegistry = data["registry"]
	registry._persistent_refs = data["documents"].duplicate(true)
	registry._persistent_blobs = data["blobs"].duplicate(true)
	var chunk_store: DrawingChunkStore = data["chunk_store"]
	var base: String = _base(path)
	var load_document: Callable = func(id: String) -> DrawingResult:
		var reference: Dictionary = registry._persistent_refs.get(id, {})
		if reference.is_empty():
			return DrawingResult.failure("DOCUMENT", "Unknown saved Drawing source")
		var content: DrawingResult = _read_ref(base, reference, "Drawings/manifests/", DrawingBundleManifest.MAX_MANIFEST_BYTES)
		if not content.ok:
			return content
		var normalized: Dictionary = registry._stored_detail(id)
		var provider: Callable = func(digest: String) -> Variant:
			return chunk_store.read(digest, normalized["stride"])
		return DrawingBundleManifest.decode(content.value, provider)
	registry._lazy_document_loader = load_document
	var library: AtlasObjectLibrary = AtlasObjectLibrary.new(path)
	var objects_loaded: DrawingResult = library.load_snapshot(data["objects"])
	if not objects_loaded.ok:
		return AtlasStoreResult.failure(ERR_FILE_CORRUPT, objects_loaded.message, path)
	var result: AtlasStoreResult = AtlasStoreResult.new()
	result.campaign = data["campaign"]
	result.registry = registry
	result.library = library
	result.generation = data["generation"]
	result.source_path = pointer_file
	return result
