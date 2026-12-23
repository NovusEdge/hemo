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
trap 'tm kill-server 2>/dev/null || :; kill_hung; cleanup' EXIT
# A failed case can leave a fake curl or zsh sleeping in a process group of its own.
kill_hung() {
    local f p
    for f in "$work"/pane-*/net/*.pids; do
        [ -e "$f" ] || continue
        while read -r p; do kill "$p" 2>/dev/null || :; done < "$f"
    done
}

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
finished() { # EXIT_CODE [ROOT]
    for _ in $(seq 200); do [ -s "$dir/after" ] && break; sleep 0.1; done
    [ -s "$dir/after" ] || { pane >&2; fail "still running after 20 seconds"; }
    [ "$(cat "$dir/rc")" = "$1" ] || { pane >&2; fail "exit $(cat "$dir/rc"), expected $1"; }
    cmp -s "$dir/before" "$dir/after" || fail "terminal modes were not restored"
    [ "$(tm display -p '#{cursor_flag}')" = 1 ] || fail "the cursor stayed hidden"
    no_scratch "${2:-$dir/r}"
}

# net NAME LATEST: a curl for one pane that serves the test releases. Files beside it change what it
# does: `offline` makes every call fail, `hang` makes it wait, `nolatest` fails only the lookup.
net() {
    dir="$work/pane-$1"
    mkdir -p "$dir/net" "$dir/home"
    printf '%s' "$2" > "$dir/net/latest"
    printf '[{"tag_name":"v0.0.99"},{"tag_name":"v0.0.98"},{"tag_name":"v0.0.97","prerelease":true}]' > "$dir/net/list"
    cat "$work/sums-0.0.98" "$work/sums-0.0.99" > "$dir/net/SHA256SUMS.txt"
    ln -sf "$work"/blood-0.0.9[89]-"$host".tar.gz "$dir/net/"
    cat > "$dir/net/curl" <<'NET'
#!/bin/sh
here=$(dirname "$0")
[ ! -e "$here/offline" ] || { echo "curl: (6) Could not resolve host: github.com" >&2; exit 6; }
echo $$ >> "$here/curl.pids"
[ ! -e "$here/hang" ] || exec sleep 60
out='' url=''
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2;; -D) shift 2;; https://*) url=$1; shift;; *) shift;; esac; done
case "$url" in
    */releases/latest) [ ! -e "$here/nolatest" ] || exit 22; printf 'https://github.com/anomalyco/blood/releases/tag/v%s' "$(cat "$here/latest")" ;;
    *per_page=20) cat "$here/list" ;;
    *) cat "$here/${url##*/}" > "$out" ;;
esac
NET
    chmod +x "$dir/net/curl"
}

# open NAME COLSxROWS PREFIX ARGS...: runs hemo as a user would, in its own home. PREFIX goes before
# the binary (`env NO_COLOR=1`, `taskset -c 0`), or is empty. `$feed` and `$from` wrap the command in
# a pipe and a redirection, for the case that needs them. `$early` is a key typed before hemo starts.
open() {
    local name=$1 size=$2 prefix=$3; shift 3
    dir="$work/pane-$name"
    cat > "$dir/run.sh" <<RUN
trap : INT
while [ ! -e "$dir/go" ]; do sleep 0.05; done
stty -g > "$dir/before"
${feed:-} sh -c 'echo \$\$ > "$dir/pid"; exec env HOME="$dir/home" PATH="$dir/net:$PATH" $prefix "$bin" --skip-checks $* ${from:-}'
echo \$? > "$dir/rc"
stty -g > "$dir/after"
sleep 30
RUN
    tm kill-server 2>/dev/null || :
    sock="e2e$$-$name"
    tm new-session -d -x "${size%x*}" -y "${size#*x}" "bash $dir/run.sh"
    tm pipe-pane "cat > $dir/raw"
    [ -z "${early:-}" ] || tm send-keys "$early"
    : > "$dir/go"
}
# A key sent right after Escape reads as Alt+key, so a case waits for the next screen in between.
keys() { tm send-keys "$@"; }
root_of() { echo "$work/pane-$1/home/.blood"; }
untouched() { [ -z "$(ls -A "$work/pane-$1/home")" ] || fail "$1: something was written"; }
# default_is ROOT VERSION
default_is() { [ "$(readlink "$1/default")" = "toolchains/v$2" ] || fail "$1/default does not name v$2"; }
# started FILE N: waits up to 10 seconds until N processes have written their pid to FILE.
started() {
    for _ in $(seq 100); do
        [ ! -e "$1" ] || [ "$(wc -l < "$1")" -lt "$2" ] || return 0
        sleep 0.1
    done
    fail "fewer than $2 entries in $1"
}
curls() { started "$dir/net/curl.pids" "$1"; }
# gone FILE: none of the processes listed in FILE is still running.
gone() {
    local p
    while read -r p; do ! kill -0 "$p" 2>/dev/null || fail "process $p of $1 is still running"; done < "$1"
}
no_curl() { gone "$dir/net/curl.pids"; }
# caret COLUMN: waits up to 10 seconds until the terminal cursor shows at that column.
caret() {
    for _ in $(seq 100); do
        [ "$(tm display -p '#{cursor_flag} #{cursor_x}')" != "1 $1" ] || return 0
        sleep 0.1
    done
    pane >&2; fail "no caret at column $1: $(tm display -p '#{cursor_flag} #{cursor_x}')"
}
# The first summary, once the latest version has arrived.
summary() { shows "0.0.99 (latest)"; shows "3) Cancel installation"; }
# question TITLE [KEY...]: waits for the question, then sends the keys.
question() {
    shows "$1"
    shift
    [ $# -eq 0 ] || keys "$@"
}
# The Make default and Add to PATH questions, with the answers as they are.
accept_rest() {
    question "Make it the default toolchain?" Enter
    question "Add blood to your PATH?" Enter
    shows "1) Proceed with installation"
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

net enter-all 0.0.99; open enter-all 80x24 ""; root=$(root_of enter-all)
summary; keys Enter; finished 0 "$root"
default_is "$root" 0.0.99
grep -qF "$root/bin" "$dir/home/$rc_file" || fail "enter-all: no PATH line"
"$root/bin/hemo" --installer-version | grep -q '^hemo [0-9]' || fail "enter-all: the kept hemo does not run"
shows "Installed blood 0.0.99"; shows "Next"
echo "ok: enter-all"

# An Enter typed while the shim was still downloading must not accept Proceed unseen.
net early-enter 0.0.99; early=Enter open early-enter 80x24 ""; root=$(root_of early-enter)
summary; keys q; finished 130 "$root"
shows "Cancelled. Nothing was changed."; untouched early-enter
echo "ok: early-enter"

net customize 0.0.99; open customize 80x24 ""; root="$dir/home/other"
summary; keys 2
question "Which version?"; shows "    0.0.98"; keys Down Down Enter
question "Where should it go?" C-u
# shellcheck disable=SC2088 # the tilde is typed into the field; hemo expands it, not the shell
keys -l '~/otherq'; shows "│ ~/otherq "; caret 10
keys BSpace; caret 9; keys Enter
question "Make it the default toolchain?" Enter
question "Add blood to your PATH?" Space Enter
shows "1) Proceed with installation"; keys Enter; finished 0 "$root"
default_is "$root" 0.0.98
[ ! -e "$dir/home/$rc_file" ] || fail "customize: the startup file was edited"
[ ! -e "$dir/home/.blood" ] || fail "customize: the default root was used too"
echo "ok: customize"

net customize-back 0.0.99; open customize-back 80x24 ""; root=$(root_of customize-back)
summary; keys 2
question "Which version?" Escape
shows "1) Proceed with standard installation"; keys Enter; finished 0 "$root"
default_is "$root" 0.0.99
grep -qF "$root/bin" "$dir/home/$rc_file" || fail "customize-back: no PATH line"
echo "ok: customize-back"

net bad-root 0.0.99; open bad-root 80x24 ""; root="$dir/home/ok"
summary; keys 2
question "Which version?" Enter
question "Where should it go?" C-u
keys -l '/'; keys Enter; shows "must not be '/'"
keys C-u
# shellcheck disable=SC2088
keys -l '~/ok'; keys Enter
accept_rest; keys Enter; finished 0 "$root"
default_is "$root" 0.0.99
[ ! -e "$dir/home/.blood" ] || fail "bad-root: the default root was used too"
echo "ok: bad-root"

net paste-root 0.0.99; open paste-root 80x24 ""; root="$dir/home/pasted"
summary; keys 2
question "Which version?" Enter
question "Where should it go?" C-u
# tmux turns the newline into a carriage return, as most terminals do inside a bracketed paste.
tm set-buffer $'~/pasted\n'; tm paste-buffer -p
shows "│ ~/pasted "; caret 10; shows "2 of 4"
keys Enter; accept_rest; keys Enter; finished 0 "$root"
default_is "$root" 0.0.99
echo "ok: paste-root"

# Esc while a root is being checked. zsh is asked for its startup directory on each check, so a
# zsh that hangs keeps the check running.
net checking 0.0.99
cat > "$dir/net/zsh" <<'ZSH'
#!/bin/sh
here=$(dirname "$0")
[ ! -e "$here/zhang" ] || { echo $$ >> "$here/zsh.pids"; exec sleep 60; }
printf '%s\n' "$HOME"
ZSH
chmod +x "$dir/net/zsh"
open checking 80x24 "env SHELL=$work/pane-checking/net/zsh"
summary; keys 2
question "Which version?" Enter
question "Where should it go?"
: > "$dir/net/zhang"
keys Enter; shows "checking..."; started "$dir/net/zsh.pids" 1
keys Escape; shows "Which version?"
keys q; finished 130 "$(root_of checking)"
gone "$dir/net/zsh.pids"; untouched checking
echo "ok: Esc on a running root check"

# cancel NAME KEY
cancel() {
    net "$1" 0.0.99; open "$1" 80x24 ""
    summary; keys "$2"; finished 130 "$(root_of "$1")"
    shows "Cancelled. Nothing was changed."; untouched "$1"
    echo "ok: $1"
}
cancel cancel-menu 3
cancel cancel-q q
cancel cancel-esc Escape
cancel cancel-ctrlc C-c

# quit_hang NAME KEY [list]: cancels while the latest lookup hangs, and with `list` the list call too.
quit_hang() {
    net "$1" 0.0.99; : > "$dir/net/hang"; open "$1" 80x24 ""
    shows "latest (checking...)"; curls 1
    if [ "${3:-}" = list ]; then keys 2; shows "Which version?"; curls 2; fi
    SECONDS=0
    keys "$2"; finished 130 "$(root_of "$1")"
    [ "$SECONDS" -le 3 ] || fail "$1: took $SECONDS seconds to quit"
    no_curl; shows "Cancelled. Nothing was changed."; untouched "$1"
    echo "ok: $1"
}
quit_hang quit-hang-q q
quit_hang quit-hang-ctrlc C-c
quit_hang quit-hang-list q list

# signalled NAME SIGNAL CODE PREFIX summary|version
signalled() {
    net "$1" 0.0.99; : > "$dir/net/hang"; open "$1" 80x24 "$4"
    shows "latest (checking...)"; curls 1
    if [ "$5" = version ]; then keys 2; shows "Which version?"; curls 2; fi
    kill -"$2" "$(cat "$dir/pid")"
    finished "$3" "$(root_of "$1")"
    no_curl; untouched "$1"
    echo "ok: $1"
}
for place in summary version; do
    signalled "sig-INT-$place" INT 130 "" "$place"
    signalled "sig-TERM-$place" TERM 143 "" "$place"
    signalled "sig-HUP-$place" HUP 129 "" "$place"
done
if [ "$(uname -s)" = Linux ] && command -v taskset >/dev/null && taskset -c 0 true 2>/dev/null; then
    signalled sig-one-cpu TERM 143 "taskset -c 0" summary
else
    echo "skip: sig-one-cpu (needs Linux and taskset on CPU 0)"
fi

# preinstall VERSION ROOT
preinstall() { install "$1" "$2" --no-modify-path </dev/null >/dev/null || fail "could not preinstall $1"; }

net update 0.0.99; preinstall 0.0.98 "$(root_of update)"; open update 80x24 ""; root=$(root_of update)
shows "1) Update to 0.0.99"; keys Enter; finished 0 "$root"
default_is "$root" 0.0.99
[ -x "$root/toolchains/v0.0.98/blood" ] || fail "update: 0.0.98 is gone"
echo "ok: update"

# listing ROOT: every entry with its size and time.
listing() { find "$1" -exec ls -ld {} + | LC_ALL=C sort; }
net current 0.0.99; preinstall 0.0.99 "$(root_of current)"; root=$(root_of current)
listing "$root" > "$dir/listing"; : > "$dir/marker"
open current 80x24 ""
shows "1) Nothing to do, exit"; keys Enter; finished 0 "$root"
[ "$(listing "$root")" = "$(cat "$dir/listing")" ] || fail "current: the root changed"
[ -z "$(find "$root" -newer "$dir/marker")" ] || fail "current: something was written"
echo "ok: current"

net reinstall 0.0.99; preinstall 0.0.99 "$(root_of reinstall)"; root=$(root_of reinstall)
: > "$root/toolchains/v0.0.99/mark"
open reinstall 80x24 ""
shows "4) Reinstall 0.0.99"; keys 4; finished 0 "$root"
[ ! -e "$root/toolchains/v0.0.99/mark" ] || fail "reinstall: the directory was not replaced"
[ -x "$root/toolchains/v0.0.99/blood" ] || fail "reinstall: no toolchain afterwards"
echo "ok: reinstall"

net no-latest 0.0.99; : > "$dir/net/nolatest"; open no-latest 80x24 ""; root=$(root_of no-latest)
shows "latest (could not check)"; keys 2
question "Which version?"; shows "    0.0.98"; keys Down Down Down Enter
shows "Ctrl-C cancel"; keys -l '0.0.98'; shows "❯ 0.0.98"; keys Enter
question "Where should it go?" Enter
accept_rest; keys Enter; finished 0 "$root"
default_is "$root" 0.0.98
echo "ok: no-latest"

net offline 0.0.99; : > "$dir/net/offline"; open offline 80x24 ""; root=$(root_of offline)
shows "latest (could not check)"; keys Enter; finished 1 "$root"
shows "Could not resolve host"
[ -z "$(find "$root" -path "$root/toolchains/v*" 2>/dev/null)" ] || fail "offline: a toolchain was left"
echo "ok: offline"

net yes 0.0.99; open yes 80x24 "" -y; root=$(root_of yes)
finished 0 "$root"
[ -s "$dir/raw" ] || fail "no output was recorded"
! grep -aqF "Cancel installation" "$dir/raw" || fail "-y: the summary menu was drawn"
grep -qF "$root/bin" "$dir/home/$rc_file" || fail "-y: no PATH line"
echo "ok: -y"

net mono-screens 0.0.99; open mono-screens 80x24 "env NO_COLOR=1"
summary; keys q; finished 130 "$(root_of mono-screens)"
grep -aqE "$sgr_colour" "$work/pane-enter-all/raw" || fail "the colour check finds nothing on the screens"
[ -s "$dir/raw" ] || fail "no output was recorded"
! grep -aqE "$sgr_colour" "$dir/raw" || fail "colour on the screens despite NO_COLOR"
echo "ok: mono-screens"

net narrow 0.0.99; open narrow 50x24 ""; root=$(root_of narrow)
summary; shows "▲ Blood"
! pane | grep -qF '█▀▙' || fail "narrow: the banner was drawn"
keys Enter; finished 0 "$root"
default_is "$root" 0.0.99
echo "ok: narrow"

net short 0.0.99; open short 80x19 "" --no-modify-path; root=$(root_of short)
finished 0 "$root"
shows "Installed blood 0.0.99"
! pane | grep -qF "Current installation options" || fail "short: a panel was drawn"
default_is "$root" 0.0.99
echo "ok: short"

net box-22 0.0.99; open box-22 100x22 ""; root=$(root_of box-22)
summary; keys Enter; finished 0 "$root"
shows "✓ Installed blood"; shows "Set default toolchain to"
echo "ok: box-22"

net box-21 0.0.99; open box-21 100x21 ""; root=$(root_of box-21)
summary; keys Enter; finished 0 "$root"
shows "✓ Publish"; shows "Set default toolchain to"
! pane | grep -qF "✓ Installed blood" || fail "box-21: the box was drawn"
echo "ok: box-21"

# shim/install.sh: the script arrives on a pipe and the program gets the terminal as its stdin.
net pipe 0.0.99; feed="echo x |" from="</dev/tty" open pipe 80x24 ""
summary; keys q; finished 130 "$(root_of pipe)"
shows "Cancelled. Nothing was changed."
echo "ok: pipe"
