# T-332: binary Drawing and Atlas preferences

Linux x86_64, Godot `4.8.stable.official.6b1d9928d`; native checks used
X11/Xvfb with Mesa llvmpipe. Baseline: `52a04605`.

The four [preference records](../DRAWING_STORAGE_CONTRACT.md#application-preferences)
share the bounded binary codec and a leased staging/recovery path. The
standalone Drawing app and the Atlas-hosted Object Editor use their own
Godot user directories. Current settings never read or write JSON.

| Witness | Checks passed |
| --- | ---: |
| Dock persistence model / standalone native | 46/46, 63/63 |
| Single-group dock model | 54/54 |
| Workspace preferences and history model / standalone native | 71/71, 53/53 |
| Standalone native brush panel | 53/53 |
| Recent colors model | 56/56 |
| Object discovery model / standalone native | 56/56, 27/27 |
| Window panel behavior: standalone / real Atlas Object Editor recreated | 69/69, 27/27 |
| Interrupted color gestures: standalone / Atlas | 17/17, 10/10 |
| Storage, dock, color-history and Object discovery Python contracts | 21/21 |
| Selected desktop CI replay | 6/6 (`/tmp/opencode/t332-ci-replay/report.json`) |

`make check test-window-panels test-color-interruption TOOLCHAIN=system`
passed (`/tmp/opencode/t332-make.log`), including both native imports and
48 Rust tests. Additional checks exercised identical saves with a blocked
staging path, a failed changed write leaving the primary byte-identical,
lease contention, rejection of JSON in the binary path, early size limits,
and reuse of a valid binary backup when the primary is oversized or uses an
unsupported version.

The dock model on the baseline failed exactly the two new format checks: it
wrote JSON and accepted JSON at the binary path
(`/tmp/opencode/t332-baseline-dock.log`, exit 1). The candidate passes both.

The hosted window witness also verifies restored hidden group ownership,
the selection-history toggle, the brush preset, all six recent colors with
exact RGB under zero alpha, and explicit reopening of the remembered
Objects folder. These operations do not change the Atlas history or the
published source. This ticket changes the storage format; no layout or
appearance changes were made. Owner acceptance remains under T-250.
