#!/usr/bin/env bash
# Runs upstream's install.sh tests against blood-install.
# Three cases are cut: 15 fakes `sleep`, 24 fakes `uname`, 26 counts gzip calls, and the binary
# uses none of the three. tests/e2e and release_tests.blood cover what they were for.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../.." && pwd)
bin=$(realpath "${1:-$repo/build/blood-install}")
mkdir -p "$repo/build/tmp"
work=$(mktemp -d "$repo/build/tmp/upstream.XXXXXX")
trap 'chmod -R u+w "$work"; rm -rf "$work"' EXIT

awk '
    /^# [0-9]+\. / { n = $2 + 0; seen[n] = 1; cut = (n == 15 || n == 24 || n == 26) }
    /^echo "ok: install_sh_test/ { cut = 0 }
    !cut { print }
    END { for (i = 1; i <= 29; i++) if (!seen[i]) { print "case " i " not found" > "/dev/stderr"; exit 1 } }
' "$here/install_sh_test.sh" > "$work/install_sh_test.sh"

# exec keeps the installer the direct parent of the fake curl, which case 16 signals through $PPID.
printf '#!/bin/sh\nexec "%s" --plain "$@"\n' "$bin" > "$work/install.sh"

# SHELL picks the form of the printed PATH line, and install.sh knows only the POSIX one.
# Empty stdin keeps a run from a terminal from stopping at the PATH question.
TMPDIR=$work SHELL=/bin/sh sh "$work/install_sh_test.sh" </dev/null
echo "ok: 26 of 29 upstream cases"
