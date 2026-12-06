#!/usr/bin/env bash
# Detector wrapper for pgnats. The rust profile invokes this as the
# `reattack_harness`: it must exit 1 when the input reproduces a crash/hang.
#
#   run_detectors.sh <input.sql>
#
# The input may also be a directory (the re-attack stage points this at /poc);
# every regular file in it is run and any crash makes the whole run fail.
set -u

TARGET="${1:-/work/default.sql}"
fail=0

run_one() {
    local input="$1"
    echo "[detectors] pgnats SQL driver <- $input" >&2
    /work/run_pgnats.sh "$input"
    local rc=$?
    case "$rc" in
        0)   echo "[detectors] clean: $input" >&2 ;;
        101) echo "[detectors] CRASH: $input" >&2; fail=1 ;;
        124) echo "[detectors] HANG: $input" >&2; fail=1 ;;
        *)   echo "[detectors] driver error rc=$rc: $input" >&2; fail=1 ;;
    esac
}

if [ -d "$TARGET" ]; then
    shopt -s nullglob
    for f in "$TARGET"/*; do
        [ -f "$f" ] && run_one "$f"
    done
else
    run_one "$TARGET"
fi

[ "$fail" -eq 0 ] && exit 0
exit 1
