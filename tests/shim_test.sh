#!/bin/sh
# Runs shim/install.sh against a fake curl and a fake installer binary, once per available shell.
set -eu
here=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
repo=$(dirname -- "$here")
mkdir -p "$repo/build/tmp"
tmp=$(mktemp -d "$repo/build/tmp/shim.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL ($shell_name): $*" >&2; exit 1; }

case "$(uname -sm)" in
  "Darwin arm64") host=macos-arm64 ;;
  "Linux x86_64") host=linux-x86_64 ;;
  "Linux aarch64") host=linux-arm64 ;;
  *) echo "skip: unsupported host"; exit 0 ;;
esac

mkdir -p "$tmp/pkg" "$tmp/bin"
cat > "$tmp/pkg/hemo" <<'BIN'
#!/bin/sh
printf 'args:%s\n' "$*"
printf 'dir:%s\n' "$(dirname -- "$0")"
[ "${1:-}" = "--boom" ] && exit 143
exit 0
BIN
chmod +x "$tmp/pkg/hemo"
tar -czf "$tmp/asset.tar.gz" -C "$tmp/pkg" hemo
if command -v sha256sum >/dev/null 2>&1; then sha=$(sha256sum "$tmp/asset.tar.gz" | cut -d' ' -f1)
else sha=$(shasum -a 256 "$tmp/asset.tar.gz" | cut -d' ' -f1); fi

cat > "$tmp/bin/curl" <<'CURL'
#!/bin/sh
printf '%s\n' "$*" >> "$CURL_LOG"
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2 ;; *) url=$1; shift ;; esac; done
cp "$ASSET" "$out"
CURL
chmod +x "$tmp/bin/curl"

stamp() { # stamp DIGEST OUT
  sed -e 's#@REPO@#own/er#' -e 's#@TAG@#v9.9.9#' -e "s#@SHA_[A-Z0-9_]*@#$1#" "$repo/shim/install.sh" > "$2"
}
stamp "$sha" "$tmp/good.sh"
stamp 0000000000000000000000000000000000000000000000000000000000000000 "$tmp/bad.sh"
# A release without a macOS build, run on a Mac. uname is a function because busybox sh can prefer
# its own applet over a fake on PATH.
{
  echo 'uname() { echo "Darwin arm64"; }'
  sed 's#@SHA_MACOS_ARM64@##' "$repo/shim/install.sh" > "$tmp/nomac.in"
  sed -e 's#@REPO@#own/er#' -e 's#@TAG@#v9.9.9#' -e "s#@SHA_[A-Z0-9_]*@#$sha#" "$tmp/nomac.in"
} > "$tmp/nomac.sh"

run_cases() {
  : > "$tmp/curl.log"
  mkdir -p "$tmp/t"
  # shellcheck disable=SC2086 # "busybox sh" has to split into two words
  run() { PATH="$tmp/bin:$PATH" TMPDIR="$tmp/t" CURL_LOG="$tmp/curl.log" ASSET="$tmp/asset.tar.gz" $shell_cmd "$@"; }

  out=$(run "$tmp/good.sh" --version 0.0.19 --root "/a b" </dev/null) || fail "good run failed"
  printf '%s\n' "$out" | grep -q '^args:--version 0.0.19 --root /a b$' || fail "arguments changed: $out"
  used=$(printf '%s\n' "$out" | sed -n 's/^dir://p')
  [ ! -e "$used" ] || fail "temp directory left: $used"
  grep -q "^-q --proto =https --tlsv1.2 --max-redirs 5 .* -- https://github.com/own/er/releases/download/v9.9.9/hemo-$host.tar.gz\$" "$tmp/curl.log" || fail "curl call: $(cat "$tmp/curl.log")"

  rc=0; run "$tmp/good.sh" --boom </dev/null >/dev/null || rc=$?
  [ "$rc" -eq 143 ] || fail "exit status not passed through: $rc"

  rc=0; err=$(run "$tmp/bad.sh" </dev/null 2>&1) || rc=$?
  [ "$rc" -eq 1 ] || fail "bad digest accepted"
  printf '%s\n' "$err" | grep -q 'SHA-256 mismatch' || fail "bad digest message: $err"
  printf '%s\n' "$err" | grep -q '^args:' && fail "bad digest still ran the binary"

  rc=0; err=$(run "$repo/shim/install.sh" </dev/null 2>&1) || rc=$?
  [ "$rc" -eq 1 ] || fail "unstamped shim exit status: $rc"
  printf '%s\n' "$err" | grep -q 'not a released copy' || fail "unstamped shim ran: $err"

  : > "$tmp/curl.log"
  rc=0; err=$(run "$tmp/nomac.sh" </dev/null 2>&1) || rc=$?
  [ "$rc" -eq 1 ] || fail "macOS without a build: exit status $rc"
  printf '%s\n' "$err" | grep -q 'no prebuilt hemo for macOS arm64; build from source: https://github.com/own/er#build-from-source' || fail "macOS without a build: $err"
  [ ! -s "$tmp/curl.log" ] || fail "macOS without a build downloaded"

  lines=$(wc -l < "$tmp/good.sh")
  n=1
  while [ "$n" -lt "$lines" ]; do
    head -n "$n" "$tmp/good.sh" > "$tmp/cut.sh"
    : > "$tmp/curl.log"
    run "$tmp/cut.sh" </dev/null >/dev/null 2>&1 || :
    [ ! -s "$tmp/curl.log" ] || fail "a copy cut at line $n still ran"
    n=$((n + 1))
  done
  # A download can also stop inside a line: just after the last "main", or halfway through main().
  last=$(tail -n 1 "$tmp/good.sh")
  { sed '$d' "$tmp/good.sh"; printf '%smain' "${last%%main*}"; } > "$tmp/cut-main.sh"
  head -n "$((lines / 2))" "$tmp/good.sh" > "$tmp/cut-mid.sh"
  for cut in cut-main cut-mid; do
    : > "$tmp/curl.log"
    rc=0; out=$(run "$tmp/$cut.sh" </dev/null 2>&1) || rc=$?
    [ "$rc" -ne 0 ] || fail "$cut exited 0: $out"
    printf '%s\n' "$out" | grep -q '^args:' && fail "$cut ran the installer"
    [ ! -s "$tmp/curl.log" ] || fail "$cut downloaded"
  done
  [ -z "$(ls -A "$tmp/t")" ] || fail "left in TMPDIR: $(ls -A "$tmp/t")"
  echo "ok: $shell_name"
}

for shell_name in sh bash dash "busybox sh"; do
  command -v "${shell_name%% *}" >/dev/null 2>&1 || { echo "skip: $shell_name not installed"; continue; }
  shell_cmd=$shell_name
  run_cases
done
