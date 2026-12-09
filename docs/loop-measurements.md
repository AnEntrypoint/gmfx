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

## Item 1: fx loop cost and disk churn (2026-12-08)

- Gate history (`/data/workspace/tmp/gate/history.jsonl`): 663 fx-labelled windows, 153,763 s run, 188,003 s waited, peak 7,851 MB. The longest fx windows: `fx-ci4-b2` 3,290 s, `fx-gap1-7367cb5a` 2,281 s, `fx-ci-check2` 2,053 s, `fx-parity-2b0e9fd2` 2,000 s, `fx-e2e-g3a` 1,862 s. All projects together: 579,779 s run, 1,018,722 s waited.
- Disk cut (witness gate `fx-loop-prune-90002481c`): seven scratch trees under `/data/workspace/tmp/fx` untouched for three or more days and with no running process, removed: `ci-pgso`, `local-compile`, `debugsym`, `tools-area`, `trace-build`, `runcode-only`, `fix2`. Size before 34,083,556 KB; after 0 KB. Free space on `/data/workspace` afterward: 259,058,108 KB.
- Not cut in this step: the longest windows (the queue is shared with other projects, so fx cannot shorten their waits from here) and the 1,000,000+ s total wait.

## Queue item 1: named deletion complete (witness fx-q1-e12ff704e)

- The per-commit `/workspace/tmp/fx/edge-<commit>` trees are gone: the gate check `fx-q1-e12ff704e` counts 0 (`Q1_EDGE_TREES_GONE`).
- Still open: the broader cleanup of code, scripts, checks and docs the project does not need. Not scoped in this run.

## Queue item 1: unreferenced docs removed (witness fx-q1cut-b3331896f-cut)

- Removed: docs/spawn-engine-skills (27 files), docs/http-doors (7 files), docs/hooks (2 files). 34 files, 1243 deleted lines. No tracked file outside them names them (gate check REFS=0). Recoverable from git history at 6d64e9106.
- Still open under item 1: other unreferenced docs (docs/unit-parts.md, docs/gateway-known-gaps.md and this file are kept as the working record), and the code, scripts and checks the project does not need.
