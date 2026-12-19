extends SceneTree
## T-065: portable source import/export through the Atlas-owned registry.

var checks: int = 0
var failures: int = 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("T065_PORTABLE_FAILED: " + label)


func _erase_tree(path: String) -> void:
	var directory: DirAccess = DirAccess.open(path)
	if directory == null:
		return
	for file: String in directory.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	for child: String in directory.get_directories():
		_erase_tree(path.path_join(child))
	DirAccess.remove_absolute(path)


func _run() -> void:
	var folder: String = OS.get_cache_dir().path_join("t065-portable-" + DrawingDocument.new_id())
	check(DirAccess.make_dir_recursive_absolute(folder) == OK, "create temporary campaign folder")
	var outside: String = folder.path_join("incoming")
	check(DirAccess.make_dir_recursive_absolute(outside) == OK, "create separate import directory")
	var source_file: String = outside.path_join("portable.drawing")
	var doc: DrawingDocument = DrawingDocument.new("portable-stable-id", 16)
	var group: DrawingResult = doc.create_layer(DrawingLayerNode.GROUP, "Art")
	check(group.ok, "create source group")
	var source: DrawingResult = DrawingObjectEditorFile.save(doc, source_file,
		"Amber lamp", Vector2i(-4, 8), Rect2i(-2, 7, 30, 24), 9)
	check(source.ok, "save portable source with revision and explicit local frame")
	var library: AtlasObjectLibrary = AtlasObjectLibrary.new(folder.path_join("Campaign.scn"))
	var imported: DrawingResult = library.import_portable_source(source_file)
	check(imported.ok and imported.value == doc.id, "import preserves embedded source identity")
	if not imported.ok:
		print("T065_PORTABLE_FAILED setup import: " + imported.message)
		_erase_tree(folder)
		quit(1)
		return
	var info: Dictionary = library.asset_info(doc.id)
	check(info["name"] == "Amber lamp" and info["revision"] == 1 and
		info["origin"] == [-4, 8] and info["bounds"] == [-2, 7, 30, 24],
		"campaign starts at revision one and retains portable name/frame")
	check(info["path"] == "Objects/portable-stable-id/v000001.drawing" and
		library.asset_exists(doc.id), "registered revision is a canonical campaign-relative Object")
	check(library.asset_ids() == [doc.id] and library.instance_ids().is_empty(),
		"import registers source without creating an Atlas placement")
	check(not library.import_portable_source(source_file).ok, "duplicate source ID fails closed")
	check(not library.import_portable_source(library._absolute(String(info["path"]))).ok,
		"cannot import a campaign revision from its own Objects directory")
	var placed: DrawingResult = library.place(doc.id, "world", "first", "D0")
	check(placed.ok and library.source_usage(doc.id)["linked"] == 1,
		"imported asset can be placed as an Atlas-linked instance")
	var path: String = outside.path_join("export.drawing")
	var exported: DrawingResult = library.export_portable_source(doc.id, path, 1)
	check(exported.ok and FileAccess.file_exists(path), "export writes a new portable file")
	var reopened: DrawingResult = DrawingObjectEditorFile.open(path)
	check(reopened.ok and reopened.value["source_id"] == doc.id and
		reopened.value["source_revision"] == 1 and reopened.value["name"] == "Amber lamp" and
		reopened.value["origin"] == Vector2i(-4, 8) and
		reopened.value["bounds"] == Rect2i(-2, 7, 30, 24),
		"export reconstructs stable portable metadata and local frame")
	check(reopened.ok and reopened.value["document"].id == doc.id,
		"export keeps document source identity")
	check(not library.export_portable_source(doc.id, path, 1).ok,
		"export never overwrites an existing file")
	check(not library.export_portable_source(doc.id, outside.path_join("no.drawing"), 2).ok,
		"stale expected revision is rejected before writing")
	check(not library.export_portable_source(doc.id, library.root_path.path_join("unsafe.drawing")).ok,
		"export cannot pollute campaign-managed Objects directory")
	var stale_handle: AtlasObjectLibrary = AtlasObjectLibrary.new(folder.path_join("Campaign.scn"))
	check(stale_handle.load().ok, "second library loads published registry")
	var other: DrawingDocument = DrawingDocument.new("fresh-object", 16)
	var another_path: String = outside.path_join("another.drawing")
	check(DrawingObjectEditorFile.save(other, another_path, "Another", Vector2i.ZERO,
		Rect2i(), 1).ok, "create second portable source")
	check(library.import_portable_source(another_path).ok, "second source publication succeeds")
	var stale_import: DrawingResult = stale_handle.import_portable_source(source_file)
	check(not stale_import.ok and stale_import.code == "STALE_INDEX",
		"stale library cannot import after concurrent registry publication")
	check(not stale_handle.export_portable_source(doc.id,
		outside.path_join("stale.drawing")).ok,
		"stale registry cannot export a potentially replaced source")
	var third: AtlasObjectLibrary = AtlasObjectLibrary.new(folder.path_join("Campaign.scn"))
	check(third.load().ok and third.asset_ids().size() == 2,
		"portable registry reload keeps both published identities")
	check(third.instance_info(String(placed.value))["source_id"] == doc.id,
		"portable registry reload preserves linked instance binding")
	var broken: String = outside.path_join("broken.drawing")
	var handle: FileAccess = FileAccess.open(broken, FileAccess.WRITE)
	check(handle != null, "create retired JSON input")
	if handle != null:
		var legacy: DrawingDocument = DrawingDocument.new("retired-source", 16)
		handle.store_string(JSON.stringify({"standalone_schema": "drawing-standalone-v1",
			"blob_encoding": "base64-rgba8", "document": legacy.export_manifest().value, "blobs": {}}))
		handle.close()
	var old_source_bytes: PackedByteArray = FileAccess.get_file_as_bytes(broken)
	var old_index_bytes: PackedByteArray = FileAccess.get_file_as_bytes(third._index_path())
	check(third.import_portable_source(broken).code == "FORMAT" and third.asset_ids().size() == 2 and
		not DirAccess.dir_exists_absolute(third.root_path.path_join("retired-source")) and
		FileAccess.get_file_as_bytes(third._index_path()) == old_index_bytes and
		FileAccess.get_file_as_bytes(broken) == old_source_bytes,
		"legacy JSON Import cannot mutate the registry or the original input")
	check(not third.import_portable_source("relative.drawing").ok,
		"relative input paths are refused")
	var missing_id: String = "reserved-object"
	check(DirAccess.make_dir_recursive_absolute(library.root_path.path_join(missing_id)) == OK,
		"create unreferenced reserved Object revision directory")
	var reserved: DrawingDocument = DrawingDocument.new(missing_id, 16)
	var reserved_path: String = outside.path_join("reserved.drawing")
	check(DrawingObjectEditorFile.save(reserved, reserved_path, "Reserved", Vector2i.ZERO,
		Rect2i(), 1).ok, "create reserved-ID portable candidate")
	var refused: DrawingResult = third.import_portable_source(reserved_path)
	check(not refused.ok and refused.code == "DUPLICATE_ID" and third.asset_ids().size() == 2,
		"unindexed revision directory cannot be silently adopted")
	var aborted: DrawingDocument = DrawingDocument.new("rollback-portable", 16)
	var aborted_path: String = outside.path_join("abort.drawing")
	check(DrawingObjectEditorFile.save(aborted, aborted_path, "Rollback", Vector2i.ZERO,
		Rect2i(), 1).ok, "create source for rejected registry publication")
	third.publication_guard = func() -> bool: return false
	var failed_publish: DrawingResult = third.import_portable_source(aborted_path)
	check(not failed_publish.ok and failed_publish.code == "PUBLISH" and
		third.asset_info(aborted.id).is_empty(), "rejected import cannot mutate the registry")
	check(not FileAccess.file_exists(third.root_path.path_join(aborted.id).path_join("v000001.drawing"))
		and not DirAccess.dir_exists_absolute(third.root_path.path_join(aborted.id)),
		"failed import removes its unreferenced staged revision directory")
	third.publication_guard = Callable()
	check(third.import_portable_source(aborted_path).ok and third.asset_exists(aborted.id),
		"a failed import is safely retryable once the publication guard clears")
	_binary_registry_contract(third, doc.id)
	var output: String = "T065_PORTABLE_PASSED %d checks, failures=%d" % [checks, failures]
	_erase_tree(folder)
	print(output)
	quit(0 if failures == 0 else 1)


func _binary_registry_contract(library: AtlasObjectLibrary, source_id: String) -> void:
	var io: AtlasStoreIO = AtlasStoreIO.new()
	var index_path: String = library._index_path()
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(index_path)
	var parsed: DrawingResult = DrawingBinaryRecord.unpack(bytes, AtlasObjectLibrary.INDEX_MAGIC,
		AtlasObjectLibrary.INDEX_LIMIT)
	check(index_path.ends_with(".bin") and bytes.slice(0, 8).get_string_from_ascii() == "DIAOBJ02" and
		parsed.ok and parsed.value == library.export_index(), "working registry uses one typed binary record")
	if not parsed.ok:
		return
	var retired: String = library.root_path.path_join(library.campaign_path.get_file() +
		DrawingAssetBrowserIndex.RETIRED_ATLAS_INDEX_SUFFIX)
	var json_fixture: PackedByteArray = '{"schema":"atlas-objects-v1","assets":[],"instances":[]}'.to_utf8_buffer()
	check(io.write_bytes(retired, json_fixture) == OK, "place a retired sibling index")
	var observer: AtlasObjectLibrary = AtlasObjectLibrary.new(library.campaign_path)
	check(observer.load().code == "FORMAT" and not observer.create_asset(DrawingDocument.new(), "Rejected").ok and
		FileAccess.get_file_as_bytes(retired) == json_fixture and FileAccess.get_file_as_bytes(index_path) == bytes,
		"retired JSON cannot supply or replace a working registry")
	check(DirAccess.remove_absolute(retired) == OK, "remove retired test fixture")
	for offset: int in [0, 8, 20, 24]:
		var damaged: PackedByteArray = bytes.duplicate()
		damaged[offset] ^= 0xff
		check(io.write_bytes(index_path, damaged) == OK and not library.load().ok and
			library.export_index() == parsed.value, "bad header at %d cannot replace live Object state" % offset)
	var oversized: FileAccess = FileAccess.open(index_path, FileAccess.WRITE)
	check(oversized != null and oversized.resize(AtlasObjectLibrary.INDEX_LIMIT + 1) == OK,
		"create oversized registry without allocating its contents")
	if oversized != null:
		oversized.close()
	check(library.load().code == "INDEX_LIMIT" and library.export_index() == parsed.value,
		"oversized registry fails before reading or discarding live state")
	check(io.write_bytes(index_path, bytes) == OK and observer.load().ok,
		"restore valid binary bytes and capture a second writer's lease")

	var draft: DrawingResult = library.begin_draft(source_id)
	if draft.ok:
		var published: String = library._absolute(library.asset_info(source_id)["path"])
		var original: PackedByteArray = FileAccess.get_file_as_bytes(published)
		check(io.write_bytes(published, "replaced source".to_utf8_buffer()) == OK and
			library.save_draft(draft.value).code == "STALE_SOURCE" and FileAccess.get_file_as_bytes(index_path) == bytes,
			"source replacement cannot be covered up by a new immutable revision")
		check(io.write_bytes(published, original) == OK, "restore exact immutable revision")
	else:
		check(false, "open a source draft before replacement")

	var lease: RefCounted = ClassDB.instantiate("DrawingFileLease") as RefCounted
	check(lease.call("try_acquire", index_path + ".lock") == OK and
		library.place(source_id, "world", "first", "D0").code == "BUSY" and
		FileAccess.get_file_as_bytes(index_path) == bytes, "contending writer cannot replace the binary registry")
	lease = null
	library.publication_guard = func() -> bool:
		return observer.place(source_id, "world", "first", "D0").ok
	var raced: DrawingResult = library.place(source_id, "world", "first", "D0")
	library.publication_guard = Callable()
	check(raced.code == "STALE_INDEX" and observer.instance_ids().size() == 2 and
		library.instance_ids().size() == 1, "late compare rejects the stale candidate without publishing its placement")
	check(library.load().ok and library.export_index() == observer.export_index(),
		"reload adopts only the winning publication")
