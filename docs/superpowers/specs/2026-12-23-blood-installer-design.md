# Blood installer: design

Date: 2026-12-23. Status: awaiting owner review.

## Purpose

An unofficial terminal installer for the [Blood](https://github.com/anomalyco/blood) toolchain, written in Blood. It installs the same toolchain, into the same layout, with the same safety checks as upstream's `tools/install/install.sh`, and adds what that script leaves to the user: prerequisite checks with specific failure messages, a download progress display, and the PATH edit.

It lives in its own repository. Upstream takes no outside pull requests, so the hand-off is an issue on `anomalyco/blood` that links this repo. Upstream's `AGENTS.md` says new repo tooling is to be written in Blood and not shell, which is the argument for them adopting it.

Success means: on a clean Linux x86-64, Linux arm64 or macOS arm64 machine, one command produces a working `blood` on PATH in a new shell, and every case in upstream's `install_sh_test.sh` that applies still passes.

## Out of scope for v1

Windows, uninstall, switching between installed versions, HTTP proxies, and IPv6-only hosts under `--native`. `blood update` already handles upgrades once Blood is installed.

## What the user runs

```sh
curl -fsSL https://github.com/<owner>/blood-installer/releases/latest/download/install.sh | sh
```

The shim is a short POSIX script. It detects the host, downloads `blood-installer-<host>.tar.gz` and `SHA256SUMS.txt` from this repo's release, verifies the checksum, unpacks to a temp directory, and runs the binary with the arguments it was given and stdin reattached to `/dev/tty` when one exists.

## Behaviour

The installer runs these steps in order. Each is one line in the display.

| Step | What it does | Failure is |
|---|---|---|
| Check machine | OS and architecture; glibc version; CPU level; Clang version; on macOS, Xcode Command Line Tools | fatal for unsupported OS/arch, musl host, glibc below 2.27, CPU below the release baseline; a warning for Clang missing or below 16 and for missing Xcode tools |
| Resolve version | `latest` through the `releases/latest` redirect, then the GitHub API; or the given `X.Y.Z` | fatal |
| Download | `SHA256SUMS.txt`, then the archive, into a temp directory | fatal |
| Verify | SHA-256 of the archive against its `SHA256SUMS.txt` entry, before any byte is unpacked | fatal |
| Unpack | gzip and tar, streamed, into `toolchains/.stage-<ver>.<random>` under the root | fatal |
| Smoke test | staged `blood --version` with a cleaned environment; first line must be `blood <ver>` | fatal |
| Publish | take the per-version lock, move staging to `toolchains/v<ver>`, swap the `bin/` and `default` symlinks | fatal |
| PATH | add `<root>/bin` to the shell's startup file, if the user agrees | a warning; the line is printed for manual use |

A fatal check message names the measured value and the requirement, for example `glibc 2.26 found; Blood 0.0.19 needs 2.27 or newer`. The CPU check exists so that an old CPU is reported as such, where `install.sh` reports "incompatible CPU/libc or corrupt archive" for three different causes.

If the requested version is already installed and complete from the same source repo, the download through publish steps are skipped and shown as already done.

### Display

On a terminal, the UI is inline (no alternate screen), built on `pkg/tui`: one row per step with a spinner on the active step and a mark on finished ones, plus a progress bar with bytes and percentage during the download. The final frame stays in scrollback. Ctrl-C stops the child process, removes temp and staging directories, releases the lock, restores the terminal, and exits 130.

When stdin or stdout is not a terminal, or `--plain` is given, the same steps print as plain lines with no escape codes. `NO_COLOR` is honoured.

### Options

The options and environment variables of `install.sh` keep their names and meaning: `--version`, `--repo`, `--root`, `--archive`, `--checksums`, `--no-default`, `BLOOD_VERSION`, `BLOOD_HOME`, `BLOOD_TOOLCHAIN_REPO`, `BLOOD_RELEASE_REPO`. New ones:

| Option | Meaning |
|---|---|
| `--plain` | plain line output even on a terminal |
| `--modify-path` / `--no-modify-path` | edit, or never edit, the shell startup file without asking |
| `--native` | download with Blood's own HTTP and TLS stack in place of curl |

With neither PATH option, the installer asks on a terminal and does not edit when there is none.

### Downloads

curl is the default transport, with the flags `install.sh` uses (`--proto =https --tlsv1.2 --max-redirs 5 --retry 3`, connect and total timeouts). It runs as a child process; the UI reads the growing file's size for the progress bar. The total comes from a prior `HEAD` request and the bar becomes a byte counter when no length is known.

Blood's TLS stack is marked unaudited upstream, and the checksum file arrives over the same connection as the archive, so a TLS flaw would not be caught by the checksum. `--native` therefore stays opt-in, prints one line saying the stack is unaudited, follows redirects by hand, and refuses any non-HTTPS hop. When curl is absent and `--native` was not given, the installer stops and names both options. It never falls back silently.

### PATH edit

| `$SHELL` | File | Line |
|---|---|---|
| bash | `~/.bashrc`, and `~/.bash_profile` on macOS | `export PATH="<root>/bin:$PATH"` |
| zsh | `${ZDOTDIR:-~}/.zshrc` | same |
| fish | `~/.config/fish/conf.d/blood.fish` | `fish_add_path <root>/bin` |
| other | none | the line is printed |

The edit appends one marked block, is skipped when the marker or the directory is already present in the file, and is skipped when `<root>/bin` is already on `PATH`. The prompt shows the file and the exact line first.

## Safety requirements

These carry over from `install.sh` and each has a test.

- `SHA256SUMS.txt` parsing accepts the two-space and space-star separators, CRLF and a `./` prefix, and rejects malformed, conflicting or missing entries.
- Checksum comparison happens before unpacking.
- Archive entries are limited to regular files and directories. Absolute paths, drive letters, `..` segments, duplicates, symlinks, hard links and devices are refused, and files are created exclusively so an existing path is never followed.
- File modes and modification times are restored to the nanosecond. The compiler trusts its bundled proof of `std` by file time; losing the times makes a user's first check re-verify `std`.
- Staging is on the same volume as the target, so publishing is one rename.
- The root, `toolchains/` and `bin/` must be real directories. A real file or directory at a symlink path is never overwritten.
- `.source-repo` and `.archive-sha256` are written into the installed toolchain.
- A regular file at `~/.local/bin/blood` produces the shadowing note.

One deliberate difference: the lock. `install.sh` creates a directory at `toolchains/.install-<ver>.lock`; the compiler's `blood update` takes `flock` on a regular file at the same path and never removes it. The installer uses `flock` like the compiler, and when it finds a directory there it treats `install.sh` as the holder and waits up to 300 seconds.

## Structure

One package, `installer`, pinned with `toolchain: "0.0.19"` and a committed `package.lock`. Dependencies: `tui`, `terminal`, `tar` from upstream (`source: .Blood`), plus `http` and `http.tls` for `--native`.

| File | Responsibility | Depends on |
|---|---|---|
| `main.blood` | parse options, pick TUI or plain, run, map the result to an exit code | all |
| `plan.blood` | the ordered steps, the `Event` type they emit (`started`, `progress`, `done`, `warned`, `failed`), and the `Reporter` interface that receives events | nothing |
| `checks.blood` | machine checks; pure parsers for `ldd --version`, `clang --version`, `/proc/cpuinfo` | process, fs |
| `release.blood` | semver and repo-slug validation, asset names and URLs, latest-version resolution | fetch |
| `fetch.blood` | curl child with size polling; native streaming client | process, http |
| `verify.blood` | `SHA256SUMS.txt` parser, streaming SHA-256 | fs |
| `unpack.blood` | gzip into tar into a staging directory, with the entry rules above | tar, fs |
| `publish.blood` | completeness and provenance checks, smoke test, lock, rename, symlink swap | fs, process |
| `shellrc.blood` | pick the startup file, build and apply the edit | fs, env |
| `ui_tui.blood`, `ui_plain.blood` | the two `Reporter` implementations | plan, tui |

The install logic runs on a forked task and knows only `Reporter`. The TUI reporter forwards events through the `tui` inbox and wakes the UI; the plain reporter prints. The PATH question is the one place the logic waits on the UI, through a reply channel.

Error handling: each module has one error enum whose variants carry the values the message needs. `main` is the only place that turns an error into text and an exit code. Messages that exist in `install.sh` keep its wording so anything matching on them keeps working.

## Testing

- **Unit tests** beside each file for the pure parts: sums parser, semver, repo slug, root normalisation, version parsers, CPU flag parsing, shell-file selection and idempotent edit.
- **Archive tests** on synthetic archives built in the test: traversal, absolute path, symlink, hard link, duplicate, read-only directory, fractional mtimes. Extraction is compared against expected mode and mtime.
- **End-to-end tests** run the built binary with `--archive`, `--checksums`, `--root <temp>` and `--plain`, covering the applicable cases of upstream's `install_sh_test.sh`: bad checksum leaves nothing behind, idempotent rerun, upgrade removes a stale `blood-dev` link, `--no-default`, concurrent installs, SIGINT and SIGTERM cleanup, pre-existing lock file and lock directory.
- **TUI test**: one run under a pseudo-terminal asserting exit code, final frame and restored terminal state.
- **Network test**, run by hand and in the release job only: a real install of the latest release into a temp root.

## Build and release

GitHub Actions builds three archives on a tag, each holding the binary, `LICENSE` and `THIRD-PARTY-NOTICES.md` (upstream's MIT notice and the notices for linked `std` and package code, plus musl's licence on Linux):

| Host | Runner | Build |
|---|---|---|
| linux-x86_64 | Ubuntu x86-64 | static musl, `BLOOD_CPU=generic`, `BLOOD_MUSL_SYSROOT` set |
| linux-arm64 | Ubuntu arm64 | static musl, `BLOOD_CPU=generic`, `BLOOD_MUSL_SYSROOT` set |
| macos-arm64 | macOS 15 | default build |

Static musl removes any glibc floor from the installer itself, and `generic` lets it start on a CPU older than Blood supports so it can report that. The Linux jobs fail if `strings` finds `GLIBC_` in the binary: on a host that has both libcs, Blood 0.0.19 links static glibc for a musl target without warning unless the sysroot variable is set. The spike measured about 1.2 MB for a static TUI binary.

The release also carries `install.sh` (the shim) and `SHA256SUMS.txt`.

## Risks

- **No compatibility promise upstream.** Blood APIs, the archive layout and asset names can change in any release. The toolchain pin and lockfile fix the build; the end-to-end network test in the release job catches a changed release layout.
- **macOS is tested only in CI.** There is no local Mac. Keychain trust roots matter only under `--native`.
- **arm64 musl** was not built in the spike (no sysroot on the dev machine). The CI job is the first real test.
- **Trust.** Users run a binary from a third-party repo to install a compiler. The shim verifies its checksum, the source is open, and the README says plainly that this is unofficial.

## Upstream issues to file

Separate from the installer hand-off, with reproductions from `spike/RESULT.md`:

1. `--target x86_64-unknown-linux-musl` links static glibc without warning when `/usr/lib` holds glibc's `crt1.o` and `libc.a` (Arch).
2. `install.sh` and the compiler use incompatible locks on the same path.
3. Three diagnostics that do not name the cause: a bare catch arm over two error types, `errdefer` that consumes a value followed by a fallible consume, and `match try f() {` / a struct literal in an `if` condition.

Each is checked against open issues first.
