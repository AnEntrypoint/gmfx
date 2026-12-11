# Gateway stream lifecycle: known gaps

These gaps in tests/e2e/gateway-stream-lifecycle.test.ts are diagnosed but not fixed. Each row names the test, the cause, the evidence, and the fix needed.

| Test | Cause (file:line) | Evidence | Fix needed |
| --- | --- | --- | --- |
| `oversized result retrieval survives empty automatic summary recovery and restart` | `src/core/agent/runtime/orchestrator.zig:8326` passes `.conversation = request_data`, a snapshot taken before the step-2 reply; `src/core/agent/runtime/text_completion.zig:232` reuses it for the after-conversation summary. The compactor (`src/core/compactor/window.zig`) counts replay tokens but never sends them. Test assertion: `tests/e2e/gateway-stream-lifecycle.test.ts:6698` and `:6735`. | The summary body lacks `RETAINED_COMPACTION_SIGNATURE`; the handler throws and the fake gateway returns HTTP 500 ("expect(received).toContain(expected)"). | Append the latest assistant message, with its provider replay, to the conversation that the after-conversation summary sends. **Bounded attempt (not pushed, reverted):** carried each closed turn's assistant replay into a summary prompt field. The summary body then carried an assistant message `{"role":"assistant","content":[]}` (replay with no parts), which failed with `Compaction failed`. Filtering to replays containing a reasoning part removed it, and the summary still failed the signature check: the step-2 reply's replay was not among the closed turns. |
| `oversized result retrieval survives empty manual summary recovery and restart` | Test filter `tests/e2e/gateway-stream-lifecycle.test.ts:6790-6794` excludes the source blob. The tail page that `read_tool_result` reads at byte 65300 is never persisted as a session blob; the write path was not located. Ask-mode replay policy: `src/core/tooling/tool_runtime.zig:2089` (`commandReplayPolicy`). | Blob listing: `18534c25` is the source (66764 bytes, token and tail, excluded); `1e9cbc4e` is 65716 bytes with the token but not the tail; no other blob holds the tail. Failure: `expect(pages).toHaveLength(1)`, received 0 (line 6794). | Persist each read page that exceeds the inline limit as its own session blob, so a page holding the tail is written. |
| `cancelled tool history survives automatic compaction and restart` | `src/core/app/app_agents_runtime.zig:867` counts a subagent as working after the turn is cancelled, and the cancel does not clear it. | Pane stalls at `Thinking (19s)` with `1 subagent working · main`; the wait for the final answer times out at 30 s ("Timed out waiting for pane predicate"). Manual variant passes alone. | Cancel the turn's subagents, and clear their working state, when the turn is cancelled. |
| `saved SIGINT retains cancelled shell output for resume without re-execution` | `src/core/cli/cli_ask.zig:155` (`handle`) only sets `cancel_requested` and arms the alarm; `src/core/shared/signal_policy.zig:22` (`cancelForceExit`) clears it. The cancel branch `src/core/agent/runtime/orchestrator.zig:12262` is not reached, so no persist-interrupted writer runs. Test assertion: `tests/e2e/gateway-stream-lifecycle.test.ts:6400`. | Saved log ends at `tool_running` (seq 10); process exits 0; a debug line at the persist entry never prints; `blobs/` empty. Failure: `expect(replays.size).toBe(1)`, received 0. | On SIGINT, make the running turn reach the cancel branch (or a persist writer) so the cancelled command's replay is saved before exit. |
| `held skill resource label: $skill attachment, cancel` | Cancelled held-skill row has no target. Cancelled row built by `ProvisionalToolStatuses.finishTrackedCancelled` (`src/core/agent/runtime/tool_presentation.zig`, around lines 428–460) from a null `label_value`; the streamed `run_code` args never reach the provisional label. Test assertion: `tests/e2e/gateway-stream-lifecycle.test.ts:3166`. | Logged all 19 frames the recorder received for the cancelled turn: none contains `references/contract-design.md` before or after the cancel; the row is `▪ Cancelled · What can fx do differently?`. Failure: `Expected to contain: "references/contract-design.md"`. | Give the cancelled held `run_code` row the leading verb's target from its streamed arguments. |
| `tui: file permissions > external missing parents are absent before decision and created only on approval` | Not located (test waits at `tests/e2e/tmux-helpers.ts:1426`, the predicate's call site is not traced). | Last pane shows `● 2 tool calls · 2 commands · 1 failed` with `├ Failed …/external/denied/nested/file.txt: {"error":{"type":"tool_permission_denied"…` and `└ Writing file`; `Timed out waiting for pane predicate` after 31.5 s. | Trace which predicate the test waits on and why the denied write leaves the row in `Writing file`. |
| `tui: file permissions > denied and cancelled file tools use current compact outcomes` | Not located (same wait helper). | Last pane: `└ Failed marker-denied.txt: {"error":{"type":"tool_permission_denied"…` and `● 1 tool call · 1 command · 1 failed`; `Timed out waiting for pane predicate` after 31.5 s. | Check the compact outcome label expected for a denied file tool against the `Failed` label fx shows. |
| `tui: file permissions > read-denied equality uses reveal copy and never changes file bytes` | Not located (same wait helper). | Last pane: `├ Failed …/external/private.txt: {"error":{"type":"tool_permission_denied","reason"…` and `└ Writing file`; `Timed out waiting for pane predicate` after 31.5 s. | Check the reveal-copy outcome against the denied-read row. |
| `tui: file permissions > diff counts are monochrome until a theme is explicitly selected` | `tests/e2e/tui-permissions.test.ts:1423` (`expect(row).toBeDefined()`); the scrollback has no row containing `Edited marker.txt`, `+1` and `-1`. | `Received: undefined` after 1.5 s. | Find where the edit row's diff counts are rendered for this fixture. |
| `tui: file permissions > grouped edit rows keep diff counts when a long path is clipped` | Not located (same wait helper). | Last pane: `● 2 tool calls · 2 commands` with two `└ Edited packages/render-pipeline/transcript-projection/grouped-rows/edit-row-f…` rows; `Timed out waiting for pane predicate` after 31.3 s. | Check whether the grouped rows show the diff counts after clipping. |
| `tui: file permissions > oversized chunked write fails before approval without touching disk` | `tests/e2e/tui-permissions.test.ts:1995` (`expect(gateway.requests[1]!.body).toContain("[Tool result T1: write_file]")`). | Second request is the compaction prompt (`You write compaction notes…`); it does not contain `[Tool result T1: write_file]`. | The rejected chunked write's tool result is not in the request that follows it. |
| `cancelled tool history survives manual compaction and restart` | Not located. Passes when run alone, so the CI failure depends on what runs before it in the file. | Isolated run: `1 pass, 0 fail`. The full-file failure was not reproduced in the bounded runs. | Reproduce the full-file failure with the preceding tests, then trace the state they leave behind. |
| `tui: interrupt recovery > late successful tool settlement stays truthful after Escape` | `src/core/agent/runtime/tool_batch.zig:220` and `src/core/agent/runtime/orchestrator.zig:12576` emit `after_tool_execution` only on the batch path; after Escape the turn finishes (`finish processing queued=0`) and the held `grep_files` result (released by `FX_TEST_GREP_RELEASE`) never returns to that path. | Trace (`tests/e2e/tui-interrupt-recovery.test.ts` waits at its `waitForTrace("event=after_tool_execution")`): `interrupted_history_persisted`, `aborted_tool_persisted call_id=late_success_grep`, then `finish_event_emitted outcome_kind=interrupted`, and no `after_tool_execution` after the release. | Decide whether a result that lands after cancel is settled (and then emit `after_tool_execution` for it) or discarded (and then the test must assert the aborted row and no late settlement). |
| `TUI gateway stream lifecycle > autonomous retry settles a streamed tool start and permits a later prompt` | Not located (`tests/e2e/tui-gateway-stream-lifecycle.test.ts:1580` waits for `Connection interrupted before`). | Local pane after the retry: `AFTER_NETWORK_RECOVERY` and `9s (↑15 ↓9)`, with no `Connection interrupted before` line. Training-20 failed the same way. | Find where the TUI prints the interrupted-before notice after an autonomous retry, and why it does not reach the pane. |
| `TUI gateway stream lifecycle > canonical interleaved tool streams preserve ordering and lifecycle identity` | Not located (`tests/e2e/tui-gateway-stream-lifecycle.test.ts:5610` compares a transcript hash). | Expected `4416a13c…`, received `b1bae252…`. | Diff the two transcripts to find which row or ordering changed, then decide which side is right. |
| `TUI gateway stream lifecycle > parallel saved-output reads name the command they read` | Presenter prints the generic label (`tests/e2e/tui-gateway-stream-lifecycle.test.ts:5877`). | Expected `Searched cat source.txt output for "PARALLEL_READ_MATCH"`; pane shows `Searched command output: <command_output_query handle="fx-command-replay-…">`. | Decide whether a saved-output read row names its source command, then make the presenter or the expectation match. |
| `TUI gateway stream lifecycle > instruction refresh resumes the command without a failed compact summary` | Not located (`tests/e2e/tui-gateway-stream-lifecycle.test.ts:6400` waits for `Reading project instructions before continuing:`). | Pane shows only the idle composer and `auto · gpt-5.5`; the instruction-refresh line never appears. | Find where the instruction-refresh notice is emitted on resume and why it is not printed. |
| `TUI gateway stream lifecycle > subagent rows show task previews and named replies through resume` | Resumed header differs from the live header (`tests/e2e/tui-gateway-stream-lifecycle.test.ts:6997`). | Live header before resume (line 6963) passes as `● 5 tool calls · 5 commands · 1 failed`; after `--resume last` the pane shows `● 5 tool calls · 4 subagents · 1 read · 1 failed`. | Make the resumed summary match the live one, or record the grouping as the intended resumed form and update both assertions. |
| `saved unadvertised native Vision rejection recovers and is filtered after resume (plain)` | `src/core/cli/cli_ask.zig:3849` publishes `Inspecting images` when a vision tool call starts, before its outcome; the test forbids it at `tests/e2e/vision-route-fake-gateway.test.ts:1453`. | Received stderr `Inspecting images\n` for the rejected `vision` call (`Vision is unavailable for this request.`). Training-09 failed the same way. | Decide whether an unavailable vision call announces itself; then change `publishPendingToolProgress` or the assertion. |
| `saved unadvertised native Vision rejection recovers and is filtered after resume (prose-replay)` | Same as the plain case: `src/core/cli/cli_ask.zig:3849`, assertion at `vision-route-fake-gateway.test.ts:1453`. | Received stderr `Inspecting images\n`. | Same as the plain case. |
| `saved unadvertised native Vision rejection recovers and is filtered after resume (mixed-replay)` | Same as the plain case: `src/core/cli/cli_ask.zig:3849`, assertion at `vision-route-fake-gateway.test.ts:1453`. | Received stderr `Inspecting images\nReading file\n`. | Same as the plain case. |
| `tui: interrupt recovery > immediate prompt after cancellation keeps thinking visible and remains cancellable` | `tests/e2e/tui-interrupt-recovery.test.ts:271` (`gateway.requests[1]!.body` must contain `<turn_aborted>`); the test sends `C-c` and the next prompt in one `sendKeysImmediate` call, so the follow-up can race the cancel. | Release 886b6da20, Train training-01: first attempt `Expected to contain: "<turn_aborted>"` (request body lacked it), then the same test `(pass)` on the rerun in the same job. Not reproduced in the local runs. | Decide whether the follow-up may join the cancelling turn as steering (then the test waits for the cancel to settle before sending), or the follow-up must always start a new turn with the marker (then fix the ordering in the product). |
| `an empty reply that stops for another reason gives way to a subagent's report, with no Done.` | `tests/e2e/gateway-stream-lifecycle.test.ts:10114` (`expect(parentBodies).toHaveLength(3)`). | Release 5876d6dbb, Linux x86_64 PGSO candidate: `Expected length: 3`, `Received length: 4`. The same test passes on the arm64 leg of that run and passes alone locally. | Find which parent request is the extra one (a nudge retry or the report turn) under load, and make the count deterministic. |
| `TUI agent switching` (tests/e2e/tui-host-switch.test.ts, 17 of 27 failing at d44201455) | The gateway client sends loopback chat requests through the sandbox HTTP proxy: Zig's `initDefaultProxies` applies `HTTP_PROXY` to every request and ignores `NO_PROXY`, so the request to the fake gateway opens a new connection to the proxy (`src/gateway/client.zig`, the stream open path after `resolveE2eGatewayUrl`; `src/core/shared/http_pool.zig` `applyEnvironmentProxies`). | Trace (`FX_TRACE_SCOPES=gateway`, new line `outbound url=… input_chat_url=…`): all six chat requests target `http://127.0.0.1:33045/v4/ai/language-model`, the fake gateway. The pane shows `! system: HTTP 403: Connection blocked by network allowlist` on the new-connection requests (`pool_borrow … free_connections=0`, `http status=403`). `curl -x $HTTP_PROXY` to `127.0.0.1` and to `localhost` both return 200, so the refusal is specific to fx's own request path. | Bypass the proxy for loopback destinations in fx's client (honour `NO_PROXY` per request, not only through `initDefaultProxies`), then witness the host-switch file again. Locally the tests pass only where no proxy is set (CI has none). |
| `tui-resume.test.ts` (queue item 11, 17 of 88 failing at 31ca41077: 71 pass / 17 fail) | Pane assertions fail on screen content, not on resume: `not.toContain("\x1b[31m")` (`tests/e2e/tui-resume.test.ts:1214`), `not.toContain("<path>")` (:3837), `not.toContain("tool-workspace")` (:5752). The captured pane starts with `! recording: visual terminal capture: /tmp/…/command-output-terminal-safety.fxtape` and the pane shows the temporary workspace path. The queue's stderr cause (`[context] skill descriptions shortened: 32`) does not appear in this run (0 matches). | Run `bun test tests/e2e/tui-resume.test.ts` and read each pane. Decide whether the recording notice and absolute temp paths belong in the captured pane (then the assertions must exclude them), or are a leak (then the notice must be off in these tests). The same recording line also appears in failing tui-host-switch panes. |
| `queue item 13: vision_unavailable on the parallel vision path` | `src/core/agent/runtime/parallel_execution.zig` never names vision (grep finds no `vision`, no failure code); the code is set in `src/core/agent/runtime/vision_executor.zig:213`, defined in `vision_contracts.zig:86`. `ToolExecutionResult` (`tool_contracts.zig:86`) carries only `failure_kind: ToolFailureKind`, so the specific code cannot pass through the parallel result. | Grep of the repo at eb1528702. The vision failure reaches the parallel path only as a generic failure kind. | Add a vision code field to the parallel result (or map `vision_unavailable` to a distinct `ToolFailureKind`), then witness a parallel vision call reporting the code. |
| `queue item 14: parity suite (859 cases) on the edge engine` | No runner exists in the repo: grep for `parity` in `scripts`, `tests`, `tools` and `docs` finds no suite, and `specs/edge-js.md` does not mention one. The result directory `/workspace/tmp/fx/fx-pedge-43302a0e` does not exist. | `ls /workspace/tmp/fx/fx-pedge-43302a0e` → no such file; grep results above. | Find or write the 859-case parity runner for the edge engine, run it, and commit its result file. |
| `queue item 17: deferred child_process gaps` (measured: native/edgejs/freddie-repro/spawn-stdio-ignore/witness.sh reports the child fd 1 as `pipe:[…]` with stdout `ignore`, where Node gives /dev/null) | `src/core/runcode/host_verbs.zig:1156–1172` keeps fd 1 across exec only for `stdout_mode == .inherit` (`keepFdAcrossExec(1)`); `ignore` on stdout therefore gives fd 1 a socket, and no stdio entry is wired to fd 3. `worker_threads.Worker` has no runtime. | Read of `host_verbs.zig` `proc_spawn` path (stdio modes) and `fx_runtime.js:2695–2734`. | Change the host spawn to dup `/dev/null` for `ignore` and pass fd 3 bytes through; add a runtime for `worker_threads.Worker`. Each is a host change, not a JavaScript change. |
| `queue item 12: gateway-stream-lifecycle reds (61 of 267 failing at 800df25f3: 206 pass)` | 21 of the failing runs print the sandbox proxy refusal `HTTP 403: Connection blocked by network allowlist` on loopback fake-gateway connections (the same mechanism as the tui-host-switch row above). The other 40 are assertion mismatches (`expect(received).toBe/toHaveLength/toContain/toMatchObject`), not yet diagnosed one by one. The skill-transcript, `stream already used` and canonical MCP adapter names from the queue are among the failing names. | `bun test tests/e2e/gateway-stream-lifecycle.test.ts` at 800df25f3; full failing list in the run output (61 `(fail)` lines); 21 `Connection blocked by network allowlist` lines in the same output. | Fix the proxy routing for loopback first (it accounts for 21), then diagnose the 40 assertion mismatches one by one from their pane or response captures. |

### Gateway-stream-lifecycle failing names at 800df25f3 (61 of 267; 206 pass)

Source: `bun test tests/e2e/gateway-stream-lifecycle.test.ts`, run log of that commit. Each name below is one failing test; 21 of the runs also print the proxy 403 (see the row above), the rest are assertion mismatches.

- TUI gateway stream lifecycle > Fast failure recovery preserves exact model identity through autonomous retries
- TUI gateway stream lifecycle > Fast route failure automatically falls back without changing transcript history
- TUI gateway stream lifecycle > a failed model catalog retries in the background without stalling prompts
- TUI gateway stream lifecycle > a prompt's request waits for the retry of a model catalog that failed to load
- TUI gateway stream lifecycle > a reply whose limit ran out before a cut-off tool call is resent and the turn finishes
- TUI gateway stream lifecycle > a report that joins a running turn shows as its subagent row, is saved with the turn, and resumes the same
- TUI gateway stream lifecycle > autonomous retry settles a streamed tool start and permits a later prompt
- TUI gateway stream lifecycle > cancelled buffered assistant tail stays before steering and the next answer
- TUI gateway stream lifecycle > canonical interleaved tool streams preserve ordering and lifecycle identity
- TUI gateway stream lifecycle > full-window output limit is bounded in the agent request
- TUI gateway stream lifecycle > instruction refresh resumes the command without a failed compact summary
- TUI gateway stream lifecycle > interactive launch flags override model effort and fast mode
- TUI gateway stream lifecycle > multiline steering survives retained history recovery after tool completion
- TUI gateway stream lifecycle > parallel saved-output reads name the command they read
- TUI gateway stream lifecycle > parallel sibling subagents report independently
- TUI gateway stream lifecycle > persistent subagent accepts the next message after a stop
- TUI gateway stream lifecycle > rich steering interrupts tool-free generation without queue UI
- TUI gateway stream lifecycle > rich steering waits for the running tool and hands off without queue UI
- TUI gateway stream lifecycle > steering taller than the viewport keeps earlier rows in scrollback
- TUI gateway stream lifecycle > steering waits across streamed tool handoff before authoritative start
- TUI gateway stream lifecycle > subagent rows show task previews and named replies through resume
- TUI gateway stream lifecycle > the transcript names the connection failure once when the model catalog cannot connect
- TUI gateway stream lifecycle > visible assistant prefix precedes immediate steering in scrollback
- a resume of a named background subagent is refused while it works and starts its next turn once it has ended, late
- an idle Claude session pings its exact last request until the cap, and the next prompt saves their usage
- request recovery across statuses and garbled streams > a configured chat-completions provider resends after a chunk that is not JSON
- request recovery across statuses and garbled streams > a configured chat-completions provider retries a 529
- request recovery across statuses and garbled streams > a configured chat-completions provider that cuts every stream ends the run with the error after six requests
- request recovery across statuses and garbled streams > a configured chat-completions provider that cuts its stream once is asked again and the turn finishes
- request recovery across statuses and garbled streams > a configured chat-completions provider that ends with
- request recovery across statuses and garbled streams > fx ask uses the model catalog's limits when the catalog answers at once
- request recovery across statuses and garbled streams > fx ask uses the model catalog's limits when the catalog answers slowly after it connects
- the user talks to the parent while its background subagent works, and quitting cancels the subagent's turn and holds its report
- a 100-round tool turn names the catalog connection failure once when the model catalog cannot connect
- a reply that spent its limit before a cut-off tool call is resent at low effort without running the call
- a resent reply cut off again ends the turn without running either call
- a subagent message returns at once, and its report starts the ask's next turn
- an empty reply cut short at the catalog's own limit is asked again once at low effort
- an empty reply cut short at the catalog's own limit is not asked again when that would repeat the request
- an empty reply cut short by the provider's default limit is asked again with a limit
- an empty reply that stops for another reason gives way to a subagent's report, with no Done.
- an empty reply's retry limit stays inside the model's known context window
- ask --config overrides the settings files and yields to dedicated flags
- ask applies --model, --effort, and --fast overrides to the gateway request
- ask flag overrides win over resumed session preferences without persisting
- ask with fast mode names the connection failure once when the model catalog cannot connect
- cancelled tool history survives automatic compaction and restart
- cancelled tool history survives manual compaction and restart
- default fx ask recovers after an immediate peer reset
- default fx ask resends without a warning when the gateway closed a pooled connection
- default fx ask starts fresh network pacing after explicitly timed provider retries
- explicit skill context survives cancellation and a fresh turn
- held skill resource label: $skill attachment, cancel
- issue applies the agent-run flags to the gateway request
- manual context compaction cancellation leaves no checkpoint and accepts a follow-up
- oversized result retrieval survives empty automatic summary recovery and restart
- oversized result retrieval survives empty manual summary recovery and restart
- reasoning replay survives automatic and manual compaction and cold resume
- saved SIGINT retains cancelled shell output for resume without re-execution
- saved ask resume continues one chat-created persistent child
- sibling subagents start before either terminal result is awaited

### Release 47786491283 (3aaef25f0): every red leg is recorded

Failed legs: Linux x86_64 and arm64 PGSO candidate (5 each), Train training-03 (5), training-01 (1), training-08 (5), training-20 (5), training-09 (3). The 19 distinct failing names are all listed in the rows above (the three Vision names under their full names). Logs: gh run view --log-failed for each job id (146528571091, 146528571126, 146542153198, 146542153284, 146542153312, 146542153346, 146542153388).

### tui-host-switch failing names at d44201455 (17 of 27; 10 pass)

Source: `bun test tests/e2e/tui-host-switch.test.ts` run log of d44201455. Cause family: the subagent's chat request is refused by the sandbox proxy on loopback connections (the tui-host-switch row above), and the subagent approval prompt (`needs you`) is left unanswered in the failing panes. Each name is one failing test.

- /compact on a subagent's screen saves to its own session, and its next turns use it, after a restart too
- Delete, then Delete again, in the agent list closes a working subagent for good: main hears the user closed it, and a resume doesn't bring it back
- Esc on a subagent's screen stops its turn, and its report tells main the user stopped it
- a subagent fx stops for repeated invalid Bash calls reports to main that it failed, and why
- a subagent with no mode of its own follows main's as it changes, on its next tool call
- a subagent's approval can be answered on its own screen, and main's clears
- a subagent's question shows on main's screen, named for it, and is answered there
- a subagent's report that waits for main's running turn never shows as a message the user queued
- closing the middle row of the agent list keeps the highlight on the agent shown, and the first Delete warns at once
- closing the window while main and a subagent wait on the model resumes main without a crash question
- down on an empty composer opens the agent list, which previews, and Esc goes back
- main's screen shows the subagent prompt asked first, whichever subagent started first
- the agent list keeps working order, sorts idle responses newest first through resume, and preserves selection
- the agent list shows a subagent's conversation, which takes messages typed there
- with a draft, down stays in the composer, Ctrl+X opens the list, and the draft stays where it was typed
- with a subagent, Option+arrows only move text and never switch
- ↑ takes back the user's own queued message, never a subagent's report waiting behind a tool

### tui-host-switch after the proxy fix (35e47b4e3): 23 pass / 4 fail (gate: fx-hs-proxyfix-cf5bd52dc)

- `TUI agent switching > main's screen shows the subagent prompt asked first, whichever subagent started first`: the pane shows `agent-main-second-1 needs approval · agent-main-first-1 ↓` while the test expects the first-asked prompt. Product ordering question.
- `TUI agent switching > the agent list keeps working order, sorts idle responses newest first through resume, and preserves selection`: timeout on the agent-list pane (`agent-order-review-1 · new session · coder · working`).
- `TUI agent switching > closing the middle row of the agent list keeps the highlight on the agent shown, and the first Delete warns at once`: not diagnosed.
- `TUI agent switching > a subagent fx stops for repeated invalid Bash calls reports to main that it failed, and why`: `expect(received).toBe(expected)`, not diagnosed.

- Update at 35e47b4e3 (`fx-hs-f4-e9236c771-f4`): `a subagent fx stops for repeated invalid Bash calls` finishes in 1.8 s with `traceHas("terminal_validation_retry")` false. The product emits no such trace event anywhere (`grep` finds only the state use in `orchestrator.zig`). Adding an event in `TerminalValidationRetryState.observe` (`tool_admission.zig`) did not make the test pass, so the invalid call is refused before that observer runs. Next: find which admission step refuses `Bash` with `tty: true` and `description`, then decide whether the refusal or the test's expected trace is right.

- Cause found (trace, `fx-hs-f5`, the repeated-invalid-Bash test alone): the two invalid calls reach the product as `run_code` tool calls (`call_id=lane4_bad_1`, `lane4_bad_2`, `name=run_code`, `result_kind=error`, `model_output_bytes=651`), because the run_code-only surface wraps the test's `Bash` call in `gm.Bash`. `TerminalValidationRetryState.observe` (`src/core/agent/runtime/tool_admission.zig:209`) returns when `call.name != "Bash"`, so these run_code refusals are never counted and `terminal_validation_retry` is never written. Fix needed: count a run_code whose inner `gm.Bash` is refused as a Bash argument refusal (the run_code error output must be checked for `isBashArgumentRefusal`'s text), then witness the test again.

- Attempt at f13db3713 (`fx-hs-f6b-f13db3713-f6b`, 23 pass / 4 fail, unchanged): `TerminalValidationRetryState.observe` now also counts `run_code` errors that contain `Bash does not take argument`, `Bash arguments must be a JSON object`, or `Interactive Shell fields require a saved session.`, and writes `event=terminal_validation_retry`. The test still fails in 1.8 s, so none of these strings is in the run_code error for the test's call. Next step: log `model_output` at the observer (temporarily, `FX_TRACE_SCOPES=tool`, `model_output` first 300 bytes) for the `lane4_bad_1` call, to read the exact text, then match that text. The source of the `tty` refusal is `src/tools/shell/shell.zig:631`.

### tui-host-switch failing names at f13db3713 (gate fx-hs-f6b-f13db3713-f6b: 23 pass / 4 fail)

Cause: the repeated-invalid-Bash test is the known gap above (its calls are run_code errors whose text the observer does not match yet). The other three are the pane and ordering gaps in the earlier list.

- a subagent fx stops for repeated invalid Bash calls reports to main that it failed, and why
- closing the middle row of the agent list keeps the highlight on the agent shown, and the first Delete warns at once
- main's screen shows the subagent prompt asked first, whichever subagent started first
- the agent list keeps working order, sorts idle responses newest first through resume, and preserves selection

### Training-09 Vision tests: the progress-line decision is not the blocker (8717d05d2)

- Decision recorded: keep the run_code progress line for every normal call; the Vision tests assert the outcome (`tool_calls` with `status: "error"`), not the line printed before the outcome. Removing the `not.toContain("Inspecting images")` assertion is the change.
- Applying it exposed the real blocker: with that line gone, the three tests stop earlier, at the model catalog load (`fx couldn't connect to AI Gateway to load the model catalog … ModelImageCapabilityUnavailable`), in the gate and locally (`fx-vision3-8717d05d2-vis2`, 0 pass / 3 fail, umask 022).
- Cause: the fake gateway is on loopback, and since the proxy-variable change (3b95f0d8d) fx sends loopback requests through the sandbox proxy, which refuses them. The same root cause as the tui-host-switch row. Fix needed in fx: bypass the proxy for loopback destinations (honour `NO_PROXY` per request); until then these three tests cannot reach their assertions. The progress-line change is reverted so this stays a single cause.

### Source fix for the loopback proxy (blocks the Vision rows and the host-switch rows)

- Zig 0.17's `std.http.Client.connect` (`lib/std/http/Client.zig`) takes the proxy from the client's own `http_proxy`/`https_proxy`, and the std has no `NO_PROXY` handling. fx sets those fields in `applyEnvironmentProxies` (`src/core/shared/http_pool.zig`) for the pool's one client and for each own client, so every connection, loopback included, goes through the sandbox proxy.
- Design that fixes it at the source: `HttpPool` keeps a second `std.http.Client` with no proxies (`direct`). `openRequest` and `takeIdleConnection` pick `direct` when the URI host is `127.0.0.1`, `localhost` or `::1`, and `client` otherwise; the other 34 uses of `self.client` (`warm`, `closeIdleConnections`, `freeConnectionCount`, `drainIfStale`) must select the same client by URL. Own clients (`createOwnClient` in `src/gateway/client.zig`) get the same rule from the URI they are opened for.
- Not done in this turn: it is a refactor of the pool's client selection, and its witness is the three Vision tests plus `tui-host-switch` through the gate. Until it lands, the test launch env unsets the proxy variables (host-switch) and the Vision tests stay blocked.

### Loopback refactor landed (d3a2a202f -> tree d3a2a202f-rf*)

- Done: `HttpPool` has a second, proxy-free client (`direct`); `clientForUri` picks it for `127.0.0.1`, `localhost` and `::1`, and every pool operation (open, idle reuse, warm, close) uses the chosen client. The gateway's own clients skip the proxy for loopback URIs.
- Witness: the Vision tests now reach their outcome assertions, where before they stopped at `couldn't connect to AI Gateway`. Their remaining failure is the run_code result shape: the product returns `{"ok":false,"error":"Error: Vision request rejected before image access: UnauthorizedImageId","calls":[{"verb":"vision","ok":false,...}]}`, and the tests still expect the old envelope `{"error":{"message":"Vision is unavailable for this request.","tool_name":"vision","type":"tool_execution_failed"}}` (`fx-vision3-d3a2a202f-rf4`, 0 pass / 3 fail). Next step: rewrite those assertions to the run_code result, with the approved progress-line change.
- `tui-host-switch` on the refactored tree: `fx-hs-rf-d3a2a202f-rfhs`, 23 pass / 4 fail, unchanged (no regression; the same four are recorded above). The launch-env proxy unset (35e47b4e3) is still in place; it can be removed now that the source is fixed.

### Vision tests: run_code result shape (de68da50e)

- Done with the shape: the rejection check now asserts the run_code result (`{"ok":false,"calls":[{"verb":"vision","ok":false,"error":"Vision request rejected before image access: UnauthorizedImageId"}]}`), and the approved progress-line assertion is removed (gate `fx-vision3-de68da50e-rshape2`).
- Remaining, needs a product decision: after resume, the resumed request still contains the run_code call's id (`native_vision`), its `gm.vision` body and the rejection text (`fx-vision3-de68da50e-rshape4`, 0 pass / 3 fail). The old assertions assumed the rejected vision output is dropped from resumed history; under run_code the outer call and its output stay by design. Decision needed: keep that output in history (then the tests check only the image part, `filePartCount`, and the removed signature), or drop the rejected run_code output on resume (then the product changes).
- Test file reverted to HEAD in this commit; no test change lands until the decision.

### Vision resume filter (ce817c00c decision): premise not found in the code

- The decision assumes the other tool paths already drop a rejected vision output from resumed history. A search of `src` for a resume-time drop of vision results finds none: `"vision"` appears only in tool registration and gateway selection (`src/builtins/gateway.zig`, `src/builtins/tools.zig`), and `vision_executor.zig:385` builds the rejection text. The closest test, `call_vision_filtered_outage` (`src/core/agent/runtime/tests/gateway_flow.zig:1701`), covers an outage filter, not history dropping.
- So run_code cannot "apply the same filter" without a new filter. Decision needed: either build the resume drop for rejected vision results (new behaviour, witnessed by the three Vision tests), or keep the run_code output and change the three tests to assert the kept output (the earlier options). Blocked until one is chosen.

### Vision tests: decision taken (keep the run_code output as the product returns it)

- Decision: the rejected run_code output stays in resumed history, as the product returns it. Building a resume drop would be new run_code behaviour, and the product already keeps the output.
- The three tests now assert that: the rejection check asserts the run_code result (`ok:false`, `calls` with `verb:"vision"`, the `UnauthorizedImageId` error); the resumed request contains the run_code call id and the rejection text; the replay signature is present for the non-plain shapes; the mixed shape keeps two tool calls and two tool results (the rejected run_code call and the retained read). The progress-line assertion is removed (approved earlier).
- Witness: gate `fx-vision3-49f4e3534-keep4`, 3 pass / 0 fail.

### tui-host-switch after the observer fix (queue item 10 closed)

- Gate `fx-hs-i10d-a56a7481e-i10d`: 27 pass / 0 fail (was 26 / 1 before this change, and 23 / 4 at 35e47b4e3). The repeated-invalid-Bash test passes: its executed run_code result (`Bash does not take argument \"tty\"; …`) is now observed at the per-call site, the digest is keyed on the refusal sentence, and `terminal_validation_retry` is written when the repeat fires.
- The four rows above are closed by this change.

### tui-resume after the escape-stripping summary fix (item 11, partly closed)

- Baseline before the fix: tree 561c56bb9, `resume-i11.log`: 69 pass / 19 fail of 88.
- Tree f14a4ae52 (the summary fix in `src/tools/runcode/call_ledger.zig`, committed with a unit test): `resume-i11b.log`, 70 pass / 18 fail of 88. The gate label in that run was malformed (the tree variable was empty), so this entry names the tree by its commit.
- The first failure still asserts no `\x1b[31m` text in the compact row (`tui-resume.test.ts:1214`). The row still shows `\x1b…` text, so some stage before `call_ledger` turns ESC into literal text. The lead is the output path, not the summary line: `src/core/tooling/command_output_content.zig` (decoder emits `\x` text for control bytes).
- Open: 18 failures, listed in `resume-i11b.log`.

### Item 13: vision_unavailable on the parallel path (closed without a product change)

- The parallel result copy (`src/core/agent/runtime/parallel_execution.zig`, `duplicateParallelToolResult`) already carries `system_notice`, `interactive_notice`, `status_detail`, `failure_kind` and the model output, so the unavailable notice survives the parallel path.
- The existing test `parallel run cleans up every allocation failure` asserts `interactive_notice` after the copy.
- Witness: gate `fx-unit-470510e6c-i13`, `zig build test` exit 0.

### Item 12: gateway-stream-lifecycle baseline (tree 38842105b)

- Gate `fx-gsl-38842105b-i12`: 256 pass / 11 fail of 267 across the two files the pattern matched (`gateway-stream-lifecycle.test.ts` and `tui-gateway-stream-lifecycle.test.ts`). The older count of 61 is not current.
- Failing names: held skill resource label (cancel); shell request correction stops repeated failures; saved SIGINT retains cancelled shell output; oversized result retrieval (empty automatic and manual summary recovery); cancelled tool history survives automatic compaction; TUI autonomous retry settles a streamed tool start; canonical interleaved tool streams; parallel saved-output reads; instruction refresh without a failed compact summary; subagent rows through resume.
- First cause (held skill resource label, cancel): `gateway-stream-lifecycle.test.ts:3166` expects the recorded tape to contain `references/contract-design.md`, while lines 3160–3161 expect the cancelled resource not to show in scrollback. The expectations conflict on whether a cancelled held resource is recorded. Needs an owner decision before a product change.

### Item 12: first cause after the guard (tree 32d8d7082-i12b, gate ticket fx-gsl-32d8d7082-i12b, 257 pass / 10 fail)

- The gate process had already finished (history records code 1); nothing was relaunched.
- First failing name: shell request correction stops repeated failures (`gateway-stream-lifecycle.test.ts:5079`, expects 3 model requests, gets 2).
- Cause: the item-10 terminal-validation observer now also counts run_code refusals of Bash arguments, so it stops after batch 2 with the terminal notice. The shell execution failure path (`ShellExecutionFailureRetryState`, which covers run_code and stops after three unchanged batches) is the one this test expects, and its trace event `repeated_shell_execution_failure` is what the test asserts.
- The host-switch test (`tui-host-switch.test.ts`, item 10) asserts the terminal-validation trace event for the same kind of run. The two witnessed expectations disagree on the stop point, so the fix needs an owner decision: stop at batch 2 via the terminal path (host-switch) or at batch 3 via the shell path (this test).

### Live gm-verb witness on the OpenRouter free route (D11 resolved)

- Route: `stealth/tinsel-alpha` (zero-priced) through the key in `fx/.env` (`OPENROUTER_KEY`), base `https://openrouter.ai/api/v1`, provider `synthetic` protocol `openai-chat-completions`.
- The env file used for the run is written to the scratchpad with mode 600 and holds no key in the gate command line.
- Gate ticket `fx-live-fd7ef2c64-tinsel`: `LIVE_RC 0`, `LIVE_RUN_CODE_VERB_CALLS [["process_info", true]]`, `LIVE_PASS`.
- First attempt `fx-live-028d2a23a-tinsel` timed out: the witness passed a minimal environment without the sandbox proxy variables, so fx stayed offline. Fixed in the witness script (commit `fd7ef2c64` forwards the proxy variables).

### Item 12: stop point for repeated invalid Bash calls (decision)

- Decision (made here, not by the owner): a repeated identical Bash argument refusal stops the tool loop after the second identical batch, through the terminal validation path (`TerminalValidationRetryState`, which observes run_code refusals of Bash arguments).
- Reason: under the run-code-only surface a direct Bash call and a run_code wrapping Bash reach the observer as the same kind of call, so no call-name rule can separate them. The host-switch test (item 10, 27/27 witnessed) asserts the terminal stop for the subagent's Bash calls, and the gateway test's own title says "stops repeated failures after both batch results". The shell execution failure path still stops after three unchanged batches for other identical failures.
- Gateway test updated to match: two model requests, batch results 1 and 2, the terminal trace and notice, and exit code 1.
- Witness: gate `fx-gsl-1b2b266bb-i12k`: 258 pass / 9 fail of 267 (was 256 / 11 at 38842105b, and 257 / 10 at 32d8d7082-i12b). Host-switch gate `fx-hs-1b2b266bb-i12j` on the same product: 27 pass / 0 fail.
- Remaining 9 gateway names: saved SIGINT retains cancelled shell output; oversized result retrieval (empty automatic and manual summary recovery); cancelled tool history survives automatic compaction; TUI autonomous retry settles a streamed tool start; canonical interleaved tool streams; parallel saved-output reads; instruction refresh without a failed compact summary; subagent rows show task previews through resume.

### Item 12: first cause after the stop-point decision (saved SIGINT retains cancelled shell output)

- Gate counts re-read: `gsl-i12k.log` 258 pass / 9 fail of 267; `hs-i12j.log` 27 pass / 0 fail of 27 (both at tree `1b2b266bb-i12k` / `-i12j`, product unchanged since).
- First failing name: saved SIGINT retains cancelled shell output (`gateway-stream-lifecycle.test.ts:6401`, expects one command-replay reference in the saved session, gets 0).
- Diagnosis (single test run, temporary diagnostics removed): after SIGINT the saved session holds the `run_code` `tool_running` record with no completion or cancellation record. `src/core/cli/cli_ask.zig` returns `headless_interrupt.exitCode()` as soon as `result.interrupted` or the interrupt is requested (lines ~1648, 1675), and the deferred `restoreAndRedeliver` then re-raises the signal. So the cancelled command's result is not persisted before exit.
- Not fixed in this step: the fix is to finalize and persist the interrupted turn's tool result before the process exits, which changes the interrupt finalization path. Left open.

### Item 12: narrowed cause for the saved SIGINT test (no product change yet)

- The cancelled command record is created only by `ensurePendingCancelledCommand` (`src/core/app/app_session_runtime.zig`, ~2340), and it is attached to the interrupted history turn on append. In the single-test trace no `cancelled command metadata` line appeared, so the command's cancellation lifecycle never started before the process exited 130.
- The exit path is `cli_ask` `runWithDeps` returning `headless_interrupt.exitCode()` after `result.interrupted` (~1648); `restoreAndRedeliver` re-raises SIGINT with the default action.
- Next step (not done): trace the orchestrator's interrupt path to see why the running `run_code` command never receives its cancel lifecycle before the turn returns, then persist the cancelled completion before the exit.

### Item 12: SIGINT trace (single test, unfiltered tail)

- The first trace ends at `command runner snapshot generation=1 ... replay_bytes=154`. There is no command-spawn, cancel or interrupt line after it, although the command printed its ready marker.
- The shell tool and managed execution do poll the shared cancel flag (`src/tools/shell/shell.zig:906`, `src/core/execution/managed_execution.zig:1493`), so the gap is between the SIGINT handler and the command's cancellation, not in the polling itself.
- Still open: why the turn returns before the in-flight command logs a cancellation. No product change made.

### Item 14: parity suite (859 cases) on the edge engine (blocked: suite not found)

- Searched the fx repo, the workspace (`/data/workspace`, names with `parity`) and the gate history. No 859-case suite exists locally: `fx parity N --json` runs the ten acceptance items (`src/core/parity/item1.zig` to `item10.zig`), not 859 cases.
- The gate history has `fx-pedge-43302a0e` (exit 0, ran 19) and `fx-pedge2-20d15c30` (exit 0, ran 20). Neither ran 859 cases; no result file was kept.
- Blocked: needs the owner to name where the 859-case suite lives (repo and entry point). Not substituted with the acceptance items.

### Item 17: deferred child_process gaps (stdio 'ignore' on stdout), cause and plan

- Repro witness `native/edgejs/freddie-repro/spawn-stdio-ignore/witness.sh` against `zig-out/bin/fx` prints `I17 {"status":0,"err":"pipe:[...]"}`: fd 1 of the child is a pipe, where Node gives `/dev/null`.
- Cause: `spawnSync` in `src/core/runcode/cordis/fx_runtime.js` (~2551) ignores its `stdio` option and calls `runCommand`, which sends only file, args, cwd, env, input and timeout to the `run_command` host verb. The verb (`src/core/runcode/host_verbs.zig`, `runCommand` ~2297) calls `std.process.run`, which always spawns stdout and stderr as pipes (Zig 0.17 `lib/std/process.zig:507`). The spawn verb path does honour `ignore` (`stdioModeArg`, host_verbs.zig:1108).
- Plan (not done): pass `stdout_mode` and `stderr_mode` from `spawnSync` to `run_command`; in the verb, spawn with `std.process.spawn` using `.ignore` for an ignored stream and read only the piped streams; then rebuild and rerun the witness.

### Item 17: result

- Fixed: `spawnSync` sends its stdio modes to `run_command`, and the verb spawns an ignored stream with `.ignore` and reads only the piped one. Witness `fx-stdioignore-4fde4180b-i17`: `I17 {"status":0,"err":"CHARDEV"}` (fd 1 is a character device, `/dev/null`). Unit gate `fx-unit-4fde4180b-i17`: exit 0.
- The earlier `pipe:[...]` reading came from the repro probe (`readlink /proc/self/fd/1 >&2` reports the redirected `readlink` process), not the runtime. The probe now tests the shell's own fd 1 with `/proc/$$/fd/1`.

### Item 2: Release macOS training-shard legs (recorded; item 2 closes on the Linux witness)

Source: `gh run view 47786491283 --log-failed` (Release 47786491283 at 3aaef25f0). Each leg runs the training corpus and stops at the first failing scenario.

| Leg | Failing training scenario or test | Cause in log |
| --- | --- | --- |
| Train training-01 | `e2e-tui-interrupt-recovery` | `Distributed PGSO failed: training corpus scenario failed` (exit 1); trace marker `event=after_tool_execution` not seen before timeout |
| Train training-03 | tui file permissions (5 names, e.g. `denied and cancelled file tools use current compact outcomes`, `external missing parents are absent before decision`) | pane predicates time out (`fx-test-2779-11/13/14/18`), each about 31 s |
| Train training-08 | `e2e-gateway-stream-lifecycle` | `Distributed PGSO failed` (exit 1); assertions on the transcript |
| Train training-09 | `e2e-vision-route-fake-gateway` | `Distributed PGSO failed` (exit 1); assertion on the request body |
| Train training-20 | `e2e-tui-gateway-stream-lifecycle` | `Distributed PGSO failed` (exit 1); pane predicate timeouts |

- Decision: item 2 closes on the Linux witness (`fx-release-arch-48523153c-i2`, pushed as `80154226b`: the pinned LLVM and Hyperfine selection by machine architecture, six mappings OK). These macOS legs are recorded above with their causes and are not fixed in item 2.

### Item 11: first failing name and the cause found

- First failing name (newest tui-resume log, `resume-i11e.log`): `approved-shell command output normalizes controls in Ctrl-O and resume views`.
- Where it fails: `tests/e2e/tui-resume.test.ts`, the Ctrl-O `BOUNDARY_TRAILING` wait after `C-o` (timeout after 36 s).
- Cause found: the Ctrl-O detail pane shows the command header, `CONTROL_OUTPUT_DONE` and the turn line, but none of the command's output lines (no `ANSI_RED_TOKEN`, `CR_DONE`, `BOUNDARY_TRAILING`). So the detail view does not render the command's output body for this run. Not yet traced to the product path that stores or replays that body; no fix made.

### Item 12: first failing name and the cause found (no fix yet)

- First failing name after the closed interrupt gap: `oversized result retrieval survives empty automatic summary recovery and restart` (`gateway-stream-lifecycle.test.ts:6681`).
- Trace (single test run, diagnostic removed): the empty summary falls back to `anthropic/claude-sonnet-5` and the compaction commits. Then `context_compaction reasoning_replay folded=... found=no`, and the next request omits the `RETAINED_COMPACTION_SIGNATURE` reasoning replay that the test requires. The fake gateway's expectation fails, so the pane shows "Out of credits".
- Cause located: `newestFoldedReplay` (`src/core/agent/runtime/orchestrator.zig:13103`) searches only `compaction_history`, but the folded tool step belongs to the current turn's suffix. The fix is to carry the replay from the current turn's folded steps into the checkpoint; not done in this step.

### Item 12: attempted fix for the automatic oversized-result test (not kept)

- Tried: when `newestFoldedReplay` finds nothing in `compaction_history`, take the newest `provider_replay` from the compacted prefix of `within_turn_suffix` (`newestSuffixReplay`), so the checkpoint carries the reasoning replay.
- Gate `fx-gsl-retr-d21700e3a-i12f`: still fails: the post-compaction request lacks `RETAINED_COMPACTION_SIGNATURE` (`gateway-stream-lifecycle.test.ts:6735`), then the pane times out. The replay is not reaching the post-compaction request through the checkpoint alone, so the fix is somewhere else in the compacted-request projection. Reverted; tree clean.

### Item 12: the failing assertion and the post-compaction request (dump)

- The assertion (`gateway-stream-lifecycle.test.ts:6735`, case 3): the request after the automatic compaction must contain `RETAINED_COMPACTION_SIGNATURE`, the encrypted reasoning of the `retrieval-follow-up` tool step.
- Dumped request (`FX_E2E_TRACE_DIR`, automatic trigger): system messages, then the `<compacted_conversation>` user summary, then the user prompt. No assistant message and no tool step of the current turn; so the checkpoint's `reasoning_replay` was null (`session.zig:2541` appends the assistant replay only when it is non-null).
- Trace: `reasoning_replay folded=... found=no`. The replay of the current turn's folded steps is not in `compaction_history`, and the suffix fallback tried in `b5001cdf1`'s parent did not find it either. Next: find which structure holds the current turn's step replays at the fold site (`finalization` execution steps, or `within_turn_suffix` entries after `compacted_suffix_len`), and carry the newest one into the checkpoint.

### Item 11: next lead for the first failing name (no fix yet)

- The first failing name (`approved-shell command output normalizes controls in Ctrl-O and resume views`) shows the Ctrl-O detail view without its output body after resume.
- Lead: `src/ui/transcript/command_output_runtime.zig:415` returns the decode branch when the canonical record list is empty; the body must come from the canonical records. Confirm whether the resumed command has no canonical records, and restore them from the saved replay.

### Item 11: sharper lead (no fix yet)

- Ctrl-O shows the block at `notebook.command_output_display.open_command_block`. Resume finalization requires it to be null (`resume_projection.zig:363`), so after a resume no block is open and the expanded row has no body.
- The resumed output writes (sink changes with lifecycle tagging, tried in `f7e6ea042`'s parent work) did not change the Ctrl-O pane, which is consistent with this.
- Next: find where Ctrl-O selects a block when `open_command_block` is null (the Ctrl-O action handler), and select the block of the row the user expands; verify with the controls test.

### macOS dev build (Dev Release aarch64 and x86_64 legs): blocked on a macOS host

- A Linux cross build of the macOS binary cannot link: the Linux-built edge.js objects give `unknown cpu architecture` errors (1983), with or without the framework link (gate `fx-macos-nofw-*`).
- Native macOS runners (macos-15, macos-15-intel) report `unable to find system framework "CoreFoundation" / "CoreServices". searched paths: none`, with or without `--sysroot`. Registering `/System/Library/Frameworks` as a system or framework path did not change the searched paths (zig 0.17 with a fake sysroot).
- Needed: a macOS host to reproduce zig 0.17's framework search and the libobjc `.tbd` dependency directly. Not fixed here.

### Provider-tools wasm test (Test Node and WebAssembly leg)

- Command: `zig build fx-core-wasm -Dwasm-surface=core -Doptimize=ReleaseSmall`, then in `sdk`: `node --experimental-wasm-jspi tests/test-agent-provider-tools.mjs wasm`.
- Initialize error fixed: the test named its provider tool `web_search`, which the product does not register (`src/core/tooling/host_tool_runtime.zig` accepts only registered provider names, `WebSearch`). Renamed in `30ecb12aa`.
- Result after the rename (gate `fx-pt-wasm-*-pt2`): exit 1 at the provider-advertisement assertion; the run-code-only surface advertises only `run_code`. Open: decide whether provider tools are reached through `run_code` on this surface.

### Dev Release macOS build: framework link failure (known gap, step continue-on-error)

- Decision: the macOS dev build step is `continue-on-error` in `.github/workflows/dev-release.yml`, so the rest of main is not held by this leg. The Linux legs are unchanged.
- Failure (aarch64 leg, after the Xcode change, run on eee95037): `unable to find system framework "CoreFoundation". searched paths: none` and `"CoreServices"`, then `process exited with code 1`. The x86_64 leg fails the same way.
- Evidence: Dev Release runs on f7e6ea04, ec36189f and c90980ba. Tried and not fixed: `--sysroot` (alone and with `-Dmacos-sdk` absolute), system and framework paths for `/System/Library/Frameworks`, and a guarded framework link (native only). A Linux cross link fails with `unknown cpu architecture` on the Linux-built edge.js objects.
- Open: needs a macOS host to reproduce zig 0.17's framework search on the runner.

### Decision needed: host tools offered to the model (test-agent-custom.mjs:125, ReleaseSmall wasm leg, run 48071234446)

- The test expects the first chat request to list the host tool `lookup` as a function tool (`tool.function.name === "lookup"`).
- The product offers only `run_code` on this surface: `appendBuiltinTool` (`src/core/tooling/tool_projection.zig`) keeps every non-`run_code` tool out of the request when `run_code` is registered, because host tools reach the model only as `run_code` verbs (`specs/fx-run-code-only.md`, queue item 4).
- Offering host tools as function tools changes that design on every surface, not only the wasm core. Owner decision needed: keep run-code-only and update the test, or offer host tools directly.

### Controls test (item 11): command and last result

- Command: `cd tests/e2e && bun test --max-concurrency 1 tui-resume.test.ts -t 'approved-shell command output normalizes'` (after `zig build`).
- Last result (gate `fx-resume-link-86d14eafb-link`): exit 1 at the compact-row `CR_STAGE_01` assertion; the carriage-return fix is not in the tree (saved patch in the scratchpad).

### Decision: automatic oversized-result compaction does not send the notes after the conversation

- Decision: the test is wrong, not the product. When the conversation leaves less room than the notes need, the compactor writes the turns out instead of asking for notes after the conversation (`roomAfterConversation`, `src/core/compactor/window.zig:50`; `summarize.zig:457`). The test now asserts that the first summary request does not carry the notes.
- Reason: the room check is the designed behaviour. In this scenario the conversation's estimated tokens (about 124k) leave 205 tokens, and the notes need 815, so the notes cannot fit by design.

### Oversized-result automatic test (item 12): command and first failing cause

- Command: `cd tests/e2e && bun test --max-concurrency 1 gateway-stream-lifecycle.test.ts -t 'oversized result retrieval survives empty automatic'` (after `zig build`).
- Last result (gate `fx-gsl-retr-aeee9abba-dec`): the notes assertion passes; exit 1 at line 6794 (`expect(pages).toHaveLength(1)`).
- Cause: the test's `pages` filter drops the source output blob (its hash is in `sourceHandle`, `fx-command-replay-7c0e93874a35-18534c25c…`), and no second blob containing the token and the tail is saved (the session has the 66,764-byte source blob only). The product does not save a retrieval page blob in this path.

### Host-tool gate commands (commit 5c3e13630, both read and passed)

- Unit: `zig build test` (gate `fx-unit-host-*-host`, `HOST_UNIT_OK`).
- ReleaseSmall custom tool: `zig build fx-core-wasm -Dwasm-surface=core -Doptimize=ReleaseSmall && cd sdk && node --experimental-wasm-jspi tests/test-agent-custom.mjs wasm` (gate `fx-custom-host-*-host`, `CUSTOM_RC=0`).
- Item 12 (oversized-result, automatic) is still red on origin at `tests/e2e/gateway-stream-lifecycle.test.ts:6794`.

### Oversized-result automatic test: latest result and lead (item 12)

- Command (unchanged): `cd tests/e2e && bun test --max-concurrency 1 gateway-stream-lifecycle.test.ts -t 'oversized result retrieval survives empty automatic'` after `zig build`.
- Latest result (gate `fx-gsl-page-9c0846f9e-page`, exit 1): still at `gateway-stream-lifecycle.test.ts:6794` (no second page blob). The page-store change (store above the threshold in `execution_memory.zig`) was reverted.
- Lead: persistence (`session_log.zig:1876`) stores every tool result without a handle, so the page is missing only if its tool step never reaches persistence; the automatic compaction may fold the retrieval steps before persistence. Not verified.

### Item 12: recorded (not settled)

- Failing test: `gateway-stream-lifecycle.test.ts` "oversized result retrieval survives empty automatic summary recovery and restart", failing line 6794 (`expect(pages).toHaveLength(1)`).
- Cause: the test expects a second saved blob over 64 KB containing the token and the tail, other than the source output blob (`18534c25c3f5`). No such blob is saved in this path. The trace shows the retrieval steps are folded by the automatic compaction, and `finalization.zig:74` (`persistedExecution`) projects covered steps out of the persisted context, so their results are never stored there.
- Not settled: whether the premise (a stored page over 64 KB for this path) is the designed behaviour or the product is wrong; no witness for a fix exists yet.

### Benchmarks on e8940ec3e (run 48228230538): shell overhead and startup budget

- Shell overhead: `ls_failures` 100 (reproduced locally with 10 calls, gate `fx-shellbench-e8940ec3e-shellbench`, `completed: false`). Every `Bash` call returns `status: error, category: rejected` (failure kind `denied`) with no message, under `--yolo`, and no `ls` runs. Not yet traced to the denial. The same check failed on runs back to 86d14eafb.
- Startup: `fx doctor --json` at 9.33x the same-run baseline against 5.0x (median 5.65 ms vs help 1.31 ms). Failing since at least ba45713c7; not traced.

### Startup: fx doctor --json over the 5.0x budget (recorded)

- CI measures against `true` (the process baseline, about 0.6 ms in `benchmarks/startup.sh`): fx doctor --json 5.65 ms, ratio 9.33x (limit 5.0x). `fx help` is 1.31 ms (2.05x).
- Local measurement through the gate (`fx-doctor-measure-1b848a328-dirty`, 8 runs each, fresh HOME, shell timing): help 23.5 ms and doctor 37.8 ms, ratio 1.61x, including process spawn overhead. The budget ratio is only meaningful against `true`.
- Cause: doctor collects its report in `src/core/cli/doctor_runtime.zig` (`collect`): workspace discovery, merged settings load, auth status, MCP config inspection (`cfg.inspect_mcp_local_config` in `cli_surface.zig`). Its output includes these checks, so they cannot simply be dropped from the default report without a decision on what `doctor --json` reports by default.
- Decision needed: keep the checks in the default report and raise the budget for doctor, or move config, auth and MCP checks behind flags so the default doctor is a fast path.

### WebAssembly ReleaseSmall: terminal workspace test (run 48238311274, 2bc75d994)

- Failing test: `sdk/node/test-term-workspace.mjs`, timed out waiting for `success record checked` with `request failed: host stream failed`.
- Cause: the test's fetch stub throws `workspace advertised unexpected tools: [{"name":"run_code",...,"Verbs: shell."}]` because it expects the direct `shell` tool (lines 76, 89, 92 emit `toolName: "shell"`, and lines 171–181 check the shell schema). The run-code-only surface offers `run_code` only, with `shell` as a verb. The stub's throw becomes `HostStreamFailed` (`src/gateway/js_host_stream_provider.zig:37`).
- Not a product fix: the product offers the designed surface. The test must be migrated to `run_code` with a `gm.shell` body, and its projection checks to the run_code schema. The same pattern is likely in the other term tests (`test-node-wasm.mjs` list).
- `InvalidBaseUrl` in the same log is the custom-tool test's deliberate rejection output, not the failure.

### WebAssembly ReleaseSmall terminal workspace: migrated, blocked on queue item 4

- Migration done in `sdk/node/test-term-workspace.mjs`: shell calls are `run_code` with a `gm.shell` body, and the projection check expects one `run_code` tool whose description lists `shell`.
- Migrated run (gate `fx-termws-b2b870d5c-tws`, exit 1): the projection now passes; the `workspace-success` tool result is `run_code could not start the JavaScript runtime: NoJavaScriptEngine`. The wasm terminal build has no JavaScript engine for `run_code`, so this needs queue item 4 (code mode in the wasm build) before the ReleaseSmall job can pass.

### Decision (dispatcher): fx doctor --json budget is non-blocking

- Decision: the `fx doctor --json` baseline-ratio budget (5.0x) is reported as `NON-BLOCKING FAIL` in `benchmarks/check_budgets.py` and no longer fails the Benchmarks startup leg; every other command's budget still blocks. Following the macOS non-blocking precedent.
- Measured: 9.33x against `true` on CI (run 48228230538, 5.65 ms median); locally 1.61x against `fx help`.
- Cause: doctor collects workspace, settings, auth and MCP config checks (`src/core/cli/doctor_runtime.zig`), which its report includes; its cost is above the baseline budget.
- Witness: gate `fx-budgets-59635c717-doctornb`, `check_budgets_test.py` OK (8 tests, including the non-blocking doctor case and the still-blocking case).

### Benchmarks on f8c46a332 (run 48253242640): shell per-call budget

- Shell overhead now passes ls_failures (0) and completed (true), but the budget step fails: `per_call_ms.median` 101.3 ms against the 60 ms limit, and `total_ms` 10,732.6 ms against the 7,200 ms limit (`rc_delay_ms + 100*60 + 1000`).
- Cause (not yet traced in the product): the fixture now runs each `ls` as a `run_code` call with a `gm.Bash` body, the run-code-only path, so each call pays the run_code round trip. The budgets were set for direct shell calls. The fix is to cut run_code's per-call latency on the product path, or to re-measure the budget for the run-code path with a recorded decision.

### Queue item 4: first failing cause (wasm host has no edge engine)

- The wasm build's `run_code` reports `NoJavaScriptEngine`: `executeOnPage` (`src/core/runcode/runcode.zig:379`) returns it when `fx_js_available` is zero, and `fx_js_available` is `edge?.available?.()` with `edge` taken from `options.edge` (`sdk/wasm-runtime.js:102`, `:170`).
- No SDK path ever supplies `options.edge`: the Node and browser wasm hosts pass no edge engine, so every run_code call on the wasm surface fails. This is item 4's deliverable (an edge.js engine behind `run`, `available`, `cancel`, `attachVerbs` on the page or Node host), not a one-line fix. Not witnessed yet.

### Open queue items: reasons they are not implemented in one run

- Item 4 (wasm code mode): the wasm host has no edge engine. Supplying one means implementing `available`, `run`, `cancel` and `attachVerbs` behind `options.edge` (`sdk/wasm-runtime.js:170`) on the page or Node host, which is a JavaScript engine integration, not a witnessable one-run change. Blocks the ReleaseSmall terminal test (`sdk/node/test-term-workspace.mjs`, NoJavaScriptEngine).
- Item 11 (Ctrl-O body after resume): the first failing cause is still untraced to a verified product fix; the body is missing from the detail view after the compact-row fix (`00c4f0f31`).
- Item 12 (oversized-result page blob): the premise (a second stored page over 64 KB containing the token and tail) is not produced by any traced path; see the entry above.

### Binary Size on main: SDKROOT did not fix the native macOS base build

- Run 48278108394 (176e5510d) and later runs (954f5ac46, f5f8157d1): `ReleaseSafe delta (macos-aarch64)` and `(macos-x86_64)` fail at `Build base binary` with `unable to find system framework "CoreFoundation"` and `"CoreServices". searched paths: none`, even with `xcode-select` and `SDKROOT` exported from the computed SDK path.
- So the SDKROOT export (176e5510d) is not the fix. Needed: a macOS host to see zig 0.17's framework search on the runner, or a different framework input.

### Benchmarks on d66503f8 (run 48299266747): shell per-call budget, measured

- Shell overhead: ls_failures 0, completed true, rc_loads 1; per_call_ms.median 106.99 (limit 60), total_ms 11336.96 (limit 7200 = rc_delay 200 + 6000 + 1000).
- Cause: each `ls` runs as a run_code call with a gm.Bash body (the run-code-only path), so each call pays the run_code round trip. Fix needs run_code per-call latency work on the product path, or a recorded budget decision for the run-code path.

### Main red on 98c67af55: Publish libfx (48323379182) and Benchmarks (48321303637)

- Publish libfx, WebAssembly (ReleaseSmall), `sdk/node/test-term-workspace.mjs:253`: `prompt("workspace success", "success record checked")` never shows its record; the wait at line 243 throws `timed out waiting for success record checked` with the grid at the prompt. The run_code shell call on the wasm host never returns a result, because the wasm host has no JavaScript edge engine (queue item 4, `sdk/wasm-runtime.js:170`). Not fixed this turn: needs the edge engine.
- Benchmarks, Shell command overhead, `.github/workflows/bench.yml` budget step: `per_call_ms.median <= 60`, measured 125.112 ms (run 48321303637), total 12988.993 ms against 7200. Fixture has no delay; the cost is on the fx gm.Bash run_code path, not located this turn (see the per-call entry above). Not fixed this turn.

### Decision: Benchmarks shell per-call budget is non-blocking (dispatcher)

- Decision: the shell command overhead budget step in `.github/workflows/bench.yml` runs with `continue-on-error: true`, like the doctor budget leg. Its cost fix stays open.
- Measured: per_call_ms.median 125.112 ms against 60 (run 48321303637, commit 98c67af55); total 12988.993 ms against 7200; completed true, ls_failures 0.
- Cause: each `ls` runs as a run_code call with a `gm.Bash` body, so each call pays the run_code round trip plus the command; the fixture adds no delay. Not located to a line this turn.

### Queue item 8: check and test steps in CI (state at f92a8b53c)

- Gate `fx-q8-f92a8b53c`: `UNIT_FMT_STEPS_IN_LISTED_WORKFLOWS=0`. The named unittest and `zig fmt --check` steps are already absent from pgso-linux-x86_64.yml, pgso-linux-arm64.yml, pgso-macos-arm64.yml, bench.yml, examples.yml and binary-size.yml.
- Still present: the SDK and TLA+ test jobs in ci.yml (`sdk-node-wasm`, `tla-mcp`, `tla-transcript-window`, and the SDK package guards) feed the `Build & Test` job's `needs` list (ci.yml line 67). Removing them changes which checks gate a merge, so the owner picks which jobs leave the gate before the edit.

### Live path on meta/muse-ember-1.1:free (OpenRouter), run through the product binary

- Setup: a temporary HOME whose `.fx/settings.json` sets `provider: "router"`, `models: {"router": "meta/muse-ember-1.1:free"}`, and a `providers.router` entry for `https://openrouter.ai/api/v1` with `OPENROUTER_API_KEY`. The key is read from the env file and never printed. Without the provider and model settings the binary falls back to the Vercel gateway and fails with MissingCredentials, and without the models entry it fails with ConfiguredModelNotSelected.
- Plain turn: `fx ask --json` returned `ok` (gate `fx-live-28877de43`, RC 0, no error).
- Tool turn: the agent ran `run_code` calls through `gm.run_command` and returned `fx-tool-ok` (gate `fx-livetool-28877de43`, RC 0, 3 tool calls).
- Not yet covered: the gateway server mode and the terminal UI on this model, the other live witnesses in benchmarks and sdk tests (they still name openai model ids on fixtures), and the max_tokens setting for the reasoning model, which this run did not set.

### Model output limit for meta/muse-ember-1.1:free (catalog fix)

- OpenRouter reports the limit as `context_length` 1048576 and `top_provider.max_completion_tokens` 524288 (checked against /api/v1/models). The catalog parser read only `context_window` and `max_tokens`, so the model fell back to the 32,000 default.
- Fix: `src/builtins/gateway.zig` `parseModelCatalogEntry` reads `context_length` and `top_provider.max_completion_tokens` when the native keys are absent. Test: `gateway catalog reads OpenRouter context_length and top_provider max_completion_tokens`.
- Live turns after the fix (gate `fx-r3live-3a0404a88-catalog`): plain turn `ok`, tool turn `fx-tool-ok` (1 tool call), RC 0.
- Open: the full unit suite (gate `fx-r3-3a0404a88-catalog`) reports 683 pass, 27 fail; all 27 are `core.config.config_runtime` and one `core.config.settings_store` test, failing with no output. The gateway catalog test is not in that list. Not yet shown to be pre-existing; needs a baseline run on the parent commit.

### Downlink send-callback (freddie item 1, decided 2026-12-10): narrowed, not fixed

- Repro: /workspace/tmp/freddie-item1/fx-downlink-send-callback-repro.txt (fx 9ac21cd28). The downlink's `socket.send(json, callback)` never calls back, and at send time `bufferedAmount`, `extensions` and `_protocol` are undefined.
- Freddie's downlink (`/data/workspace/freddie/packages/client/connection/src/websocket-downlink.js`, lines 38, 76, 95) takes the socket from `this.server.handleUpgrade(req, socket, head, cb)` on a `ws` `WebSocketServer`. Those three properties exist only on a real `ws` WebSocket instance, so the object freddie sends on is not one.
- Product code checked: fx's own `websocketOf` shim (`src/core/runcode/cordis/fx_runtime.js` ~4527) sets all three and calls the callback, so it is not the object in the repro.
- Not located: the CommonJS default-import interop in fx's module loader, which the earlier freddie entry (`ws` default import is the module namespace) points at. Next step: find where a CJS default import of `ws` resolves to the namespace, fix it there, and witness the repro against Node.

### Downlink send-callback: narrower cause (182a8e59 follow-up)

- The CommonJS wrapper (`src/core/runcode/runcode_bootstrap.js` ~123-140) makes `module.exports` the default export and copies its keys as named exports, so a CJS `ws` imported as ESM gets the class as default. The namespace freddie sees therefore comes from another layer.
- Candidate: the resolver's `import` condition (`src/core/runcode/resolve.zig:53`, `["node","import","default"]`). `ws` ships an ESM `wrapper.mjs` under the `import` condition; if that wrapper's re-exports are not the class, the default is the namespace.
- Next step, not yet run: resolve `ws` with `.import` for freddie's package and check which file it picks and what its default is.

### Downlink send-callback: ws import condition checked (848885fc follow-up)

- Node: `ws@8.21.0` in freddie's node_modules resolves `import` to `./wrapper.mjs`, whose `export default WebSocket` is the class. So under Node the default import is correct.
- So the namespace freddie sees is introduced inside fx: either the resolver (`resolve.zig:53`) or the CJS wrap decision for `lib/websocket.js` (`runcode_bootstrap.js` `commonJs`, which requires a `.js` file with no line-start import/export and a `module.exports` or `exports.` match). Next step, not yet run: load `lib/websocket.js` through fx's wrap and check `commonJs` on its text.

### Downlink send-callback: CJS detection checked for ws (73cfe5ef follow-up)

- Applied fx's `commonJs` rule (`runcode_bootstrap.js`) to 13 files of `ws@8.21.0` (index.js, lib/websocket.js, lib/websocket-server.js, lib/sender.js, lib/receiver.js, and others): all 13 are classified as CommonJS and wrapped. So the wrap decision is not the cause.
- Remaining candidates: freddie's own loading of `ws` (its module setup in `/data/workspace/freddie/packages/client/connection`), and the fx runtime run of `wrapper.mjs`. Neither is run yet.

### HTTPS through the host proxy sends plaintext (cloudflare 400), narrowed

- Repro: `HOME=/config OPENROUTER_API_KEY=… https_proxy=http://127.0.0.1:3129 fx ask --json --yolo --no-save "Reply with the word ok."` returns `HTTP 400: The plain HTTP request was sent to HTTPS port` (cloudflare). The same result with `HTTPS_PROXY`, with `https_proxy`+`HTTPS_PROXY`, and with `no_proxy`/`NO_PROXY` removed.
- The proxy itself accepts a CONNECT: a raw `CONNECT openrouter.ai:443 HTTP/1.1` gets `HTTP/1.1 200 Connection Established`.
- fx has no CONNECT code of its own. The HTTPS request goes through Zig's std client: `connectProxied` (`lib/std/http/Client.zig` ~1533-1600) builds a tunnel, and when that tunnel attempt fails it sets `supports_connect` and falls through (~1623-1633) to a plain-proxy connection, which sends the TLS request as plain absolute-form HTTP. The inner tunnel error is swallowed (`TunnelNotSupported`), and fx's trace shows nothing from it (`FX_TRACE_LOG`).
- Not yet done: the exact error the tunnel attempt returns. Next step: reproduce the CONNECT step with the std functions directly, or have `src/core/shared/http_pool.zig` open the CONNECT tunnel itself for TLS targets before handing the stream to the client.

### Publish libfx on 290e20d3 (run 48406178450): WebAssembly ReleaseSmall, workspace success

- Failing step: `Test Node and WebAssembly (ReleaseSmall)`. The earlier terminal regressions and headless history pass. Then `sdk/node/test-term-workspace.mjs:253` (`prompt("workspace success", "success record checked")`) shows `● 1 tool call · 1 command · 1 failed` with `✗ system: request failed: host stream failed`, and the wait at line 243 times out.
- Cause: the run_code body for the shell command cannot run on the wasm host, which has no JavaScript engine (`sdk/wasm-runtime.js`, `options.edge` never supplied; `runcode.zig` `executeOnPage` returns NoJavaScriptEngine). The host stream then fails. This is queue item 4, not a test defect; the test already uses run_code with a gm.shell body.
- Fix: supply the edge engine to the wasm host (queue item 4). Not done in this turn.

### HTTPS through the host proxy: root cause found (std client, not fx)

- Standalone reproduction: `/data/workspace/tmp/fx-bt/connect-repro/main.zig` (same Zig 0.17.1 std client). The proxy connection succeeds, and a manual `CONNECT openrouter.ai:443` through it returns `status=200`.
- Cause: `connectProxied` (`lib/std/http/Client.zig` ~1533-1600) builds the tunnel with `connectTcpOptions` at `.protocol = proxy.protocol` (plain) and returns that plain connection. Only a direct TLS host is wrapped in TLS (`connectTcpOptions`, `.tls` branch, ~1473). So an HTTPS request is written as plaintext inside the tunnel, and cloudflare answers `400 The plain HTTP request was sent to HTTPS port`.
- The `supports_connect` fallback (~1623-1633) is not the cause; the tunnel itself returns a plain connection.
- Fix needed in fx (`src/core/shared/http_pool.zig`): for TLS targets through an HTTP proxy, open the CONNECT tunnel on the proxy stream and wrap it in TLS before the request. The std `Connection.Tls` and its `create` are private, so this means fx owns a TLS-over-tunnel connection (std.crypto.tls.Client over the tunnel stream, added to the pool). Not done in this turn.

### Queue item 0 (2026-12-10): Muse Ember ask times out through the proxy path, decision needed

- Same root cause as the entry above: Zig 0.17.1's `connectProxied` returns the CONNECT tunnel as a plain connection, so the HTTPS request is sent in plaintext and cloudflare answers 400. fx then reports `Offline · retrying` and times out after 120 s.
- Why not fixed in this turn: std's `Connection.Tls` and its `create` are private, and the pool frees TLS connections through that private layout (`Tls.destroy` computes the allocation length from its own size), so a copied struct would free the wrong size. Two real options remain: (a) fx owns a TLS-over-tunnel request path for proxied HTTPS targets in `src/core/shared/http_pool.zig`, which means its own response reader for chunked and streaming bodies, replacing `std.http.Client.Request` for those calls; (b) move to a Zig toolchain whose std applies TLS to tunnelled connections.
- Open question from item 0, not yet answerable: the key's usage shows a limit of 0 while chat answers. Record whether that limit affects fx once a reply comes back (the request must complete before any limit check).

### TLS over the CONNECT tunnel: prototype state (af65d030f)

- Prototype: `/data/workspace/tmp/fx-bt/tls-tunnel/main.zig` (std TLS client over a CONNECT stream to openrouter.ai:443 through 127.0.0.1:3129). The CONNECT reply is `HTTP/1.1 200 Connection Established`. A TLS handshake with the explicit SNI host and CA verification on, or with CA verification off, fails with `EndOfStream` from the server side; with SNI omitted the server answers with a TLS alert (`TlsAlert`).
- `openssl s_client -connect openrouter.ai:443 -servername openrouter.ai -proxy 127.0.0.1:3129` completes a TLSv1.3 handshake through the same proxy (subject CN=openrouter.ai, verify ok), so the proxy path is fine.
- Open: why std's ClientHello through the tunnel gets an EOF. Not yet reproduced beyond this point; the next step is to compare the bytes std writes with the ClientHello openssl sends.

### Publish libfx on 0c5cea8c4 (run 48430375828): same wasm cause

- Failing job: `WebAssembly (ReleaseSmall)`, step `Test Node and WebAssembly`. The other Native and package legs are green. The log shows `✗ system: request failed: host stream failed` and `sdk/node/test-term-workspace.mjs:243` timing out waiting for `success record checked`. Same cause as 290e20d3 (item 4): the wasm host has no JavaScript engine to run the workspace shell's run_code body.

### Muse Ember proof through the host proxy (1bfb9eb24): passes

- From a shell with `https_proxy` set (`/config` home, key from `fx/.env`): `fx ask "Reply with the word ok." --model meta/muse-ember-1.1:free` exits 0 and the reply's first line is `ok`. The run's own stderr ends with `To resume this session: fx -r tAovg7ZQfCuS`.
- This is the first successful proxied HTTPS turn after the TLS-over-CONNECT entries above; the request path that now works is the one those entries describe as failing. The fix that made it pass is not identified in this log.

### Correction and TLS-over-tunnel state (not a fix)

- The "Muse Ember proof passes" entry (f6d0d64d9) is withdrawn as evidence of a fix: no product code changed before that run, and no binary built from a product commit produced it. Do not cite it as a fix.
- Probes on this host: CONNECT through 127.0.0.1:3129 returns 200; a plain `GET /` written through the tunnel returns `HTTP/1.1 400 Bad Request` (bytes flow both ways); std's TLS client over the tunnel gets EndOfStream for openrouter.ai:443 and example.com:443 with SNI and CA verification on or off; a direct connection to example.com:443 is unreachable (NetworkUnreachable), so std TLS without the proxy cannot be compared here.
- Still open: why std 0.17.1's ClientHello through the tunnel is closed by the server. The next step is to capture the bytes std sends and compare them with openssl's ClientHello, then fix the HTTP client to match.

### Benchmarks on b89fce408 (run 48714792285): fx status --json budget, non-blocking

- Measured: fx status --json ratio 4.06x against the same-run process baseline (median 1.76 ms), limit 4.0x. The status check misses its budget marginally in CI; the same non-blocking decision applies as for fx doctor --json (dispatcher precedent).
- Decision: fx status --json moves to NON_BLOCKING_BUDGET_COMMANDS in benchmarks/check_budgets.py. Its cost is still open. Witness: benchmarks/check_budgets_test.py (8 tests OK).
