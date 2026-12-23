#!/bin/sh
# Downloads the hemo binary of one release, checks its digest and runs it.
# The release job fills in the values between @ signs.
set -eu

die() { printf 'hemo: %s\n' "$*" >&2; exit 1; }

can_execute_in() {
  probe="$1/probe"
  printf '#!/bin/sh\nexit 0\n' > "$probe" && chmod +x "$probe" && "$probe" 2>/dev/null
}

main() {
  repo='@REPO@'
  tag='@TAG@'
  case "$tag" in v*) ;; *) die "this is not a released copy of the script" ;; esac

  platform=$(uname -sm) || die "failed to detect host platform (uname -sm)"
  case "$platform" in
    "Darwin arm64") host=macos-arm64; want='@SHA_MACOS_ARM64@' ;;
    "Linux x86_64") host=linux-x86_64; want='@SHA_LINUX_X86_64@' ;;
    "Linux aarch64") host=linux-arm64; want='@SHA_LINUX_ARM64@' ;;
    *) die "no prebuilt Blood toolchain for $platform (supported: macOS arm64, Linux x86_64, Linux arm64)" ;;
  esac
  if [ "$host" = macos-arm64 ]; then
    [ -n "$want" ] || die "release $tag has no prebuilt hemo for macOS arm64; build from source: https://github.com/$repo#build-from-source"
    os_version=$(sw_vers -productVersion)
    [ "${os_version%%.*}" -ge 15 ] || die "macOS $os_version found; the installer needs 15 or newer"
  fi
  command -v curl >/dev/null 2>&1 || die "curl was not found on PATH"

  work=""
  trap '[ -z "$work" ] || rm -rf "$work"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  trap 'exit 129' HUP

  first=${TMPDIR:-/tmp}
  second="${HOME:-/nonexistent}/.cache"
  for base in "$first" "$second"; do
    [ "$base" = "$first" ] || mkdir -p "$base" 2>/dev/null || continue
    work=$(mktemp -d "$base/hemo.XXXXXX" 2>/dev/null) || { work=""; continue; }
    if can_execute_in "$work"; then break; fi
    rm -rf "$work"
    work=""
  done
  [ -n "$work" ] || die "cannot run programs from $first or $second (mounted noexec?); set TMPDIR to a directory that allows it"

  name="hemo-$host.tar.gz"
  curl -q --proto '=https' --tlsv1.2 --max-redirs 5 -fsSL --connect-timeout 30 --max-time 600 \
    --retry 3 --retry-delay 2 -o "$work/$name" -- "https://github.com/$repo/releases/download/$tag/$name" ||
    die "could not download $name from release $tag of $repo"

  if command -v sha256sum >/dev/null 2>&1; then
    got=$(sha256sum "$work/$name")
  elif command -v shasum >/dev/null 2>&1; then
    got=$(shasum -a 256 "$work/$name")
  else
    die "neither sha256sum nor shasum is available on PATH"
  fi
  got=${got%% *}
  [ "$got" = "$want" ] || die "SHA-256 mismatch for $name (got $got, expected $want)"

  tar -xzf "$work/$name" -C "$work" hemo || die "failed to unpack archive: $name"

  # Piped into sh, stdin is this script, so the installer gets the terminal when there is one.
  # Not exec: the EXIT trap has to remove the temp directory.
  rc=0
  if (exec </dev/tty) 2>/dev/null; then
    "$work/hemo" "$@" </dev/tty || rc=$?
  else
    "$work/hemo" "$@" </dev/null || rc=$?
  fi
  exit "$rc"
}

# The braces make a download cut inside this line a syntax error, not a run without the arguments.
{ main "$@"; }
