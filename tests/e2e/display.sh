#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
bin=$(realpath "${1:-$repo/build/hemo}")
. "$repo/tests/e2e/lib.sh"

export LANG=C.UTF-8 LC_ALL=C.UTF-8
sock="e2e$$"
# A private server without the user's configuration. One per pane: a server that was just told to
# exit can still be on its socket, and a new session there dies with "server exited unexpectedly".
tm() { tmux -L "$sock" -f /dev/null "$@"; }
trap 'tm kill-server 2>/dev/null || :; cleanup' EXIT

sgr_colour=$'\x1b\\[([0-9;]*;)?(3[0-7]|38|4[0-7]|48|9[0-7])[;m]'

# start NAME ENV ARGS...: runs the installer in a new 80x24 pane, without --plain.
start() {
    local name=$1 env=$2; shift 2
    dir="$work/pane-$name"
    mkdir -p "$dir"
    # The installer waits for `go`: it can finish before pipe-pane attaches, which leaves `raw`
    # empty and the colour check with nothing to read.
    cat > "$dir/run.sh" <<RUN
trap : INT
while [ ! -e "$dir/go" ]; do sleep 0.05; done
stty -g > "$dir/before"
env $env "$bin" --version 0.0.99 --skip-checks --root "$dir/r" --archive "$work/blood-0.0.99-$host.tar.gz" --checksums "$work/sums-0.0.99" $*
echo \$? > "$dir/rc"
stty -g > "$dir/after"
sleep 30
RUN
    tm kill-server 2>/dev/null || :
    sock="e2e$$-$name"
    tm new-session -d -x 80 -y 24 "bash $dir/run.sh"
    tm pipe-pane "cat > $dir/raw"
    : > "$dir/go"
}
# -J joins wrapped lines: the paths here are longer than the pane is wide. -S - adds the scrollback.
pane() { tm capture-pane -p -J -S -; }
shows() { # TEXT: waits up to 10 seconds
    for _ in $(seq 100); do pane | grep -qF -- "$1" && return; sleep 0.1; done
    pane >&2; fail "the pane never showed: $1"
}
finished() { # EXIT_CODE
    for _ in $(seq 200); do [ -s "$dir/after" ] && break; sleep 0.1; done
    [ -s "$dir/after" ] || { pane >&2; fail "still running after 20 seconds"; }
    [ "$(cat "$dir/rc")" = "$1" ] || { pane >&2; fail "exit $(cat "$dir/rc"), expected $1"; }
    cmp -s "$dir/before" "$dir/after" || fail "terminal modes were not restored"
    [ "$(tm display -p '#{cursor_flag}')" = 1 ] || fail "the cursor stayed hidden"
    no_scratch "$dir/r"
}

start full "A=1" -y --no-modify-path; finished 0
shows "✓ Publish"; shows "✓ Set default"; shows "Installed blood 0.0.99 to"
echo "ok: final frame"

start mono "NO_COLOR=1" -y --no-modify-path; finished 0
grep -aqE "$sgr_colour" "$work/pane-full/raw" || fail "the colour check finds nothing in a coloured run"
[ -s "$dir/raw" ] || fail "no output was recorded"
! grep -aqE "$sgr_colour" "$dir/raw" || fail "colour despite NO_COLOR"
echo "ok: NO_COLOR"

mkdir -p "$work/pane-ctrlc/r/toolchains/.install-0.0.99.lock"
start ctrlc "A=1" -y --no-modify-path; shows "waiting for another installer"
tm send-keys C-c; finished 130
[ ! -e "$dir/r/toolchains/v0.0.99" ] || fail "Ctrl-C: continued installing"
echo "ok: Ctrl-C"

start enter "A=1" --plain; shows "[Y/n]"
! pane | grep -qF "Resolve version" || fail "the display started before the question"
tm send-keys Enter; finished 0
grep -qF "$dir/r/bin" "$HOME/$rc_file" || fail "Enter did not edit the file"
echo "ok: PATH question, Enter"

start y "A=1" --plain; shows "[Y/n]"; tm send-keys y Enter; finished 0
grep -qF "$dir/r/bin" "$HOME/$rc_file" || fail "y did not edit the file"
echo "ok: PATH question, y"

start no "A=1" --plain; shows "[Y/n]"; tm send-keys n Enter; finished 0
! grep -qF "$dir/r/bin" "$HOME/$rc_file" || fail "n still edited the file"
echo "ok: PATH question, no"
