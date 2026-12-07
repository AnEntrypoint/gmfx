# Unit test parts

`zig build test -Dtest-area=<area>` runs one of twelve parts. Each part below was run through `scripts/gate-ticket.cjs run fx-unit-<area>-7` on the host zig 0.17.1 at 3b95f0d8d-era HEAD (2026-12-07). Durations and peak memory come from the gate history.

| Part | Duration (s) | Peak (MB) | Exit |
| --- | ---: | ---: | ---: |
| minimal | 35 | 1233 | 0 |
| ui | 140 | 500 | 0 |
| core | 555 | 1335 | 1 |
| gateway | 37 | 538 | 0 |
| tools | 36 | 764 | 0 |
| mcp | 86 | 737 | 0 |
| acp | 28 | 803 | 0 |
| usage | 6 | 0 | 0 |
| permissions | 17 | 29 | 0 |
| tooling | 29 | 538 | 0 |
| session | 27 | 499 | 0 |
| runcode | 21 | 544 | 0 |

Every part is under 30 minutes. `core` is the largest; its run reports 8133 of 8162 tests passing, one failed (`core.agent.runtime.tests.finalization_flow.test.processQueuedPrompt terminal outcomes finalize exactly once before optional finish`) and one aborted with SIGABRT (`core.agent.runtime.tests.tool_flow.test.processQueuedPrompt preserves execution when Esc ends a retry or a failure ends the turn`).
