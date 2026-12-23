#!/usr/bin/env bash
# Writes shim/install.sh to OUT with one release's repository, tag and archive digests filled in.
set -euo pipefail

die() { echo "stamp-shim: $*" >&2; exit 1; }

[ $# -eq 4 ] || die "usage: tools/stamp-shim.sh REPO TAG DIST OUT"
repo=$1 tag=$2 dist=$3 out=$4
shim=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/shim/install.sh

# Both values land inside single quotes in a script that users pipe into sh.
[[ $repo =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "not an OWNER/NAME repository: $repo"
[[ $tag =~ ^v[A-Za-z0-9._+-]+$ ]] || die "not a release tag: $tag"

digest() { # HOST
    local archive="$dist/hemo-$1.tar.gz" line
    [ -f "$archive" ] || die "missing archive: $archive"
    if command -v sha256sum >/dev/null 2>&1; then
        line=$(sha256sum "$archive")
    else
        line=$(shasum -a 256 "$archive")
    fi
    printf '%s\n' "${line%% *}"
}

# Empty when the release has no macOS build; the shim then tells macOS users to build from source.
macos_arm64=""
[ ! -f "$dist/hemo-macos-arm64.tar.gz" ] || macos_arm64=$(digest macos-arm64)
linux_x86_64=$(digest linux-x86_64)
linux_arm64=$(digest linux-arm64)

# OUT appears only when it is complete.
partial=$out.partial
trap 'rm -f "$partial"' EXIT
sed -e "s#@REPO@#$repo#g" \
    -e "s#@TAG@#$tag#g" \
    -e "s#@SHA_MACOS_ARM64@#$macos_arm64#g" \
    -e "s#@SHA_LINUX_X86_64@#$linux_x86_64#g" \
    -e "s#@SHA_LINUX_ARM64@#$linux_arm64#g" \
    "$shim" > "$partial"
if grep -n '@[A-Z0-9_]*@' "$partial" >&2; then
    die "the shim has a placeholder this script does not fill"
fi
mv "$partial" "$out"
