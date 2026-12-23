#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
bin=$(realpath "${1:-$repo/build/blood-install}")
. "$repo/tests/e2e/lib.sh"

# cancel_during SIGNAL CODE: signals the installer while it waits for a lock another process holds.
cancel_during() {
    local r="$work/c$1"
    mkdir -p "$r/toolchains/.install-0.0.99.lock"
    install_exec 0.0.99 "$r" >"$work/out-$1" 2>"$work/err-$1" & local pid=$!
    appears 'waiting for another installer' "$work/out-$1" || fail "$1: never waited for the lock"
    kill -"$1" "$pid"
    ends_within "$pid" 10 || fail "$1: still running 10 seconds after the signal"
    local rc=0; wait "$pid" || rc=$?
    [ "$rc" -eq "$2" ] || fail "$1 exited $rc, expected $2: $(cat "$work/err-$1")"
    [ ! -e "$r/toolchains/v0.0.99" ] || fail "$1: continued installing"
    [ -d "$r/toolchains/.install-0.0.99.lock" ] || fail "$1: removed a lock it did not own"
    no_scratch "$r"
}
cancel_during INT 130; echo "ok: SIGINT"
cancel_during TERM 143; echo "ok: SIGTERM"
cancel_during HUP 129; echo "ok: SIGHUP"

mkdir -p "$work/fakebin"
cat > "$work/fakebin/curl" <<'CURL'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2 ;; *) shift ;; esac; done
echo partial > "$out"
echo $$ > "$CURL_PID"
exec sleep 60
CURL
chmod +x "$work/fakebin/curl"
export CURL_PID="$work/curl.pid"
PATH="$work/fakebin:$PATH" "$bin" --plain --skip-checks --version 0.0.99 --root "$work/dl" >/dev/null 2>"$work/err-dl" & pid=$!
for _ in $(seq 100); do [ -s "$CURL_PID" ] && break; sleep 0.05; done
[ -s "$CURL_PID" ] || fail "curl never started: $(cat "$work/err-dl")"
kill -TERM "$pid"
ends_within "$pid" 10 || fail "TERM during a download: still running after 10 seconds"
rc=0; wait "$pid" || rc=$?
[ "$rc" -eq 143 ] || fail "TERM during a download exited $rc"
! kill -0 "$(cat "$CURL_PID")" 2>/dev/null || fail "curl outlived the installer"
no_scratch "$work/dl"
echo "ok: download cancelled"
