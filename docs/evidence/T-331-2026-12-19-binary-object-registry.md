# T-331: binary Object registry

Linux x86_64, Godot `4.8.stable.official.6b1d9928d`, Rust `1.100.1`.
Baseline: `800f5508` (T-330).

- Source Save, Save As, placement and nested binding operations still publish
  independently of Campaign Save. They use **one writable registry** at
  `Objects/<campaign-file>.atlas-object-index.bin` (`DIAOBJ02`, schema
  `atlas-objects-v2`). `objects.bin` in a campaign generation is a frozen
  checkpoint in the same format, not a second working index.
- Object operations compare the captured digest under the native lease
  before replacing the registry. Campaign Save holds that lease through root
  publication and fails if the working index changed during staging.
  Campaign Open reads frozen rows and never grants a write lease from a
  malformed working index. It does not merge working rows into a checkpoint.
- Copy verifies and preserves typed Object records and source bytes, renames
  the working registry for the destination campaign basename, and omits lock
  files. Standalone Import and linked placement reject Atlas-managed
  directories. Retired JSON names are recognized only for refusal.

## Verification

| Witness | Local Linux result |
| --- | --- |
| Native campaign Save/Open | 148/148, including concurrent Object publication during checkpoint and retry |
| Whole-project / Objects-only Copy | 53/53 and 37/37, including exact frozen/working bytes, 64-bit metadata divergence, cancellation and nested IDs |
| Atlas Object Assets / portable registry | 97/97 and 50/50, including oversized/corrupt/legacy rejection, stale source bytes, lock contention, and rollback |
| Nested graph, Save As policies and native Object ownership | 56/56, 42/42 and 38/38 |
| `make check test-object-sources test-object-drop TOOLCHAIN=system` | Pass: both native imports; 48 Rust tests; T-093 56 model/27 X11; T-120 21 X11; T-271 24 Atlas X11; T-308 40 standalone and 12 Atlas X11 |
| Atlas native Object source manager | 22/22 X11/Mesa |
| Storage and Object documentation contracts | 18/18 |
| Affected desktop CI replay | 19/19 selected steps; `/tmp/opencode/t331-ci-replay/report.json` |

Fail-first: the [baseline](../Tickets/T-330.md) wrote JSON and replaced the
campaign root when a second writer published during scene staging
(`/tmp/opencode/t331-probe-baseline.log`, exit 1). The candidate keeps the
root unchanged and returns `STALE_INDEX`
(`/tmp/opencode/t331-probe-final.log`, exit 0).

T-250 owner acceptance and the exact-head hosted release validation remain
separate gates. The transitional JSON preference stores are T-332.
