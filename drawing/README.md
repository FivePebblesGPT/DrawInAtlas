# Standalone Drawing desktop application (T-053)

The tracked `drawing/project.godot` and `drawing/main.tscn` are a **second
Godot project**, independent of Atlas's root `project.godot`. The single
editable Drawing engine lives at **`addons/drawing/`**, not in this directory.
The standalone build stages those exact source bytes under its own `res://`.
Never hand-edit generated `drawing/addons/` or copy it into source control.

## Run the standalone app

From the repository root:

```sh
make doctor
make drawing
# Or use a generated offline archive:
make drawing TOOLCHAIN=bundle BUNDLE=/path/to/drawing-toolchain-linux-x86_64.tar.zst
```

GNU Make and Bash are required on the Linux build/test host, including
`make test-live-stroke` with fail-closed native log pipelines.

Brush/Eraser require the Rust Hokusai GDExtension. Make builds, stages and
registers it before Godot import. Configure installed executable paths in
`local.mk` or command-line overrides; see [toolchain setup](../docs/TOOLCHAIN.md).

With **Brush** or **Eraser** active, the top options row contains the native
**Hard Round / Soft / Ink / Airbrush** selector and **Brush px** width field.
For the 96px hard-round fill check, choose **Hard Round** and enter **96**.
On narrow windows, use the option-row chevrons, Shift+wheel or keyboard focus
to reach controls that overflow. `make test-graphical` runs the moving-stroke
tile-retention regression under Xvfb; this requires `xvfb-run` on the test host.

## Artwork color space

Drawing uses straight encoded sRGB RGBA8 for artwork and linear alpha. Brush pigment is decoded to linear RGB for Hokusai and encoded back to sRGB once; ordinary layer and edit source-over retains its established encoded-byte arithmetic. PNG export declares sRGB; JPEG and WebP export standard sRGB sample values without embedded ICC profiles. Arbitrary ICC profiles are not color-managed on import; convert non-sRGB source images to sRGB in an external color-managed editor first. See the [artwork color contract](../docs/DRAWING_COLOR_SPACE.md) for PNG gamma behavior, exact roundtrip boundaries and display limitations. `make test-srgb` checks actual native pigment and software framebuffer color.

## Export artwork

Use **File > Export…** for PNG, WebP or JPEG. Choose the finite image frame first; the exporter composites visible layers within that frame, including signed coordinates. PNG and lossless WebP retain composite RGBA8; lossy WebP exposes quality and JPEG adds an opaque matte. Update encoded preview to see the decoded preview and actual byte size. Choose a destination independently of native Save; pending edits must be finished or cancelled first. The bounded exporter accepts up to 4096 pixels per side, 4,194,304 pixels total and 32 MiB encoded. `make test-raster-export` exercises codecs, native standalone and hosted export.

Standalone Linux application export (requires the matching official Godot export templates
and a built native extension; **not** a native-absent release):

```sh
make native
mkdir -p /tmp/drawing-release
python3 tools/build_drawing_app.py --output /tmp/drawing-release/project
# Use the same Godot 4.8-stable executable and its matching export templates.
godot --headless --editor --path /tmp/drawing-release/project --import --quit
godot --headless --path /tmp/drawing-release/project --export-release Linux \
  /tmp/drawing-release/Drawing.x86_64
python3 tools/package_linux_export.py \
  --stage /tmp/drawing-release/project --linux /tmp/drawing-release
python3 tools/benchmarks/t068_release_gate.py \
  --stage /tmp/drawing-release/project --linux /tmp/drawing-release \
  --launch-linux --output /tmp/drawing-release/verification.json
```

The pack contains the `.gdextension` manifest, but the loadable Rust ELF must
be distributed alongside the PCK at
`addons/drawing/native/bin/libdrawing_brush.so`. Packaging refuses unexpected,
missing, mismatched or symlinked native files; the release gate copies only
the exported artifacts into an unrelated temporary directory, verifies the
**actual native classes and stroke ABI** from the exported PCK, and boots the
app with a disposable profile. Invocations use `--path` to make external
library resolution independent of the caller's working directory. Do not ship
only `Drawing.x86_64` and `Drawing.pck`.

The historical Windows `.exe`/`.pck` structural inspection is **not** a
required-native Windows release: its DLL, native portability and runtime
acceptance remain under T-105. This Linux validation measures neither physical
pointer-to-photon timing nor GPU/VRAM. The offline toolchain archive supplies
the development engine, not export templates.

The output directory must be empty and outside the repository. The build copies
only the standalone `project.godot`, scenes, app scripts, tests, export presets
and the canonical package's `.gd`, `.gd.uid`, licensed assets, presets and required
native extension. The third generic
consumer is staged through `tools/build_drawing_contract_consumer.py --fixture
drawing_package_consumer --output /tmp/consumer` and also has no Atlas source.
Linux/Windows export presets target x86_64 desktop; Windows export requires
its Godot template on the build host.

## Working with the editor

- **File** New, Open, Save, Save As use independent `.drawing` files; **Ctrl/Cmd+Shift+S opens Save As**, with Ctrl/Cmd+Y as the primary redo shortcut (Shift+Z alias). The eight-menu compact header keeps File/Edit/View visible and moves additional commands into More at narrow widths; per-tool options scroll through chevrons or wheel rather than wrapping. Multiple
  documents open as tabs with a dirty `*` indicator. To remove the row labeled
  `Untitled`, uncheck **Window → Show document tabs**; use Ctrl/Cmd+Tab or
  Ctrl/Cmd+Shift+Tab to change documents without the strip. The active filename
  and dirty marker remain in the status bar; visibility resets on app restart.
- **Tools** The compact left rail has icon-only, keyboard-focusable Brush,
  Eraser, Select, Move, Text and Pan buttons; hover or focus for tool names.
  Brush, Eraser, Select (drag rectangle), Move (drag previously selected
  pixels), Pan (left drag); middle drag pans in any tool. Scroll zooms around
  the pointer. A 1–96px brush-width field, optional generic 8px snap and color
  picker control the Drawing core's gestures.
- **Layers** Select a group row without making it a paint target. +Layer/+Group
  append inside that group, or insert immediately above a selected sibling row.
  Click the eye and lock icon on **any** row; group state also applies to its
  descendants. The Layer menu offers rename, remove and structural operations.
  When the Layers Tree has focus, use Ctrl+Alt+Up/Down to reorder a sibling,
  Ctrl+Alt+Right/Left to indent into a preceding group/outdent, Ctrl+Alt+V/L
  to toggle visibility/lock and Ctrl+Alt+R to rename. Guarded creation,
  removal, rename, reorder, visibility and lock are each one undoable step
  in standalone Drawing; the selected row/paint target are restored by Undo.
  Click the group's chevron or use Left/Right with its row focused to
  collapse/expand its actual nested TreeItems. Folding is view-only, not
  visibility or history. If a descendant was selected, collapse selects the
  group and clears the paint target (blocked while a source stroke is pending).
  Disclosure survives tab switching and dock layout changes; new/reopened
  documents start expanded. Search includes collapsed descendants and their
  ancestor context; clearing the filter restores folds, except ancestors of a
  newly selected result. Pages contain up to 200 matches plus ancestor context
  and, at a page boundary, a nonselectable child-page hint. Atlas API
  callers retain their own external/legacy structural chronology. The **Edit → Preferences… → Record selection changes in Undo History**
  checkbox (OFF by default)
  optionally adds separate clean selection steps; content undo always restores
  layer/selection/tool context.
- **Keyboard** Ctrl/Cmd+N/O/S, Ctrl/Cmd+Shift+S, Z, Y (Shift+Z alias), W for New/Open/Save/Save As/Undo/Redo/Close. Status reports cursor pixel coordinates, visible canvas dimensions and zoom. The right Colors/Layers/History dock stacks independently collapsible groups and scrolls at short heights. Use **Window → Minimize/expand panel dock** (or the dock's own button) to switch between the expanded groups and a narrow icon rail. Each attached panel has an icon with a tooltip; adjacent icons in a group share one flyout/tab set, while a separator denotes a different group. The flyout overlays the drawing canvas without changing its layout or creating an OS window; click the active icon to close it. Collapse and active tab state survive minimize/restore during the session. **Drag a panel icon** to another tab position, another group, or a between-group insertion marker; **drag the ↕ handle** to reorder or merge its whole group. The in-app hint appears only for valid drops; Esc and leaving the dock cancel without layout changes. The group **⋮ Arrange** menu provides keyboard-accessible move/split/merge actions. On a focused panel icon use `Ctrl+Alt+Left/Right` to reorder, `Ctrl+Alt+Up/Down` to move to an adjacent group and `Ctrl+Alt+S` to split; on a focused ↕ handle, `Ctrl+Alt+Shift+Up/Down` reorders groups. Large tab strips scroll horizontally, and dragging near the top/bottom of the dock scrolls through offscreen group targets. Drag a dock group handle onto the bare canvas to move all its current tabs into a floating **in-app Control**; drag an individual panel icon to float only that panel. Drag the host's ⠿ grip to move (or Shift+drag to transfer its whole group); resize from any edge or corner, with the ◢ diagonal as a hint. Drag individual floating tabs to reorder or transfer panels; splitting a tab creates a separate host. Close × **hides** the host without redocking or discarding its panels. The **Window → Panels** section lists each available panel by name (checked means its tab is available). Select an entry to reveal only that panel in its original group or host; other hidden peers remain hidden. Selecting a checked entry focuses/reveals rather than toggling it off. A minimized dock opens the selected flyout. **Show hidden floating panels** is the explicit bulk recovery action. Each host contains exactly one tabbed group, never multiple stacked groups; old multi-group saved layouts migrate into separate hosts. Drag a floating tab or whole group onto the expanded dock, a minimized-rail group gap, or another floating host to transfer the **original** panel(s), preserving relative tab order. Drop on the bare canvas to create an in-app floating host; Esc or an invalid drop leaves both sides unchanged. The dock ⋮ menu and keyboard shortcuts offer cross-container moves; a focused floating tab can use Ctrl+Alt+D, or focused group handle Ctrl+Alt+Shift+D, to redock at the end of the right dock. The original floating container disappears when all its groups have moved away. Dock/group/flyout/floating-host layout is now saved across application relaunches as a **workspace preference** (never inside `.drawing` documents). **Window → Reset workspace layout** restores Colors/Layers/History singleton groups and resets floating hosts without discarding edits. Settings are stored in the Godot user data directory (`user://drawing-workspace-dock-v1.bin`); if no valid settings can be recovered, the editor uses safe defaults. Offscreen hosts are clamped on restart or resize. Hidden floating panels still recover from Window. A host that embeds the shared editor can override `layout_settings_path` to isolate separate workspaces, and can register optional panels by stable ID before restore. The complete Drawing feature inventory and Asset Browser implementation remain separate tickets; **T-083 awaits explicit owner UX review**, and automated tests do not approve it.

## Standalone image frame, checkerboard and grid (T-087)

New ordinary Drawing tabs start with a **512×512 image frame at (-256,-256)**,
fit to the viewport. A thin visible edge separates the intended image extent
from the darker surrounding workspace. A two-tone transparency checkerboard
appears **only behind the frame**, with **16-pixel squares in screen space**:
zooming changes image pixel scale, not checker square size. It is a UI backdrop,
not a raster layer or exported pixel data. Sparse pixels **outside the frame**
remain editable, visible and saved; the frame is deliberately **not a crop**.

- **Image → Drawing image frame…** changes the signed image origin and positive
  width/height (up to 1,000,000 px). This is a metadata-only edit, flagged as
  unsaved until a successful Save. It does **not** scale, resample, clip, erase,
  resize source tiles, or change the canonical document revision/history.
  Actual destructive crop/resize is not implemented; a later dedicated feature
  must specify how to handle outside pixels and history before offering it.
- **View → Show grid** toggles source-space lines inside the image frame;
  **View → Grid spacing and origin…** chooses 2–4096 source pixels and signed
  X/Y origin. The Brush/Eraser/Select/Move/Text tool option **Snap** is
  independent of grid visibility. At very small zooms, closely spaced grid
  lines are visually thinned to whole multiples of the chosen spacing to
  avoid subpixel clutter; snapping still uses every actual intersection.
  The status bar reports cursor, image origin/size, grid spacing/origin and
  snap state. Grid/snap toggles and spacing are per-tab *session* preferences,
  not `.drawing` raster data; object/world/Atlas grids are not modified.
- New-format `.drawing` envelopes may include an optional `image_frame` with
  **signed decimal-string origin** and validated integer size. Old files without
  it still load: the workspace computes a conservative guide around occupied
  source tiles/text (minimum 512px); extremely distant sparse content falls
  back to the default centered guide, **without discarding any pixels**. Object
  Asset `origin`/`bounds` continue using their own existing semantics, and
  generic Atlas canvas consumers default to no standalone image frame.

Verification after staging and editor import:

```sh
godot --headless --path drawing --script res://tests/image_frame_smoke.gd
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --audio-driver Dummy --path drawing --script res://tests/image_frame_native.gd
```

The second test captures real X11/Mesa framebuffer pixels and delivers mouse
input through a Godot viewport. It is a **software-only** witness; physical
Windows/Linux owner usability still belongs to the separate review gates.

## Selection, clipboard and Move (T-088)

- **Select** drag a marquee; click blank/outside an existing mask to deselect,
  rather than selecting one pixel. Select → Replace/Add/Subtract/Intersect
  (or the Select tool's mode option) changes how the next dragged rectangle
  combines with the independent selection channel. A small irregular mask
  outlines its actual edges/holes; large masks use bounded guides. Select →
  Deselect or Ctrl/Cmd+D explicitly clears selection.
- **Brush, Eraser and bounded core fill/clear** respect the active mask.
  With no selection, editing is unrestricted. Brush/Eraser freeze the exact
  selection (including holes) at pointer-down; changing or clearing it during
  a held/queued stroke cancels the entire uncommitted stroke instead of
  applying later samples to a different edit region. Reapplying an identical
  mask does not interrupt painting. Selection-only operations are clean and
  optional history recording remains OFF unless enabled in **Edit → Preferences…**.
- **Edit → Copy/Cut/Paste/Delete selected pixels** (Ctrl/Cmd+C/X/V, Delete
  when canvas has keyboard focus) operate on the active raster layer, **not**
  the visible merged composite. Copy is read-only; content changes require an
  editable (visible, unlocked) layer. Paste advances by 8 source pixels in X
  and Y for each consecutive paste and selects the new pixels. It preserves
  exact nonzero hidden RGB in alpha-zero pixels while fully zero transparent
  source pixels do not overwrite target bytes. Paste is not clipped by the
  old selection. This is an internal clipboard, not the OS PNG clipboard.
- **Move** drags selected *layer* pixels with an actual detached source-clear
  and target-paste preview while held; release commits once, Escape cancels.
  Undo/redo restores changed pixels and the complete mask/mode snapshot.
  Multi-layer transformations, OS clipboard image exchange, ellipse/lasso/
  Magic Wand producers and scale/rotate remain future broader inventory UX.

Verify after a clean standalone import:

```sh
godot --headless --path drawing --script res://tests/selection_clipboard_smoke.gd
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --audio-driver Dummy --path drawing --script res://tests/selection_clipboard_native.gd
```

The native test captures true Xvfb/Mesa framebuffer pixels and viewport
input, not a physical Windows/Linux owner acceptance run.

## File format and boundaries

Standalone and Object `.drawing` saves use the versioned `DIADRAW2` binary
file with typed metadata, sparse deduplicated straight RGBA8, Zstandard
compression and exact SHA-256 checks. Open and Import reject legacy
`drawing-standalone-v1` JSON/base64 files without migrating them.
The file preserves stable IDs, signed tile coordinates, hidden RGB, editable
text and licensed font bytes, source metadata and the image frame. Load
validates every referenced blob; missing/corrupt chunks fail closed.
Stored and decoded bytes are capped at 128 MiB, with 4096 chunk references
and 128 MiB expanded raster data. Writes use a same-directory pending file
then rename, preserving dirty state on failure. See the [format specification
and benchmark](../docs/DRAWING_FILE_FORMAT.md) for compatibility and limits.

This single-file format is separate from the Atlas campaign's multi-file
sparse storage and generation recovery (T-066). The compact T-063 layout does not implement
all approved tools/advanced options, while physical owner UX acceptance and hardware performance
remain separately gated. T-058 now supplies standalone editable text and explicit rasterization. T-059 and T-056 still own hands-on owner UX acceptance.

## Verification

```sh
python3 -m unittest discover -s tests -p 'test_drawing_app.py' -v
# Native framebuffer, via Xvfb on Linux:
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --path drawing --script res://tests/native_pointer.gd
```

T-060 notes: `.drawing` semantic objects now preserve non-Object Godot Variant
values with a checksummed payload; older JSON records remain readable.

## Live paint-preview verification (T-085)

Brush and Eraser show a detached, layer-correct draft while the left button
is still pressed, including the stationary first dab. Raw canvas-source
samples are queued and timestamped, then staged in bounded frames. A long
release may finish its queue over subsequent frames before the single normal
commit; **Esc cancels**, changing tool/layer/document/zoom cancels, and
releasing outside the canvas finishes the captured path. No uncommitted bytes
are written to `.drawing`. Brush footprint is outlined at the pointer.

```sh
python3 tools/build_drawing_app.py --in-place
godot --headless --editor --path drawing --import --quit
godot --headless --path drawing --script res://tests/live_stroke_smoke.gd
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --audio-driver Dummy --path drawing --script res://tests/live_stroke_native.gd
```

The Xvfb framebuffer test samples pixels **while mouse-down remains active**
at 100%, 50% and 25% zoom. It is software rendering only and does not replace
physical Windows/Linux usability validation or T-086's dirty-tile viewport
cache. See [T-085 evidence](../docs/Tickets/T-085.md).

## Source-aligned viewport cache (T-086)

Viewport redraws reuse persistent 128×128 source-space `ImageTexture` tiles
(up to 144 retained; approximately 9 MiB of RGBA8 texture payload). Zoom/pan
rescale native Godot texture quads; small edits/Undo/Redo invalidate only
intersecting cached display tiles. Rendering still composites the canonical
RGBA8 source in layer order, including uncommitted detached Brush/Eraser
pixels; cancellation does not publish history. Empty source tiles are skipped
through bounded occupancy metadata. A Godot `ImageTexture.update()` refreshes
one **whole 128px display texture**, not a partial upload. All sizes are
editor-display/cache quantities and do not alter sparse storage tile stride.

```sh
python3 tools/build_drawing_app.py --in-place
godot --headless --editor --path drawing --import --quit
godot --headless --path drawing --script res://tests/viewport_cache_smoke.gd
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --audio-driver Dummy --path drawing --script res://tests/viewport_cache_native.gd
python3 tools/benchmarks/t086_compare_viewport.py --godot godot
```

The native check uses a **software framebuffer**. The benchmark compares the
pinned pre-cache T-085 code to the current implementation under the same Xvfb
Mesa process profile, at 100/50/25% zoom. It reports CPU composition, full
texture bytes uploaded, software frame submission, and process HWM, **not**
physical input-to-photon or GPU VRAM. The cache keeps a 9MiB retained-texture
payload bound; when a dense/unknown viewport exceeds 144 tiles, extra textures
are transient and can exceed that limit for one submitted frame, but in-view
retained entries avoid full-cache LRU churn. First-time zoom-out population
may still be slow. See [T-086 measurements](../docs/Tickets/T-086.md).

## Editable text (T-058, T-307)

Choose **Text** then click the canvas to reveal the dockable **Text Options** panel.
Type or change style, size, pigment, alignment and rotation for a live in-canvas
preview at the original layer position. **Apply** (Ctrl+Enter) atomically creates
or updates one editable text element; **Cancel** (Escape) restores the initial
view, and empty content cannot commit. Select an existing text layer and use
**Text → Edit selected text** or click with the Text tool. **Text → Text Options**
reveals the same panel, including when floated; style, alignment and size menu
commands share the draft controls. Tab/tool/layer changes cancel a draft; apply
or cancel before Save, Close or Export. The Layer menu's **Rasterize text layer** command explicitly converts
editable text to ordinary pixels; Undo restores the original text and stable
layer ID. Paint/Erase can then edit the rasterized layer. Layer names and label
contents can be searched in the paged Layers view (200 rows per page).

Only Lato Regular/Bold/Italic are bundled, under `addons/drawing/fonts/`
(SIL Open Font License 1.1). The standalone `.drawing` file carries the
referenced font's full bytes and license, with a pinned identity and SHA-256.
In desktop exports, Godot stores imported `.fontdata` rather than a readable raw
`.ttf` file; the codec extracts the unchanged source bytes from the `FontFile`
resource, and the export preset includes the OFL license as an extra asset.
Missing/modified fonts fail explicitly, while unsupported glyphs show a visible
`?` replacement with a `GLYPH_FALLBACK` warning; original editable text is intact.
Arbitrary system fonts are never silently embedded. The same glyph atlas CPU path is used for
editable preview and rasterization so their RGBA8 output matches exactly at
native pixel density. Advanced typography and full Unicode fallback remain downstream work. The same panel and preview are used in the hosted Atlas Object Editor (T-307).

```sh
# Import after each fresh --in-place staging to rebuild FontFile resources.
godot --headless --editor --path drawing --import --quit
godot --headless --path drawing --script res://tests/text_editor_smoke.gd
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --path drawing --script res://tests/native_text.gd
make test-text-options
```

Validate the font bundle **inside an exported Linux `.pck`** after building
`/tmp/drawing-dist/Drawing.pck` from `/tmp/drawing-dist/project`:

```sh
godot --headless --path /tmp/drawing-dist \
  --main-pack /tmp/drawing-dist/Drawing.pck \
  --script /tmp/drawing-dist/project/tests/packaged_fonts_smoke.gd
```

## Object Editor tabs (T-062)

The **Object** menu can open a new or existing object source in a dedicated
Drawing document tab using the **same** shared canvas, raster, selection,
editable text and layer-group tools. Object tabs display their own stable
source ID and revision; unsaved changes to content, name, origin and bounds
show `*`. **Save** publishes the current source; **Save As** from standalone
Drawing saves a distinct portable `.drawing` source with fresh document/layer
IDs and no Atlas binding for flat sources. Linked/nested standalone sources
require a graph-aware Save As policy and cannot use that command. The Object menu includes rename, signed origin,
optional bounds guides, close tab and a Save/Discard/Cancel unsaved-close
prompt. File-native Object metadata (`drawing-object-source-v1`) is optional
inside the standard `.drawing` wrapper and is validated on load. Opening it
as a regular drawing still reads its pixels. Object bounds guide the author
but do not clip sparse pixels or discard transparent RGB. T-308 restores the
checkerboard transparency backdrop in Object Editor: finite frame if provided,
otherwise the visible canvas. It is never saved as paint.

The canonical drawing canvas and workspace scripts now reside **only** under
`addons/drawing/`, not `drawing/scripts/`; this allows Atlas's host window
to use exactly the same Drawing UI. In Atlas, the
`AtlasObjectEditorWindow` injects source publication and captured instance
selection through `AtlasObjectEditorBridge`; ordinary source Save refreshes
all linked placements and instance-launched Save As publishes B and rebinds
only the origin, with one Atlas history command. Undo retains the saved B.

**Drawing and Object opening (T-093, T-120):** **File → Open…** opens a
saved `.drawing` document or a bounded PNG/WebP/JPEG file. A raster image
starts an independent **unsaved Drawing** tab with the imported pixels and
image frame; Save selects a new `.drawing` path, never overwrites the input
image. There is no separate image-import menu action. **Object → Open Source…**
opens a portable source in its dedicated Object Editor tab, while
**Object → New Source** creates a new Object source identity.
**Object → Browse Sources…** (or **Window → Asset Browser**) opens the browser
without choosing or scanning a project folder. The top-level Object menu
moves into **More → Object › …** when the menu bar is too narrow. Source commands
remain separate from ordinary Drawing Open and never bind Atlas placements.
Use the browser's **Choose Objects/ folder…** and the current project/Objects root label. Hover or use **Copy root path**
for the exact absolute path. Opening the browser scrolls the right dock to
its chooser when attached. Select an *existing*
project's `Objects/` subdirectory; do **not** select the project root or guess
from the drawing filename. After one successful explicit choice, **Use last
folder** offers that path on subsequent launches, but opening the app alone
never scans or binds the saved root. An invalid or missing folder explains
how to recover without changing the previous valid listing; corrupt and
duplicate sources are skipped with warnings. Edit Source opens a source tab,
while Atlas **Place at view center** links an instance on a map and is not
offered in standalone. Unreferenced saved sources are not automatically deleted;
missing/NULL links and source removal/repair require Atlas's explicit manager.

**Asset Browser (T-065 engineering preview):** Choose **Window → Asset Browser**
to reveal the browser's root selection controls, then select an existing
absolute `Objects/` directory from a portable project. The resulting panel is a normal, movable/collapsible dock peer of Colors,
Layers and History. It searches source *names* and stable *IDs*, lists loose
`Objects/*.drawing` and the newest `Objects/<id>/vNNNNNN.drawing`, and opens
selected sources in an independent Object Editor tab via **Edit Source**.
The source path appears as a tooltip; **Refresh** rechecks the folder. A
host embedding this workspace may set `initial_asset_browser_root` before
`add_child()` so the panel is registered before the T-083 layout restore.
The browser currently indexes source metadata on explicit refresh. Visible
rows render transparent 48×48 thumbnails from actual source pixels with a
bounded 192×192 center crop for oversized frames; a missing/empty authoring
frame previews a 128×128 neighborhood of the Object origin. At most two new
thumbnails are decoded per process frame; a 24-image content-hash cache is
invalidated on refresh or successful local Object Editor publication. External
changes require **Refresh** and cannot be opened from a stale listing. This
is **not** an Atlas instance-placement, source-deletion or NULL-repair UI.

**Standalone placement (T-308):** Drag a saved loose `.drawing` source row
onto the ordinary Drawing canvas or a local Object Editor tab. The source
origin snaps to the signed integer pixel under the pointer; a cyan frame
outline and thumbnail identify the prospective link. Escape or an invalid
drop cancels without edits. One drop adds a named semantic Object layer with
a stable source ID and local position; Undo/Redo preserves that identity.
No pixel copy or filesystem path is embedded. Sources resolve only from the
explicitly selected flat standalone `Objects/` catalog; registry-owned roots
and version directories cannot be linked this way. Re-select the catalog
after relaunch to resolve a saved document; until then, unresolved links
show NULL markers and raster export refuses incomplete artwork. Refresh or
successful local source publication resolves the current saved revisions
(including nested dependencies); unsaved source edits never propagate.
Hidden/locked destinations, stale or unsafe sources, and self/cyclic graphs
are rejected. Linked local Object sources must be saved directly in the
authorized catalog. Nested Save As, single-source Import/Export and generic
subtree transfer fail closed pending an explicit link/copy policy.
**Import…** copies a separate valid `.drawing` into a standalone portable
`Objects/` root under its embedded stable ID; it refuses duplicate identities
and an Atlas-managed registry root because that requires campaign registration.
**Export…** writes the selected indexed source as a new portable `.drawing`
file, rejecting stale source bytes and existing destinations rather than
silently replacing files. Both commands use ordinary Godot file dialogs, not
a web runtime, and never delete artwork or create Atlas instances. Do not use source names as IDs
or take its list as authorization to delete unused variants. Atlas placement
and NULL repair/delete policy are still T-065 work; no automatic asset
relinking, deletion or publication is triggered by browsing.

**Atlas host behavior (T-065):** In Atlas's **Layers** sidebar, use
**Browse published Object sources** to see registry-backed assets and usage,
then drag an Object source over the map or select it and choose **Place at
view center**. The source creates one linked Atlas instance at the drop
coordinate, not another Drawing document. **Edit Source** opens the shared
Object Editor. Atlas's separate **Object Assets and missing links…** manager
owns campaign Import/Export, Source Delete (Remove/NULL/Cancel) and deliberate
NULL repair. A registry asset ID need not equal the embedded Drawing document
ID; the browser retains both, and Atlas validates path/hash/revision before
placement. The shared browser does not auto-import an unknown source.
Actual physical pointer gesture acceptance, large-library review and explicit
owner UX approval are still pending under T-065.

Atlas main-canvas `Edit Source` integration, instance placement, complete
Asset Browser/NULL management and campaign-wide atomic saves remain scoped
to T-055/T-065/T-066, respectively. The
Object Editor's initial UI is a reversible engineering implementation; owner
acceptance remains under T-056/T-059.

```sh
python3 tools/build_drawing_app.py --in-place
godot --headless --editor --path drawing --import --quit
godot --headless --path drawing --script res://tests/object_editor_ui_smoke.gd
```

## Compact Colors, event History and app preferences (T-092)

The Colors dock stays compact: foreground/background and previous swatches,
FG/BG swap, `#RRGGBBAA` and RGB 0–255 fields, six recent colors and a
collapsed **Advanced picker**. A clicked recent or background swatch changes the
active Brush pigment without altering source pixels. The background is a
secondary UI color, not a document fill operation. The History dock shows
short event descriptions, applied position and Undo/Redo buttons; click a
listed step to replay undo/redo up to that cursor. **Internal** Drawing
revision remains monotonic on content Undo, while the UI reads `history n/m`
instead of exposing that revision as an apparent undo position.

**Edit → Preferences…** holds the optional selection-history switch (OFF by
default). It saves to `user://drawing-workspace-preferences-v1.bin` with schema
checks/atomic replacement, separate from both `.drawing` content and the dock
layout file. All tabs share that setting, including a new/reopened tab. A
connected host can disable `preferences_persistence_enabled` or use a private
`preferences_settings_path` before adding the workspace to its scene tree.
Dock layout, recent colors, and the last explicitly chosen Objects folder
are separate [binary preferences](../docs/DRAWING_STORAGE_CONTRACT.md#application-preferences).
The previous JSON settings are ignored.

Run `godot --headless --path drawing --script res://tests/color_history_smoke.gd`
after staged import, or the **on-demand** native
`godot-native-t092-color-history.yml` workflow (Xvfb/Mesa screenshot/log
witness). Actual owner Windows/Linux UI/scale approval remains outstanding.

## Layer hierarchy and structural history verification (T-089)

A selected group is a navigable row, never an active raster target; eye/lock
buttons act on the clicked row without changing the selection. Group lock or
visibility blocks child editing. Changes to structure are saved in `.drawing`
and are locally undoable; one step per operation, including restoring removed
subtree pixels, IDs and lazy references. The action shortcuts above require
focus in the Layers Tree (not the canvas). Run after staging/import:

```sh
godot --headless --path drawing --script res://tests/layer_structure_smoke.gd
xvfb-run -a godot --display-driver x11 --rendering-method gl_compatibility \
  --audio-driver Dummy --path drawing --script res://tests/layer_structure_native.gd
```

T-089 model 62/62 and software Xvfb/Mesa native 32/32 are engineering evidence;
physical Windows/Linux pointer/DPI owner approval is still separate in T-059.
T-311 extends `make test-layer-hierarchy` with native pointer/keyboard disclosure,
search/page and hosted Object Editor witnesses; see the [T-311 evidence](../docs/evidence/T-311-2026-11-25-layer-disclosure.md).

### Responsive chrome and tool-width input (T-090)

Standalone `drawing/project.godot` uses `canvas_items` with aspect `expand`,
minimum 800×600 physical desktop window. One File/Edit/View/Image/Layers/Select/
Window/Help row retains overflow More; File holds Object source creation/open/
rename/Save As plus Close tab. Each document tab has its own × and the existing
unsaved-content guard. Open a new file with **File → New** or **Ctrl+N** (no
floating + tab button). Hover **Brush px** and wheel up/down for ±1 px; use
**[**/**]** with Brush or Eraser (except while editing text), or Shift+wheel/
left-right wheel/chevrons to scroll overflowed tool options. Keyboard widths and
wheel changes do not modify document pixels or add undo entries.

The six tool rail SVGs are redistributed from the bundled **MIT at-icons**
control family with `addons/drawing/icons/LICENSE.at-icons.txt` in all staged
standalone/third-consumer packages. `drawing/tests/responsive_workspace_native.gd`
provides a 24-check X11/Mesa software witness (29 with `T090_SCREENSHOTS=...`)
for real tab-close pointers, brush wheel, menu grouping, framebuffer edges at
800×600/1280×760/1920×1080, and 150%/200% UI scaling. Run after a clean
`python3 tools/build_drawing_app.py --in-place` and `godot --headless --editor
--path drawing --import --quit` to import the bundled SVGs/fonts. The native
on-demand workflow preserves screenshots/logs; neither software tests nor
historical T-063 Done constitute physical Windows/Linux owner UX approval.

### Floating dock controls (T-091)

Each floating host contains **one tabbed group**. Drag its compact ⠿ grip to
move the host; **Shift+drag the grip** to transfer the entire group between
dock/hosts. Drag individual tabs to reorder or merge them into other groups;
the Window menu can restore a host hidden with ×. All four host edges and
corners are resizable (the bottom-right diagonal cue is only a hint). A
floating tab split creates another floating host rather than nested groups.
The expanded dock width is saved when you drag the splitter and recovered
on restart, even if a narrow window temporarily clamps its displayed size.
These controls have Xvfb native input coverage; final physical owner UX review
remains open under T-083.
