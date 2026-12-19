extends "res://drawing/tests/t309_window_panels_native.gd"
## Real hosted Object Editor menu and private artwork/Atlas state isolation.

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("T309_ATLAS_FAILED: " + description)

func menu_label(app: Control, label: String) -> String:
	return label if app.top_bar._menus[7].visible else "Window › " + label

func run() -> void:
	if DisplayServer.get_name() == "headless" or not ClassDB.class_exists("DrawingNativeTiles"):
		quit(1)
		return
	root.size = Vector2i(1340, 900)
	var folder: String = OS.get_cache_dir().path_join("t309-atlas-" + DrawingDocument.new_id())
	var settings: String = folder.path_join("preferences")
	node_added.connect(func(node: Node) -> void:
		if node.get_parent() is AtlasObjectEditorWindow and "layout_settings_path" in node:
			node.layout_settings_path = settings.path_join("dock.bin")
			node.preferences_settings_path = settings.path_join("workspace.bin")
			node.recent_colors_settings_path = settings.path_join("colors.bin")
			node.recent_objects_root_settings_path = settings.path_join("root.bin"))
	var scene: Node = load("res://main.tscn").instantiate()
	var editor: AtlasEditor = scene.get_node("Interface/UI/WorkspaceSplit/Workspace")
	editor.load_saved_on_startup = false
	editor.save_path = folder.path_join("Campaign.scn")
	root.add_child(scene)
	await frames(12)
	var library: AtlasObjectLibrary = editor.drawing_composition.library
	var source: DrawingDocument = DrawingDocument.new("t309-atlas-source", 16)
	var layer: String = str(source.create_layer(DrawingLayerNode.RASTER, "Pixels").value)
	var edit: DrawingEditSession = source.begin_edit(layer, source.revision).value
	check(edit.fill_rect(Rect2i(-16, -12, 32, 24), 0xffdc5b1a).ok and edit.commit().ok, "published pixel fixture")
	var created: DrawingResult = library.create_asset(source, "Panel witness")
	check(created.ok, "registry source created")
	if not created.ok:
		quit(1)
		return
	var source_id: String = str(created.value)
	var path: String = library._absolute(str(library.asset_info(source_id)["path"]))
	var digest: String = FileAccess.get_sha256(path)
	var atlas_undo: bool = editor.edits.can_undo()
	var atlas_dirty: bool = editor.edits.is_dirty()
	editor._open_object_source(source_id)
	var window: AtlasObjectEditorWindow = editor.object_editor_window
	check(window != null and window.visible, "real hosted editor opens")
	if window == null or not window.visible:
		quit(1)
		return
	var app: Control = window.workspace
	await frames(12)
	var layout: DrawingDockLayout = app.dock_layout
	var doc: DrawingDocument = app.current_document()
	var rev: int = doc.revision
	var history: int = doc.history_length()
	var dirty: bool = doc.is_dirty()
	check(layout.merge_groups("layers", "colors", 1) and layout.merge_groups("text_options", "colors", 2), "hosted group includes hidden Text Options peer")
	app._render_dock()
	var host_id: String = app.float_group("colors")
	check(not host_id.is_empty(), "float hosted group")
	if host_id.is_empty():
		quit(1)
		return
	var host: DrawingFloatingHost = app.floating_hosts[host_id]
	await frames(8)
	await click(window, (host.get_node("FloatingColumn/FloatingTitleBar/HideHost") as Button).get_global_rect().get_center())
	check(not host.visible and not checked(window_popup(app), "Colors") and not checked(window_popup(app), "Layers"), "native close updates menu")
	var popup: PopupMenu = await open_window_menu(app, window)
	await invoke_key(popup, menu_label(app, "Layers"))
	check(host.visible and host.tab_buttons.keys() == ["layers"], "only Layers restored in hosted group")
	check(not checked(window_popup(app), "Colors") and not checked(window_popup(app), "Text Options"), "unrelated peers remain hidden")
	popup = await open_window_menu(app, window)
	await invoke_key(popup, menu_label(app, "Text Options"))
	check(host.tab_buttons.keys() == ["layers", "text_options"] and host.is_ancestor_of(app.text_panel), "Text Options individually restored to original host")
	check(not app.text_edit.editable and not checked(window_popup(app), "Colors"), "no implicit draft or restoration of Colors")
	check(layout.owner_of("text_options") == host_id and layout.owner_of("colors") == host_id, "all original ownership preserved")
	popup = await open_window_menu(app, window)
	await screenshot("window-atlas")
	popup.hide()
	var objects: String = folder.path_join("external/Objects")
	check(DirAccess.make_dir_recursive_absolute(objects) == OK, "create a separate Objects folder")
	app._chosen_objects_root(objects)
	app._selection_history_preference_changed(true)
	app._select_brush_preset("soft")
	for index: int in range(7):
		app._set_foreground(Color8(20 + index, 40, 60, 0))
	var pigment: Color = app.active_color
	var recents: Array[Color] = app.recent_colors.duplicate()
	app.hide_floating_host(host_id)
	await frames()
	check(doc.revision == rev and doc.history_length() == history and doc.is_dirty() == dirty, "private native artwork unchanged")
	check(FileAccess.get_sha256(path) == digest and editor.edits.can_undo() == atlas_undo and editor.edits.is_dirty() == atlas_dirty, "registry source and Atlas history unchanged")
	window.close_requested.emit()
	await frames()
	check(app.tabs.is_empty(), "close the hosted Object tab through the window action")
	window.queue_free()
	editor.object_editor_window = null
	await frames()
	editor._open_object_source(source_id)
	window = editor.object_editor_window
	app = window.workspace
	await frames(12)
	host = app.floating_hosts.get(host_id)
	check(window.visible and host != null and not host.visible and
		app.dock_layout.owner_of("layers") == host_id, "recreated host restores hidden floating group ownership")
	check(app.record_selection_history and app.selected_brush_preset == "soft",
		"recreated host restores workspace preferences")
	check(app.active_color == pigment and app.recent_colors == recents and recents.size() == 6,
		"recreated host restores the full recent palette with exact transparent RGB")
	check(app._recent_objects_root == objects and app.asset_browser != null and
		app.asset_browser.index.root_path.is_empty(), "recreated host remembers the path without scanning")
	app._use_recent_objects_root()
	check(app.asset_browser.index.root_path == objects, "explicit Use last folder reopens the remembered catalog")
	print("T309_ATLAS: %d checks; %d failed" % [checks, failures])
	if failures == 0:
		print("T309_ATLAS_PASSED")
	quit(1 if failures else 0)
