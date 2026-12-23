#!/usr/bin/env bash
# Builds the release archive for this machine into build/dist. BLOOD is the blood command: a name on
# PATH or a path to a wrapper such as tools/blood.sh, relative to the repository root.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
blood=${BLOOD:-blood}

case "$(uname -sm)" in
    "Linux x86_64") host=linux-x86_64 target=x86_64-unknown-linux-musl ;;
    "Linux aarch64") host=linux-arm64 target=aarch64-unknown-linux-musl ;;
    "Darwin arm64") host=macos-arm64 target="" ;;
    *) echo "unsupported build host" >&2; exit 1 ;;
esac

archive=build/dist/blood-install-$host.tar.gz
mkdir -p build/dist build/pkg
# A failed run must not leave an earlier archive that looks like its result.
rm -f "$archive"

if [ -n "$target" ]; then
    # generic: the installer has to start on a CPU too old for Blood in order to say so.
    BLOOD_CPU=generic "$blood" build installer.main --target "$target" -o build/pkg/blood-install
    # Blood 0.0.19 can link static glibc for a musl target and report success (upstream #2374).
    # grep reads the file itself: in `strings | grep -q` under pipefail, the SIGPIPE that strings
    # gets on an early match fails the pipeline, and the check would pass a glibc binary.
    if grep -q GLIBC_ build/pkg/blood-install; then
        echo "linked against glibc instead of musl; set BLOOD_MUSL_SYSROOT" >&2
        exit 1
    fi
else
    "$blood" build installer.main -o build/pkg/blood-install
fi

cp LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt build/pkg/
tar -czf "$archive" -C build/pkg blood-install LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
ls -l "$archive"
