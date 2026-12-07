# Loop measurements (queue item 1)

Measured on the host zig 0.17.1 (the pinned zig 0.17.0 is held, D2).

## Gate windows (recorded with commands in `/data/workspace/tmp/gate/history.jsonl`)

| Window | Command | Ran (s) | Peak (MB) | Exit |
| --- | --- | --- | --- | --- |
| fx-unit-de757d129 | `zig build test`, warm cache | 39 | 1375 | 0 |
| fx-unit-cold-debug | `zig build test --cache-dir <fresh>` | 63 | 1864 | 0 |
| fx-pgso-repro-2ac357b19 | `scripts.pgso all` (uses the pinned-zig shim; depends on D2) | 1400 | 3482 | 1 |

The longest window that does not depend on D2 is the 63 s cold unit run. Under the 30-minute split bar in the queue, no fx window needs splitting.

## Disk (`/workspace/tmp/fx`)

- Before: 67,719,140 KB
- After removing 15 per-attempt caches older than one day (`resend-probe-cache`, `perm-test-cache`, `core-trace-cache`, `cache-d2efd5c5`, `acp-cache`, `rc-test-cache`, `rc-test-cache2`, `rc-test-cache3`, `unit-a674-cache`, `ledger-test-cache`, `body-6ab223db`, `body2-59383418`, `quick-watch-c697a8bd`, `quick-watch-c697a8bdb`, `abort-ebb4eca7`): 48,672,392 KB, about 19 GB freed.
- No process held any of these paths open or as a working directory.

## Update (queue item 1, finished part)

- Stale repo copy removed: `/data/workspace/tmp/fx-9f4` (a two-day-old copy of the repo, not the shared checkout). `/data/workspace/tmp` before 114,618,844 KB, after 114,401,376 KB, freed 217,468 KB.
- Kept on purpose: the repo's `.zig-cache` (37,258,048 KB) is the incremental build cache for the one profile in use. Deleting it would force a cold rebuild of every window, so it stays.
- Per-attempt caches named in the queue (`/workspace/tmp/fx/edge-<commit>`) are no longer present under `/workspace/tmp/fx`; nothing else there is provably this project's over-a-day scratch, so nothing more was removed.
