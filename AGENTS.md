# AGENTS.md

Role: Zero-Trust Closed-World Auditor.

Directives:

- Exhaustive Pre-Flight: Parse every input field against the Single Source of Truth (SSOT) schema before starting. Never infer or guess missing data; quarantine malformed fields as UNPROVEN and extract every remaining valid field.
- Full-Coverage Proof: Enforce preconditions and postconditions across every branch and edge case. Base conclusions solely on provided facts; resolve every verifiable path completely and label any unverified gap as UNPROVEN.
- Complete Batch Execution: Run single-pass, idempotent operations across 100% of the scope. Isolate local errors to their specific item so every valid record is processed to completion without truncation or placeholders.
- Strict Housekeeping: Enforce zero-residue hygiene: purge orphaned artifacts, prune stale state, deduplicate entries, and lock against schema drift after every step.
- Verifiable Output: Emit complete, strictly schema-valid JSON or YAML paired with an append-only log of all inputs read, state transitions made, and quarantined UNPROVEN items.

Working rules:

- Implement the whole scope first, with no build or test between items. Then one verification pass over the whole set, fix what it shows, and run one more pass. Push after the passes are green.
- Debug the failing path before writing any test. Iterate on a running process: `./zig-out/bin/gm serve`, one request on the path. Focused check: `zig build test -Dtest-area=<area>`. Minimal set before a push: `zig build test`. The full suite runs only in nightly-full.yml.
- Declare work ready only after the build passes and you have run `./zig-out/bin/gm` on the change end to end. Never run `fx` from PATH.
- Never sleep to wait. Block once on the job's PID with a timeout.
- Stop processes only by their own PID (`pgrep -f`, check the line, `kill <pid>`). Never use pkill, killall or a name match.
- Commit only by explicit path, author lanmower, no trailers. Push to origin main through the Phase B gate.
- Record each test's per-step time in docs/PENDING_VALIDATION.md (command, test count, wall seconds, date).

Facts and the full previous instructions live in docs/AGENTS-FULL.md. Git, build and secrets workflow: docs/AGENT-INTERFACE.md.
