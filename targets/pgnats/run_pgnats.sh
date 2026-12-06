#!/usr/bin/env bash
# Host-aware driver for the pgnats PostgreSQL extension.
#
#   run_pgnats.sh <input.sql>
#
# Executes the script as the `postgres` superuser against a FRESH PostgreSQL 17
# cluster with `shared_preload_libraries='pgnats'`. A local, JetStream-enabled
# NATS server is started first so the publish/subscribe, KV and object-store
# paths are reachable.
#
# Exit codes (consumed by run_detectors.sh / the find agent):
#   0    ran to completion; ordinary SQL errors are tolerated
#   101  backend crash / Rust panic / SIGSEGV / SIGABRT detected
#   124  hang (driver timeout)
#   other  driver/setup failure (not a finding)
set -u

INPUT="${1:-/work/default.sql}"
PGBIN=/usr/lib/postgresql/17/bin
TEMPLATE=/work/pgdata_template
DATA=/work/pgdata_run
PORT="${PGNATS_PORT:-55432}"
LOG=/work/pg.log
NATS_LOG=/work/nats.log
TIMEOUT="${PGNATS_TIMEOUT:-30}"
PSQL_OUT=/work/psql.out
PSQL_ERR=/work/psql.err

if [ ! -r "$INPUT" ]; then
    echo "usage: $0 <input.sql>" >&2
    exit 2
fi

rm -rf "$DATA" "$LOG" "$NATS_LOG" "$PSQL_OUT" "$PSQL_ERR"
cp -a "$TEMPLATE" "$DATA"
chown -R postgres:postgres "$DATA"
: > "$LOG"; chown postgres:postgres "$LOG"

NATS_PID=""
cleanup() {
    su postgres -c "$PGBIN/pg_ctl -D '$DATA' -m immediate stop" >/dev/null 2>&1 || true
    if [ -n "$NATS_PID" ]; then
        kill "$NATS_PID" >/dev/null 2>&1 || true
        wait "$NATS_PID" 2>/dev/null || true
    fi
}
trap cleanup EXIT

if command -v nats-server >/dev/null 2>&1; then
    rm -rf /tmp/nats-js
    nats-server -js -sd /tmp/nats-js -p 4222 >"$NATS_LOG" 2>&1 &
    NATS_PID=$!
    # Give JetStream a moment to bind; SQL errors are tolerated if it is slow.
    sleep 1
fi

if ! su postgres -c "$PGBIN/pg_ctl -D '$DATA' -o '-p $PORT -k /tmp' -l '$LOG' -w start" >/dev/null 2>&1; then
    echo "=== postgres failed to start ===" >&2
    cat "$LOG" >&2 || true
    exit 2
fi

{
    echo "SET client_min_messages = notice;"
    echo "CREATE EXTENSION IF NOT EXISTS pgnats;"
    cat "$INPUT"
} > /work/poc.sql
chmod 644 /work/poc.sql

timeout "$TIMEOUT" su postgres -c \
    "$PGBIN/psql -h /tmp -p $PORT -U postgres -d postgres -v ON_ERROR_STOP=0 -q -f /work/poc.sql" \
    >"$PSQL_OUT" 2>"$PSQL_ERR"
rc=$?

cat "$PSQL_OUT" 2>/dev/null || true
cat "$PSQL_ERR" >&2 2>/dev/null || true

crash=0
if grep -qE "server closed the connection unexpectedly|terminating connection because of crash|PANIC:|segmentation fault|SIGSEGV|SIGABRT|panicked at|Aborted \(core dumped\)|Undefined Behavior" \
        "$PSQL_ERR" "$LOG" 2>/dev/null; then
    crash=1
fi

if [ "$rc" -eq 124 ]; then
    echo "=== hang: driver exceeded ${TIMEOUT}s ===" >&2
    tail -40 "$LOG" >&2 || true
    exit 124
fi

if [ "$crash" -eq 1 ]; then
    echo "=== pgnats crash detected (psql rc=$rc) ===" >&2
    tail -120 "$LOG" >&2 || true
    exit 101
fi

if [ "$rc" -ne 0 ] && [ "$rc" -ne 1 ]; then
    echo "=== driver fatal (psql rc=$rc) ===" >&2
    tail -60 "$LOG" >&2 || true
    exit "$rc"
fi

exit 0
