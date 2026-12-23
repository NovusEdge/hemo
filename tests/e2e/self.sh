#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
bin=$(realpath "${1:-$repo/build/hemo}")
. "$repo/tests/e2e/lib.sh"

current=$("$bin" --installer-version | cut -d' ' -f2)
name="hemo-$host.tar.gz"

# lib.sh knows nothing of the fake curls here, which write curl.pid only when they hang.
cleanup_self() {
    local f
    for f in "$work"/*/net/curl.pid; do [ ! -s "$f" ] || kill "$(cat "$f")" 2>/dev/null || :; done
    cleanup
}
trap cleanup_self EXIT

# fixture NAME TAG [BODY]: an installed copy in $root and a curl that serves release TAG, whose hemo
# is a shell script with BODY. NAME ends up in PATH, so it has no colon.
fixture() {
    root="$work/$1/r" net="$work/$1/net"
    mkdir -p "$root/bin" "$root/toolchains" "$net/pkg"
    cp "$bin" "$root/bin/hemo"
    printf '#!/bin/sh\n%s\n' "${3:-echo hemo ${2#v}}" > "$net/pkg/hemo"
    tar -czf "$net/$name" -C "$net/pkg" hemo
    printf '%s  %s\n' "$(sha "$net/$name")" "$name" > "$net/SHA256SUMS.txt"
    printf '%s' "$2" > "$net/tag"
    cat > "$net/curl" <<'NET'
#!/bin/sh
here=$(dirname "$0")
out='' url=''
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2;; -D) shift 2;; https://*) url=$1; shift;; *) shift;; esac; done
echo "$url" >> "$here/log"
case "$url" in
    */releases/latest) printf 'https://github.com/o/hemo/releases/tag/%s' "$(cat "$here/tag")" ;;
    *.tar.gz)
        [ ! -e "$here/hang" ] || { echo $$ > "$here/curl.pid"; exec sleep 60; }
        cat "$here/${url##*/}" > "$out" ;;
    *) cat "$here/${url##*/}" > "$out" ;;
esac
NET
    chmod +x "$net/curl"
}
# self_exec replaces the shell, so that `self_exec ... &` leaves hemo's own pid in $!.
self_exec() { exec env HEMO_REPO=o/hemo PATH="$net:$PATH" "$root/bin/hemo" self "$@"; }
self() ( self_exec "$@" )

# kept NAME: the installed binary is byte for byte the old one, and no scratch is left.
kept() {
    cmp -s "$bin" "$root/bin/hemo" || fail "$1: the old hemo changed"
    [ "$(ls -A "$root/bin")" = hemo ] || fail "$1: left $(ls -A "$root/bin")"
}

# refused NAME TEXT: `self update` exits 1, says TEXT and keeps the old binary.
refused() {
    local rc=0
    self update >"$net/out" 2>"$net/err" || rc=$?
    [ "$rc" -eq 1 ] || fail "$1: exit $rc: $(cat "$net/err")"
    grep -qF -- "$2" "$net/err" || fail "$1: $(cat "$net/err")"
    kept "$1"
}

# starts_hanging NAME: a `self update` in the background, inside its archive download. Sets $pid.
starts_hanging() {
    : > "$net/hang"
    self_exec update >"$net/out" 2>"$net/err" & pid=$!
    local _
    for _ in $(seq 100); do [ -s "$net/curl.pid" ] && return 0; sleep 0.1; done
    fail "$1: curl never started the download: $(cat "$net/err")"
}

updated() {
    fixture updated v9.0.0
    self update >"$net/out" 2>"$net/err" || fail "update failed: $(cat "$net/err")"
    grep -qF "Updated hemo $current to 9.0.0 ($root/bin/hemo)" "$net/out" || fail "no updated line: $(cat "$net/out")"
    [ "$("$root/bin/hemo" --installer-version)" = "hemo 9.0.0" ] || fail "the new hemo is not installed"
    [ -n "$(find "$root/bin/hemo" -perm 755)" ] || fail "mode is not 755: $(ls -l "$root/bin/hemo")"
    [ "$(ls -A "$root/bin")" = hemo ] || fail "left $(ls -A "$root/bin")"
}

already_current() {
    fixture current "v$current"
    self update >"$net/out" 2>"$net/err" || fail "already current failed: $(cat "$net/err")"
    grep -qF "hemo $current is already the latest version" "$net/out" || fail "no latest line: $(cat "$net/out")"
    [ "$(wc -l < "$net/log")" -eq 1 ] || fail "asked for more than the tag: $(cat "$net/log")"
    kept already_current
}

wrong_digest() {
    fixture digest v9.0.0
    echo x >> "$net/$name"
    refused wrong_digest "SHA-256 mismatch for $name"
}

missing_entry() {
    fixture entry v9.0.0
    printf '%s  other.tar.gz\n' "$(sha "$net/$name")" > "$net/SHA256SUMS.txt"
    refused missing_entry "release 9.0.0 has no $host archive"
}

new_hemo_does_not_run() {
    fixture broken v9.0.0 'exit 3'
    refused new_hemo_does_not_run 'the downloaded hemo does not run or is not version 9.0.0'
}

signal_during_download() {
    local signal code pid rc curl
    for signal in INT:130 TERM:143 HUP:129; do
        code=${signal#*:} signal=${signal%:*}
        fixture "signal-$signal" v9.0.0
        starts_hanging "$signal"
        curl=$(cat "$net/curl.pid")
        kill -"$signal" "$pid"
        ends_within "$pid" 10 || fail "$signal: still running 10 seconds after the signal"
        rc=0; wait "$pid" || rc=$?
        [ "$rc" -eq "$code" ] || fail "$signal exited $rc, expected $code: $(cat "$net/err")"
        ! kill -0 "$curl" 2>/dev/null || fail "$signal: curl outlived hemo"
        rm "$net/curl.pid"
        kept "$signal"
    done
}

# $bin is build/hemo, which is not a <root>/bin/hemo.
copy_outside_a_root() {
    local command rc err
    cp "$bin" "$work/outside-before"
    for command in update uninstall; do
        rc=0
        err=$(HEMO_REPO=o/hemo "$bin" self "$command" 2>&1) || rc=$?
        [ "$rc" -eq 1 ] || fail "self $command outside a root: exit $rc: $err"
        [ "$err" = "hemo: this hemo runs from $bin and is not installed; run hemo to install it" ] ||
            fail "self $command outside a root: $err"
        cmp -s "$work/outside-before" "$bin" || fail "self $command changed the copy outside a root"
    done
}

deleted_while_running() {
    local pid rc=0
    fixture deleted v9.0.0
    starts_hanging deleted_while_running
    rm "$root/bin/hemo" "$net/hang"
    kill "$(cat "$net/curl.pid")"
    ends_within "$pid" 20 || fail "still running after the download failed"
    wait "$pid" || rc=$?
    rm "$net/curl.pid"
    [ "$rc" -eq 1 ] || fail "deleted while running: exit $rc: $(cat "$net/err")"
    grep -qF "$name" "$net/err" || fail "deleted while running: $(cat "$net/err")"
    [ ! -e "$root/bin/hemo" ] || fail "put the deleted hemo back"
    [ -z "$(ls -A "$root/bin")" ] || fail "left $(ls -A "$root/bin")"
}

uninstall() {
    fixture uninstall v9.0.0
    touch "$root/bin/blood"
    self uninstall >"$net/out" 2>"$net/err" || fail "uninstall failed: $(cat "$net/err")"
    printf '%s\n' "Removed $root/bin/hemo." \
        "Blood is still installed in $root. The README says how to remove it." \
        "Startup files were not changed. A PATH line added by hemo is under \"# hemo: $root/bin\"." > "$net/expected"
    cmp -s "$net/expected" "$net/out" || fail "uninstall said: $(cat "$net/out")"
    [ ! -e "$root/bin/hemo" ] || fail "hemo is still there"
    [ -f "$root/bin/blood" ] && [ -d "$root/toolchains" ] || fail "removed more than hemo"
    [ ! -e "$net/log" ] || fail "uninstall used the network: $(cat "$net/log")"
}

own_root() {
    fixture own v9.0.0
    "$root/bin/hemo" --plain --skip-checks --version 0.0.99 --archive "$work/blood-0.0.99-$host.tar.gz" \
        --checksums "$work/sums-0.0.99" >"$net/out" 2>"$net/err" || fail "install from an installed hemo failed: $(cat "$net/err")"
    [ "$("$root/bin/blood")" = "blood 0.0.99" ] || fail "did not install into its own root"
    [ ! -e "$HOME/.blood" ] || fail "installed into $HOME/.blood"
}

# rejects TEXT ARGS...: exit 1 and `hemo: TEXT` alone.
rejects() {
    local text=$1 rc=0 err; shift
    err=$("$bin" "$@" 2>&1) || rc=$?
    [ "$rc" -eq 1 ] && [ "$err" = "hemo: $text" ] || fail "hemo $*: exit $rc: $err"
}

usage() {
    rejects 'self needs update or uninstall' self
    rejects 'self needs update or uninstall' self remove
    rejects 'unknown option: x (run with --help)' self update x
    rejects 'unknown option: self (run with --help)' --plain self
}

for t in updated already_current wrong_digest missing_entry new_hemo_does_not_run signal_during_download \
    copy_outside_a_root deleted_while_running uninstall own_root usage; do
    "$t"; echo "ok: $t"
done
