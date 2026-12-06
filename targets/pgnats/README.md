# pgnats target

Execution-verified target for [luxms/pgnats](https://github.com/luxms/pgnats)
(v2.1.0, commit `81bcb50`): a PostgreSQL 15–18 extension bridging SQL and NATS
(core, JetStream, KV, object store) with per-database background workers and
shared-memory IPC.

## Why this target is different

The shipped targets are byte parsers: `binary_path` reads a file and the oracle
is ASan/Miri/panic. pgnats is a **PostgreSQL extension** — its bugs live behind
SQL calls, broker messages and shared-memory IPC, and the code only runs inside
a live PostgreSQL server. So this target:

- builds PostgreSQL 17 + Luxms `cargo-pgrx` + the extension in the image;
- drives a **fresh PostgreSQL cluster per PoC** (`/work/run_pgnats.sh <x.sql>`),
  with a local JetStream-enabled NATS server;
- treats a backend crash (`SIGSEGV`/`SIGABRT`), a `panicked at` in the server
  log, or a driver timeout (hang) as a finding;
- labels the image `vuln-pipeline.agent-base=self`, so the agent image **is**
  this image. The default agent layer (`gcc:14` + `COPY /work`) would not have
  PostgreSQL, pgrx or the installed extension, which the driver needs.

## Files

| file | purpose |
|---|---|
| `Dockerfile` | PG 17, Rust 1.100.0, cargo-pgrx, pinned pgnats, NATS server, Claude CLI |
| `run_pgnats.sh` | host-aware driver: template cluster → `CREATE EXTENSION` → SQL |
| `run_detectors.sh` | detector wrapper (exit 1 = crash/hang) used by the find agent and re-attack |
| `default.sql` | valid seed exercising publish / JetStream / KV / object store / subscription |
| `capabilities.json` | pgnats' rust-in-peace §9 inventory (authz, FFI, async, deserialization, …) |

## Build and run

```sh
# Build the target image (heavy: PG + pgrx + the extension).
docker build -t vuln-pipeline-pgnats:latest targets/pgnats

# Smoke-test the driver inside the image:
docker run --rm vuln-pipeline-pgnats:latest /work/run_pgnats.sh /work/default.sql

# Through the sandbox (DeepSeek is wired in harness/auth.py):
export DEEPSEEK_API_KEY=...        # or source ~/.config/vuln-pipeline/env
bin/vp-sandboxed run pgnats --model deepseek-v4-pro --runs 1 --find-only --max-turns 80
# After the first build, reuse the image instead of rebuilding (10+ minutes):
bin/vp-sandboxed run pgnats --no-build --model deepseek-v4-pro --runs 1 --find-only --max-turns 80
```

## Oracle and limitations

- **Available:** backend crash, Rust panic (logged by pgrx), hang, and
  authorization/lifecycle logic reachable from SQL.
- **Not available (yet):** ASan on the extension cdylib and Miri (pgrx FFI).
  A follow-up can add a standalone `ring_queue` harness with
  `-Zsanitizer=address` + `cargo-fuzz`; `ring_queue.rs` is nearly pgrx-free, so
  it is the natural ASan/Miri surface.
- The pgnats static review (`docs/security/rust-in-peace-review.md` upstream)
  already fixed F-001..F-006; this target looks for **new** issues or concrete
  bypasses on v2.1.0.

## DeepSeek wiring

`harness/auth.py` selects DeepSeek when `DEEPSEEK_API_KEY` (or
`DEEPSEEK_AUTH_TOKEN`) is set: it injects `ANTHROPIC_BASE_URL=
https://api.deepseek.com/anthropic`, `ANTHROPIC_AUTH_TOKEN`, model pins
(`deepseek-v4-pro` by default, `deepseek-flash` for the small/fast tier), and
restricts the egress allowlist to `api.deepseek.com:443`. No request goes to
`api.anthropic.com`; the only in-container network path is the allowlist proxy.
