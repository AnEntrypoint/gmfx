# gm

gm v0.2 is a tiny, open, embeddable, native coding agent for the terminal, written in Zig.

Status: experimental. Use at your own risk.

## Build

Needs Zig 0.17.1 on your PATH.

```sh
zig build
```

The binary is written to `zig-out/bin/gm`.

## Run

```sh
./zig-out/bin/gm --version
./zig-out/bin/gm help
```

`gm --version` prints `gm v0.2.0`. `gm help` prints the usage. Running `gm` with no arguments starts an interactive session in a terminal; `gm ask` runs one request without the interface.

## Test

```sh
zig build test -Dtest-filter=version
```

The filter runs the tests whose names match `version`.

## Settings

gm keeps its settings and sessions under `~/.fx`; that directory name is unchanged in v0.2.

## Layout

- `src/` — the Zig source: the CLI, the agent runtime and the gateway.
- `sdk/` — the JavaScript SDK and its tests.
- `scripts/` — build, acceptance and release helpers.
- `docs/` — agent interface and gateway notes.
