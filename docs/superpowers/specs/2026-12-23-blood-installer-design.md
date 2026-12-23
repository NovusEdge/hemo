# Blood installer: design

Date: 2026-12-23. Status: revised after review, awaiting owner review.

## Purpose

An unofficial terminal installer for the [Blood](https://github.com/anomalyco/blood) toolchain, written in Blood. It installs the same toolchain, into the same layout, with the same safety checks as upstream's `tools/install/install.sh`, and adds what that script leaves to the user: prerequisite checks with specific failure messages, a download progress display, and the PATH edit.

It lives in its own repository under the MIT licence. Upstream takes no outside pull requests, so the hand-off is an issue on `anomalyco/blood` that links this repo. Upstream's `AGENTS.md` says new repo tooling is to be written in Blood and not shell, which is the argument for them adopting it.

**Reference.** "install.sh" in this document means `tools/install/install.sh` at upstream commit `9aed4b2` on `dev`, which is what the README's `raw/HEAD` link serves, with its 29-case `install_sh_test.sh`. The commit is recorded in the repo as `UPSTREAM_REF` so a later comparison is one `git diff`. The tagged `v0.0.19` script is older and has no smoke test.

**Success.** On a clean Linux x86-64, Linux arm64 or macOS arm64 machine, one command produces a working `blood` on PATH in a new terminal, and the upstream test cases pass as listed under Testing.

## Out of scope for v1

Windows, uninstall, switching between installed versions, the `gh` fallback, HTTP proxies and IPv6-only hosts under `--native`. `blood update` handles upgrades for an install under `$HOME/.blood`. It refuses any other root, so the installer prints that note when `--root` or `BLOOD_HOME` points elsewhere. The README gives manual uninstall steps.

## What the user runs

```sh
curl -fsSL https://github.com/<owner>/blood-installer/releases/latest/download/install.sh | sh
curl -fsSL .../install.sh | sh -s -- --no-modify-path     # with options
```

The shim is a POSIX script, checked with `shellcheck` and run under `dash` and `busybox sh` in CI.

- Its whole body is one function called on the last line, so a truncated download runs nothing.
- The release job stamps the release tag and the three archive digests into it. It downloads the archive from that tag with install.sh's hardened curl flags and compares the digest; there is no separate sums download and no second sums parser.
- On macOS it checks `sw_vers` for 15 or newer before downloading.
- It unpacks under `$TMPDIR`, then `$HOME/.cache` if the first is mounted `noexec`, and names `noexec` in the error when both fail.
- It runs the binary with stdin from `/dev/tty` when `(exec </dev/tty) 2>/dev/null` succeeds, and from `/dev/null` otherwise. It does not `exec`: a trap removes the temp directory and the binary's exit status is passed through.

## Behaviour

Input is validated in this order, and the first failure stops the run: options, `--archive`/`--checksums` pairing, root, repo slug, version, host. Then these steps run, each as one line in the display.

| Step | What it does | Failure is |
|---|---|---|
| Check machine | see Machine checks | fatal or a warning, per that section |
| Resolve version | `latest` through the `releases/latest` redirect (accepted only when curl exits 0), then the top-level `tag_name` from the GitHub API; or the given `X.Y.Z` | fatal |
| Download | `SHA256SUMS.txt`, then the archive, into `<root>/toolchains/.download-<ver>.<random>` | fatal |
| Verify | SHA-256 of the archive against its `SHA256SUMS.txt` entry, before any byte is unpacked | fatal |
| Unpack | gzip and tar, streamed, into `<root>/toolchains/.stage-<ver>.<random>` | fatal |
| Smoke test | run the staged `blood --version`; see Smoke test | fatal |
| Publish | take the install lock, re-check, move staging to `toolchains/v<ver>` | fatal |
| Set default | take the default lock, swap `bin/blood`, `bin/blood-dev`, then `default` | fatal |
| PATH | add `<root>/bin` to the shell startup file if the user agreed | a warning; the line is printed |

If the requested version is already installed, complete, and from the same source repo, Download through Publish are skipped and shown as already done. **Set default always runs** unless `--no-default` is given, as in install.sh, so rerunning for an installed version makes it the default. `--no-default` also skips PATH, since it creates no `bin/` links.

Downloads go under the root and not `$TMPDIR`: the archive is 125 MB and `/tmp` is often RAM.

### Output and exit codes

Errors go to stderr with the `blood-install: ` prefix and exit 1. SIGINT exits 130, SIGTERM 143 and SIGHUP 129. Notices keep install.sh's wording on stdout (`already installed at`, `Installed blood X to`, `Set default toolchain to`, `already exists and may shadow`). Error messages that exist in install.sh keep its wording.

The run always ends with the PATH line and "open a new terminal, or run: <line>" when `<root>/bin` is not on the current `PATH`.

### Display

On a terminal the UI is inline (no alternate screen), built on `pkg/tui`: one row per step with a spinner on the active step and a mark on finished ones, a progress bar with bytes and percentage during the download, and "waiting for another installer" during a lock wait. The final state is drawn with a redraw and the UI quits on the following message, so the last frame stays in scrollback.

Plain line output with no escape codes is used when stdin or stdout is not a terminal, when `--plain` is given, when `TERM` is `dumb`, when the locale is not UTF-8, or when the terminal has fewer rows than the frame. `NO_COLOR` is honoured.

### Cancelling

SIGINT, SIGTERM, SIGHUP and a typed Ctrl-C all cancel the install. Cancelling kills a running child, removes the download and staging directories (after `chmod u+w` on their directories, since `std-store/` is read-only), releases locks, restores the terminal, and exits with 128 plus the signal number: 130, 143 or 129.

The mechanism was measured in a second spike (`spike/CANCEL-RESULT.md`), in TUI and plain mode:

1. `main` opens a `std.sys.Signals` watcher for INT, TERM and HUP before anything forks and closes it last. The watcher blocks those signals, which is how it coexists with the exit handlers `pkg/terminal` installs.
2. The install runs as one forked job inside a `scope` and returns its result through a channel.
3. In plain mode `main` alternates between a 100 ms signal wait and a non-blocking receive of the result. In the TUI a second forked task opens its own watcher (a fork cannot capture one) and posts a signal message to the inbox, and `on_event` maps the Ctrl-C key event to code 130, since the TUI quits on Ctrl-C by itself and returns 0.
4. Either way `main` cancels the job, leaving the scope waits for its `defer` blocks, and `main` returns the code.

A cancel only stops code that checks for it, which puts three rules on the job:

- **No `Process.run` or `run_status`, and no blocking file lock.** Both ignored a cancel in the spike; the blocking lock went on to start the next step after the signal. Every child, including the smoke test and the version probes, uses `spawn_io` with a `try_wait` and `wait_within` poll loop. Every lock is a non-blocking poll with a sleep.
- **Children are spawned in their own process group** and aborted on cancel. Without that, a typed Ctrl-C in plain mode also reaches the child, and in 2 of 30 runs the job read the child's death as an ordinary return and carried on.
- **A zero-length sleep is a checkpoint.** `wait_within` returns "still running" on a cancelled scope, so the poll loop needs one per iteration, as do the hashing and unpack loops and the gap between steps.

Not measured: a second signal during cleanup, a child orphaned when the installer itself is killed with SIGKILL, and Ctrl-C on non-Latin keyboard layouts.

### Options

The options and environment variables of install.sh keep their names, meaning and precedence: `--version`, `--repo`, `--root`, `--archive`, `--checksums`, `--no-default`, `BLOOD_VERSION`, `BLOOD_HOME`, `BLOOD_TOOLCHAIN_REPO`, `BLOOD_RELEASE_REPO`. New ones:

| Option | Meaning |
|---|---|
| `--plain` | plain line output even on a terminal |
| `--modify-path` / `--no-modify-path` | edit, or never edit, the shell startup file without asking |
| `--skip-checks` | skip the machine checks |
| `--native` | download with Blood's own HTTP and TLS stack in place of curl |
| `--installer-version` | print the installer's own version (`--version` means the Blood version) |

### Machine checks

| Check | How | Result |
|---|---|---|
| OS and architecture | `std.os.target()`, `host_arch_raw()` | fatal if not Linux x86-64, Linux arm64 or macOS arm64 |
| libc (Linux) | glibc host: the glibc loader exists (`/lib64/ld-linux-x86-64.so.2` or `/lib/ld-linux-aarch64.so.1`). musl host: only the musl loader exists. Version from `getconf GNU_LIBC_VERSION`, then `ldd --version` | musl host is fatal; glibc below 2.27 per the rule below; below 2.29 a warning that native tests needing their own directory fail |
| CPU (Linux) | `/proc/cpuinfo`: `flags` must hold `avx2 bmi2 fma` on x86-64; `Features` must hold `asimddp atomics` on arm64 | per the rule below |
| C compiler (Linux) | `$BLOOD_CC` if set, else `clang`, `--version` | warning if missing or below 16 |
| macOS | `sw_vers -productVersion` 15 or newer; `xcode-select -p` succeeds. `clang` is not run, because without the tools it opens an install dialog | warning |

The glibc and CPU thresholds are facts about Blood 0.0.19. A failure is fatal when the version being installed is no newer than `CHECKED_THROUGH`, a constant holding the newest Blood version the table was checked against. For a newer version it is a warning, and the smoke test decides. A value that cannot be determined is a warning. When the smoke test fails, its error names any check that warned as the likely cause.

A fatal message gives the measured value and the requirement: `glibc 2.26 found; Blood 0.0.19 needs 2.27 or newer`.

### Downloads

curl is the default transport and is found through `PATH`. It runs as a child process with stderr captured (inheriting it would corrupt the display) and included in any download error. The argument list follows install.sh, with `-q` first so a user's `.curlrc` cannot change it and `--` before the URL:

```
curl -q --proto =https --tlsv1.2 --max-redirs 5 -fsSL --connect-timeout 30 --max-time 600
     --retry 3 --retry-delay 2 --max-filesize 536870912 -D <headers> -o <dest> -- <url>
```

The progress total is the `Content-Length` of the last header block in `<headers>`; without one, the bar becomes a byte counter. There is no separate HEAD request, so a full install makes the same four curl calls as install.sh. The UI polls the size of `<dest>`.

Blood's TLS stack is marked unaudited upstream, and the checksum file arrives over the same connection as the archive, so a TLS flaw would not be caught by the checksum. `--native` therefore stays opt-in, prints one line saying the stack is unaudited, follows redirects by hand, and refuses any non-HTTPS hop. When curl is absent and `--native` was not given, the installer stops and names both options. It never falls back on its own.

When `SHA256SUMS.txt` has no entry for this host's archive, the error is `release X has no <host> archive`.

### Smoke test

The staged binary runs as `blood --version` with:

- working directory: the physical path of the download directory;
- `BLOOD_DB`, `BLOOD_HOME` and `BLOOD_STD_STORE` removed from the environment;
- `TMPDIR` set to that same absolute path, `BLOOD_TOOLCHAIN=local`, `BLOOD_TOOLCHAIN_AUTO=0`, `BLOOD_CALLS=off`;
- environment variables that are not valid UTF-8 dropped.

The first stdout line must equal `blood <ver>` or start with `blood <ver> `. Stderr is captured and shown only on failure. The two failure messages are install.sh's.

### PATH edit

The question is asked in plain text before the display starts, when stdin and stdout are both terminals and neither PATH option was given. Enter, `y` or `yes` (any letter case) mean yes; end-of-file or any other answer means no. With no terminal and no option, the file is not edited. The answer is applied at the PATH step.

| `$SHELL` | File | Line |
|---|---|---|
| bash, Linux | `~/.bashrc` | `export PATH="<root>/bin:$PATH"` |
| bash, macOS | the first that exists of `~/.bash_profile`, `~/.bash_login`, `~/.profile`; `~/.bash_profile` is created only when none does | same |
| zsh | `.zshrc` in the directory printed by `zsh -c 'print -r -- ${ZDOTDIR:-$HOME}'` | same |
| fish | `${XDG_CONFIG_HOME:-~/.config}/fish/conf.d/blood.fish`, written whole | `fish_add_path -g <root>/bin` |
| other | none | the line is printed |

Rules:

- `<root>` is the physical absolute root, also for the "already on PATH" test. A relative `--root` never reaches a startup file as a relative entry.
- The file is edited only when that path matches `[A-Za-z0-9_./+@-]+`. Any other path gets the printed line and a warning, which avoids a quoting routine per shell.
- The edit is one marked block appended through an append-mode open, never a rename, so a startup file that is a symlink stays one. A leading newline is added when the file does not end in one. A file that cannot be opened for append gets the printed line.
- Nothing is written when the exact line is already present or `<root>/bin` is already on `PATH`. A marker that names a different directory produces a warning and the new line is appended.

### Shadowing

Besides install.sh's note for a regular file at `~/.local/bin/blood`, the installer compares the first `blood` on `PATH` with `<root>/bin/blood` and names the other one when they differ.

## Safety requirements

Each has a test.

**Root.** `root.blood` ports install.sh's rules, with upstream test cases 18 to 22 as its acceptance list: `/` and its aliases through `..` and symlinks, trailing `/` and `/.`, a symlinked root reached through `link/.` or `link/sub/..`, missing parents, a leading `-`, a newline. The root, `toolchains/` and `bin/` must be real directories.

**Checksums.** The parser accepts the two-space and space-star separators, CRLF and a `./` prefix, and rejects malformed, conflicting or missing entries. Comparison happens before unpacking. The archive is opened once, no-follow, as a regular file, and that one descriptor is used for hashing and then for unpacking, so `--archive FILE` cannot be swapped in between.

**Unpacking.**

- The staging directory is created exclusively with mode 0700 and checked with `lstat`. It becomes 0755 after extraction.
- `pkg/tar`'s extract options reject absolute paths, drive prefixes, `..`, duplicates and devices. They admit in-root symlinks and hard links, so the installer refuses every entry whose kind is not regular file or directory.
- Files are created exclusively. Modes are masked with `0o777`. `blood` and `blood-dev` get the execute bit.
- Modes and modification times are restored to the nanosecond; for directories, after all entries, deepest first. The compiler trusts its bundled proof of `std` by file time, and losing the times makes a user's first check re-verify `std`.
- Limits: 512 MiB archive, 1 GiB unpacked, 100,000 entries.
- A `.source-repo` or `.archive-sha256` inside the archive is removed, and fresh ones are written.

| Reader result | Message |
|---|---|
| path rejected: absolute, drive prefix, parent escape | install.sh's three `archive contains unsafe ... path` messages, without the member name, which the reader does not expose |
| link rejected, or an entry that is not a file or directory | `archive contains unsafe non-regular entry (only files and directories are permitted)` |
| gzip error or any other tar error | `failed to unpack archive: <name>` |

**Publish.** Under the install lock the target is checked again; a complete install from the same repo that appeared meanwhile is kept and reported as `was installed concurrently`. An existing target that is incomplete or from another repo is renamed aside, the staging directory is renamed into place, and the old one is then removed after `chmod u+w` on its directories. Staging is on the same volume, so publishing is one rename.

**Set default.** Order: `bin/blood`, `bin/blood-dev` when present, `default` last, then removal of a stale `bin/blood-dev` link. Each swap creates the link under a temp name and renames it over the target. A real file or directory at a link path is never overwritten.

**Locks.** Two deliberate differences from install.sh, both matching the compiler:

- The install lock is `flock` on a regular file at `toolchains/.install-<ver>.lock`, opened no-follow and rejected if it is not a regular file. install.sh creates a directory at that path, so a directory there means install.sh holds the lock: sleep one second and retry. Once the file is open, the lock is polled non-blocking so a cancel is seen. Both waits share one 300-second deadline and end with install.sh's timeout message. The lock file and a lock directory are never removed.
- The symlink swap is done under `flock` on `<root>/.default.lock`, which the compiler takes for `blood update` and `blood toolchain default`.

## Structure

One package, `installer`, pinned to the newest Blood release at the time the build starts, with a committed `package.lock`. Dependencies: `tui`, `terminal`, `tar` from upstream (`source: .Blood`), plus `http` and `http.tls` for `--native`.

| File | Responsibility |
|---|---|
| `main.blood` | wire the modules, ask the PATH question, pick the reporter, exit |
| `options.blood` | argument and environment parsing, pairing rules |
| `errors.blood` | one top-level `Error` enum, `message(e) -> str`, `exit_code(e) -> u8` |
| `plan.blood` | the ordered steps, the `Event` type (`started`, `progress`, `done`, `warned`, `failed { error }`), the `Reporter` interface |
| `root.blood` | root normalisation and the lstat walk |
| `checks.blood` | machine checks; pure parsers for tool versions and cpuinfo |
| `release.blood` | semver and repo-slug validation, host mapping, asset names and URLs, latest-version resolution |
| `fetch.blood` | curl child with header parsing and size polling; native streaming client |
| `verify.blood` | sums parser, streaming SHA-256 |
| `unpack.blood` | gzip into tar into a staging directory, with the entry rules and the message mapping |
| `smoke.blood` | child environment and the `--version` check |
| `publish.blood` | completeness and provenance checks, install lock, rename |
| `default.blood` | default lock, symlink swaps, shadowing note |
| `shellrc.blood` | startup-file selection, path safety test, the edit |
| `ui_tui.blood`, `ui_plain.blood` | the two reporters |

Rules that keep this buildable in Blood 0.0.19:

- Every public function fails with exactly one error type, its module's enum, and wraps `IoError`, `tar.Error`, gzip errors and `Malformed` at the call. A function that fails with two types cannot be caught with one arm.
- `errors.Error` has one variant per module enum. `plan` depends only on `errors`. Both reporters and `main` render through `errors.message`, so there is one place that turns an error into text.
- The install logic runs on a forked task and knows only `Reporter`. `started`, `done`, `warned` and `failed` events must be delivered (a blocking send); `progress` is lossy (`try_send`).
- No module waits on the UI: the PATH question is asked before the display starts.

## Testing

**Unit tests** beside each file: sums parser, semver, repo slug, host mapping, root normalisation, option pairing, version and cpuinfo parsers, the `CHECKED_THROUGH` rule, curl header parsing, shell-file selection, the path safety test, and the idempotent edit including a symlinked file, a file with no trailing newline and a marker for another root.

**Archive tests** on synthetic archives built in the test: traversal, absolute path, in-root symlink, absolute symlink, hard link, duplicate, setuid bit, bundled receipts, read-only directory, fractional mtimes, each size limit.

**Upstream cases.** A two-line `install.sh` wrapper execs the built binary with `--plain`, and upstream's `install_sh_test.sh` runs against it unmodified where the table says "same". Its fake `curl` works because curl is found through `PATH`.

| Upstream case | Status |
|---|---|
| 1, 2 bad and conflicting checksum | same |
| 3 install, links, shadow note | same |
| 4 idempotent rerun | same |
| 5 upgrade drops stale `blood-dev` | same |
| 6 `--no-default` | same |
| 7 refuses a real `bin/blood` | same |
| 8 invalid version | same |
| 9, 10 symlink and traversal archives | same |
| 11 other `--repo` replaces | same |
| 12, 13, 17 latest by redirect, API fallback, curl exit 22 | same |
| 14 curl stderr shown | same |
| 15 SIGINT during lock wait | adapted: the test signals the installer process itself |
| 16 SIGTERM during download | same |
| 18 to 22 root rules | same |
| 23 receipts | same |
| 24 arm64 mapping through fake `uname` | replaced by a unit test of the host mapping |
| 25 curl hardening, four calls | same |
| 26 gzip called once | not applicable; assert the download directory is gone |
| 27 corrupt gzip with a matching digest | same |
| 28, 29 smoke test | same |

**Added end-to-end cases:** install A, install B, rerun A, and `default` points at A; a leftover regular file at the install lock path (the state `blood toolchain install` leaves) does not block; a lock directory blocks until removed; two installers at once.

**Display test:** one run under a pseudo-terminal asserting the exit code, the final frame and the restored terminal state, and one cancelled run.

**Network tests:** a real install of `latest` into a temp root, with curl and with `--native`. They run in the release job and in a scheduled daily workflow on all three hosts, which opens an issue on failure, so a changed upstream layout is noticed between releases and does not block the release that fixes it.

## Build and release

GitHub Actions builds three archives on a tag. Each holds the binary, `LICENSE`, `THIRD-PARTY-NOTICES.md` and `UNICODE-LICENSE.txt` (upstream's notices for linked `std` and package code, plus musl's licence on Linux).

| Host | Runner | Build |
|---|---|---|
| linux-x86_64 | Ubuntu x86-64 | static musl, `BLOOD_CPU=generic` |
| linux-arm64 | Ubuntu arm64 | static musl, `BLOOD_CPU=generic` |
| macos-arm64 | macOS 15 | default build |

- Every job installs Blood with upstream's `install.sh`, fetched at `UPSTREAM_REF`, at the pinned version. Upstream's `setup-blood` action has no Linux arm64 support.
- The Linux jobs `apt-get install clang musl-dev`, which provides `/usr/lib/<arch>-linux-musl`, the first directory Blood's linker tries, so `BLOOD_MUSL_SYSROOT` stays unset. They fail if `strings` finds `GLIBC_` in the binary: on a host with both libcs, Blood 0.0.19 can link static glibc for a musl target and report success.
- The release is created as a draft, assets are uploaded, the tag and digests are stamped into `install.sh`, and then it is published, so `releases/latest/download/install.sh` never points at a release without its archives.

Static musl removes any glibc floor from the installer itself, and `generic` lets it start on a CPU older than Blood supports and report that. The spike's 1.2 MB figure is for a TUI-only binary; the real one also links `tar`, gzip and, for `--native`, `http` and `tls`.

## Build order

1. Everything except `--native`, through a tagged release that passes the network test with curl.
2. `--native`, as its own release. It is the largest optional piece: five more packages, IPv4 only, TLS 1.3 only, no proxy.

## Risks

- **No compatibility promise upstream.** Blood APIs, the archive layout and asset names can change in any release; 0.0.20 followed 0.0.19 by a day. The toolchain pin and lockfile fix the build. The daily network test catches a changed release layout. `CHECKED_THROUGH` keeps stale thresholds from blocking a newer Blood.
- **macOS is tested only in CI.** There is no local Mac.
- **arm64 musl** was not built in the spike. The CI job is its first test.
- **Trust.** Users run a binary from a third-party repo to install a compiler. The shim pins the digest, the source is open, and the README says plainly that this is unofficial.
- **GitHub's `latest` can be a dev-channel release**, newer than the stable version `blood update` reads. This matches install.sh and is noted in the README.

## Upstream issues

Separate from the installer hand-off:

1. Filed as anomalyco/blood#2374: a musl target links static glibc on a glibc host that has the musl loader installed.
2. Drafted: install.sh cannot take the install lock after the compiler has installed that version, because one uses `mkdir` and the other `flock` on the same path.
3. Three diagnostics that do not name the cause (`spike/RESULT.md`, Q8), to be retested on 0.0.20 and filed only if they still reproduce.
