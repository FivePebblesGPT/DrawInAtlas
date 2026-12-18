# DrawInAtlas

**Status: [ALPHA] implementation exists, but the 2026-10-30 manual review found the editing experience unusable. Core usability/model corrections precede projector and collaboration work.**

Start with the [completion checklist](docs/Index.md), [manual review](docs/ManualReview_2026-10-30.md), and current epic/ticket notes. Historical implementation reports are archived; previous passing checks are not current usability acceptance.

DrawInAtlas is a drawing board and map-first tabletop editor for West Marches / hexcrawl campaigns. Artwork is primary; grids and linked world, regional, city or encounter maps are optional structure, with one editable map at a time.

The Linux development engine is **Godot 4.8-stable**. Application UI code is GDScript; Brush/Eraser require the Rust Hokusai GDExtension. Canonical raster artwork must use lossless **WebP**; derived previews may use lossy WebP. Web export compatibility is required.

## Current split architecture and standalone Drawing — 2026-11-05

**Important:** The Atlas-specific walkthrough below describes substantial **older pre-split** workflows and is not a reliable description of current standalone Drawing or the new Atlas multi-file storage contract. The active architecture is one canonical `addons/drawing/` package, an independently runnable `drawing/` Godot project, and the root Atlas Godot project. Current Windows/Linux desktop is first; Web is paused. See [E-009](docs/Epics/E-009.md), [Drawing storage](docs/DRAWING_STORAGE_CONTRACT.md) and the [new owner usability review](docs/DRAWING_USABILITY_REVIEW_2026-11-05.md).

To build and launch **standalone Drawing** from a Linux x86-64 checkout:

```sh
make drawing                      # installed Godot/Cargo/uv; see local.mk.example
# or from a verified portable offline archive:
make drawing TOOLCHAIN=bundle BUNDLE=/path/to/drawing-toolchain-linux-x86_64.tar.zst
```

GNU Make and Bash are required for the Linux development targets; the held-stroke
`make test-live-stroke` target uses Bash `pipefail` to reject failing Godot
processes even when their output is piped through `tee`.

The Rust Hokusai extension is mandatory. `make drawing` builds it, stages the addon,
registers the GDExtension before Godot import, and launches the editor. To generate
a new source-pinned offline archive on an online Linux host, run `make bundle`;
use `make bundle-check` for offline-native smoke validation. See
[toolchain setup](docs/TOOLCHAIN.md) and [T-180](docs/Tickets/T-180.md).
The generated archive uses zstd level 19 and is capped at **500 MiB** compressed.
For an explicitly network-isolated cold rebuild, use
`tools/check_offline_toolchain.py` as documented in the toolchain guide.

`drawing/main.tscn` is the entry scene, not a separate 'Drawing module' scene inside Atlas. For a clean isolated package use `python3 tools/build_drawing_app.py --output /tmp/drawing-project` and launch that project. The app is **not yet owner-accepted as usable**: live strokes, zoom, selection, layer and dock issues remain. `.drawing` Save/Open worked in the owner's reported test; older single-file Atlas `.scn` save descriptions below are historical. [Corrective tickets](docs/Index.md).

## Confirmed target interaction model

- Hexes overlay one continuous, chunked drawing board, including higher-detail artwork across their borders; no separate canvas/document per hex.
- Automatic zoom-dependent **artwork-layer LOD** selects separately authored detail groups and should be on by default. The editing target stays explicit, including throughout a gesture.
- “Restrict edits to current tile” acts as a selection mask.
- Retire the battlemat/battlemap concept: closer local-map views are authored detail, not separate documents or movable containers.
- A projector framing object on the GM board matches the output aspect ratio. Moving/resizing it pans/zooms the player view without transforming artwork; physical calibration is separate.
- Paint.net is the primary tool-interaction reference. Selection defaults to the active layer; editable open/closed wall paths and persistent editable text with small-text culling are explicit requirements.
- Raster owns all ordinary drawing, including lines and shapes. **Objects** owns editable walls, text and placed image props. Ink is deprecated and cannot be created or painted by the UI. The palette-cell TerrainLayer has been **removed** (T-050). Grid/hex-region properties stay independent. See [raster and Objects](docs/RASTER_OBJECTS_WORKFLOW.md).
- The target model and existing implementation differ. See the epic notes and checklist for pending work; local table/projector and collaboration remain later milestones.

## Run and test the existing implementation

- Open `project.godot` in Godot **4.8-stable** and run `main.tscn` / F5.
- The sample campaign includes world and city coordinate grids with a linked Greyhaven map. Paint raster with the brush, clear pixels with the eraser, and undo/redo complete gestures. Artwork uses continuous board coordinates, including on gridless maps.
- **File → New board** creates an independent blank board with no grid, square cells, or pointy/flat hexes. Choose native units and distance per cell. The inspector edits spacing, origin, rotation and visibility without moving artwork; creation/grid edits support undo/redo.
- The **Tools** sidebar groups raster drawing/shapes and Objects tools. B/E/F and L/R/O/P automatically target raster; W/T/V/M target Objects. Lines, rectangles, ellipses and polygons commit pixels. Walls, text and image props remain independently selectable, movable and editable. Inspector transforms also scale and rotate selected objects.
- Ctrl+C/X/V copies/cuts/pastes objects; Ctrl+A selects Objects and Delete removes the selection. Native clipboard images are placed as image props. Ctrl+N opens New board, Ctrl+Z / Ctrl+Shift+Z undo/redo, Ctrl+S saves, and Escape cancels a gesture. An asterisk marks unsaved work.
- New floors contain **Raster** and **Objects**, starting with the raster brush. Painting uses **4 pixels per board unit on each axis**. The Layers panel creates either layer type and imports images as movable props on Objects. Drawing on an older low-density raster upgrades its pixel dimensions with nearest-neighbor replication while preserving board size and placement. Selected-cell scope masks pixels and protects complete object footprints.
- The Layers sidebar controls Raster and Objects names, visibility, locks, opacity and order. Tool choice selects an editable target of the correct type in the presented detail group; a missing target is created through history. Hidden/locked content remains protected.
- Save/load uses `user://drawinatlas_campaign.scn`: one compressed binary scene containing every map and embedded lossless WebP artwork, plus an adjacent `drawinatlas_campaign.bak.scn` recovery generation. Load reports backup recovery instead of silently dropping bad content. Old JSON saves are left untouched and are not imported. Native save version 2 / dictionary schema 7 intentionally reject older prototype terrain-bearing saves; there is no data migration (T-050).
- The sidebar supports Maps, Search, Layers and Tools views, draggable width, active-icon collapse, and Ctrl+B (Command+B on macOS).
- One top menu bar provides **File** (new board/save/load), **Edit** (undo/redo), and **View** (sidebar, grid overlay, navigation). Drawing-tool choice lives in the categorized Tools sidebar; contextual options live in the grouped right inspector; the document title and dirty marker appear at the top right.
- Normal zoom stays on the current board; automatic linked-map navigation is opt-in. Native distance/unit labels are independent per map and never rescale artwork.
- **Artwork detail LOD is automatic by default** and separate from linked-map navigation. The Layers panel displays the presented `D` level and the selected editing layer; turn off **Automatic artwork detail (zoom)** to inspect a level manually. If an automatic transition hides the editing target, choose **Show editing layer detail** before drawing into it. Zoom can reach 24×; transitions use provisional viewport-coverage thresholds pending manual tuning.
- The Floors inspector adds, renames, reorders and chooses the saved default floor through undoable edits. Each floor retains independent artwork and viewer camera/layer preferences. Referenced/protected floors cannot be deleted.
- Maps edits board names and comma-separated tags. Search supports names, floors, kinds and exact `#tags`, with campaign/current-floor/visible-area/selected-cell filters and bounded descendant traversal. Open enters the selected floor; Focus visits an entrance's source, including broken links.
- Map/overview previews are read-only, floor-specific and cached. Visible-area search updates when the canvas pans, zooms or resizes. Preview clicks never edit the source map.
- **Linked maps…** in the inspector/View menu creates or edits marker entrances and spatial/symbolic footprints. Choose an existing target or a new independent document, destination floor and arrival camera. Select / enter drags source locations; numeric controls resize/rotate them. Edits and unlinking support undo/redo; unlinking keeps the destination.
- Linked-map entrances can use spatial or symbolic footprints, with reversible changes. Overlapping entrances open a chooser rather than selecting an arbitrary destination. Obsolete battlemap creation controls are retired; full legacy cleanup remains tracked under T-015.
- Parent references render all visible artwork types, with source entrance/floor, opacity and freeze controls. Child Spatial overlay aligns registered footprints and falls back to pinned thumbnails for symbolic links. References remain derived viewer content, never editable map layers. See [linked-map workflows](docs/LINKED_MAPS.md).
- Headless smoke tests: `godot --headless --path . --script res://tests/smoke.gd`.
- Artwork/history tests: `godot --headless --path . --script res://tests/artwork_smoke.gd`.
- Board/grid tests: `godot --headless --path . --script res://tests/board_grid_smoke.gd`.
- Continuous board/detail-level tests: `godot --headless --path . --script res://tests/continuous_canvas_smoke.gd`.
- Automatic artwork-LOD tests: `godot --headless --path . --script res://tests/automatic_artwork_lod_smoke.gd` (native witness: `tests/automatic_artwork_lod_visual.gd` with Xvfb).
- Native adjacent-hex/detail framebuffer test: `xvfb-run -a godot --display-driver x11 --audio-driver Dummy --rendering-method gl_compatibility --path . --script res://tests/continuous_canvas_visual.gd`.
- Layer/storage tests: run `tests/layers_smoke.gd`, `tests/storage_smoke.gd` and `tests/layer_ui_smoke.gd` with the same headless invocation.
- Tool palette acceptance: `godot --headless --path . --script res://tests/tool_palette_smoke.gd` and native `tests/tool_palette_visual.gd` (Xvfb) for actual pointer/keyboard selection and compact layout.
- Editing tests: run `tests/fill_scope_smoke.gd`, `tests/clipboard_smoke.gd`, `tests/selection_smoke.gd` and `tests/tools_ui_smoke.gd` the same way.
- Drawing performance/input regression: run `tests/drawing_performance_visual.gd` with the native Xvfb invocation above. It replays a 2,049-sample one-cell scribble on high-resolution raster; see [drawing performance](docs/DRAWING_PERFORMANCE.md).
- Raster/Objects workflow: `tests/raster_objects_smoke.gd` headlessly, and native `tests/raster_rendering_visual.gd` for crisp edges and focus-stable transparency.
- Workspace/organization tests: run `tests/editor_modules_smoke.gd`, `tests/organization_ui_smoke.gd`, `tests/floors_view_smoke.gd`, `tests/overview_smoke.gd` and `tests/preview_cache_smoke.gd` the same way.
- Linked-map command/UI tests: run `tests/links_smoke.gd` and `tests/linked_maps_ui_smoke.gd` headlessly. The UI suite also runs with the native renderer.
- Native framebuffer test: `godot --path . --script res://tests/visual_smoke.gd`. The local client is the current priority; Web smoke testing is deferred while Web-compatible architecture is retained.
- Native preview acceptance: `godot --path . --script res://tests/preview_ui_smoke.gd`. For an isolated software-rendered run, use `LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a godot --display-driver x11 --audio-driver Dummy --rendering-method gl_compatibility --path . --script res://tests/preview_ui_smoke.gd`.
- Native linked-map/reference acceptance: use the same Xvfb/Mesa command with `tests/linked_maps_ui_smoke.gd` and `tests/references_ui_smoke.gd`.
- Reproduce historical raster codec/save-transaction measurements with the commands in [archived native raster benchmarks](docs/Archive/2026-10-30/NATIVE_SAVE_BENCHMARKS.md).

## Project layout

Editor UI is composed in `prefab/*.tscn`, with controllers in
`scripts/interface/`. Core document types live in `scripts/campaign/` and
`scripts/artwork/`. Commands and editing tools live in `scripts/editing/`,
view/navigation services in `scripts/navigation/`, and save/load code in
`scripts/persistence/`. The editable bundled campaign is in
`examples/northern_marches.tres` (Godot Resources); user saves use a single embedded binary `.scn` and an adjacent validated
`.bak.scn` recovery generation.

`AtlasEditor` composes scene-owned inspector/browser forms, an
`AtlasArtworkEditor` for scoped editing and an `AtlasMapNavigator` for view
state. See [Code readability](docs/CODE_READIBILITY.md) for responsibilities.
The native campaign save implementation uses one binary **`.scn`**
containing Resource-backed domain data and embedded lossless WebP chunks.
No standalone `.res` or artwork sidecars are written.

## Documentation

| Document | Purpose |
| --- | --- |
| [Index](docs/Index.md) | Obsidian epic/task completion checklist |
| [Manual review](docs/ManualReview_2026-10-30.md) | Original usability and code-review findings |
| [Implementation notes archive](docs/Archive/2026-10-30/IMPLEMENTATION_NOTES.md) | Historical implementation/check evidence |
| [Code readability](docs/CODE_READIBILITY.md) | UI scene composition, naming, comments and remaining cleanup work |
| [Product design](docs/PRODUCT_DESIGN.md) | Goals, planned features and acceptance criteria |
| [Architecture](docs/ARCHITECTURE.md) | Proposed runtime boundaries, rendering and commands |
| [Maps and grids](docs/MAPS_AND_GRIDS.md) | Map/floor/layer semantics and geometry |
| [Semantic zoom and previews](docs/SEMANTIC_ZOOM.md) | Existing linked-document behavior and earlier design, superseded where marked |
| [Linked-map workflows](docs/LINKED_MAPS.md) | Existing implementation reference, not accepted revised UX |
| [Data model and storage](docs/DATA_MODEL.md) | Current domain/native storage contract and historical examples |
| [Native-save report archive](docs/Archive/2026-10-30/NATIVE_SAVE_IMPLEMENTATION.md) | Historical scene format and validation report |
| [Raster benchmark archive](docs/Archive/2026-10-30/NATIVE_SAVE_BENCHMARKS.md) | Recorded codec measurements and reproduction commands |
| [Milestone plan archive](docs/Archive/2026-10-30/IMPLEMENTATION_PLAN.md) | Previous roadmap, milestones and decision log |

The active backlog is local Obsidian Markdown: one note per epic/ticket, wikilinks for relationships, and only the checkboxes in `docs/Index.md` for completion. Priorities and dependencies live in the notes. Browser runtime smoke remains deferred.
