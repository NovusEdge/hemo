#!/usr/bin/env bash
# Installs the latest Blood release from GitHub with BINARY and runs it. Needs the network, so no
# run.sh calls it: only the release and daily workflows do.
set -euo pipefail

fail() { echo "FAIL: $*" >&2; exit 1; }

[ $# -eq 1 ] || fail "usage: tests/network.sh BINARY"
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
bin=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")

# A toolchain is about 1 GB unpacked, too much for a RAM-backed /tmp.
base=${RUNNER_TEMP:-$repo/build/tmp}
mkdir -p "$base"
work=$(mktemp -d "$base/network.XXXXXX")
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT

# A fresh HOME keeps an installed toolchain and the shell startup files out of the run.
export HOME="$work/home"
unset BLOOD_VERSION BLOOD_HOME BLOOD_TOOLCHAIN_REPO BLOOD_RELEASE_REPO
mkdir -p "$HOME" "$work/hello"

# blood obeys the `toolchain:` pin of the nearest package.blood, and this repository's would be
# found from build/tmp. The hello package has no pin and stops that search.
cd "$work/hello"
cat > package.blood <<'BLOOD'
Package {
    name: "p"
    entry: "p.main"
}
BLOOD
cat > main.blood <<'BLOOD'
namespace p

pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    std.sys.Stdio.write_out("hello\n")?
}
BLOOD

root="$work/root"
"$bin" --plain --no-modify-path --version latest --root "$root"

version=$(readlink "$root/default") || fail "the install left no default link in $root"
version=${version#toolchains/v}
reported=$("$root/bin/blood" --version)
case "$reported" in
    "blood $version" | "blood $version "*) ;;
    *) fail "default points at $version, but bin/blood reports: $reported" ;;
esac
echo "ok: installed blood $version"

if ! command -v clang >/dev/null 2>&1; then
    echo "skip: hello world needs clang"
    exit 0
fi
"$root/bin/blood" build p.main -o hello
[ "$(./hello)" = hello ] || fail "hello world printed the wrong text"
echo "ok: built and ran hello world"
