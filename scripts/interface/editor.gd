class_name AtlasEditor
extends Control
## Composes one workspace: session lifecycle, document commands and UI wiring.
## Panels own forms, ArtworkEditor owns gestures, MapNavigator owns view state.

const MIN_ZOOM: float = AtlasMapNavigator.MIN_ZOOM
const MAX_ZOOM: float = AtlasMapNavigator.MAX_ZOOM
const ZOOM_FACTOR: float = AtlasMapNavigator.ZOOM_FACTOR
const NATIVE_UNITS: Array[String] = ["mi", "km", "ft", "m", "tiles"]
const BROWSER_SCENE: PackedScene = preload("res://prefab/campaign_browser.tscn")
const LAYER_PANEL_SCENE: PackedScene = preload("res://prefab/layer_panel.tscn")
const OVERVIEW_PANEL_SCENE: PackedScene = preload("res://prefab/overview_panel.tscn")
const TOOL_PALETTE_SCENE: PackedScene = preload("res://prefab/tool_palette.tscn")
const ASSET_BROWSER_SCRIPT: Script = preload("res://addons/drawing/asset_browser_panel.gd")
const ASSET_BROWSER_PAGES_SCRIPT: Script = preload("res://scripts/objects/object_browser_pages.gd")

@export var sidebar: Sidebar
@export var load_saved_on_startup: bool = true
@export var save_path: String = AtlasCampaignStore.DEFAULT_PATH
@export var title_label: Label

var campaign: AtlasCampaign
var drawing_composition: AtlasDrawingComposition
var object_editor_window: AtlasObjectEditorWindow
var object_source_manager: AtlasObjectSourceManager
var asset_browser_panel: DrawingAssetBrowserPanel
var asset_browser_toggle: Button
var _asset_browser_page: int = 0
var edits: AtlasEditHistory = AtlasEditHistory.new()
var store_io: AtlasStoreIO
var _restored_bundle: AtlasStoreResult
var _discard_drawing_dialog: ConfirmationDialog
var _pending_discard_action: Callable
var _campaign_copy_dialog: ConfirmationDialog
var _campaign_copy_parent_picker: FileDialog
var _campaign_copy_parent: LineEdit
var _campaign_copy_folder: LineEdit
var _campaign_copy_filename: LineEdit
var browser: AtlasCampaignBrowser
var layer_panel: AtlasLayerPanel
var overview_panel: AtlasOverviewPanel
var tool_palette: AtlasToolPalette
var text_editor: AtlasTextEditorPopup
## A text dialog retains the exact authorization it opened under, even when
## another editor action changes the selected cell, grid or underlying layer.
var _text_scope_at_open: AtlasEditScope
var _text_campaign_at_open: AtlasCampaign
var _text_map_at_open: AtlasMapDocument
var _text_floor_at_open: AtlasFloor
var _text_layer_at_open: AtlasObjectsLayer

@onready var canvas: AtlasCanvas = $Shell/CanvasAndInspector/Canvas
@onready var inspector: AtlasInspector = $Shell/CanvasAndInspector/InspectorPanel
@onready var status_label: Label = $Shell/Status
@onready var board_dialog: AtlasBoardDialog = $BoardDialog
@onready var raster_importer: AtlasRasterImporter = $RasterImporter
@onready var navigator: AtlasMapNavigator = AtlasMapNavigator.new(canvas)
@onready var artwork: AtlasArtworkEditor = AtlasArtworkEditor.new(canvas, edits)
@onready var link_dialog: AtlasLinkDialog = $LinkDialog
@onready var linked_maps: AtlasLinkedMaps = AtlasLinkedMaps.new(canvas, edits, navigator, link_dialog)
@onready var map_references: AtlasMapReferences = $MapReferences
@onready var link_chooser: PopupMenu = $LinkChooser
var _link_choices: Array[String] = []

# Keep existing menu/test integrations pointing at the scene-owned controls.
# These references never own another copy of the form or its state.
@onready var preview_picker: OptionButton = inspector.preview_picker
@onready var lock_checkbox: CheckBox = inspector.lock_checkbox
@onready var reference_checkbox: CheckBox = inspector.reference_checkbox
@onready var opacity_slider: HSlider = inspector.opacity_slider
@onready var grid_settings_popup: AtlasGridSettingsPopup = get_node("../../GridSettingsPopup") as AtlasGridSettingsPopup
@onready var grid_settings_button: Button = get_node("../../Chrome/Layout/GridSettingsButton") as Button
@onready var projector_frame_button: Button = get_node("../../Chrome/Layout/ProjectorFrameButton") as Button
@onready var projector_aspect_picker: OptionButton = get_node("../../Chrome/Layout/ProjectorAspect") as OptionButton
@onready var grid_controls: AtlasGridControls = get_node("../../GridSettingsPopup/Panel/Margin/Layout/Scroll/GridControls") as AtlasGridControls
@onready var distance_spinner: SpinBox = grid_controls.distance_spinner
@onready var unit_picker: OptionButton = grid_controls.unit_picker
@onready var brush_color_picker: ColorPickerButton = inspector.brush_color_picker
@onready var brush_width_spinner: SpinBox = inspector.brush_width_spinner
@onready var selection_label: Label = inspector.selection_label
@onready var move_x_spinner: SpinBox = inspector.move_x_spinner
@onready var move_y_spinner: SpinBox = inspector.move_y_spinner
@onready var scale_spinner: SpinBox = inspector.scale_spinner
@onready var artwork_rotation_spinner: SpinBox = inspector.artwork_rotation_spinner
@onready var floor_picker: OptionButton = inspector.floor_picker
@onready var floor_name_input: LineEdit = inspector.floor_name_input

var map_list: ItemList:
	get: return browser.map_list
var map_list_ids: Array[String]:
	get: return browser.map_list_ids
var search_list: ItemList:
	get: return overview_panel.result_list
var search_map_ids: Array[String]:
	get: return browser.search_map_ids
var map_name_input: LineEdit:
	get: return browser.map_name_input
var map_tags_input: LineEdit:
	get: return browser.map_tags_input
var map_preview: AtlasPreviewPanel:
	get: return browser.map_preview
var history: Array[Dictionary]:
	get: return navigator.history
var view_session: AtlasViewSession:
	get: return navigator.views
var zoom_gate: AtlasZoomGate:
	get: return navigator.zoom_gate
var _startup_scope_locked: bool = false
var _startup_clipboard: String = ""
var locked_to_cell: bool:
	get: return artwork.locked_to_cell if artwork != null else _startup_scope_locked
	set(value):
		if artwork == null:
			_startup_scope_locked = value
		else:
			artwork.locked_to_cell = value
var clipboard_text: String:
	get: return artwork.clipboard_text if artwork != null else _startup_clipboard
	set(value):
		if artwork == null:
			_startup_clipboard = value
		else:
			artwork.clipboard_text = value

# Startup options can be set before _ready (including by embedding scenes).
# Once composed, the corresponding module is the sole runtime state owner.
var use_system_clipboard: bool = true:
	set(value):
		use_system_clipboard = value
		if artwork != null:
			artwork.use_system_clipboard = value
var automatic_artwork_lod: bool = true
var artwork_lod: AtlasArtworkLOD = AtlasArtworkLOD.new()
var _lod_refresh_queued: bool = false

var automatic_navigation: bool = false:
	set(value):
		automatic_navigation = value
		if navigator != null:
			navigator.automatic_navigation = value


func _ready() -> void:
	artwork.clipboard_text = _startup_clipboard
	artwork.locked_to_cell = _startup_scope_locked
	_startup_clipboard = ""
	artwork.use_system_clipboard = use_system_clipboard
	navigator.automatic_navigation = automatic_navigation
	map_references.bind(canvas)
	canvas.references = map_references
	_mount_sidebar_views()
	_discard_drawing_dialog = ConfirmationDialog.new()
	_discard_drawing_dialog.title = "Unsaved Drawing content"
	_discard_drawing_dialog.dialog_text = "Discard unsaved Drawing edits? The last saved campaign generation will remain intact."
	add_child(_discard_drawing_dialog)
	_discard_drawing_dialog.confirmed.connect(_confirm_drawing_discard)
	_build_campaign_copy_dialog()
	text_editor = AtlasTextEditorPopup.new()
	add_child(text_editor)
	text_editor.text_confirmed.connect(_confirm_text_edit)
	text_editor.visibility_changed.connect(_on_text_editor_visibility_changed)
	_connect_workspace()
	projector_aspect_picker.add_item("16:9")
	projector_aspect_picker.add_item("4:3")
	projector_aspect_picker.add_item("1:1")
	projector_frame_button.toggled.connect(_toggle_projector_frame)
	projector_aspect_picker.item_selected.connect(_choose_projector_aspect)
	_on_tool_changed(AtlasCanvas.Tool.PEN)
	var restored: AtlasStoreResult
	if load_saved_on_startup:
		restored = AtlasCampaignStore.load_portable_result(save_path, store_io)
		campaign = restored.campaign
	var loaded: bool = campaign != null
	if campaign == null:
		campaign = AtlasCampaign.sample()
	navigator.reset(campaign)
	edits.changed.connect(_refresh_edit_state)
	edits.changed.connect(_on_documents_changed)
	edits.changed.connect(map_references.refresh)
	edits.reset(campaign, loaded and (restored == null or not restored.recovered))
	_restored_bundle = restored
	_bind_drawing_composition()
	_show_map(campaign.get_map(campaign.root_map_id))
	_message("B brush · E eraser · V select · M move · F fill · L/R/O outlines · Ctrl+Z undo · Middle-drag pan")
	if restored != null and restored.recovered:
		_message(restored.message + " Save to establish a fresh checkpoint.")
	elif restored != null and restored.error != OK and restored.error != ERR_FILE_NOT_FOUND:
		_message(restored.message + " A temporary sample is open; the save was not replaced.")


## The same canonical Drawing engine is staged in the independent Drawing app.
## The portable campaign generation root now saves these documents (T-066).
func _bind_drawing_composition() -> void:
	if drawing_composition == null:
		var location: String = ProjectSettings.globalize_path(save_path)
		var assets: AtlasObjectLibrary = AtlasObjectLibrary.new(location)
		assets.load() # Absence of an index is a new, empty Object Asset library.
		drawing_composition = AtlasDrawingComposition.new(edits, assets,
			Callable(self, "_capture_history_context"))
		drawing_composition.composition_error.connect(_message)
		drawing_composition.changed.connect(func() -> void:
			canvas._refresh_composition_view()
			if layer_panel != null and canvas.floor != null:
				layer_panel.set_drawing_registry(drawing_composition.registry, drawing_composition.library))
		canvas.drawing_error.connect(_message)
		canvas.object_instance_selected.connect(_on_object_instance_selected)
		canvas.object_child_hit_requested.connect(_on_object_child_hit_requested)
		canvas.object_child_drag_requested.connect(func(context: Dictionary, released_at: Vector2) -> void:
			var result: DrawingResult = _on_object_child_drag_requested(context, released_at)
			if not result.ok:
				_message(result.message))
		canvas.object_source_dropped.connect(_on_browser_source_drop)
		canvas.object_instance_edit_requested.connect(func(_id: String) -> void:
			var opened: DrawingResult = open_selected_object_editor()
			if not opened.ok:
				_message(opened.message))
		edits.changed.connect(drawing_composition.invalidate)
		drawing_composition.library.asset_published.connect(func(_id: String, _rev: int) -> void:
			canvas._refresh_composition_view()
			_refresh_asset_browser())
		layer_panel.drawing_layer_selected.connect(_on_drawing_layer_selected)
	if _restored_bundle != null and _restored_bundle.registry != null:
		drawing_composition.cancel_stroke()
		drawing_composition.registry = _restored_bundle.registry
		drawing_composition.set_library(_restored_bundle.library)
		_restored_bundle = null
	if object_source_manager != null:
		object_source_manager.bind_library(drawing_composition.library)
	_refresh_asset_browser()
	canvas.drawing_composition = drawing_composition
	var attached: DrawingResult = drawing_composition.attach_campaign(campaign)
	if not attached.ok:
		_message(attached.message)
	layer_panel.set_drawing_registry(drawing_composition.registry, drawing_composition.library)
	if browser != null and browser.map_preview != null:
		browser.map_preview.drawing_composition = drawing_composition


func _on_drawing_layer_selected(map_id: String, floor_id: String,
		level: int, layer_id: String) -> void:
	if canvas.map == null or canvas.map.id != map_id or canvas.floor.id != floor_id:
		return
	var result: DrawingResult = drawing_composition.registry.document_at(map_id, floor_id, level)
	if result.ok and result.value != null and result.value.has_node(layer_id):
		drawing_composition.active_layer_by_detail[drawing_composition._detail_key(map_id, floor_id, level)] = layer_id
		canvas.set_presented_detail_level(level)
		_refresh_layers()


func _on_object_instance_selected(id: String) -> void:
	if drawing_composition == null:
		return
	var info: Dictionary = drawing_composition.library.instance_info(id)
	_message("Object %s selected — Alt+click a nested child to inspect; Alt+drag it to move. Open Object Editor to edit source pixels." % info.get("source_id", ""))


## Re-resolve the Alt+click against the active map, selected placement and
## current published graph. The canvas does not own graph/editor state.
func _on_object_child_hit_requested(instance_id: String, world_point: Vector2) -> DrawingResult:
	if drawing_composition == null or drawing_composition.library == null or \
			canvas.map == null or canvas.floor == null or not world_point.is_finite() or \
			drawing_composition.selected_instance_id != instance_id:
		return DrawingResult.failure("CHILD", "Nested selection no longer matches the active map")
	var library: AtlasObjectLibrary = drawing_composition.library
	if not library._index_unchanged():
		return DrawingResult.failure("STALE_CHILDREN", "Published Object registry changed; reload before selecting")
	var instance: Dictionary = library.instance_info(instance_id)
	if instance.is_empty() or not bool(instance.get("visible", false)) or \
			instance.get("status") != "linked" or \
			instance.get("map_id") != canvas.map.id or \
			instance.get("floor_id") != canvas.floor.id or \
			instance.get("detail_id") != "D%d" % canvas.presented_detail_level:
		return DrawingResult.failure("CHILD", "Nested selection is no longer visible here")
	var hit: DrawingResult = library.hit_test_path(instance_id, world_point)
	if not hit.ok:
		return hit
	if not hit.value is Dictionary:
		return DrawingResult.failure("CHILD", "No published Object artwork at that point")
	var path: PackedStringArray = hit.value.get("path", PackedStringArray())
	if path.is_empty():
		return DrawingResult.failure("CHILD", "Alt+click a nested child; normal click selects the parent")
	var parent_id: String = String(instance["source_id"])
	var selected_child: String = ""
	for depth: int in range(path.size()):
		selected_child = path[depth]
		var found: Dictionary = {}
		for row: Dictionary in library.children_for_asset(parent_id):
			if row["id"] == selected_child:
				found = row
				break
		if found.is_empty() or not bool(found.get("visible", false)):
			return DrawingResult.failure("STALE_CHILDREN", "Nested child changed before selection")
		if depth < path.size() - 1:
			if found["status"] != "linked":
				return DrawingResult.failure("STALE_CHILDREN", "Nested ancestor source is unavailable")
			parent_id = String(found["source_id"])
	# The source manager is the single owner of the nested inspector.
	_ensure_object_source_manager()
	if object_source_manager.library != library:
		object_source_manager.bind_library(library)
	var focused: DrawingResult = object_source_manager.focus_child_from_canvas(parent_id, selected_child)
	if not focused.ok:
		_message(focused.message)
	return focused


## Commit a nested-child canvas drag only if the press-time registry, map and
## placement are unchanged. Convert the world-space displacement into the
## immediate owning parent's coordinates, including all ancestor transforms.
## The existing inspector owns the single history entry and stale-child gate.
func _on_object_child_drag_requested(context: Dictionary, released_at: Vector2) -> DrawingResult:
	if drawing_composition == null or drawing_composition.library == null or \
			canvas.map == null or canvas.floor == null or not released_at.is_finite():
		return DrawingResult.failure("CHILD_DRAG", "The canvas drag is no longer valid")
	var library: AtlasObjectLibrary = drawing_composition.library
	var instance_id: String = String(context.get("instance_id", ""))
	var start: Variant = context.get("start")
	var path: Variant = context.get("path")
	if not start is Vector2 or not (start as Vector2).is_finite() or \
			not path is PackedStringArray or (path as PackedStringArray).is_empty() or \
			context.get("map_id") != canvas.map.id or \
			context.get("floor_id") != canvas.floor.id or \
			context.get("detail") != canvas.presented_detail_level or \
			drawing_composition.selected_instance_id != instance_id or \
			not library._index_unchanged() or context.get("registry_hash") != library._index_hash:
		return DrawingResult.failure("STALE_CHILDREN", "Map or Object source changed during drag")
	var instance: Dictionary = library.instance_info(instance_id)
	if instance.is_empty() or instance != context.get("instance") or \
			instance.get("status") != "linked" or not bool(instance.get("visible", false)):
		return DrawingResult.failure("STALE_INSTANCE", "The selected Object placement changed")
	var hit: DrawingResult = library.hit_test_path(instance_id, start)
	if not hit.ok or not hit.value is Dictionary or \
			(hit.value as Dictionary).get("path") != path:
		return DrawingResult.failure("STALE_CHILDREN", "The original nested hit changed")
	var root: Array = instance["transform"]
	var parent_world: Transform2D = Transform2D(Vector2(float(root[0]), float(root[1])),
		Vector2(float(root[2]), float(root[3])), Vector2(float(root[4]), float(root[5])))
	var parent_id: String = String(instance["source_id"])
	var selected_child: Dictionary = {}
	for depth: int in range((path as PackedStringArray).size()):
		selected_child = {}
		for row: Dictionary in library.children_for_asset(parent_id):
			if row["id"] == path[depth]:
				selected_child = row
				break
		if selected_child.is_empty() or not bool(selected_child.get("visible", false)):
			return DrawingResult.failure("STALE_CHILDREN", "Nested ancestor changed")
		if depth < (path as PackedStringArray).size() - 1:
			if selected_child.get("status") != "linked":
				return DrawingResult.failure("STALE_CHILDREN", "Nested ancestor is unavailable")
			parent_world = parent_world * AtlasObjectChildEditSession._transform(selected_child)
			parent_id = String(selected_child["source_id"])
	var delta: Vector2 = parent_world.affine_inverse().basis_xform(released_at - (start as Vector2))
	if not delta.is_finite() or absf(delta.x) > 1000000000.0 or absf(delta.y) > 1000000000.0:
		return DrawingResult.failure("COORD_RANGE", "Nested transform exceeds safe coordinates")
	if delta.length_squared() < 0.000001:
		return DrawingResult.success(false)
	# Do not open an inspector for an invalid move. Focus only after every
	# optimistic snapshot and coordinate check above has succeeded.
	var focused: DrawingResult = _on_object_child_hit_requested(instance_id, start)
	if not focused.ok:
		return focused
	var session: AtlasObjectChildEditSession = object_source_manager.child_inspector.session
	if session.parent_source_id != parent_id or \
			session.selected_child_id != path[(path as PackedStringArray).size() - 1]:
		return DrawingResult.failure("CHILD", "Nested inspector focus changed")
	var moved: Transform2D = AtlasObjectChildEditSession._transform(selected_child)
	moved.origin += delta
	var committed: DrawingResult = session.set_selected_transform(moved)
	if committed.ok:
		object_source_manager.child_inspector.refresh()
	return committed


func open_selected_object_editor() -> DrawingResult:
	if drawing_composition == null or drawing_composition.selected_instance_id.is_empty():
		return DrawingResult.failure("SELECTION", "Select a linked Object instance first")
	if object_editor_window == null:
		object_editor_window = AtlasObjectEditorWindow.new()
		add_child(object_editor_window)
		object_editor_window.configure(drawing_composition.library, edits,
			Callable(self, "_capture_instance_history_context"))
	return object_editor_window.open_instance(drawing_composition.selected_instance_id)


## Atlas owns linked placements. The shared Drawing browser never assumes a
## campaign context, while this explicit Atlas manager binds to the active one.
func _ensure_object_source_manager() -> void:
	if object_source_manager != null:
		return
	object_source_manager = AtlasObjectSourceManager.new()
	add_child(object_source_manager)
	object_source_manager.open_source_requested.connect(_open_object_source)
	object_source_manager.place_source_requested.connect(_place_object_source)
	object_source_manager.registry_mutated.connect(func(summary: String) -> void:
		drawing_composition.invalidate()
		_refresh_asset_browser()
		_message(summary))


func _open_object_source_manager() -> void:
	if drawing_composition == null or drawing_composition.library == null:
		_message("Atlas Object registry is unavailable")
		return
	_ensure_object_source_manager()
	if object_source_manager.library != drawing_composition.library:
		object_source_manager.bind_library(drawing_composition.library)
	object_source_manager.popup_centered()


func _open_object_source(source_id: String) -> void:
	if drawing_composition == null or not drawing_composition.library.asset_exists(source_id):
		_message("Object source changed; refresh the source manager")
		return
	if object_editor_window == null:
		object_editor_window = AtlasObjectEditorWindow.new()
		add_child(object_editor_window)
		object_editor_window.configure(drawing_composition.library, edits,
			Callable(self, "_capture_instance_history_context"))
	var opened: DrawingResult = object_editor_window.open_source(source_id)
	if not opened.ok:
		_message(opened.message)


func _place_object_source(source_id: String) -> void:
	if drawing_composition == null or canvas.map == null or canvas.floor == null:
		_message("Choose a map and floor before placing an Object Asset")
		return
	var center: Vector2 = canvas.local_to_document(canvas.size * 0.5)
	if not center.is_finite():
		_message("Current view cannot be used for placement")
		return
	var placed: DrawingResult = drawing_composition.place_asset(source_id,
		canvas.map.id, canvas.floor.id, canvas.presented_detail_level,
		Transform2D.IDENTITY.translated(center))
	if not placed.ok:
		_message(placed.message)
		return
	drawing_composition.selected_instance_id = String(placed.value)
	_message("Placed Object source %s in the current map" % source_id)


## One shared portable browser view, bound to the active Atlas registry.
## Its scanned file listing is never authoritative for a linked placement.
func _toggle_published_asset_browser() -> void:
	if asset_browser_panel == null:
		return
	asset_browser_panel.visible = not asset_browser_panel.visible
	if asset_browser_panel.visible:
		_refresh_asset_browser()
	asset_browser_toggle.text = "Hide Object Browser ▴" if asset_browser_panel.visible else \
		"Browse published Object sources ▾"
	if asset_browser_panel.visible and asset_browser_panel.search != null:
		asset_browser_panel.search.grab_focus()


func _asset_browser_query_changed(_query: String) -> void:
	_asset_browser_page = 0
	_refresh_asset_browser()


func _asset_browser_page_requested(offset: int) -> void:
	_asset_browser_page = maxi(0, _asset_browser_page + offset)
	_refresh_asset_browser()


func _refresh_asset_browser() -> void:
	if asset_browser_panel == null or drawing_composition == null or \
			drawing_composition.library == null or not asset_browser_panel.visible:
		return
	var library: AtlasObjectLibrary = drawing_composition.library
	var catalog: Array[Dictionary] = []
	var warnings: Array[String] = []
	if not library._index_unchanged():
		asset_browser_panel.set_published_entries(library.root_path, catalog, warnings)
		return # Unverified registry state is never presented as drop-authorized.
	# Search and sort *registry metadata* before opening any source documents.
	# This keeps the entire campaign searchable even beyond the old 512-source
	# cutoff, while bounding the costly hash/decode work to one visible page.
	var metadata: Array[Dictionary] = []
	for source_id: String in library.asset_ids():
		var item: Dictionary = library.asset_info(source_id)
		metadata.append({"id": source_id, "name": String(item["name"])})
	var selected: Dictionary = ASSET_BROWSER_PAGES_SCRIPT.select_page(
		metadata, asset_browser_panel.search.text, _asset_browser_page)
	_asset_browser_page = int(selected["page"])
	for summary: Dictionary in selected["records"]:
		var source_id: String = String(summary["id"])
		var item: Dictionary = library.asset_info(source_id)
		if not library.asset_exists(source_id):
			warnings.append("Skipped unavailable published source: " + source_id)
			continue
		var path: String = library._absolute(String(item["path"]))
		var embedded: DrawingResult = DrawingObjectEditorFile.inspect_metadata(path, item["sha256"])
		if not embedded.ok:
			warnings.append("Skipped unreadable published source: " + source_id)
			continue
		var data: Dictionary = embedded.value
		var count: int = int(library.source_usage(source_id)["total"])
		catalog.append({"id": source_id, "name": item["name"],
			"revision": item["revision"], "path": path, "sha256": item["sha256"],
			"bounds": data["bounds"], "embedded_id": data["source_id"],
			"embedded_revision": data["source_revision"],
			"usage": "unused" if count == 0 else "%d in use" % count})
	asset_browser_panel.set_published_entries(library.root_path, catalog, warnings,
		_asset_browser_page, int(selected["pages"]), int(selected["total"]))


func _valid_browser_source(token: Dictionary) -> bool:
	if asset_browser_panel == null or asset_browser_panel.index == null or \
			drawing_composition == null or drawing_composition.library == null:
		return false
	var library: AtlasObjectLibrary = drawing_composition.library
	var source_id: String = String(token.get("id", ""))
	var published: Dictionary = library.asset_info(source_id)
	if published.is_empty() or not library._index_unchanged() or \
			asset_browser_panel.index.root_path != library.root_path:
		return false
	if String(token.get("kind", "")) != "drawing-object-source-v1" or \
			int(token.get("revision", -1)) != int(published.get("revision", -2)) or \
			String(token.get("sha256", "")) != String(published.get("sha256", "")) or \
			String(token.get("path", "")) != library._absolute(String(published.get("path", ""))):
		return false
	if not asset_browser_panel.index.safe_to_open(token) or not library.asset_exists(source_id):
		return false
	var on_disk: DrawingResult = DrawingObjectEditorFile.open(String(token["path"]), String(token["sha256"]))
	return on_disk.ok and String(on_disk.value["source_id"]) == String(token.get("embedded_id", "")) and \
		int(on_disk.value["source_revision"]) == int(token.get("embedded_revision", -1))


func _on_browser_open_source(_path: String) -> void:
	var source_id: String = asset_browser_panel.selected_asset_id()
	var selected: PackedInt32Array = asset_browser_panel.assets.get_selected_items()
	if selected.is_empty() or selected[0] >= asset_browser_panel._visible_entries.size():
		return
	var token: Dictionary = asset_browser_panel._drag_entry_for_row(selected[0])
	if _valid_browser_source(token):
		_open_object_source(source_id)
	else:
		_message("Object source changed or is not published here; refresh before editing")


func _on_browser_place_source(token: Dictionary) -> void:
	_on_browser_source_drop(token, canvas.size * 0.5)


func _on_browser_source_drop(token: Dictionary, local_position: Vector2) -> void:
	if canvas.map == null or canvas.floor == null or canvas.is_editing() or \
			not local_position.is_finite() or \
			not Rect2(Vector2.ZERO, canvas.size).has_point(local_position) or \
			not _valid_browser_source(token):
		_message("Object drop rejected: refresh the published source or finish the current edit")
		return
	var world: Vector2 = canvas.local_to_document(local_position)
	if not world.is_finite():
		_message("Object drop rejected: invalid map coordinate")
		return
	var source_id: String = String(token["id"])
	var placed: DrawingResult = drawing_composition.place_asset(source_id,
		canvas.map.id, canvas.floor.id, canvas.presented_detail_level,
		Transform2D.IDENTITY.translated(world))
	if not placed.ok:
		_message(placed.message)
		return
	drawing_composition.selected_instance_id = String(placed.value)
	_message("Placed linked Object %s at the drop position" % source_id)


func _capture_instance_history_context() -> DrawingHistoryContext:
	var context: DrawingHistoryContext = _capture_history_context()
	if drawing_composition != null:
		context.selected_instance_id = drawing_composition.selected_instance_id
		var info: Dictionary = drawing_composition.library.instance_info(context.selected_instance_id)
		context.asset_id = String(info.get("source_id", ""))
		context.detail_group_id = "D%d" % canvas.presented_detail_level
	return context


func _mount_sidebar_views() -> void:
	var maps_view: Control = sidebar.get_view_content(&"Maps")
	maps_view.get_node("Heading").text = "Campaign maps"
	maps_view.get_node("Description").text = "Double-click a map to open it."
	browser = BROWSER_SCENE.instantiate() as AtlasCampaignBrowser
	maps_view.add_child(browser)
	var search_view: Control = sidebar.get_view_content(&"Search")
	search_view.get_node("Description").text = "Name, floor, kind or #tag. Double-click to open."
	overview_panel = OVERVIEW_PANEL_SCENE.instantiate() as AtlasOverviewPanel
	search_view.add_child(overview_panel)
	browser.bind_context(sidebar, overview_panel, canvas, navigator.views)
	browser.map_requested.connect(open_map)
	browser.source_focus_requested.connect(_focus_overview_source)
	browser.metadata_requested.connect(update_map_metadata)
	var layers_view: Control = sidebar.get_view_content(&"Layers")
	layers_view.get_node("Heading").hide()
	layers_view.get_node("Description").hide()
	layer_panel = LAYER_PANEL_SCENE.instantiate() as AtlasLayerPanel
	var objects_button: Button = Button.new()
	objects_button.name = "ObjectAssetManagerButton"
	objects_button.text = "Object Assets and missing links…"
	objects_button.tooltip_text = "Published sources, source-delete choices and explicit NULL-instance repair (Ctrl+Shift+B)"
	layers_view.add_child(objects_button)
	objects_button.pressed.connect(_open_object_source_manager)
	asset_browser_toggle = Button.new()
	asset_browser_toggle.name = "BrowsePublishedObjectsButton"
	asset_browser_toggle.text = "Browse published Object sources ▾"
	asset_browser_toggle.tooltip_text = "Browse thumbnails and drag a source onto the map, or place by keyboard"
	asset_browser_toggle.pressed.connect(_toggle_published_asset_browser)
	layers_view.add_child(asset_browser_toggle)
	asset_browser_panel = ASSET_BROWSER_SCRIPT.new() as DrawingAssetBrowserPanel
	asset_browser_panel.atlas_host_mode = true
	asset_browser_panel.name = "PublishedAssetBrowser"
	asset_browser_panel.custom_minimum_size.y = 290
	asset_browser_panel.visible = false
	asset_browser_panel.open_requested.connect(_on_browser_open_source)
	asset_browser_panel.place_requested.connect(_on_browser_place_source)
	asset_browser_panel.refresh_requested.connect(_refresh_asset_browser)
	asset_browser_panel.query_changed.connect(_asset_browser_query_changed)
	asset_browser_panel.page_requested.connect(_asset_browser_page_requested)
	layers_view.add_child(asset_browser_panel)
	layers_view.add_child(layer_panel)
	layer_panel.layer_selected.connect(select_layer)
	layer_panel.object_selected.connect(_select_hierarchy_object)
	layer_panel.link_action_requested.connect(_on_hierarchy_link_action)
	layer_panel.link_action_rejected.connect(func() -> void:
		_message("Map link changed. Select its refreshed hierarchy row before continuing."))
	layer_panel.layers_changed.connect(apply_layers)
	layer_panel.presented_detail_selected.connect(_on_presented_detail_selected)
	layer_panel.automatic_detail_toggled.connect(_on_automatic_detail_toggled)
	layer_panel.show_editing_detail_requested.connect(_show_editing_detail)
	layer_panel.import_requested.connect(raster_importer.request_import)
	tool_palette = TOOL_PALETTE_SCENE.instantiate() as AtlasToolPalette
	sidebar.get_view_content(&"Tools").add_child(tool_palette)
	tool_palette.tool_selected.connect(_on_tool_changed)


func _connect_workspace() -> void:
	artwork.message.connect(_message)
	artwork.layers_changed.connect(_refresh_layers)
	artwork.tool_requested.connect(_choose_tool)
	navigator.message.connect(_message)
	navigator.view_changed.connect(_on_view_changed)
	navigator.candidates_requested.connect(_show_link_choices)
	linked_maps.message.connect(_message)
	linked_maps.changed.connect(_refresh_after_history)
	link_chooser.id_pressed.connect(_choose_link)
	board_dialog.theme = sidebar.theme
	board_dialog.board_requested.connect(_on_board_requested)
	raster_importer.image_ready.connect(artwork.import_prop)
	raster_importer.failed.connect(_message)
	canvas.stroke_requested.connect(artwork.stroke)
	canvas.line_rejected.connect(_message)
	canvas.polygon_rejected.connect(_message)
	canvas.wall_rejected.connect(_message)
	canvas.path_edit_requested.connect(artwork.edit_path)
	canvas.token_edit_requested.connect(_edit_token)
	canvas.token_rejected.connect(_message)
	canvas.fog_edit_requested.connect(_edit_fog)
	canvas.text_requested.connect(_open_text_editor)
	canvas.transform_requested.connect(artwork.transform_selection)
	canvas.fill_requested.connect(artwork.commit_preview_fill)
	canvas.fill_preview_requested.connect(artwork.preview_fill)
	canvas.fill_cancel_requested.connect(artwork.cancel_preview_fill)
	canvas.selection_requested.connect(_on_select)
	canvas.selection_changed.connect(_on_selection_changed)
	canvas.wheel_step.connect(navigator.wheel_step)
	canvas.enter_requested.connect(navigator.enter_link)
	canvas.link_candidates_requested.connect(navigator.choose_links)
	canvas.magnify_requested.connect(navigator.magnify)
	canvas.link_move_requested.connect(linked_maps.move)
	canvas.zoom_interrupted.connect(navigator.zoom_gate.reset)
	canvas.pointer_moved.connect(navigator.pointer_moved)
	canvas.interaction_started.connect(navigator.zoom_gate.reset)
	canvas.mouse_exited.connect(navigator.zoom_gate.reset)
	canvas.interaction_started.connect(artwork.refresh_scope)
	canvas.interaction_finished.connect(_queue_lod_refresh)
	canvas.view_region_changed.connect(_queue_lod_refresh)
	edits.context_provider = Callable(self, "_capture_history_context")
	edits.context_restorer = Callable(self, "_restore_history_context")
	edits.restoration_warning.connect(_message)
	edits.changed.connect(_rebuild_lod)
	inspector.token_name_input.text_changed.connect(func(value: String) -> void: canvas.token_label = value)
	inspector.token_radius_spinner.value_changed.connect(func(value: float) -> void: canvas.token_radius = value)
	inspector.floor_selected.connect(switch_floor)
	inspector.floor_created.connect(create_floor)
	inspector.floor_renamed.connect(rename_floor)
	inspector.floor_moved.connect(move_floor)
	inspector.floor_default_requested.connect(make_floor_default)
	inspector.floor_removed.connect(remove_floor)
	grid_controls.settings_changed.connect(apply_grid)
	grid_settings_button.pressed.connect(open_grid_settings)
	inspector.scope_toggled.connect(_on_scope_toggled)
	inspector.wall_restyle_requested.connect(canvas.restyle_selected_wall)
	inspector.token_restyle_requested.connect(_restyle_selected_token)
	inspector.polygon_fill_toggled.connect(func(enabled: bool) -> void:
		canvas.polygon_solid_fill = enabled
		if canvas.tool == AtlasCanvas.Tool.POLYGON and canvas.is_editing():
			canvas._update_polygon_preview(canvas._brush_cursor_local))
	inspector.grid_snapping_toggled.connect(func(enabled: bool) -> void:
		canvas.snap_to_grid = enabled)
	inspector.selection_transform_requested.connect(_transform_from_inspector)
	inspector.brush_color_changed.connect(func(color: Color) -> void: canvas.brush_color = color)
	inspector.brush_width_changed.connect(func(width: float) -> void: canvas.brush_width = width)
	inspector.fill_tolerance_changed.connect(func(value: float) -> void: canvas.fill_tolerance = value)
	inspector.fill_global_changed.connect(func(enabled: bool) -> void: canvas.fill_global = enabled)
	inspector.preview_changed.connect(func(index: int) -> void:
		canvas.preview = index as AtlasCanvas.Preview
		map_references.refresh()
		canvas.queue_redraw())
	inspector.reference_toggled.connect(func(enabled: bool) -> void:
		canvas.show_reference = enabled
		map_references.refresh()
		canvas.queue_redraw())
	inspector.reference_opacity_changed.connect(func(value: float) -> void:
		canvas.reference_opacity = value
		canvas.queue_redraw())
	inspector.automatic_navigation_toggled.connect(func(enabled: bool) -> void:
		automatic_navigation = enabled
		zoom_gate.reset())
	inspector.linked_maps_requested.connect(linked_maps.open)
	inspector.back_requested.connect(_on_back)
	inspector.reference_source_changed.connect(map_references.select_source)
	inspector.reference_freeze_toggled.connect(map_references.set_frozen)
	inspector.sync_brush(canvas.brush_color, canvas.brush_width)


func _on_view_changed() -> void:
	projector_frame_button.set_pressed_no_signal(false)
	link_dialog.hide()
	link_chooser.hide()
	map_references.select_source(navigator.active_entrance_id)
	edits.active_map_id = canvas.map.id
	if drawing_composition != null:
		drawing_composition.registry.attach_campaign(campaign)
		canvas._refresh_composition_view()
	_rebuild_lod()
	_refresh_layers()
	_refresh_grid_controls()
	_choose_tool(canvas.tool)
	locked_to_cell = false
	lock_checkbox.button_pressed = false
	inspector.refresh_floors(canvas.map, canvas.floor)
	browser.refresh_metadata()
	_refresh_edit_state()
	browser.refresh(campaign)
	_refresh_reference_controls()


func _refresh_after_history() -> void:
	navigator.reconcile_floors()
	_rebuild_lod()
	_refresh_layers()
	inspector.refresh_floors(canvas.map, canvas.floor)
	browser.refresh_metadata()
	_refresh_grid_controls()
	browser.refresh(campaign)
	_refresh_edit_state()
	canvas.queue_redraw()
	linked_maps.refresh()
	_refresh_reference_controls()


func _refresh_layers(preferred_id: String = "") -> void:
	if not preferred_id.is_empty():
		canvas.active_layer_id = preferred_id
	if canvas.floor.layer_by_id(canvas.active_layer_id) == null:
		var raster: AtlasRasterLayer = canvas.floor.raster_layer()
		canvas.active_layer_id = raster.id if raster != null else ""
		if raster == null and not canvas.floor.layers.is_empty():
			canvas.active_layer_id = canvas.floor.layers[-1].id
	var target: AtlasLayer = canvas.floor.layer_by_id(canvas.active_layer_id)
	var required: String = AtlasArtworkEditor.tool_layer_kind(canvas.tool)
	if not required.is_empty() and target != null 			and not AtlasArtworkEditor._eligible_target(target, required, target.detail_level):
		canvas.choose_tool(AtlasCanvas.Tool.TOKEN if target is AtlasTokenLayer else
			AtlasCanvas.Tool.ART_SELECT if target is AtlasObjectsLayer else AtlasCanvas.Tool.PEN)
	if tool_palette != null:
		tool_palette.sync_tool(canvas.tool)
	layer_panel.set_floor(canvas.floor, canvas.active_layer_id, canvas.presented_detail_level, automatic_artwork_lod)
	if drawing_composition != null:
		layer_panel.set_drawing_registry(drawing_composition.registry, drawing_composition.library)
	layer_panel.set_navigation_context(campaign, canvas.map)
	layer_panel.sync_object_selection(canvas.selection)
	# Fill requires raster pixels; the grid remains independent of artwork.
	inspector.refresh_tool(canvas.tool, canvas.map.grid.kind != AtlasGrid.Kind.GRIDLESS)


func _on_presented_detail_selected(level: int) -> void:
	automatic_artwork_lod = false
	if canvas.set_presented_detail_level(level):
		_refresh_layers()
		if not canvas.editing_target_is_presented():
			var target: AtlasLayer = canvas.floor.layer_by_id(canvas.active_layer_id)
			_message("Viewing detail D%d; editing target stays %s. Select its level before editing." % [
				level, "%s (D%d)" % [target.display_name, target.detail_level] if target != null else "none"])
	else:
		_refresh_layers()


func _on_automatic_detail_toggled(enabled: bool) -> void:
	automatic_artwork_lod = enabled
	if enabled:
		_queue_lod_refresh()
	_refresh_layers()


func _show_editing_detail() -> void:
	var target: AtlasLayer = canvas.floor.layer_by_id(canvas.active_layer_id)
	if target != null:
		_on_presented_detail_selected(target.detail_level)


func _rebuild_lod() -> void:
	if canvas.map == null or canvas.floor == null:
		return
	artwork_lod.rebuild(canvas.map, canvas.floor)
	_queue_lod_refresh()


func _queue_lod_refresh() -> void:
	if not automatic_artwork_lod or _lod_refresh_queued or canvas == null:
		return
	_lod_refresh_queued = true
	call_deferred("_refresh_automatic_detail")


func _refresh_automatic_detail() -> void:
	_lod_refresh_queued = false
	if not automatic_artwork_lod or canvas.map == null or canvas.floor == null:
		return
	if canvas.is_editing():
		return # interaction_finished schedules the deferred evaluation.
	var next: int = artwork_lod.choose(canvas.map, canvas.camera_center, canvas.camera_zoom,
		canvas.size, canvas.presented_detail_level)
	if next != canvas.presented_detail_level and canvas.set_presented_detail_level(next):
		_refresh_layers()


func open_grid_settings() -> void:
	# The form is merely a view of the current board, never a pending second copy.
	if canvas.map == null:
		return
	_refresh_grid_controls()
	grid_settings_popup.open_from(grid_settings_button)


func _refresh_grid_controls() -> void:
	if not grid_controls.get_grid().same_geometry(canvas.map.grid):
		canvas.has_selected_cell = false
		locked_to_cell = false
		lock_checkbox.set_pressed_no_signal(false)
		canvas.clear_selection()
	grid_controls.set_grid(canvas.map.grid)
	lock_checkbox.disabled = canvas.map.grid.kind == AtlasGrid.Kind.GRIDLESS
	inspector.refresh_tool(canvas.tool, canvas.map.grid.kind != AtlasGrid.Kind.GRIDLESS)
	artwork.refresh_scope()


func _refresh_edit_state() -> void:
	if canvas.map != null and campaign != null:
		title_label.text = "%s%s — %s (%s)" % [
			"* " if edits.is_dirty() else "", campaign.display_name,
			canvas.map.display_name + " / " + canvas.floor.display_name, canvas.map.kind]


func _on_documents_changed() -> void:
	if campaign == null or canvas.map == null or canvas.floor == null:
		return
	if campaign.get_map(canvas.map.id) == canvas.map and canvas.map.floor_by_id(canvas.floor.id) != null:
		browser.refresh(campaign)
		linked_maps.refresh()
		if drawing_composition != null:
			drawing_composition.registry.attach_campaign(campaign)
			canvas._refresh_composition_view()
		layer_panel.set_navigation_context(campaign, canvas.map)
		canvas._overlay.queue_redraw()


func _message(value: String) -> void:
	status_label.text = value


func _clone_floors() -> Array[AtlasFloor]:
	var result: Array[AtlasFloor] = []
	for floor: AtlasFloor in canvas.map.floors:
		var copy: AtlasFloor = AtlasFloor.new()
		copy.id = floor.id
		copy.display_name = floor.display_name
		copy.layers = AtlasLayerCodec.clone_all(floor.layers)
		copy.fog_enabled = floor.fog_enabled
		copy.fog_regions = AtlasFloor.clone_fog(floor.fog_regions)
		result.append(copy)
	return result


func _apply_floors(after: Array[AtlasFloor], default_id: String) -> bool:
	canvas.cancel_edit()
	var command: AtlasFloorEdit = AtlasFloorEdit.new(canvas.map.id, canvas.map.floors, after,
		canvas.map.default_floor_id, default_id)
	if not edits.execute(command):
		_message("Floor edit rejected: invalid/stale data or protected/referenced floor.")
		return false
	_refresh_after_history()
	return true


func create_floor(name: String) -> bool:
	if name.strip_edges().is_empty():
		_message("Choose a floor name.")
		return false
	var floor: AtlasFloor = AtlasFloor.new()
	floor.id = "floor-" + Crypto.new().generate_random_bytes(16).hex_encode()
	floor.display_name = name.strip_edges()
	var after: Array[AtlasFloor] = _clone_floors()
	after.append(floor)
	if not _apply_floors(after, canvas.map.default_floor_id):
		return false
	return switch_floor(floor.id)


func rename_floor(name: String) -> bool:
	if name.strip_edges().is_empty():
		_message("Choose a floor name.")
		return false
	var after: Array[AtlasFloor] = _clone_floors()
	after[canvas.map.floors.find(canvas.floor)].display_name = name.strip_edges()
	return _apply_floors(after, canvas.map.default_floor_id)


func move_floor(direction: int) -> bool:
	var index: int = canvas.map.floors.find(canvas.floor)
	var target: int = index + direction
	if target < 0 or target >= canvas.map.floors.size():
		return false
	var after: Array[AtlasFloor] = _clone_floors()
	var floor: AtlasFloor = after[index]
	after.remove_at(index)
	after.insert(target, floor)
	return _apply_floors(after, canvas.map.default_floor_id)


func make_floor_default() -> bool:
	return _apply_floors(_clone_floors(), canvas.floor.id)


func remove_floor() -> bool:
	if canvas.map.floors.size() <= 1:
		return false
	var after: Array[AtlasFloor] = _clone_floors()
	after.remove_at(canvas.map.floors.find(canvas.floor))
	var default_id: String = canvas.map.default_floor_id
	if default_id == canvas.floor.id:
		default_id = after[0].id
	return _apply_floors(after, default_id)


func apply_grid(candidate: AtlasGrid) -> void:
	canvas.cancel_edit()
	var command: AtlasGridEdit = AtlasGridEdit.new(canvas.map.id, canvas.map.grid, candidate)
	if edits.execute(command):
		zoom_gate.reset()
		_message("Grid settings changed. Artwork coordinates are unchanged.")
	_refresh_grid_controls()
	canvas.queue_redraw()


func set_grid_visible(visible: bool) -> void:
	var candidate: AtlasGrid = canvas.map.grid.copy()
	candidate.visible = visible
	apply_grid(candidate)


func open_board_dialog() -> void:
	canvas.cancel_edit()
	board_dialog.open()


func _on_board_requested(board_name: String, grid: AtlasGrid) -> void:
	if create_board(board_name, grid):
		board_dialog.hide()
		canvas.grab_focus()


func create_board(board_name: String, grid: AtlasGrid) -> bool:
	var name: String = board_name.strip_edges()
	if name.is_empty() or not grid.is_valid():
		_message("Choose a board name and valid grid settings.")
		return false
	var id: String = "board-" + Crypto.new().generate_random_bytes(16).hex_encode()
	var document: AtlasMapDocument = AtlasMapDocument.new(id, name)
	document.kind = "BOARD"
	document.grid = grid.copy()
	var command: AtlasCreateMap = AtlasCreateMap.new(canvas.map.id, document)
	if not edits.execute(command):
		_message("Board creation failed; the campaign was not replaced.")
		return false
	navigator.push_history()
	_show_map(campaign.get_map(id))
	_choose_tool(AtlasCanvas.Tool.PEN)
	_message("Created an independent blank board. No artwork or links were copied.")
	return true


func update_map_metadata(name: String, tags: Array[String]) -> bool:
	var command: AtlasMapMetadataEdit = AtlasMapMetadataEdit.new(canvas.map.id, canvas.map.display_name,
		canvas.map.tags, name.strip_edges(), tags)
	if not edits.execute(command):
		_message("Board metadata was unchanged or invalid.")
		return false
	browser.refresh_metadata()
	browser.refresh(campaign)
	return true


func _dirty_object_drafts() -> bool:
	if object_editor_window == null or object_editor_window.workspace == null:
		return false
	for tab: Dictionary in object_editor_window.workspace.tabs:
		var session: DrawingObjectEditorSession = tab.get("object")
		if session != null and session.is_dirty():
			return true
	return false


func _dirty_drawing_documents() -> bool:
	if drawing_composition == null:
		return false
	for document: DrawingDocument in drawing_composition.registry._documents.values():
		if document.is_dirty():
			return true
	return false


func _request_drawing_discard(action: Callable) -> void:
	# Only one pending action: cancel/reopen cannot accumulate old callbacks.
	_pending_discard_action = action
	_discard_drawing_dialog.popup_centered()
	_message("Unsaved Drawing edits: confirm discarding them, or cancel to retain your work.")


func _confirm_drawing_discard() -> void:
	var action: Callable = _pending_discard_action
	_pending_discard_action = Callable()
	if action.is_valid():
		action.call()


func _on_sample(discard_unsaved: bool = false) -> void:
	if _dirty_object_drafts():
		_message("Unsaved Object Editor draft: save or close its tab before resetting the campaign.")
		return
	if not discard_unsaved and _dirty_drawing_documents():
		_request_drawing_discard(func() -> void: _on_sample(true))
		return
	var previous_root: String = drawing_composition.registry._loaded_root_digest if drawing_composition != null else ""
	campaign = AtlasCampaign.sample()
	_reset_view_helpers()
	if drawing_composition != null:
		drawing_composition.cancel_stroke()
		drawing_composition.registry = AtlasDrawingRegistry.new()
		# Resetting the document must not silently disable the root-concurrency lease.
		drawing_composition.registry._loaded_root_digest = previous_root
		var current_library: AtlasObjectLibrary = drawing_composition.library
		var blank_library: AtlasObjectLibrary = AtlasObjectLibrary.new(ProjectSettings.globalize_path(save_path))
		if current_library != null and current_library.campaign_path == blank_library.campaign_path:
			blank_library._index_hash = current_library._index_hash
		drawing_composition.set_library(blank_library)
		if object_source_manager != null:
			object_source_manager.bind_library(drawing_composition.library)
		_refresh_asset_browser()
		drawing_composition.active_layer_by_detail.clear()
		drawing_composition.selected_instance_id = ""
		drawing_composition.invalidate()
	edits.reset(campaign, false)
	_show_map(campaign.get_map(campaign.root_map_id))
	_message("Sample campaign reset (not saved).")


func _on_save() -> void:
	canvas.commit_edit()
	if drawing_composition == null:
		_message("Drawing workspace is unavailable; campaign not saved.")
		return
	var saved: DrawingResult = AtlasCampaignStore.save_portable(campaign,
		drawing_composition.registry, drawing_composition.library, save_path, store_io)
	if not saved.ok:
		_message("Campaign save failed: %s %s" % [saved.code, saved.message])
		return
	edits.mark_saved()
	_message("Saved generation %s (campaign, sparse Drawings and Object Assets)." % saved.value["generation"])


## Copy only an existing, fully saved generation. An independent project copy is
## not a nested single-source Save As; no source binding or live draft changes.
func _build_campaign_copy_dialog() -> void:
	_campaign_copy_dialog = ConfirmationDialog.new()
	_campaign_copy_dialog.title = "Copy saved campaign"
	_campaign_copy_dialog.get_ok_button().text = "Copy"
	add_child(_campaign_copy_dialog)
	_campaign_copy_dialog.confirmed.connect(_confirm_campaign_copy)
	var fields: GridContainer = GridContainer.new()
	fields.columns = 2
	_campaign_copy_dialog.add_child(fields)
	var note: Label = Label.new()
	note.text = "Saved data only; original stays open"
	fields.add_child(note)
	fields.add_child(Control.new())
	var parent_label: Label = Label.new()
	parent_label.text = "Destination parent"
	fields.add_child(parent_label)
	var row: HBoxContainer = HBoxContainer.new()
	fields.add_child(row)
	_campaign_copy_parent = LineEdit.new()
	_campaign_copy_parent.custom_minimum_size.x = 150.0
	_campaign_copy_parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_campaign_copy_parent.tooltip_text = "Existing directory that will contain the new project folder"
	row.add_child(_campaign_copy_parent)
	var browse: Button = Button.new()
	browse.text = "Browse…"
	row.add_child(browse)
	browse.pressed.connect(_browse_campaign_copy_parent)
	var folder_label: Label = Label.new()
	folder_label.text = "New folder"
	fields.add_child(folder_label)
	_campaign_copy_folder = LineEdit.new()
	_campaign_copy_folder.tooltip_text = "A new folder name; an existing project is never overwritten"
	fields.add_child(_campaign_copy_folder)
	var filename_label: Label = Label.new()
	filename_label.text = "Campaign filename"
	fields.add_child(filename_label)
	_campaign_copy_filename = LineEdit.new()
	_campaign_copy_filename.tooltip_text = "Portable campaign filename ending in .scn"
	fields.add_child(_campaign_copy_filename)
	_campaign_copy_parent_picker = FileDialog.new()
	_campaign_copy_parent_picker.title = "Choose destination parent directory"
	_campaign_copy_parent_picker.access = FileDialog.ACCESS_FILESYSTEM
	_campaign_copy_parent_picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_campaign_copy_parent_picker.use_native_dialog = false
	add_child(_campaign_copy_parent_picker)
	_campaign_copy_parent_picker.dir_selected.connect(_on_campaign_copy_parent_selected)


func _campaign_copy_is_saved() -> bool:
	return drawing_composition != null and campaign != null and not edits.is_dirty() \
		and not _dirty_drawing_documents() and not _dirty_object_drafts() \
		and not canvas.is_editing()


func _request_campaign_copy() -> void:
	if not _campaign_copy_is_saved():
		_message("Save the campaign and all open Object Editor drafts before copying the saved project.")
		return
	var source: String = ProjectSettings.globalize_path(save_path)
	if not FileAccess.file_exists(AtlasCampaignBundle.root_path(source)):
		_message("Save the campaign before copying; no portable generation exists yet.")
		return
	_campaign_copy_parent.text = source.get_base_dir().get_base_dir()
	_campaign_copy_folder.text = source.get_base_dir().get_file() + "-copy"
	_campaign_copy_filename.text = source.get_file()
	_campaign_copy_dialog.popup_centered(Vector2i(mini(650, maxi(380, int(size.x) - 24)), 240))


func _browse_campaign_copy_parent() -> void:
	_campaign_copy_parent_picker.current_dir = _campaign_copy_parent.text
	_campaign_copy_parent_picker.popup_centered_ratio(0.65)


func _on_campaign_copy_parent_selected(path: String) -> void:
	_campaign_copy_parent.text = path


## Keep user-provided names single-component: copy_portable handles the final
## filesystem trust boundary, but the dialog must not assemble a traversing path.
func _campaign_copy_destination() -> DrawingResult:
	var parent: String = _campaign_copy_parent.text.strip_edges()
	var folder: String = _campaign_copy_folder.text.strip_edges()
	var filename: String = _campaign_copy_filename.text.strip_edges()
	if not parent.is_absolute_path() or parent != parent.simplify_path() or \
			folder.is_empty() or folder in [".", ".."] or \
			filename in [".", ".."] or not filename.ends_with(".scn") or \
			filename.length() <= 4 or \
			"/" in folder or "\\" in folder or ":" in folder or \
			"/" in filename or "\\" in filename or ":" in filename:
		return DrawingResult.failure("COPY_NAME", "Choose an existing absolute parent and single-component project folder and .scn filename")
	return DrawingResult.success(parent.path_join(folder).path_join(filename))


func _confirm_campaign_copy() -> void:
	# Recheck after the dialog was opened: edits may have occurred while it was up.
	if not _campaign_copy_is_saved():
		_message("Campaign changed while choosing a destination. Save all edits before copying.")
		return
	var destination: DrawingResult = _campaign_copy_destination()
	if not destination.ok:
		_message("Campaign copy refused: " + destination.message)
		return
	var copied: DrawingResult = AtlasCampaignStore.copy_portable(save_path, str(destination.value))
	if not copied.ok:
		_message("Campaign copy failed: %s %s" % [copied.code, copied.message])
		return
	_message("Copied saved campaign to %s (%d files). Original project remains open." % [
		str(destination.value), int(copied.value["files"])])


func _on_load(discard_unsaved: bool = false) -> void:
	if _dirty_object_drafts():
		_message("Unsaved Object Editor draft: save or close its tab before loading another campaign.")
		return
	if not discard_unsaved and _dirty_drawing_documents():
		_request_drawing_discard(func() -> void: _on_load(true))
		return
	var result: AtlasStoreResult = AtlasCampaignStore.load_portable_result(save_path, store_io)
	if result.campaign == null:
		_message(result.message)
		return
	campaign = result.campaign
	_reset_view_helpers()
	if drawing_composition != null:
		drawing_composition.cancel_stroke()
		drawing_composition.active_layer_by_detail.clear()
		drawing_composition.selected_instance_id = ""
		drawing_composition.invalidate()
	if object_editor_window != null:
		object_editor_window.queue_free()
		object_editor_window = null
	edits.reset(campaign, not result.recovered)
	_restored_bundle = result
	_bind_drawing_composition()
	_show_map(campaign.get_map(campaign.root_map_id))
	_message(result.message + " Save to repair the current checkpoint." if result.recovered else "Portable campaign generation loaded.")


func _reset_view_helpers() -> void:
	navigator.reset(campaign)
	browser.reset_previews()
	map_references.reset()
	link_dialog.hide()
	link_chooser.hide()


func _capture_history_context() -> DrawingHistoryContext:
	var context: DrawingHistoryContext = DrawingHistoryContext.new()
	if canvas.map == null or canvas.floor == null:
		return context
	context.map_id = canvas.map.id
	context.floor_group_id = canvas.floor.id
	context.detail_group_id = str(canvas.presented_detail_level)
	if not canvas.active_layer_id.is_empty():
		context.selected_layer_ids.append(canvas.active_layer_id)
	context.editor_mode = str(int(canvas.tool))
	return context


func _restore_history_context(context: DrawingHistoryContext,
		_regions: Array[DrawingDirtyRegion]) -> bool:
	# A missing stable map/floor never becomes a same-name replacement.
	var destination: AtlasMapDocument = campaign.get_map(context.map_id)
	if destination == null or destination.floor_by_id(context.floor_group_id) == null:
		if campaign.get_map(campaign.root_map_id) != null:
			_show_map(campaign.get_map(campaign.root_map_id), canvas.camera_center, canvas.camera_zoom)
		return false
	var same_view: bool = canvas.map != null and canvas.floor != null \
		and canvas.map.id == context.map_id and canvas.floor.id == context.floor_group_id
	var saved: AtlasViewState = navigator.views.resolve(campaign, context.map_id,
		context.floor_group_id, canvas.camera_center, canvas.camera_zoom)
	if saved == null or not navigator.show_map(destination,
		canvas.camera_center if same_view else saved.focus,
		canvas.camera_zoom, context.floor_group_id):
		return false
	var selection_valid: bool = true
	for layer_id: String in context.selected_layer_ids:
		if canvas.floor.layer_by_id(layer_id) == null:
			selection_valid = false
			break
	if selection_valid and not context.selected_layer_ids.is_empty():
		canvas.active_layer_id = context.selected_layer_ids[0]
	if context.detail_group_id.is_valid_int():
		canvas.set_presented_detail_level(int(context.detail_group_id))
	if context.editor_mode.is_valid_int():
		var chosen: int = int(context.editor_mode)
		if chosen >= 0 and chosen < AtlasCanvas.Tool.size():
			canvas.choose_tool(chosen as AtlasCanvas.Tool)
	if context.has_focus:
		canvas.camera_center = AtlasHistoryCamera.pan_if_hidden(canvas.camera_center,
			canvas.camera_zoom, canvas.size, context.focus_bounds)
	canvas.queue_redraw()
	return selection_valid and context.selected_instance_id.is_empty()


func _on_undo() -> void:
	canvas.cancel_edit()
	canvas.clear_selection()
	if edits.undo():
		if campaign.get_map(canvas.map.id) == null:
			_on_back()
			if campaign.get_map(canvas.map.id) == null:
				_show_map(campaign.get_map(campaign.root_map_id))
		_refresh_after_history()
		_message(edits.last_playback_warning if not edits.last_playback_warning.is_empty() \
			else "Undo applied to its original board.")
	elif edits.can_undo():
		_message("Undo blocked: the target changed outside this history.")


func _on_redo() -> void:
	canvas.cancel_edit()
	canvas.clear_selection()
	var command: AtlasEditCommand = edits.get_redo_command()
	if edits.redo():
		if command is AtlasCreateMap:
			navigator.push_history()
			_show_map(campaign.get_map(command.new_map_id))
		_refresh_after_history()
		_message(edits.last_playback_warning if not edits.last_playback_warning.is_empty() \
			else "Redo applied.")
	elif edits.can_redo():
		_message("Redo blocked: the target changed outside this history.")


func _refresh_reference_controls() -> void:
	inspector.refresh_references(campaign, canvas.map, canvas.floor,
		map_references.source_link_id, map_references.source_floor_id, map_references.frozen, not history.is_empty())


func _show_link_choices(links: Array[AtlasMapLink]) -> void:
	link_chooser.clear()
	_link_choices.clear()
	for link: AtlasMapLink in links:
		var target: AtlasMapDocument = campaign.get_map(link.target_map_id)
		if target != null:
			_link_choices.append(link.id)
			link_chooser.add_item("%d · %s / %s · arrival %s" % [_link_choices.size(), target.display_name,
				link.target_floor_id, link.target_focus], _link_choices.size() - 1)
			link_chooser.set_item_tooltip(_link_choices.size() - 1, "Entrance " + link.id)
	if not _link_choices.is_empty():
		link_chooser.popup_centered_clamped(Vector2i(360, 0), 0.9)


func _choose_link(index: int) -> void:
	if index >= 0 and index < _link_choices.size():
		navigator.enter_link(campaign.link_by_id(_link_choices[index]))


## Presentation setup only. The active output does not exist until T-040;
## these presets describe intended proportions, not pixels-per-grid-cell.
func _choose_projector_aspect(index: int) -> void:
	var sizes: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1600, 1200), Vector2i(1000, 1000)]
	if index >= 0 and index < sizes.size():
		canvas.configure_projector_output_size(sizes[index])


func _toggle_projector_frame(active: bool) -> void:
	canvas.set_projector_frame_active(active)
	projector_frame_button.set_pressed_no_signal(canvas.projector_frame_active)
	if active and canvas.projector_frame_active:
		_message("GM-only frame: drag inside to pan, yellow corner to resize; Esc cancels drag. No player image is published.")


func _choose_tool(tool: AtlasCanvas.Tool) -> void:
	_on_tool_changed(tool)


func _on_tool_changed(index: int) -> void:
	canvas.set_projector_frame_active(false)
	projector_frame_button.set_pressed_no_signal(false)
	artwork.choose_tool(index as AtlasCanvas.Tool)
	if tool_palette != null:
		tool_palette.sync_tool(index)
	inspector.refresh_tool(canvas.tool, canvas.map != null and canvas.map.grid.kind != AtlasGrid.Kind.GRIDLESS)
	canvas.token_label = inspector.token_name_input.text
	canvas.token_radius = inspector.token_radius_spinner.value
	if not locked_to_cell:
		lock_checkbox.set_pressed_no_signal(false)
	zoom_gate.reset()
	_on_selection_changed()


func _restyle_selected_token() -> void:
	if canvas.floor == null or canvas.tool != AtlasCanvas.Tool.TOKEN:
		return
	var layer: AtlasTokenLayer = canvas.floor.layer_by_id(canvas.active_layer_id) as AtlasTokenLayer
	if layer == null or not layer.is_editable() or not canvas.editing_target_is_presented():
		return
	var before: AtlasToken = layer.token_by_id(canvas.selected_token_id)
	if before == null:
		_message("Select a GM token before updating it.")
		return
	var after: AtlasToken = before.copy()
	after.label = inspector.token_name_input.text.strip_edges()
	after.radius = inspector.token_radius_spinner.value
	after.tint = inspector.brush_color_picker.color
	if after.is_valid():
		_edit_token(before.copy(), after)
	else:
		_message("Token label, size, or color is invalid.")


func _edit_token(before: AtlasToken, after: AtlasToken) -> void:
	if canvas.map == null or canvas.floor == null or not canvas.editing_target_is_presented():
		return
	# The history command addresses stable IDs; do not redirect a token change
	# from detached Canvas Resources into a same-ID registered replacement.
	if campaign == null or canvas.campaign != campaign \
			or campaign.get_map(canvas.map.id) != canvas.map \
			or canvas.map.floor_by_id(canvas.floor.id) != canvas.floor:
		_message("Token action rejected: source map or floor is no longer registered.")
		return
	var layer: AtlasTokenLayer = canvas.floor.layer_by_id(canvas.active_layer_id) as AtlasTokenLayer
	if layer == null or not layer.is_editable():
		return
	var next: Array[AtlasToken] = AtlasTokenLayer.clone_tokens(layer.tokens)
	if before == null:
		if after == null or layer.token_by_id(after.id) != null:
			return
		next.append(after.copy())
	else:
		var index: int = -1
		for i: int in range(layer.tokens.size()):
			if layer.tokens[i].id == before.id:
				index = i
				break
		if index < 0 or layer.tokens[index].to_dict() != before.to_dict():
			return
		if after == null:
			next.remove_at(index)
		else:
			if after.id != before.id:
				return
			next[index] = after.copy()
	var command: AtlasTokenEdit = AtlasTokenEdit.new(canvas.map.id, canvas.floor.id, layer.id,
		layer.tokens, next, artwork.scope())
	if not edits.execute(command):
		_message("Token action rejected: locked layer, changed target or stale draft.")
		return
	canvas.queue_redraw()
	_refresh_layers(layer.id)


## Fog is floor-owned GM state, not an editable raster/Objects layer.
## The command records original map/floor identities, scope and exact snapshots.
func _edit_fog(bounds: Rect2, reveal: bool) -> void:
	if canvas.map == null or canvas.floor == null:
		return
	var region: AtlasFogRegion = AtlasFogRegion.new(bounds, reveal)
	var command: AtlasFogEdit = AtlasFogEdit.new(canvas.map, canvas.floor, region, artwork.scope())
	if not edits.execute(command):
		_message("Fog edit rejected: invalid rectangle, edit mask or stale floor.")
		return
	canvas.queue_redraw()
	canvas._overlay.queue_redraw()
	_message("Fog %s on this floor (all detail levels). Undo with Ctrl+Z." % ("revealed" if reveal else "hidden"))


func _on_selection_changed() -> void:
	inspector.refresh_selection(canvas.selection, can_modify_selection())
	if layer_panel != null:
		layer_panel.sync_object_selection(canvas.selection)


func _on_scope_toggled(enabled: bool) -> void:
	canvas.cancel_edit()
	locked_to_cell = enabled
	artwork.refresh_scope()
	_message("Selected-cell scope %s." % ("enabled" if enabled else "disabled"))


func _on_select(cell: Vector2i) -> void:
	if canvas.map.grid.kind == AtlasGrid.Kind.GRIDLESS:
		_message("This board has no grid cells to select.")
		return
	canvas.selected_cell = cell
	canvas.has_selected_cell = true
	artwork.refresh_scope()
	canvas.selection_changed.emit()
	canvas.queue_redraw()
	browser.refresh_search(sidebar.get_search_query())
	_message("Selected cell %s. Lock restricts mutations, not camera movement." % cell)


func _transform_from_inspector(offset: Vector2, factor: float, radians: float) -> void:
	transform_selection(canvas.selection, AtlasSelectionGeometry.about(canvas.selection.bounds.get_center(), offset, factor, radians))


func _focus_overview_source(entry: AtlasOverviewEntry) -> void:
	if entry.can_focus and open_map(entry.source_map_id, entry.source_floor_id):
		canvas.camera_center = entry.source_focus
		canvas.queue_redraw()
		navigator.remember_view()


# Public action facade: menus and existing integrations need not know how the
# workspace is composed. All state and implementation live in the modules.
func switch_floor(id: String) -> bool:
	return navigator.switch_floor(id)


func open_map(id: String, floor_id: String = "") -> bool:
	return navigator.open_map(id, floor_id)


func _show_map(map: AtlasMapDocument, focus: Vector2 = Vector2.ZERO, zoom_value: float = 1.0,
		floor_id: String = "", layer_id: String = "") -> bool:
	return navigator.show_map(map, focus, zoom_value, floor_id, layer_id)


func _enter_link(link: AtlasMapLink) -> void:
	navigator.enter_link(link)


func _on_back() -> void:
	navigator.back()


func _on_wheel_step(direction: int, local_position: Vector2) -> void:
	navigator.wheel_step(direction, local_position)


func _on_pointer_moved(local_position: Vector2) -> void:
	navigator.pointer_moved(local_position)


func select_layer(id: String) -> void:
	artwork.select_layer(id)


func _select_hierarchy_object(layer_id: String, stroke_index: int) -> void:
	var layer: AtlasLayer = canvas.floor.layer_by_id(layer_id)
	if layer == null or not layer.visible:
		return
	if canvas.active_layer_id != layer_id:
		select_layer(layer_id)
	# Selection is transient, scoped to the active layer and current presentation.
	if not canvas.editing_target_is_presented():
		return
	var indices: Array[int] = []
	if stroke_index >= 0:
		indices.append(stroke_index)
	canvas.selection = AtlasSelectionGeometry.select_indices(layer, indices)
	canvas.selection_changed.emit()
	canvas.queue_redraw()


func _on_hierarchy_link_action(id: String, action: StringName) -> void:
	if action == &"edit":
		canvas.selected_link_id = id
		linked_maps.open()
		return
	var link: AtlasMapLink = campaign.link_by_id(id)
	if link == null or link.source_map_id != canvas.map.id or link.source_floor_id != canvas.floor.id:
		return
	if action == &"focus":
		linked_maps.focus(id)
	elif action == &"enter":
		linked_maps.enter(id)


func apply_layers(layers: Array[AtlasLayer], selected_id: String) -> bool:
	return artwork.apply_layers(layers, selected_id)


## Release detached modal authorization when dismissed, including on Escape.
## Otherwise a closed editor can pin an old map/layer in memory indefinitely.
func _on_text_editor_visibility_changed() -> void:
	if text_editor.visible:
		return
	_text_scope_at_open = null
	_text_campaign_at_open = null
	_text_map_at_open = null
	_text_floor_at_open = null
	_text_layer_at_open = null


func _open_text_editor(anchor: Vector2, index: int) -> void:
	var original: AtlasStroke
	var layer: AtlasObjectsLayer = canvas.floor.layer_by_id(canvas.active_layer_id) as AtlasObjectsLayer
	if layer == null or not layer.is_editable():
		return
	if index >= 0 and index < layer.strokes.size():
		original = layer.strokes[index]
	_text_scope_at_open = artwork.scope()
	_text_campaign_at_open = canvas.campaign
	_text_map_at_open = canvas.map
	_text_floor_at_open = canvas.floor
	_text_layer_at_open = layer
	text_editor.open_editor(anchor, original, index, canvas.brush_color,
		canvas.map.id, canvas.floor.id, canvas.active_layer_id)


func _confirm_text_edit(index: int, expected: AtlasStroke, replacement: AtlasStroke,
		map_id: String, floor_id: String, layer_id: String) -> void:
	var current_scope: AtlasEditScope = artwork.scope()
	# IDs and even identical Resource bytes cannot authorize a modal after its
	# original source was detached from the live campaign registry.
	if _text_scope_at_open == null or _text_campaign_at_open == null \
			or campaign != _text_campaign_at_open or canvas.campaign != _text_campaign_at_open \
			or canvas.map != _text_map_at_open or canvas.floor != _text_floor_at_open \
			or _text_map_at_open == null or _text_floor_at_open == null \
			or _text_campaign_at_open.get_map(_text_map_at_open.id) != _text_map_at_open \
			or _text_map_at_open.floor_by_id(_text_floor_at_open.id) != _text_floor_at_open \
			or canvas.floor.layer_by_id(layer_id) != _text_layer_at_open \
			or current_scope.enabled != _text_scope_at_open.enabled \
			or current_scope.polygon != _text_scope_at_open.polygon:
		text_editor.show_error("Text was not applied: its target or selected-cell edit mask "
			+ "changed while the editor was open. Cancel and reopen to use the new scope.")
		return
	if artwork.edit_text_in_context(index, expected, replacement, map_id, floor_id, layer_id):
		text_editor.close_editor()
	else:
		text_editor.show_error("Text was not applied. The target, original text, layer protection, "
			+ "detail level or edit mask changed. Cancel and reopen the editor if needed.")


func _on_stroke(stroke: AtlasStroke, erasing: bool) -> void:
	artwork.stroke(stroke, erasing)


func _on_paint(cell: Vector2i) -> void:
	artwork.paint(cell)


func fill_at(point: Vector2) -> bool:
	return artwork.fill_at(point)


func transform_selection(selection: AtlasSelection, delta: Transform2D) -> bool:
	return artwork.transform_selection(selection, delta)


func select_all_artwork() -> void:
	artwork.select_all_artwork()


func can_copy_selection() -> bool:
	return artwork.can_copy_selection()


func can_modify_selection() -> bool:
	return artwork.can_modify_selection()


func copy_selection() -> bool:
	return artwork.copy_selection()


func cut_selection() -> bool:
	return artwork.cut_selection()


func paste_selection() -> bool:
	return artwork.paste_selection()


func delete_selection() -> bool:
	return artwork.delete_selection()


func paste_payload(payload: AtlasClipboardData, anchor: Vector2) -> bool:
	return artwork.paste_payload(payload, anchor)


func import_raster(image: Image) -> bool:
	return artwork.import_raster(image)


func _refresh_search_list(query: String) -> void:
	browser.refresh_search(query)


func _on_search_activated(index: int) -> void:
	browser.activate_search(index)


func _on_map_activated(index: int) -> void:
	browser.activate_map(index)


func _on_distance_changed(value: float) -> void:
	if canvas.map != null and is_finite(value) and value > 0.0:
		var candidate: AtlasGrid = canvas.map.grid.copy()
		candidate.distance_per_cell = value
		apply_grid(candidate)


func _on_unit_changed(index: int) -> void:
	if canvas.map != null and index >= 0 and index < NATIVE_UNITS.size():
		var candidate: AtlasGrid = canvas.map.grid.copy()
		candidate.distance_unit = NATIVE_UNITS[index]
		apply_grid(candidate)


func _unhandled_key_input(event: InputEvent) -> void:
	if text_editor != null and text_editor.visible:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.is_command_or_control_pressed():
		match event.keycode:
			KEY_Z:
				if event.shift_pressed:
					_on_redo()
				else:
					_on_undo()
			KEY_Y: _on_redo()
			KEY_S:
				if event.shift_pressed:
					_request_campaign_copy()
				else:
					_on_save()
			KEY_N: open_board_dialog()
			KEY_A: select_all_artwork()
			KEY_D: canvas.clear_selection()
			KEY_C: copy_selection()
			KEY_X: cut_selection()
			KEY_V: paste_selection()
			KEY_F: sidebar.select_view(&"Search")
			KEY_B:
				if event.shift_pressed:
					_open_object_source_manager()
				else:
					return
			_: return
		get_viewport().set_input_as_handled()
		return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and canvas.tool == AtlasCanvas.Tool.WALL_PATH and not canvas._wall_vertices.is_empty():
		canvas.commit_edit()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_BACKSPACE and canvas.tool == AtlasCanvas.Tool.WALL_PATH and not canvas._wall_vertices.is_empty():
		canvas._handle_wall_key(event)
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_ENTER, KEY_KP_ENTER] and canvas.tool == AtlasCanvas.Tool.POLYGON and canvas.is_editing():
		canvas.commit_edit()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_BACKSPACE and canvas.tool == AtlasCanvas.Tool.POLYGON and canvas.is_editing():
		canvas._polygon_vertices.remove_at(canvas._polygon_vertices.size() - 1)
		if canvas._polygon_vertices.is_empty():
			canvas.cancel_edit()
		else:
			canvas._update_polygon_preview(canvas._brush_cursor_local)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ENTER and canvas.tool == AtlasCanvas.Tool.ART_SELECT:
		canvas.clear_selection()
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE and canvas.projector_frame_active:
		if canvas._frame_drag != AtlasCanvas.FrameDrag.NONE:
			canvas.cancel_projector_frame_drag()
		else:
			canvas.set_projector_frame_active(false)
			projector_frame_button.set_pressed_no_signal(false)
		get_viewport().set_input_as_handled()
	elif event.keycode == KEY_ESCAPE:
		zoom_gate.reset()
		if canvas.is_editing():
			canvas.cancel_edit()
		else:
			canvas.clear_selection()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_DELETE, KEY_BACKSPACE]:
		if canvas.tool == AtlasCanvas.Tool.TOKEN:
			canvas.delete_selected_token()
		else:
			delete_selection()
		get_viewport().set_input_as_handled()
	elif event.keycode in [KEY_B, KEY_E, KEY_V, KEY_M, KEY_F, KEY_L, KEY_R, KEY_O, KEY_P, KEY_W, KEY_T, KEY_K, KEY_G, KEY_H]:
		var tools: Dictionary[int, int] = {KEY_B: AtlasCanvas.Tool.PEN, KEY_E: AtlasCanvas.Tool.ERASER,
			KEY_V: AtlasCanvas.Tool.ART_SELECT, KEY_M: AtlasCanvas.Tool.MOVE, KEY_F: AtlasCanvas.Tool.FILL, KEY_L: AtlasCanvas.Tool.LINE,
			KEY_R: AtlasCanvas.Tool.RECTANGLE, KEY_O: AtlasCanvas.Tool.ELLIPSE, KEY_P: AtlasCanvas.Tool.POLYGON, KEY_W: AtlasCanvas.Tool.WALL_PATH, KEY_T: AtlasCanvas.Tool.TEXT, KEY_K: AtlasCanvas.Tool.TOKEN, KEY_G: AtlasCanvas.Tool.FOG, KEY_H: AtlasCanvas.Tool.PAN}
		_choose_tool(tools[event.keycode] as AtlasCanvas.Tool)
		get_viewport().set_input_as_handled()
