#!/usr/bin/env bash
# Runs a blood command under a 3 GB memory cap, at most two at a time across all worktrees.
set -euo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
slots=$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)/build-slots
mkdir -p "$slots" "$repo/build/tmp"

slot=""
while [ -z "$slot" ]; do
    for n in 1 2; do
        exec {fd}>"$slots/$n"
        if flock -n "$fd"; then slot=$n; break; fi
        exec {fd}>&-
    done
    [ -n "$slot" ] || sleep 1
done

# A dev test binary does not link on 0.0.19 once a test allocates: `__blood_heap_allocs` is TLS
# in the dev object and not in the std archive.
if [ "${1-}" = test ]; then set -- test --release "${@:2}"; fi

# The child must not inherit the slot: a process it leaves behind would hold it.
cd "$repo"
systemd-run --user --scope --quiet -p MemoryMax=3G -p MemorySwapMax=0 \
    env BLOOD_JOBS=2 TMPDIR="$repo/build/tmp" PATH="$HOME/.blood/bin:$PATH" \
    blood "$@" {fd}>&-
