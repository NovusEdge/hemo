# Sourced by the end-to-end scripts. Needs $bin and $repo.
fail() { echo "FAIL: $*" >&2; exit 1; }

# rc_file: macOS terminals start login shells, so the installer edits another file for bash there.
case "$(uname -sm)" in
    "Darwin arm64") host=macos-arm64 rc_file=.bash_profile ;;
    "Linux x86_64") host=linux-x86_64 rc_file=.bashrc ;;
    "Linux aarch64") host=linux-arm64 rc_file=.bashrc ;;
    *) fail "unsupported host" ;;
esac

mkdir -p "$repo/build/tmp"
work=$(mktemp -d "$repo/build/tmp/e2e.XXXXXX")
# A failed check can leave an installer waiting on a lock, or the fake curl sleeping.
cleanup() {
    local p
    for p in $(jobs -p); do kill "$p" 2>/dev/null || :; done
    [ ! -s "$work/curl.pid" ] || kill "$(cat "$work/curl.pid")" 2>/dev/null || :
    chmod -R u+w "$work" 2>/dev/null || :
    rm -rf "$work"
}
trap cleanup EXIT
export HOME="$work/home" SHELL=/bin/bash
mkdir -p "$HOME"
unset BLOOD_VERSION BLOOD_HOME BLOOD_TOOLCHAIN_REPO BLOOD_RELEASE_REPO ZDOTDIR XDG_CONFIG_HOME NO_COLOR BASH_ENV

# No test may reach the network, so a curl nobody asked for fails instead.
mkdir -p "$work/nonet"
printf '#!/bin/sh\necho "e2e: unexpected curl $*" >&2\nexit 99\n' > "$work/nonet/curl"
chmod +x "$work/nonet/curl"
export PATH="$work/nonet:$PATH"

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

# make_release VERSION: an archive and sums whose `blood` prints that version.
make_release() {
    local p="$work/p$1" name="blood-$1-$host.tar.gz"
    mkdir -p "$p/std-store"
    printf '#!/bin/sh\necho "blood %s"\n' "$1" > "$p/blood"
    chmod +x "$p/blood"
    echo k2 > "$p/std-store/sysroot.k2"
    tar -czf "$work/$name" -C "$p" blood std-store
    printf '%s  %s\n' "$(sha "$work/$name")" "$name" > "$work/sums-$1"
}

# install_exec VERSION ROOT [ARGS...]: replaces the shell, so that `install_exec ... &` leaves the
# installer's own pid in $!.
install_exec() {
    local v=$1 r=$2; shift 2
    exec "$bin" --plain --skip-checks --version "$v" --root "$r" \
        --archive "$work/blood-$v-$host.tar.gz" --checksums "$work/sums-$v" "$@"
}

install() ( install_exec "$@" )

# ends_within PID SECONDS
ends_within() {
    local _
    for _ in $(seq $(($2 * 10))); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done
    return 1
}

# appears TEXT FILE: waits up to 10 seconds
appears() {
    local _
    for _ in $(seq 100); do grep -qF -- "$1" "$2" 2>/dev/null && return 0; sleep 0.1; done
    return 1
}

no_scratch() { # ROOT
    [ -z "$(find "$1/toolchains" -maxdepth 1 \( -name '.stage-*' -o -name '.download-*' -o -name '.old-*' \) 2>/dev/null)" ] ||
        fail "scratch left in $1/toolchains"
}

make_release 0.0.98
make_release 0.0.99
