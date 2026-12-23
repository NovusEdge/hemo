#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
bin=$(realpath "${1:-$repo/build/hemo}")
. "$repo/tests/e2e/lib.sh"

rerun_moves_default() {
    install 0.0.98 "$work/r1" >/dev/null
    install 0.0.99 "$work/r1" >/dev/null
    install 0.0.98 "$work/r1" | grep -q 'already installed at' || fail "no already-installed notice"
    [ "$(readlink "$work/r1/default")" = toolchains/v0.0.98 ] || fail "default did not move back"
    no_scratch "$work/r1"
}

leftover_lock_file() {
    mkdir -p "$work/r2/toolchains"; : > "$work/r2/toolchains/.install-0.0.99.lock"
    install_exec 0.0.99 "$work/r2" >/dev/null & local pid=$!
    ends_within "$pid" 20 || fail "blocked by a leftover lock file"
    wait "$pid" || fail "failed with a leftover lock file"
}

lock_directory_blocks() {
    local lock="$work/r3/toolchains/.install-0.0.99.lock"
    mkdir -p "$lock"
    install_exec 0.0.99 "$work/r3" > "$work/out3" & local pid=$!
    sleep 2
    kill -0 "$pid" || fail "did not wait for the lock directory"
    [ ! -e "$work/r3/toolchains/v0.0.99" ] || fail "published under a held lock"
    rmdir "$lock"
    ends_within "$pid" 20 || fail "still waiting after the lock was released"
    wait "$pid" || fail "failed after the lock was released"
    grep -q 'waiting for another installer' "$work/out3" || fail "no waiting line"
}

two_at_once() {
    install_exec 0.0.99 "$work/r4" > "$work/a4" & local a=$!
    install_exec 0.0.99 "$work/r4" > "$work/b4" & local b=$!
    wait "$a" || fail "first of two failed"; wait "$b" || fail "second of two failed"
    [ "$("$work/r4/bin/blood")" = "blood 0.0.99" ] || fail "broken after two at once"
    no_scratch "$work/r4"
}

leftover_scratch_is_ignored() {
    mkdir -p "$work/r5/toolchains/.stage-0.0.99.1-1-0/x" "$work/r5/toolchains/.download-0.0.99.1-1-0"
    install 0.0.99 "$work/r5" >/dev/null
    [ -d "$work/r5/toolchains/.stage-0.0.99.1-1-0/x" ] || fail "touched another run's staging"
    [ -d "$work/r5/toolchains/.download-0.0.99.1-1-0" ] || fail "touched another run's download"
}

# The lock holds the installer back until `head` has gone, so the lines that follow really are
# written to a closed pipe. Without it a fast install can finish writing first.
closed_stdout() {
    local lock="$work/r6/toolchains/.install-0.0.99.lock"
    mkdir -p "$lock"
    { local rc=0; install 0.0.99 "$work/r6" || rc=$?; echo "$rc" > "$work/rc6"; } | head -n 1 > "$work/out6" &
    local pipeline=$!
    appears '...' "$work/out6" || fail "no first line"
    sleep 1
    [ ! -e "$work/rc6" ] || fail "did not wait for the lock directory"
    rmdir "$lock"
    for _ in $(seq 200); do [ -s "$work/rc6" ] && break; sleep 0.1; done
    wait "$pipeline" || :
    [ "$(cat "$work/rc6" 2>/dev/null)" = 0 ] || fail "died when stdout closed: exit $(cat "$work/rc6" 2>/dev/null)"
    [ "$("$work/r6/bin/blood")" = "blood 0.0.99" ] || fail "died when stdout closed"
    no_scratch "$work/r6"
}

unwritable_root() {
    [ "$(id -u)" -ne 0 ] || { echo "skip: running as root"; return; }
    mkdir -p "$work/r7"; chmod 555 "$work/r7"
    local rc=0 err
    err=$(install 0.0.99 "$work/r7" 2>&1 >/dev/null) || rc=$?
    [ "$rc" -eq 1 ] && printf '%s' "$err" | grep -q "^hemo: $work/r7" || fail "unwritable root: rc=$rc $err"
    [ -z "$(ls -A "$work/r7")" ] || fail "left files in an unwritable root"
}

awkward_home() {
    local home="$work/höme dir"; mkdir -p "$home"
    local out; out=$(HOME="$home" "$bin" --plain --skip-checks --modify-path --version 0.0.99 \
        --archive "$work/blood-0.0.99-$host.tar.gz" --checksums "$work/sums-0.0.99" 2>/dev/null)
    [ ! -e "$home/$rc_file" ] || fail "wrote an unsafe path to $rc_file"
    [ -z "$(find "$home" -maxdepth 1 -type f)" ] || fail "created a startup file: $(ls -A "$home")"
    local line; line=$(printf '%s\n' "$out" | sed -n 's/^  \(export PATH=.*\)$/\1/p')
    [ "$(PATH=/usr/bin:/bin; eval "$line"; command -v blood)" = "$home/.blood/bin/blood" ] || fail "printed line does not work: $line"
}

path_edit_once() {
    install 0.0.99 "$work/r8" --modify-path >/dev/null
    install 0.0.99 "$work/r8" --modify-path >/dev/null
    [ "$(grep -c "$work/r8/bin" "$HOME/$rc_file")" -eq 2 ] || fail "PATH block is not there exactly once"
    install 0.0.99 "$work/r9" --no-modify-path >/dev/null
    ! grep -q "$work/r9" "$HOME/$rc_file" || fail "--no-modify-path edited the file"
}

# Every case shares one $HOME, so the startup file is searched for this case's own roots.
no_terminal_no_plain() {
    local root answer
    for answer in ask yes; do
        root="$work/nt-$answer"
        local args=(--skip-checks --version 0.0.99 --root "$root"
            --archive "$work/blood-0.0.99-$host.tar.gz" --checksums "$work/sums-0.0.99")
        [ "$answer" = ask ] || args+=(-y)
        "$bin" "${args[@]}" </dev/null >"$work/out-$answer" 2>"$work/err-$answer" ||
            fail "$answer: install without a terminal failed: $(cat "$work/err-$answer")"
        grep -qF "$root/bin" "$work/out-$answer" || fail "$answer: no plain lines: $(cat "$work/out-$answer")"
        ! grep -q "$(printf '\033')" "$work/out-$answer" || fail "$answer: escape bytes without a terminal"
        [ -x "$root/bin/hemo" ] || fail "$answer: no hemo in $root/bin"
    done
    ! grep -qF "$work/nt-ask/bin" "$HOME/$rc_file" 2>/dev/null || fail "edited $rc_file without being asked to"
    grep -qF "$work/nt-yes/bin" "$HOME/$rc_file" || fail "-y did not edit $rc_file"
}

for t in rerun_moves_default leftover_lock_file lock_directory_blocks two_at_once leftover_scratch_is_ignored \
    closed_stdout unwritable_root awkward_home path_edit_once no_terminal_no_plain; do
    "$t"; echo "ok: $t"
done
