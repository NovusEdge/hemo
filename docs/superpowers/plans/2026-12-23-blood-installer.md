# Blood Installer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Project overrides: no per-task review gates, one Opus sweep at the end (Task 21), tasks run in parallel waves in separate worktrees.

**Goal:** A Blood program, `blood-install`, that installs the Blood toolchain with the layout, checks and messages of upstream's `install.sh`, plus machine checks, a progress display and the PATH edit, with its shim and CI files, ready to publish.

**Architecture:** One Blood package with its code in `src/`. A forked install job runs the steps and reports through a `Reporter` service; `main` watches for signals and shows either plain lines or an inline TUI. Every wait inside the job observes a cancel.

**Tech Stack:** Blood 0.0.19 (`std`, `pkg/tar`, `pkg/tui`, `pkg/terminal`), curl as a child process, POSIX sh for the shim, bash and tmux for end-to-end tests, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-23-blood-installer-design.md`

**Scope:** spec "Build order" step 1 without `--native`, up to but not including creating a GitHub repo, pushing or publishing. `--native` gets its own plan.

## Waves

| Wave | Tasks | Entry check | Exit check (lead, once, on `build-v1`) |
|---|---|---|---|
| 0 | 1 contracts and harness | clean tree on `main`, branch `build-v1` created | `tools/blood.sh check`, `test`, `lint` pass; `build/blood-install --installer-version` prints |
| 1 | 2 options, 3 root, 4 release and verify, 5 tree and locks, 6 child, 7 startup file, 8 shim | wave 0 merged | full `tools/blood.sh test`, `check`, `lint`; `tests/shim_test.sh` |
| 2 | 9 fetch, 10 machine checks, 11 unpack, 12 smoke test, 13 publish and default, 14 display | wave 1 merged | full `test`, `check`, `lint` |
| 3 | 15 install job, then 16 main | wave 2 merged | full `test`, `check`, `lint`, release build; install from `spike/dl/` into a scratch root |
| 4 | 17 upstream cases, 18 end-to-end tests, 19 build and workflows, 20 README and notices | wave 3 merged | `tests/upstream/run.sh`, `tests/e2e/run.sh`, `tests/shim_test.sh`, `tools/release-build.sh` |
| 5 | 21 review sweep (Opus), 22 fix wave | wave 4 merged | every exit check above, once more |
| later | 23 pin bump, deferred until Blood 0.0.20 is released | 0.0.20 tag exists | same as wave 5 |

Tasks in one wave touch disjoint files and can run at the same time. Task 16 is the one exception: it starts after Task 15 is merged.

### How the lead runs a wave

1. Before wave 0: `git switch -c build-v1 main`.
2. Per task: `git worktree add .worktrees/tNN -b tNN build-v1`, with the task number as `NN`. One worktree each is required, because a syntax error in any file of the package fails every `blood` command in that tree.
3. Dispatch a Sonnet implementer with the whole "Implementer brief" section, the "Shared contracts" section and the one task.
4. At wave exit, cherry-pick each task's commit onto `build-v1`, run the exit check, then `git worktree remove .worktrees/tNN` and `git branch -D tNN`. Each worktree holds a `.blood/` store of about 110 MB.

Building is limited by mechanism: `tools/blood.sh` takes one of two machine-wide slots before it runs and caps the command at 3 GB. More than two implementers may be active, but a third waits for a slot. The highest peak the spikes measured for a program of this kind was 436 MiB.

## Global Constraints

- Blood 0.0.19, pinned by `toolchain: "0.0.19"`; `package.lock` is committed.
- "install.sh" means `tools/install/install.sh` at upstream commit `9aed4b2356441e33641f60003ff781e62744f9f3`. Error messages and notices that exist there keep its wording.
- Errors go to stderr with the prefix `blood-install: ` and exit 1. SIGINT exits 130, SIGTERM 143, SIGHUP 129.
- No `Process.run`, no `run_status`, no blocking file lock anywhere in the program.
- "Every public function fails with exactly one error type, its module's enum."
- Limits: 512 MiB archive, 1 GiB unpacked, 100,000 entries. Lock deadline 300 seconds.
- No test needs the network. Large files stay on disk under `build/`, never in `/tmp`.
- Commits: one per task, `git commit -s`, subject names the concrete change, no co-author or AI attribution lines. Nobody pushes.

## Owner decisions left open

Two decisions do not block any task: the project name and when to create the GitHub repo. `blood-install` is the binary name and the error prefix, and the prefix is install.sh's own, so it stays whatever the project is called.

The owner slug and repo name appear as the literal `OWNER/blood-installer` in one tracked file, `README.md`. The shim carries `@REPO@`, which the release workflow stamps from `github.repository`. One later commit runs `sed -i 's#OWNER/blood-installer#<slug>#g' README.md`.

## Spec clarifications

1. **Step order.** Resolve version runs before Check machine. The `CHECKED_THROUGH` rule compares against the version being installed, which is unknown until then.
2. **`latest`.** An explicit version is validated with the other input. A resolved tag is validated at the end of Resolve version, with the same message.
3. **Work directory.** The smoke test needs the download directory, which `--archive` has none of. A directory `toolchains/.download-<ver>.<random>` is always made; for `--archive` it is made after verification, so a bad checksum creates nothing.
4. **Package location.** `package.blood` is at the repo root with `src: "src"`. The loader walks only `src`, so the symlinks and nested packages in `spike/` are never read.
5. **Error enums** live together in `errors.blood` and carry text, not foreign error values, because events are cloned and sent between threads. Each has its own `Cancelled` where it can be cancelled.
6. **Events.** `waiting`, `skipped` and `notice` are added to the spec's five: the first two are rows in the display, the third is an install.sh line for stdout. `main` alone prints an error's text; the TUI only marks the failed row.
7. **Warnings** go to stderr as `blood-install: warning: <text>`.
8. **Extra files.** `child.blood`, `tree.blood`, `locks.blood`, `install.blood` and `project.blood` hold code that two or more spec modules share. Latest-version resolution sits in `fetch.blood`, since it runs curl; its parsers are in `release.blood`.
9. **Paths in messages** use the normalised root as install.sh does. Only PATH lines use the physical root.
10. **`--no-default`** skips the PATH step but still prints the PATH line, as install.sh does.
11. **curl missing.** The spec's message names `--native`. Until that ships, the message names installing curl and `--archive` with `--checksums`.
12. **Smoke test death by signal** is reported as exit `128+n`, which is what a shell reports. A binary that cannot be started is reported as exit 126.
13. **Archive symlink.** `--archive` pointing at a symlink is refused (install.sh accepts it), because the spec requires a no-follow open.
14. **Directory modes** are restored as `(mode & 0o777) | 0o500`, so a hostile mode of 000 cannot block cleanup. Real modes 0555 and 0755 are unchanged.
15. **Upstream cases** run from a copy with cases 15, 24 and 26 cut out by their comment markers. Task 18 has the replacements for 15 and 26, Task 4 the one for 24.
16. **Lock poll.** The spec waits one second between tries for a lock directory. One 200 ms interval serves both the directory and the held file.
17. **Event delivery.** The spec asks for a blocking send for events that must arrive. A cancel does not wake that send, so the TUI reporter retries `try_send` with a 20 ms cancellable sleep.

## Review Focus

Each line is pinned by a test in the task named.

1. The reader of stdout goes away (`blood-install | head -1`): the install finishes, since SIGPIPE would otherwise kill it halfway and leave staging behind. Task 18.
2. A home directory with a space or a non-ASCII letter: the install works, no startup file is edited, and the printed line is quoted so that it can be pasted. Tasks 7 and 18.
3. A `.zshenv` that prints text or never returns: the last line printed is used, and the probe gives up after 5 seconds. Task 10.
4. A root that is not writable: exit 1, the message names the path, nothing is left behind. Task 18.
5. Leftover `.stage-*` and `.download-*` directories from a killed run: the next install succeeds and does not touch them. Task 18.

---

# Implementer brief

Paste this section into every dispatch.

You are implementing one task in a small Blood program. You have not used Blood before.

**Read first:** `/home/novusedge/Projects/blood-upstream/skills/blood/SKILL.md`, then `references/traps.md` beside it. The upstream checkout is read-only, stays at tag v0.0.19, and holds the source of `std/` and `pkg/`. For an API question, run `blood show --docs <symbol>` or grep that checkout. Working spike programs are in `/home/novusedge/Projects/blood-installer/spike/{q2,q3,q4,q5,q6,cancel}/main.blood`, findings in `spike/RESULT.md` and `spike/CANCEL-RESULT.md`. The upstream script: `git -C /home/novusedge/Projects/blood-upstream show 9aed4b2:tools/install/install.sh`.

**About the code in this plan.** Fragments taken from the spikes compiled on 0.0.19. The rest was written from signatures and has not been compiled. When the compiler refuses a line, change its form and keep the signature, the behaviour and the test. Report a signature that cannot work instead of changing it, since another task relies on it.

**Commands.** Work only in your worktree, `/home/novusedge/Projects/blood-installer/.worktrees/tNN`. Run every Blood command through the wrapper, which caps memory, sets `BLOOD_JOBS=2` and an on-disk `TMPDIR`, and may wait for a build slot:

```sh
tools/blood.sh test src/<file>_tests.blood      # while iterating: only your tests
tools/blood.sh test src/<file>_tests.blood -k "text in the test name"
tools/blood.sh check && tools/blood.sh lint     # once, before the commit
```

`blood test` exits 2 when no test matches. Do not run the full suite; the lead does that at wave exit.

**Waiting.** Run long commands in the foreground with a bound, for example `timeout 540 tools/blood.sh test ...`. Never end your turn while a command is running. Stop anything you started before you report.

**Compiler traps:**

- A bare `e =>` arm over a body that raises two error types is refused with a misleading `type_mismatch`. Give each foreign call its own small function that converts one error type.
- `try f()` as a value also needs `f` to raise one type.
- `["-o", out, url]` with `str` parameters is refused (`moved_read_param`). Push arguments one at a time.
- `match try f() {` and `if x == E.V { a: 1 } {` are syntax errors. Bind first, or add parentheses.
- `errdefer` that consumes a value, followed by a fallible call that also consumes it, is refused. Bind the outcome as a `Result`, then `match`.
- A linear value (`std.os.Fd`, `IoChild`, `Sink`, `SignalWatcher`) in a struct field needs an explicit function that takes the struct apart, run from `defer`.
- `fork` cannot capture a `SignalWatcher`, and the message does not say so.
- `wait_within` returns `None` on a cancelled scope, the same as "still running". Follow it with `std.tasks.sleep(std.time.millis(0))?`.
- A forked task reaches only shareable services, and `std.sys.Env` is not one. Read the environment in `main` and pass it as data.
- No symlinks anywhere under `src/`. Tests make theirs in a `TempDir`.
- No `+` on `str`; use interpolation or `push`. `"$name"` interpolates, so a literal dollar is `$$`. Closures cannot be stored.
- Bare items are public. Write `pub` or `priv` on every item.
- A name exists once per package, private helpers included. Start private helper names with your file's word (`fetch_`, `root_`), in tests too.

**Style.** Match `docs/blood-style.md` upstream. A comment states a fact the code cannot show: why a branch exists, the install.sh line it mirrors, a Blood constraint. No banners, no narration. Names say what a value means to the caller. Return early.

**Tests** sit beside the file as `src/<file>_tests.blood`, and each title is a sentence about behaviour. Tests that need modes, symlinks or locks use a real directory:

```blood
provide { std.sys.Host } {
    let dir = std.r#test.TempDir.with_prefix("root")?
    defer std.r#test.TempDir.close_quiet(move dir)
    let base = dir.path().clone()
    ...
}
```

**Finish.** Commit once in your worktree with `git commit -s` and the subject the task gives. No co-author or AI attribution lines. Do not push. Then write the full findings to the task's report file under `/home/novusedge/Projects/blood-installer/spike/reports/`: what you built, test output, every change of form from this plan, and a "Blood issues" heading with a minimal reproduction and exact output for each compiler or library fault you met. File nothing upstream. Reply in at most ten lines.

Every task has the same rhythm: write the tests, run them and see them fail (`unbound_name` for the function under test), implement, run them and see them pass, `check` and `lint`, commit, report. The steps below name what is particular to the task.

---

# Shared contracts

Task 1 creates these. Every later task uses them unchanged.

`src/project.blood`:

```blood
namespace installer

pub const INSTALLER_VERSION: str = "0.1.0"
pub const DEFAULT_REPO: str = "anomalyco/blood"

/// Newest Blood version the glibc and CPU thresholds in `checks.blood` were compared with.
pub const CHECKED_THROUGH: str = "0.0.19"

pub const MAX_ARCHIVE_BYTES: u64 = 536_870_912
```

`src/plan.blood`:

```blood
namespace installer

@derive(Eq, Show, Copy)
pub enum Host { LinuxX64, LinuxArm64, MacArm64 }

@derive(Eq, Show, Copy)
pub enum Step { Resolve, Check, Download, Verify, Unpack, Smoke, Publish, SetDefault, Path }

pub const STEPS: [Step; 9] = [.Resolve, .Check, .Download, .Verify, .Unpack, .Smoke, .Publish, .SetDefault, .Path]

pub fn Step.label(s: Step) -> str {
    match s {
        .Resolve => "Resolve version",
        .Check => "Check machine",
        .Download => "Download",
        .Verify => "Verify",
        .Unpack => "Unpack",
        .Smoke => "Smoke test",
        .Publish => "Publish",
        .SetDefault => "Set default",
        .Path => "PATH",
    }
}

pub enum Event {
    Started { step: Step }
    Progress { received: u64, total: Option<u64> }
    Waiting { reason: str }
    Done { step: Step }
    Skipped { step: Step, reason: str }
    Warned { message: str }
    Notice { line: str }
    Failed { step: Step, error: Error }
}

/// What the install job knows about the display. `Progress` may be dropped by a layer; every
/// other event must arrive.
pub service Reporter {
    fn emit(move event: Event);
}

/// For work done before a display exists.
pub layer SilentReporter: Reporter {
    fn emit(move event: Event) { let _ = event }
}

pub struct LocalArchive { archive: str, checksums: str }

@derive(Eq, Show, Copy)
pub enum PathChoice { Ask, Edit, Leave }

pub struct Options {
    version: str
    repo: str
    root: Option<str>
    local: Option<LocalArchive>
    set_default: bool
    plain: bool
    path_choice: PathChoice
    skip_checks: bool
}

pub enum Command { Install { options: Options }, Help, InstallerVersion }

/// The environment as data, because a forked task cannot reach `std.sys.Env`.
pub struct HostEnv {
    home: Option<str>
    path: str
    shell: str
    blood_cc: Option<str>
    xdg_config_home: Option<str>
    /// Every variable that is valid UTF-8, as `NAME=value`.
    entries: Vec<str>
}

pub enum StartupEdit {
    /// Append `line` to `file`, which may not exist yet.
    Append { file: str, line: str }
    /// Write `file` whole, holding only `line`.
    Whole { file: str, line: str }
    /// No file is edited; the user gets `line`, and `reason` when it is not empty.
    PrintOnly { line: str, reason: str }
}

pub struct InstallPlan {
    /// `latest`, or a valid `X.Y.Z`.
    version: str
    repo: str
    /// As install.sh prints it: normalised, not resolved.
    root: str
    host: Host
    local: Option<LocalArchive>
    set_default: bool
    skip_checks: bool
    startup: StartupEdit
    edit_startup: bool
    env: HostEnv
}
```

`src/errors.blood` holds these enums and `message`. The right column is the exact text; `{x}` is the field.

| Enum and variant | Text |
|---|---|
| `InputError.MissingValue { option: str }` | `{option} requires a value` |
| `InputError.UnknownOption { option: str }` | `unknown option: {option} (run with --help)` |
| `InputError.UnpairedArchive` | `--archive and --checksums must be passed together` |
| `InputError.ArchiveNeedsVersion` | `--version X.Y.Z is required when using --archive` |
| `RootError.HomeUnset` | `HOME is unset; pass --root DIR` |
| `RootError.HasNewline` | `toolchain root must not contain a newline` |
| `RootError.IsFilesystemRoot` | `toolchain root must not be '/'` |
| `RootError.IsSymlink { root: str }` | `toolchain root {root} must be a directory, not a symlink` |
| `RootError.Unresolvable { root: str }` | `cannot resolve toolchain root: {root}` |
| `RootError.ParentMissing { root: str }` | `toolchain root parent does not exist: {root}` |
| `RootError.SubdirIsSymlink { path: str }` | `{path} must be a directory, not a symlink` |
| `ReleaseError.BadRepo { repo: str }` | `invalid repository '{repo}': expected owner/repo` |
| `ReleaseError.BadVersion { version: str }` | `invalid version '{version}': expected X.Y.Z (e.g. 0.1.0)` |
| `ReleaseError.UnsupportedHost { platform: str }` | `no prebuilt Blood toolchain for {platform} (supported: macOS arm64, Linux x86_64, Linux arm64)` |
| `ChildError.NotFound { program: str }` | `{program} was not found on PATH` |
| `ChildError.TimedOut { program: str }` | `{program} did not finish in time` |
| `ChildError.Io { detail: str }` | `{detail}` |
| `FetchError.CurlMissing` | `curl was not found on PATH; install curl, or download the release and pass --archive FILE --checksums FILE` |
| `FetchError.LatestUnresolved { repo: str, detail: str }` | `could not resolve latest release version for {repo} (pass --version X.Y.Z)`, then `: {detail}` when not empty |
| `FetchError.DownloadFailed { file: str, tag: str, repo: str, detail: str }` | `could not download {file} from release {tag} of {repo}`, then `: {detail}` when not empty |
| `VerifyError.BadLine` / `BadDigest` / `BadSeparator` | `malformed SHA256SUMS.txt line` / `digest` / `separator` |
| `VerifyError.Conflicting { name: str }` | `conflicting SHA-256 entries for {name} in SHA256SUMS.txt` |
| `VerifyError.NoHostArchive { version: str, host: str }` | `release {version} has no {host} archive` |
| `VerifyError.Mismatch { name: str, got: str, expected: str }` | `SHA-256 mismatch for {name} (got {got}, expected {expected})` |
| `VerifyError.ArchiveNotFound { path: str }` | `archive not found: {path}` |
| `VerifyError.SumsNotFound { path: str }` | `checksums file not found: {path}` |
| `VerifyError.ArchiveNotRegular { path: str }` | `archive must be a regular file, not a symlink or device: {path}` |
| `VerifyError.ArchiveTooLarge { path: str }` | `archive is larger than 512 MiB: {path}` |
| `TreeError.Io { detail: str }` | `{detail}` |
| `LockError.TimedOut { path: str }` | `timed out waiting for install lock {path} (remove if stale)` |
| `LockError.NotAFile { path: str }` | `lock {path} is not a regular file` |
| `CheckError.Unmet { reasons: Vec<str> }` | the reasons joined with `; `, then ` (--skip-checks installs anyway)` |
| `UnpackError.UnsafeAbsolute` | `archive contains unsafe absolute path` |
| `UnpackError.UnsafeDrive` | `archive contains unsafe drive-qualified path` |
| `UnpackError.UnsafeParent` | `archive contains unsafe parent traversal path` |
| `UnpackError.UnsafeEntry` | `archive contains unsafe non-regular entry (only files and directories are permitted)` |
| `UnpackError.Damaged { name: str }` | `failed to unpack archive: {name}` |
| `UnpackError.TooManyEntries { name: str }` | `archive {name} has more than 100000 entries` |
| `UnpackError.NoBlood { name: str }` | `{name} did not unpack a regular blood executable` |
| `UnpackError.Incomplete { name: str }` | `{name} did not unpack a complete toolchain (blood + std-store/sysroot.k2)` |
| `SmokeError.RunFailed { exit: u32, detail: str, suspects: Vec<str> }` | `staged blood binary failed to run --version (exit {exit}; incompatible CPU/libc or corrupt archive): {detail}`, then `; likely cause: {suspects joined with "; "}` when there are any |
| `SmokeError.WrongOutput { line: str }` | `staged blood --version produced unexpected output: {line}`, with `<empty>` for an empty line |
| `DefaultError.SymlinkedDir { path: str }` | `refusing to write into symlinked directory {path}` |
| `DefaultError.NotASymlink { path: str }` | `refusing to overwrite existing non-symlink {path}` |
| `ShellrcError.Unwritable { path: str, detail: str }` | `could not edit {path}: {detail}` |

`FetchError`, `VerifyError`, `LockError`, `UnpackError`, `SmokeError` and `ShellrcError` also have `Io { detail: str }`, whose text is `{detail}`. `PublishError` and `DefaultError` have `Lock { cause: LockError }`, whose text is the lock's, and `Io { detail: str }`. `ChildError`, `FetchError`, `VerifyError`, `LockError`, `UnpackError` and `SmokeError` have `Cancelled`, whose text is `cancelled`.

The top-level type has one variant per enum above except `ChildError` and `TreeError`, plus two of its own:

```blood
pub enum Error {
    Input { cause: InputError }
    Root { cause: RootError }
    Release { cause: ReleaseError }
    Fetch { cause: FetchError }
    Verify { cause: VerifyError }
    Lock { cause: LockError }
    Check { cause: CheckError }
    Unpack { cause: UnpackError }
    Smoke { cause: SmokeError }
    Publish { cause: PublishError }
    Default { cause: DefaultError }
    Shellrc { cause: ShellrcError }
    Io { detail: str }
    Cancelled
}

pub fn message(e: Error) -> str
pub fn is_cancelled(e: Error) -> bool        // Cancelled at the top, inside a cause, or inside a cause's Lock
pub fn exit_code(e: Error) -> u8             // 130 when is_cancelled(e), else 1
pub fn io_text(e: std.sys.IoError) -> str    // "<path>: <kind.message()>", or only the kind when path is empty
```

---

# Wave 0

### Task 1: Contracts, manifest and harness

**Files:**
- Create: `package.blood`, `package.lock`, `UPSTREAM_REF`, `tools/blood.sh`
- Create: `src/project.blood`, `src/plan.blood`, `src/errors.blood`, `src/main.blood`
- Modify: `.gitignore`
- Test: `src/errors_tests.blood`

**Interfaces:**
- Consumes: nothing.
- Produces: everything under "Shared contracts", and the wrapper `tools/blood.sh`.

Report file: `t01-contracts.md`. This task runs in the main checkout on branch `build-v1`, not in a worktree.

- [ ] **Step 1: Write the manifest and the ignore rules**

`package.blood` (authority sits on the `Dep` lines; a `grants` entry for a direct dependency is refused):

```
/// Terminal installer for the Blood toolchain.
Package {
    name: "installer"
    version: "0.1.0"
    toolchain: "0.0.19"
    entry: "installer.main"
    // Only `src` is walked. The loader refuses any symlink it meets, and `spike/` holds some.
    src: "src"
    ffi: Ffi {}
    deps: [
        Dep { name: "tar", source: .Blood }
        Dep { name: "tui", source: .Blood, caps: [.Env], allow_ffi: true }
        Dep { name: "terminal", source: .Blood, caps: [.Env], allow_ffi: true }
    ]
}
```

Append to `.gitignore`:

```
/build/
/.worktrees/
```

`UPSTREAM_REF` holds one line: `9aed4b2356441e33641f60003ff781e62744f9f3`.

- [ ] **Step 2: Write the wrapper** `tools/blood.sh`, mode 0755

```bash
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

# The child must not inherit the slot: a process it leaves behind would hold it.
cd "$repo"
systemd-run --user --scope --quiet -p MemoryMax=3G -p MemorySwapMax=0 \
    env BLOOD_JOBS=2 TMPDIR="$repo/build/tmp" PATH="$HOME/.blood/bin:$PATH" \
    blood "$@" {fd}>&-
```

- [ ] **Step 3: Write a first `src/main.blood`** and check that the package loads

```blood
namespace installer

pub fn main() -> u8 {
    provide { std.sys.Host } {
        std.sys.Stdio.eprintln("blood-install $INSTALLER_VERSION")
        0
    }
}
```

Add `src/project.blood` from the contracts. Then:

```sh
timeout 540 tools/blood.sh pkg lock
timeout 540 tools/blood.sh build installer.main -o build/blood-install && build/blood-install
```

Expected: `package.lock` lists `tar`, `tui`, `terminal` and their dependencies; the program prints `blood-install 0.1.0`. `pkg lock` uses the network once if the upstream git cache is cold.

If the load fails on a path under `spike/`, the `src` rule does not hold. Move `package.blood`, `package.lock` and `src/` into `installer/`, make `tools/blood.sh` change into that directory, and record it at the top of the report, since every later path shifts.

- [ ] **Step 4: Write the failing tests** `src/errors_tests.blood`

```blood
namespace installer

test "an error keeps the wording install.sh uses" {
    assert message(.Input(.MissingValue { option: "--root" })) == "--root requires a value"
    assert message(.Root(.IsFilesystemRoot)) == "toolchain root must not be '/'"
    assert message(.Verify(.Mismatch { name: "a.tar.gz", got: "1", expected: "2" })) == "SHA-256 mismatch for a.tar.gz (got 1, expected 2)"
}

test "a download error ends with what curl said" {
    let quiet = message(.Fetch(.LatestUnresolved { repo: "o/r", detail: "" }))
    let loud = message(.Fetch(.LatestUnresolved { repo: "o/r", detail: "curl: (22) 403" }))
    assert quiet == "could not resolve latest release version for o/r (pass --version X.Y.Z)"
    assert loud == "$quiet: curl: (22) 403"
}

test "a failed smoke test names the checks that warned" {
    let e: Error = .Smoke(.RunFailed { exit: 132, detail: "illegal instruction", suspects: ["the CPU lacks avx2"] })
    assert message(e) == "staged blood binary failed to run --version (exit 132; incompatible CPU/libc or corrupt archive): illegal instruction; likely cause: the CPU lacks avx2"
}

test "an empty version line is shown as empty" {
    assert message(.Smoke(.WrongOutput { line: "" })) == "staged blood --version produced unexpected output: <empty>"
}

test "a cancel is recognised at any depth" {
    assert is_cancelled(.Cancelled)
    assert is_cancelled(.Fetch(.Cancelled))
    assert is_cancelled(.Publish(.Lock(.Cancelled)))
    assert !is_cancelled(.Publish(.Lock(.TimedOut { path: "x" })))
    assert exit_code(.Cancelled) == 130 && exit_code(.Io { detail: "x" }) == 1
}
```

- [ ] **Step 5:** Run `tools/blood.sh test src/errors_tests.blood`. Expected: refused, `message` is not bound.

- [ ] **Step 6: Add `src/plan.blood` and `src/errors.blood`** exactly as in "Shared contracts". `message` is one `match` that calls a private `errors_<module>_text` per enum. If the compiler asks for a derive so that `Event` can be cloned or sent on a channel, add it to the enum and record which.

- [ ] **Step 7:** Run the tests again, then `check` and `lint`. Expected: 5 passed. Lint may report exports with no caller yet (`unwired_export`); list them in the report and leave them.

- [ ] **Step 8: Commit** (`git add -A` is safe here; check `git status` first)

```sh
git commit -s -m "Add installer package, shared types and error texts"
```

---

# Wave 1

### Task 2: Options

**Files:** Create `src/options.blood`. Test `src/options_tests.blood`.

**Interfaces:**
- Consumes: `Options`, `Command`, `LocalArchive`, `PathChoice`, `HostEnv`, `InputError`, `DEFAULT_REPO`.
- Produces:
  - `pub const USAGE: str`
  - `pub fn parse_command_line(args: [str]) -> Command needs { std.sys.Env } fails { InputError }`
  - `pub fn host_env() -> HostEnv needs { std.sys.Env }`

Mirrors install.sh:28-39 and 279-303. Precedence: option, then environment, then default; an empty environment variable counts as unset. Errors are raised in argument order, and `-h` stops parsing when reached. Report file: `t02-options.md`.

- [ ] **Step 1: Write the failing tests**

```blood
namespace installer

priv fn options_env(pairs: [(str, str)]) -> std.sys.EnvMap fails { std.Malformed } { std.sys.EnvMap.from(pairs)? }

priv fn options_of(args: [str]) -> Options needs { std.sys.Env } fails { InputError } {
    match parse_command_line(args)? {
        .Install { options } => options,
        _ => fail .UnknownOption { option: "not an install" },
    }
}

priv fn options_error(args: [str]) -> Option<InputError> needs { std.sys.Env } {
    try {
        let _ = parse_command_line(args)?
        .None
    } catch {
        e => .Some(e),
    }
}

test "no arguments means the latest release of the default repo" {
    provide { std.sys.Env.Empty } {
        let o = options_of([])?
        assert o.version == "latest" && o.repo == "anomalyco/blood"
        assert o.root is .None && o.local is .None
        assert o.set_default && !o.plain && !o.skip_checks && o.path_choice == PathChoice.Ask
    }
}

test "an option beats the environment and an empty variable counts as unset" {
    let map = options_env([("BLOOD_VERSION", "0.0.7"), ("BLOOD_TOOLCHAIN_REPO", ""), ("BLOOD_RELEASE_REPO", "a/b"), ("BLOOD_HOME", "/opt/blood")])?
    provide { std.sys.Env.Fixed(move map) } {
        let from_env = options_of([])?
        assert from_env.version == "0.0.7" && from_env.repo == "a/b"
        assert from_env.root is .Some(r) && r == "/opt/blood"
        let given = options_of(["--version", "0.0.9", "--repo", "c/d", "--root", "/r"])?
        assert given.version == "0.0.9" && given.repo == "c/d"
        assert given.root is .Some(r) && r == "/r"
    }
}

test "an archive needs its checksums and an exact version" {
    provide { std.sys.Env.Empty } {
        assert options_error(["--archive", "a"]) is .Some(.UnpairedArchive)
        assert options_error(["--checksums", "s"]) is .Some(.UnpairedArchive)
        assert options_error(["--archive", "a", "--checksums", "s"]) is .Some(.ArchiveNeedsVersion)
        assert options_of(["--archive", "a", "--checksums", "s", "--version", "0.0.9"])?.local is .Some(_)
    }
}

test "a missing value and an unknown option are named" {
    provide { std.sys.Env.Empty } {
        assert options_error(["--root"]) is .Some(.MissingValue { option }) && option == "--root"
        assert options_error(["--native"]) is .Some(.UnknownOption { option }) && option == "--native"
        assert options_error(["extra"]) is .Some(.UnknownOption { option }) && option == "extra"
    }
}

test "help and the installer's own version win over what follows them" {
    provide { std.sys.Env.Empty } {
        assert parse_command_line(["--help", "--bogus"])? is .Help
        assert parse_command_line(["--installer-version"])? is .InstallerVersion
    }
}

test "a variable that is not UTF-8 is left out of the child environment" {
    provide { std.sys.Env.Test } {
        std.sys.Env.Test.set("GOOD", "1")
        std.sys.Env.Test.set_bytes(b"BAD", b"\xff\xfe")
        let entries = host_env().entries
        assert entries.contains("GOOD=1")
        for e in entries { assert !e.starts_with("BAD") }
    }
}
```

- [ ] **Step 2: Run them.** Expected: `parse_command_line` is not bound.

- [ ] **Step 3: Implement**

```blood
pub fn parse_command_line(args: [str]) -> Command needs { std.sys.Env } fails { InputError } {
    let options = Options {
        version: std.sys.Env.var_non_empty("BLOOD_VERSION") ?? "latest",
        repo: std.sys.Env.var_non_empty("BLOOD_TOOLCHAIN_REPO") ?? (std.sys.Env.var_non_empty("BLOOD_RELEASE_REPO") ?? DEFAULT_REPO.clone()),
        root: std.sys.Env.var_non_empty("BLOOD_HOME"),
        local: .None,
        set_default: true,
        plain: false,
        path_choice: .Ask,
        skip_checks: false,
    }
    let archive = ""
    let checksums = ""
    let i: u64 = 0
    while i < args.len() {
        let arg = args[i].clone()
        let takes_value = arg == "--version" || arg == "--repo" || arg == "--root" || arg == "--archive" || arg == "--checksums"
        if takes_value {
            if i + 1 >= args.len() { fail .MissingValue { option: arg } }
            let value = args[i + 1].clone()
            if arg == "--version" { options.version = value }
            else if arg == "--repo" { options.repo = value }
            else if arg == "--root" { options.root = if value.is_empty() { .None } else { .Some(value) } }
            else if arg == "--archive" { archive = value }
            else { checksums = value }
            i += 2
            continue
        }
        if arg == "-h" || arg == "--help" { return .Help }
        if arg == "--installer-version" { return .InstallerVersion }
        if arg == "--no-default" { options.set_default = false }
        else if arg == "--plain" { options.plain = true }
        else if arg == "--modify-path" { options.path_choice = .Edit }
        else if arg == "--no-modify-path" { options.path_choice = .Leave }
        else if arg == "--skip-checks" { options.skip_checks = true }
        else { fail .UnknownOption { option: arg } }
        i += 1
    }
    if archive.is_empty() && checksums.is_empty() { return .Install { options } }
    if archive.is_empty() || checksums.is_empty() { fail .UnpairedArchive }
    if options.version == "latest" { fail .ArchiveNeedsVersion }
    options.local = .Some(LocalArchive { archive, checksums })
    .Install { options }
}
```

`host_env` reads `HOME`, `BLOOD_CC` and `XDG_CONFIG_HOME` with `var_non_empty`, `PATH` and `SHELL` with `var(..) ?? ""`, and builds `entries` from `std.sys.Env.vars_bytes()`. Convert each key and value with `to_str()` in a small function returning `Option<str>`, and skip the entry on `.None`.

`USAGE` is install.sh:30-38 with `usage: blood-install [options]`, plus one line each for `--plain`, `--modify-path`, `--no-modify-path`, `--skip-checks` and `--installer-version`, worded as in the spec's Options table. `--native` is not listed.

- [ ] **Step 4: Run the tests** (6 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Parse installer options and environment"`, then report.

---

### Task 3: Toolchain root

**Files:** Create `src/root.blood`. Test `src/root_tests.blood`.

**Interfaces:**
- Consumes: `RootError`.
- Produces:
  - `pub fn trim_root_tail(path: str) -> str`
  - `pub fn resolve_root(given: Option<str>, home: Option<str>) -> str needs { std.sys.Fs } fails { RootError }`, the root as install.sh prints it
  - `pub fn physical_root(root: str) -> str needs { std.sys.Fs } fails { RootError }`

A port of install.sh:264-277 and 305-372, in the same order. Upstream cases 18 to 22 (test script lines 328-439) are the acceptance list. `std.sys.Fs.stat` does not follow a final symlink; `std.sys.Fs.resolve` gives the physical path, accepts missing trailing components, and fails on `missing/..`. Report file: `t03-root.md`.

- [ ] **Step 1: Write the failing tests**

```blood
namespace installer

priv fn root_refusal(given: str) -> Option<RootError> needs { std.sys.Fs } {
    try {
        let _ = resolve_root(.Some(given.clone()), .None)?
        .None
    } catch {
        e => .Some(e),
    }
}

test "trailing slashes and dots are dropped" {
    assert trim_root_tail("/a/b///") == "/a/b"
    assert trim_root_tail("/a/./.") == "/a"
    assert trim_root_tail("///") == "/" && trim_root_tail("/./") == "/" && trim_root_tail("") == "/"
    assert trim_root_tail(".") == "." && trim_root_tail("./.") == "."
    assert trim_root_tail("/v1..v2") == "/v1..v2"
}

test "the root defaults to .blood in the home directory" {
    provide { std.sys.Host } {
        assert resolve_root(.None, .Some("/home/nobody-here"))? == "/home/nobody-here/.blood"
        let refused = try { let _ = resolve_root(.None, .None)?; false } catch { .HomeUnset => true, _ => false }
        assert refused
    }
}

test "every spelling of the filesystem root is refused" {
    provide { std.sys.Host } {
        for bad in ["/", "//", "///", "/.", "/./", "/.///./", "/..", "//..", "/../", "/usr/..", "//usr/..", "/usr/../", "/usr/bin/../..", "//usr/bin/../.."] {
            assert root_refusal(bad) is .Some(.IsFilesystemRoot)
        }
    }
}

test "a newline is refused and a leading dash is a relative path" {
    provide { std.sys.Host } {
        assert root_refusal("/a\nb") is .Some(.HasNewline)
        assert resolve_root(.Some("-local"), .None)? == "./-local"
    }
}

test "a root reached through a symlink is refused, whatever it is spelled like" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("root")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/real/sub/a")?
        std.sys.Fs.make_dir_all("$t/real/sub/b")?
        std.sys.Fs.symlink("$t/real", "$t/link")?
        std.sys.Fs.symlink("/", "$t/slash")?
        std.sys.Fs.symlink("$t/gone", "$t/dangling")?
        for tail in ["link", "link///", "link/.", "link/././/", "link/sub/..", "link/sub/./..", "link/sub/a/../..", "link/sub/a/../b/../..", "slash/.", "dangling/."] {
            assert root_refusal("$t/$tail") is .Some(.IsSymlink { .. })
        }
        for tail in ["slash/..", "slash/usr/../.."] {
            assert root_refusal("$t/$tail") is .Some(.IsFilesystemRoot)
        }
    }
}

test "a missing parent is refused only when the path climbs out of it" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("root")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/here")?
        assert root_refusal("$t/none/..") is .Some(.ParentMissing { .. })
        assert root_refusal("$t/none/../foo") is .Some(.ParentMissing { .. })
        assert root_refusal("$t/here/../new-a/new-b") is .None
        assert root_refusal("$t/v1..v2/blood") is .None
    }
}

test "a symlink popped by a parent step uses its physical target" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("root")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/one")?
        std.sys.Fs.make_dir_all("$t/two/child")?
        std.sys.Fs.symlink("$t/one", "$t/a")?
        std.sys.Fs.symlink("$t/two/child", "$t/one/b")?
        assert physical_root(resolve_root(.Some("$t/a/b/.."), .None)?)? == "$t/two"
    }
}

test "toolchains and bin must be real directories" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("root")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/r")?
        std.sys.Fs.symlink("/usr", "$t/r/bin")?
        assert root_refusal("$t/r") is .Some(.SubdirIsSymlink { path }) && path == "$t/r/bin"
    }
}
```

- [ ] **Step 2: Run them.** Expected: `trim_root_tail` is not bound.

- [ ] **Step 3: Implement**

```blood
/// install.sh:264-277.
pub fn trim_root_tail(path: str) -> str {
    let end: u64 = path.len()
    while end > 0 {
        let head = path[0..end]
        if head == "/" || head == "." { break }
        if head.ends_with("/") { end -= 1 }
        else if head.ends_with("/.") { end -= 2 }
        else { break }
    }
    if end == 0 { "/" } else { path[0..end].to_owned() }
}

priv fn root_is_symlink(path: str) -> bool needs { std.sys.Fs } {
    try { std.sys.Fs.stat(path)?.kind is .Symlink } catch { std.sys.IoError { .. } => false }
}

/// `[ -d path ]`: true through a symlink.
priv fn root_is_dir(path: str) -> bool needs { std.sys.Fs } {
    try { std.sys.Fs.stat(std.sys.Fs.resolve(path)?)?.kind is .Dir } catch { std.sys.IoError { .. } => false }
}

/// `path` without its last component; `.` for a bare name.
priv fn root_parent(path: str) -> str {
    let cut: Option<u64> = .None
    for i in 0..path.len() { if path.byte(i) == '/' { cut = .Some(i) } }
    match cut {
        .Some(at) => trim_root_tail(path[0..at]),
        .None => ".",
    }
}

/// install.sh:319-346. `link/sub/..` names `link` again, so each `..` cancels one component to
/// its left. The walk stops at a symlink it would cancel, because `..` there leaves the target.
priv fn root_climbs_back_to_symlink(root: str) -> bool needs { std.sys.Fs } {
    let rest = root.clone()
    let climbs: u64 = 0
    loop {
        if rest.ends_with("/..") {
            climbs += 1
            rest = trim_root_tail(rest[0..rest.len() - 3])
            continue
        }
        if rest == "/" || rest == "." || rest == ".." || climbs == 0 || root_is_symlink(rest) { break }
        climbs -= 1
        rest = root_parent(rest)
    }
    climbs == 0 && root_is_symlink(rest)
}
```

`resolve_root` runs these checks in order:

1. Pick `given`, else `"$home/.blood"`, else `HomeUnset`.
2. A newline gives `HasNewline`; a leading `-` gets `./` in front; then `trim_root_tail`.
3. `/` gives `IsFilesystemRoot`. A symlink gives `IsSymlink { root }`. When the root ends in `/..` and `root_climbs_back_to_symlink` holds, also `IsSymlink { root }`.
4. If `root_is_dir(root)`: resolve it (`Unresolvable` on failure), trim, and `/` gives `IsFilesystemRoot`.
5. Otherwise, if any component is `..`: when the root is `..` or ends in `/..`, `ParentMissing { root }`. When it does not, step up with `root_parent` until the prefix is `..` or ends in `/..`; `ParentMissing { root }` unless `root_is_dir` holds for that prefix. A `..` inside a name such as `v1..v2` is not a component, so compare whole components.
6. `toolchains`, then `bin`, as symlinks give `SubdirIsSymlink { path }`.

`physical_root` is `trim_root_tail(std.sys.Fs.resolve(root)?)` with `Unresolvable` on failure.

- [ ] **Step 4: Run the tests** (8 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Port install.sh root validation"`, then report.

---

### Task 4: Release names and checksum verification

**Files:** Create `src/release.blood`, `src/verify.blood`. Test `src/release_tests.blood`, `src/verify_tests.blood`.

**Interfaces:**
- Consumes: `Host`, `ReleaseError`, `VerifyError`, `MAX_ARCHIVE_BYTES`, `io_text`.
- Produces, in `release.blood`:
  - `pub fn is_semver(text: str) -> bool` (install.sh:41-57)
  - `pub fn check_version(text: str) -> str fails { ReleaseError }`: drops one leading `v`, else `BadVersion` with the text after the drop
  - `pub fn is_newer(a: str, b: str) -> bool`, both already valid
  - `pub fn check_repo(repo: str) fails { ReleaseError }` (install.sh:59-69)
  - `pub fn host_for(os: std.os.Os, arch: Option<std.os.CpuArch>) -> Host fails { ReleaseError }`
  - `pub fn Host.asset(h: Host) -> str`: `linux-x86_64`, `linux-arm64`, `macos-arm64`
  - `pub fn archive_name(version: str, host: Host) -> str`: `blood-<version>-<asset>.tar.gz`
  - `pub fn asset_url(repo: str, version: str, file: str) -> str`: `https://github.com/<repo>/releases/download/v<version>/<file>`
  - `pub fn tag_from_redirect(url: str) -> Option<str>` (install.sh:168-180)
  - `pub fn tag_from_api(body: [u8]) -> Option<str>`
- Produces, in `verify.blood`:
  - `pub fn listed_digest(sums: str, name: str) -> Option<str> fails { VerifyError }` (install.sh:106-139)
  - `pub fn read_sums(path: str) -> str needs { std.sys.Fs } fails { VerifyError }`
  - `pub fn open_archive(path: str) -> std.os.Fd needs { std.sys.Fs } fails { VerifyError }`
  - `pub fn sha256_of(fd: std.os.Fd) -> str needs { std.sys.Fs, std.tasks.Tasks } fails { VerifyError }`

Report file: `t04-release-verify.md`.

- [ ] **Step 1: Write the failing tests**

`src/release_tests.blood`:

```blood
namespace installer

test "a version is three numbers without leading zeros" {
    for ok in ["0.0.19", "1.20.300", "0.0.0"] { assert is_semver(ok) }
    for bad in ["", "1.2", "1.2.3.4", "1..3", ".1.2", "1.2.", "01.2.3", "1.2.3-rc1", "../evil", "v1.2.3"] { assert !is_semver(bad) }
    assert check_version("v0.0.19")? == "0.0.19"
}

test "versions compare by number, at any length" {
    assert is_newer("0.0.20", "0.0.19") && is_newer("0.0.100", "0.0.99") && is_newer("0.1.0", "0.0.999")
    assert is_newer("0.0.99999999999999999999999", "0.0.19")
    assert !is_newer("0.0.19", "0.0.19") && !is_newer("0.0.9", "0.0.19")
}

priv fn release_repo_ok(repo: str) -> bool {
    try { check_repo(repo)?; true } catch { _ => false }
}

test "a repo is one owner and one name" {
    for ok in ["anomalyco/blood", "a.b/c_d-e"] { assert release_repo_ok(ok) }
    for bad in ["", "blood", "/blood", "a/", "a/b/c", "a/..", "a b/c", "a/b?x"] { assert !release_repo_ok(bad) }
}

test "each supported machine maps to its archive name" {
    assert archive_name("0.0.99", host_for(.Linux, .Some(.Aarch64))?) == "blood-0.0.99-linux-arm64.tar.gz"
    assert Host.asset(host_for(.Linux, .Some(.X86_64))?) == "linux-x86_64"
    assert Host.asset(host_for(.MacOs, .Some(.Aarch64))?) == "macos-arm64"
    let refused = try { let _ = host_for(.MacOs, .Some(.X86_64))?; "" } catch { .UnsupportedHost { platform } => platform, _ => "" }
    assert refused == "Darwin x86_64"
}

test "a tag is read only from a release tag URL" {
    assert tag_from_redirect("https://github.com/o/r/releases/tag/v0.0.17?ref=test") is .Some(t) && t == "v0.0.17"
    assert tag_from_redirect("https://github.com/o/r/releases") is .None
    assert tag_from_redirect("https://github.com/o/r/releases/tag/") is .None
    assert tag_from_redirect("https://github.com/o/r/releases/tag/a/b") is .None
    assert tag_from_redirect("https://evil.example/o/r/releases/tag/v1.0.0") is .None
}

test "only the top-level tag_name counts" {
    let body = "{\"id\":1,\"tag_name\":\"v0.0.17\",\"body\":\"say \\\"tag_name\\\":\\\"v9.9.9\\\"\",\"extra\":{\"tag_name\":\"v9.9.9\"}}"
    assert tag_from_api(std.bytes.of_str(body)) is .Some(t) && t == "v0.0.17"
    assert tag_from_api(std.bytes.of_str("{\"extra\":{\"tag_name\":\"v9.9.9\"}}")) is .None
    assert tag_from_api(std.bytes.of_str("<html>")) is .None
}
```

`src/verify_tests.blood`:

```blood
namespace installer

const VERIFY_A: str = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
const VERIFY_B: str = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"

priv fn verify_refusal(sums: str) -> Option<VerifyError> {
    try {
        let _ = listed_digest(sums, "x.tar.gz")?
        .None
    } catch {
        e => .Some(e),
    }
}

test "both separators, CRLF, a leading ./ and upper case are accepted" {
    let upper = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
    for sums in ["$VERIFY_A  x.tar.gz\n", "$VERIFY_A *x.tar.gz", "$VERIFY_A  ./x.tar.gz\r\n", "$upper  x.tar.gz\n", "\n$VERIFY_B  other\n$VERIFY_A  x.tar.gz\n"] {
        assert listed_digest(sums, "x.tar.gz")? is .Some(d) && d == VERIFY_A
    }
}

test "a repeated entry is fine and a conflicting one is not" {
    assert listed_digest("$VERIFY_A  x.tar.gz\n$VERIFY_A  x.tar.gz\n", "x.tar.gz")? is .Some(_)
    assert verify_refusal("$VERIFY_A  x.tar.gz\n$VERIFY_B  x.tar.gz\n") is .Some(.Conflicting { .. })
}

test "a malformed line fails even when it is about another file" {
    assert verify_refusal("abc\n") is .Some(.BadLine)
    assert verify_refusal("zaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa  other\n") is .Some(.BadDigest)
    assert verify_refusal("$VERIFY_A\tother\n") is .Some(.BadSeparator)
    assert listed_digest("$VERIFY_A  other\n", "x.tar.gz")? is .None
}

test "hashing leaves the descriptor usable for a second read" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("verify")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let path = dir.join("abc")?
        std.sys.write_text(path, "abc")?
        let fd = open_archive(path)?
        defer std.sys.Fs.close_quiet(move fd)
        let want = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        assert sha256_of(fd)? == want && sha256_of(fd)? == want
    }
}

test "an archive over 512 MiB is refused without being read" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("verify")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let path = dir.join("big")?
        let sparse = std.sys.Fs.open(path, .CreateNew)?
        std.sys.Fs.truncate(sparse, MAX_ARCHIVE_BYTES + 1)?
        std.sys.Fs.close_quiet(move sparse)
        let refused = try {
            let fd = open_archive(path)?
            std.sys.Fs.close_quiet(move fd)
            false
        } catch {
            .ArchiveTooLarge { .. } => true,
            _ => false,
        }
        assert refused
    }
}

test "an archive must be a regular file reached without a symlink" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("verify")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.write_text("$t/real", "x")?
        std.sys.Fs.symlink("$t/real", "$t/link")?
        for (name, missing) in [("link", false), ("gone", true), (".", false)] {
            let seen = try {
                let fd = open_archive("$t/$name")?
                std.sys.Fs.close_quiet(move fd)
                "opened"
            } catch {
                .ArchiveNotFound { .. } => "missing",
                .ArchiveNotRegular { .. } => "irregular",
                _ => "other",
            }
            assert seen == (if missing { "missing" } else { "irregular" })
        }
    }
}
```

- [ ] **Step 2: Run them.** Expected: names not bound.

- [ ] **Step 3: Implement.** The parts with a choice in them:

```blood
/// Compares digit strings, so a segment longer than any integer type still orders.
pub fn is_newer(a: str, b: str) -> bool {
    let left = a.split(".")
    let right = b.split(".")
    for i in 0..3u64 {
        if left[i] == right[i] { continue }
        if left[i].len() != right[i].len() { return left[i].len() > right[i].len() }
        return left[i] > right[i]
    }
    false
}

pub fn tag_from_api(body: [u8]) -> Option<str> {
    try { std.json.Cursor.new(body).opt_str("tag_name")? } catch { std.json.Bad { .. } => .None }
}

/// Reads by offset: the same descriptor is unpacked afterwards, and `Fs` has no seek.
pub fn sha256_of(fd: std.os.Fd) -> str needs { std.sys.Fs, std.tasks.Tasks } fails { VerifyError } {
    let hasher = std.crypto.Sha256.new()
    let chunk = std.bytes.Bytes.with_capacity(VERIFY_CHUNK)
    let at: u64 = 0
    loop {
        verify_checkpoint()?
        chunk.clear()
        let n = verify_read(fd, at, mut chunk)?
        if n == 0 { break }
        hasher.update(chunk.view_of())
        at += n
    }
    std.enc.hex_str(hasher.finish())
}
```

`VERIFY_CHUNK` is 1 MiB. `verify_read` wraps `std.sys.Fs.read_at(fd, at, VERIFY_CHUNK, mut chunk)`; `verify_checkpoint` turns `std.tasks.Cancelled` from `std.tasks.sleep(std.time.millis(0))` into `VerifyError.Cancelled`. If `str` has no `>`, compare with `std.bytes` on the two byte views.

`tag_from_redirect` cuts at the first `?` or `#`, requires the prefix `https://github.com/`, and takes what follows the last `/releases/tag/`.

`listed_digest` works on each line after removing every `\r`: empty lines are skipped; under 64 bytes is `BadLine`; a non-hex byte in the first 64 is `BadDigest`; bytes 64 and 65 must be two spaces, or a space and `*`, else `BadSeparator`. Test `is_char_boundary` before slicing, because a slice inside a character traps; a failed test there is `BadDigest`.

`open_archive` opens with `.ReadNonBlockNoFollow`. `NotFound` maps to `ArchiveNotFound`; `.Other { code }` with `std.os.ELOOP` to `ArchiveNotRegular`. Then `stat_fd` must report `.File` (`ArchiveNotRegular`) and at most `MAX_ARCHIVE_BYTES` (`ArchiveTooLarge`); close the descriptor before failing.

`read_sums` uses `std.sys.Fs.read_regular_bounded(path, 1_048_576)`; `NotFound` maps to `SumsNotFound`, text that is not UTF-8 to `BadLine`.

- [ ] **Step 4: Run both test files** (6 and 6 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Add release naming and checksum verification"`, then report.

---

### Task 5: Directory helpers and locks

**Files:** Create `src/tree.blood`, `src/locks.blood`. Test `src/tree_tests.blood`, `src/locks_tests.blood`.

**Interfaces:**
- Consumes: `TreeError`, `LockError`, `Reporter`, `SilentReporter`, `io_text`.
- Produces, in `tree.blood`:
  - `pub fn create_private_dir(parent: str, prefix: str) -> str needs { std.sys.Fs } fails { TreeError }`: `<parent>/<prefix><random>`, exclusive, mode 0700
  - `pub fn set_path_mode(path: str, mode: u32) needs { std.sys.Fs } fails { TreeError }`
  - `pub fn remove_protected_tree(path: str) needs { std.sys.Fs } fails { TreeError }`: a missing path is success
  - `pub fn is_complete_toolchain(dir: str) -> bool needs { std.sys.Fs }` (install.sh:81-87)
  - `pub fn is_from_repo(dir: str, repo: str) -> bool needs { std.sys.Fs }` (install.sh:89-94)
  - `pub fn is_executable_file(path: str) -> bool needs { std.sys.Fs }`: regular, not a symlink, any execute bit
- Produces, in `locks.blood`:
  - `pub struct LockRule { directory_means_held: bool, wait_ms: u64 = 300_000 }`
  - `pub fn acquire_lock(path: str, rule: LockRule) -> std.os.Fd needs { std.sys.Fs, std.tasks.Tasks, Reporter } fails { LockError }`; the lock is held until the descriptor closes

Report file: `t05-tree-locks.md`.

- [ ] **Step 1: Write the failing tests**

`src/tree_tests.blood`:

```blood
namespace installer

priv fn tree_toolchain(dir: str) needs { std.sys.Fs } fails { std.sys.IoError, TreeError } {
    std.sys.Fs.make_dir_all("$dir/std-store")?
    std.sys.write_text("$dir/blood", "#!/bin/sh\n")?
    set_path_mode("$dir/blood", 0o755)?
    std.sys.write_text("$dir/std-store/sysroot.k2", "k2\n")?
}

test "a private directory is new each time and closed to others" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("tree")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let a = create_private_dir(t, ".stage-1.")?
        let b = create_private_dir(t, ".stage-1.")?
        assert a != b && a.starts_with("$t/.stage-1.")
        let st = std.sys.Fs.stat(a)?
        assert st.kind is .Dir && (st.mode & 0o777) == 0o700
    }
}

test "a tree with read-only directories is removed and a symlink in it is not followed" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("tree")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/keep")?
        std.sys.write_text("$t/keep/file", "x")?
        set_path_mode("$t/keep", 0o555)?
        std.sys.Fs.make_dir_all("$t/gone/std-store/deep")?
        std.sys.write_text("$t/gone/std-store/deep/f", "x")?
        std.sys.Fs.symlink("$t/keep", "$t/gone/link")?
        set_path_mode("$t/gone/std-store/deep", 0o555)?
        set_path_mode("$t/gone/std-store", 0o555)?
        remove_protected_tree("$t/gone")?
        remove_protected_tree("$t/gone")?
        assert !std.sys.Fs.exists("$t/gone")? && std.sys.Fs.exists("$t/keep/file")?
        assert (std.sys.Fs.stat("$t/keep")?.mode & 0o777) == 0o555
        set_path_mode("$t/keep", 0o755)?
    }
}

test "a toolchain is complete only with an executable blood and a non-empty sysroot" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("tree")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        tree_toolchain("$t/v")?
        assert is_complete_toolchain("$t/v")
        std.sys.Fs.symlink("$t/v", "$t/link")?
        assert !is_complete_toolchain("$t/link") && !is_complete_toolchain("$t/none")
        set_path_mode("$t/v/blood", 0o644)?
        assert !is_complete_toolchain("$t/v")
        set_path_mode("$t/v/blood", 0o755)?
        std.sys.write_text("$t/v/std-store/sysroot.k2", "")?
        assert !is_complete_toolchain("$t/v")
    }
}

test "the source repo receipt is compared without its newline" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("tree")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        assert !is_from_repo(t, "o/r")
        std.sys.write_text("$t/.source-repo", "o/r\n")?
        assert is_from_repo(t, "o/r") && !is_from_repo(t, "o/other")
    }
}
```

`src/locks_tests.blood`:

```blood
namespace installer

priv fn locks_refusal(path: str, rule: LockRule) -> Option<LockError> needs { std.sys.Fs, std.tasks.Tasks, Reporter } {
    try {
        let fd = acquire_lock(path, rule)?
        std.sys.Fs.close_quiet(move fd)
        .None
    } catch {
        e => .Some(e),
    }
}

test "a leftover lock file does not block and a held one does" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("locks")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let path = dir.join("lock")?
        std.sys.write_text(path, "")?
        {
            let held = acquire_lock(path, LockRule { directory_means_held: true, wait_ms: 1000 })?
            defer std.sys.Fs.close_quiet(move held)
            assert locks_refusal(path, LockRule { directory_means_held: true, wait_ms: 300 }) is .Some(.TimedOut { .. })
        }
        assert locks_refusal(path, LockRule { directory_means_held: true, wait_ms: 1000 }) is .None
        assert std.sys.Fs.exists(path)?
    }
}

test "a directory at the path means install.sh holds the lock" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("locks")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let path = dir.join("lock")?
        std.sys.Fs.make_dir_all(path)?
        assert locks_refusal(path, LockRule { directory_means_held: true, wait_ms: 100 }) is .Some(.TimedOut { .. })
        assert locks_refusal(path, LockRule { directory_means_held: false, wait_ms: 100 }) is .Some(.NotAFile { .. })
        assert std.sys.Fs.stat(path)?.kind is .Dir
    }
}

test "a symlink at the lock path is refused" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("locks")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.write_text("$t/target", "")?
        std.sys.Fs.symlink("$t/target", "$t/lock")?
        assert locks_refusal("$t/lock", LockRule { directory_means_held: true, wait_ms: 100 }) is .Some(.NotAFile { .. })
    }
}

test "a cancel ends the wait" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("locks")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let path = dir.join("lock")?
        std.sys.Fs.make_dir_all(path)?
        let started = std.perf.now_ns()
        scope {
            let waiting = fork { locks_wait_silently(path) }
            std.tasks.sleep(std.time.millis(100))?
            std.tasks.Task.cancel(move waiting)
        }
        assert std.perf.now_ns() - started < 2_000_000_000
    }
}

priv fn locks_wait_silently(path: str) needs { std.sys.Fs, std.tasks.Tasks } {
    provide { SilentReporter } {
        let _ = locks_refusal(path, LockRule { directory_means_held: true, wait_ms: 30_000 })
    }
}
```

- [ ] **Step 2: Run them.** Expected: names not bound.

- [ ] **Step 3: Implement the tree helpers.** `create_private_dir` builds the name from `std.sys.Fs.temp_seed(prefix)` as `<prefix><pid>-<nonce>-<attempt>`, calls `std.sys.Fs.create_dir_mode(path, 0o700)`, retries on `Exists` up to 64 times, then requires `stat` to say `.Dir`. The removal pass comes from the cancel spike:

```blood
/// `std-store/` is shipped read-only, and an entry cannot be unlinked from a read-only directory.
priv fn tree_unprotect(dir: str) needs { std.sys.Fs } fails { TreeError } {
    set_path_mode(dir, 0o700)?
    for e in tree_list(dir)? {
        if e.kind == std.sys.FileKind.Dir {
            let name = e.name.clone()
            tree_unprotect("$dir/$name")?
        }
    }
}
```

`tree_list` is `std.sys.Fs.list` with the error turned into `TreeError.Io`. `set_path_mode` opens with `.Read`, calls `std.sys.set_file_mode(fd, mode)`, and closes from a `defer`. `remove_protected_tree` looks with `stat` first: missing is success, a symlink or file is removed with `Fs.remove`, a directory is unprotected and then removed with `Fs.remove_tree`. The three predicates answer false on any I/O error.

- [ ] **Step 4: Implement the lock.** It follows the compiler's `tc_acquire_lock_in_mode` (`compiler/drive_core/toolchain/manage.blood:980-1085`) with a poll in place of the blocking `flock`.

```blood
priv enum LockTry { Held { fd: std.os.Fd }, Busy, Replaced }

pub fn acquire_lock(path: str, rule: LockRule) -> std.os.Fd needs { std.sys.Fs, std.tasks.Tasks, Reporter } fails { LockError } {
    let deadline = std.perf.now_ns() + rule.wait_ms * 1_000_000
    let announced = false
    loop {
        let pause_ms: i64 = match move locks_try(path, rule)? {
            .Held { fd } => return fd,
            .Replaced => 0,
            .Busy => 200,
        }
        if std.perf.now_ns() >= deadline { fail .TimedOut { path: path.clone() } }
        if !announced && pause_ms > 0 {
            Reporter.emit(.Waiting { reason: "waiting for another installer" })
            announced = true
        }
        locks_pause(pause_ms)?
    }
}
```

`locks_pause(ms)` is `std.tasks.sleep` with `Cancelled` turned into `LockError.Cancelled`; at 0 ms it is only a checkpoint. `locks_try` makes one attempt:

1. Open with `.ReadWriteCreateNoFollow`. `IsDir` is `Busy` when `directory_means_held`, else `NotAFile`. `.Other { code }` with `ELOOP` is `NotAFile`. Other kinds are `Io`.
2. `stat_fd` must say `.File`, else `NotAFile`.
3. `std.sys.Fs.lock(fd, .ExclusiveNonBlocking)`: `WouldBlock` closes the descriptor and answers `Busy`.
4. `std.sys.Fs.stat(path)` must have the descriptor's `file_id()`. If not, someone replaced the file between open and lock: close and answer `Replaced`.

If an enum with a linear field is awkward, return `Option<std.os.Fd>` and treat `Replaced` as `Busy`. Both cases poll every 200 ms (clarification 16).

- [ ] **Step 5: Run both test files** (4 and 4 passed), `check`, `lint`.
- [ ] **Step 6: Commit** `git commit -s -m "Add directory helpers and compiler-compatible locks"`, then report.

---

### Task 6: Cancellable child process

**Files:** Create `src/child.blood`. Test `src/child_tests.blood`.

**Interfaces:**
- Consumes: `ChildError`, `Reporter`, `Event.Progress`, `io_text`.
- Produces:
  - `pub struct Meter { file: str, headers: str }`
  - `pub struct ChildRun { meter: Option<Meter> = .None, limit_ms: Option<u64> = .None }`
  - `pub fn run_child(cmd: std.sys.Command, run: ChildRun) -> std.sys.Output needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ChildError }`; a nonzero exit is a normal `Output`
  - `pub fn exit_number(status: std.sys.Exit) -> u32`: the code, `128 + n` for signal `n`, 255 for unknown
  - `pub fn content_length(headers: str) -> Option<u64>`: from the last header block

This is the only file that spawns anything. From the cancel spike: `run_status` hung on SIGINT and left scratch directories, while `spawn_io` with a poll loop ended in 25 to 50 ms. `SpawnOptions.piped()` already sets `own_group: true`; without it a typed Ctrl-C reaches the child too, and in 2 of 30 runs the job took the child's death for an ordinary return. Report file: `t06-child.md`.

- [ ] **Step 1: Write the failing tests**

```blood
namespace installer

priv fn child_sh(script: str) -> std.sys.Command {
    let cmd = std.sys.command("sh")
    std.sys.arg(mut cmd, "-c")
    std.sys.arg(mut cmd, script)
    cmd
}

test "output and exit status come back" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let out = run_child(child_sh("echo out; echo err >&2; exit 3"), ChildRun {})?
        assert out.stdout == "out\n" && out.stderr == "err\n" && exit_number(out.status) == 3
        let killed = run_child(child_sh("kill -TERM $$$$"), ChildRun {})?
        assert exit_number(killed.status) == 143
    }
}

test "a child that writes more than a pipe holds does not stall" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let out = run_child(child_sh("head -c 1000000 /dev/zero | tr '\\0' x"), ChildRun {})?
        assert out.stdout.len() == 1_000_000
    }
}

test "a missing program and a slow one are told apart" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let missing = try { let _ = run_child(std.sys.command("no-such-program-here"), ChildRun {})?; false } catch { .NotFound { .. } => true, _ => false }
        let slow = try { let _ = run_child(child_sh("sleep 30"), ChildRun { limit_ms: .Some(300) })?; false } catch { .TimedOut { .. } => true, _ => false }
        assert missing && slow
    }
}

priv fn child_wait_silently(script: str) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks } {
    provide { SilentReporter } { let _ = try run_child(child_sh(script), ChildRun {}) }
}

test "a cancel kills the child and everything it started" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("child")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let mark = dir.join("mark")?
        let started = std.perf.now_ns()
        scope {
            let job = fork { child_wait_silently("(sleep 2; touch '$mark') & wait") }
            std.tasks.sleep(std.time.millis(300))?
            std.tasks.Task.cancel(move job)
        }
        assert std.perf.now_ns() - started < 1_500_000_000
        std.tasks.sleep(std.time.millis(2500))?
        assert !std.sys.Fs.exists(mark)?
    }
}

test "the length is read from the last response, not from a redirect" {
    let two = "HTTP/1.1 302 Found\r\ncontent-length: 0\r\n\r\nHTTP/2 200\r\nContent-Length: 125343511\r\n\r\n"
    assert content_length(two) is .Some(n) && n == 125_343_511
    assert content_length("HTTP/1.1 302 Found\r\ncontent-length: 5\r\n\r\nHTTP/2 200\r\nserver: x\r\n\r\n") is .None
    assert content_length("HTTP/2 200\r\ncontent-length: many\r\n\r\n") is .None
    assert content_length("") is .None
}
```

- [ ] **Step 2: Run them.** Expected: `run_child` is not bound.

- [ ] **Step 3: Implement**

```blood
priv fn child_watch(mut child: std.sys.IoChild, program: str, run: ChildRun) needs { std.sys.Fs, std.tasks.Tasks, Reporter } fails { ChildError } {
    let started = std.perf.now_ns()
    while child_still_running(mut child)? {
        if run.meter is .Some(meter) { child_report(meter) }
        // `wait_within` answers None at once on a cancelled scope, so without this the loop spins.
        child_checkpoint()?
        if run.limit_ms is .Some(limit) && std.perf.now_ns() - started > limit * 1_000_000 {
            fail .TimedOut { program: program.clone() }
        }
    }
}

pub fn run_child(cmd: std.sys.Command, run: ChildRun) -> std.sys.Output needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ChildError } {
    let program = cmd.program.clone()
    let child = child_spawn(cmd)?
    child.close_stdin()
    let watched = try child_watch(mut child, program, run)
    match move watched {
        .Ok(_) => child_collect(move child)?,
        .Err(e) => {
            child.abort()
            fail e
        }
    }
}
```

`child_checkpoint` is `std.tasks.sleep(std.time.millis(0))` with `Cancelled` turned into `ChildError.Cancelled`. `child_spawn` wraps `std.sys.spawn_io(cmd, std.sys.SpawnOptions.piped())` and maps `NotFound` to `ChildError.NotFound`. `child_still_running` is `try_wait`, then, when that is `.None`, `wait_within(100_000_000)`; it answers whether both were `.None`. `child_collect` wraps `child.close()`. `child_report` emits `.Progress { received, total }` with the length of `meter.file` (0 when missing) and `content_length` of `meter.headers` (missing file: `.None`). Header names are compared without case.

- [ ] **Step 4: Run the tests** (5 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Run child processes that stop on cancel"`, then report.

---

### Task 7: Startup file edit

**Files:** Create `src/shellrc.blood`. Test `src/shellrc_tests.blood`.

**Interfaces:**
- Consumes: `StartupEdit`, `HostEnv`, `Host`, `ShellrcError`.
- Produces:
  - `pub fn path_line(shell: str, bin: str) -> str`
  - `pub fn startup_edit(env: HostEnv, host: Host, bin: str, zsh_dir: Option<str>) -> StartupEdit needs { std.sys.Fs }`
  - `pub fn is_on_path(path: str, bin: str) -> bool needs { std.sys.Fs }`
  - `pub struct Applied { changed: bool, warning: str }`
  - `pub fn apply_startup_edit(edit: StartupEdit, bin: str) -> Applied needs { std.sys.Fs } fails { ShellrcError }`

`bin` is always `<physical root>/bin`. `zsh_dir` is what Task 10's probe printed; `.None` falls back to the home directory. Report file: `t07-shellrc.md`.

- [ ] **Step 1: Write the failing tests**

```blood
namespace installer

priv fn shellrc_env(home: str, shell: str) -> HostEnv {
    HostEnv { home: .Some(home.clone()), path: "/usr/bin:/bin", shell: shell.clone(), blood_cc: .None, xdg_config_home: .None, entries: [] }
}

priv fn shellrc_file(edit: StartupEdit) -> str {
    match edit {
        .Append { file, .. } => file,
        .Whole { file, .. } => file,
        .PrintOnly { .. } => "",
    }
}

test "each shell gets its own file and line" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let h = dir.path().clone()
        assert shellrc_file(startup_edit(shellrc_env(h, "/bin/bash"), .LinuxX64, "/r/bin", .None)) == "$h/.bashrc"
        assert shellrc_file(startup_edit(shellrc_env(h, "/bin/zsh"), .LinuxX64, "/r/bin", .None)) == "$h/.zshrc"
        assert shellrc_file(startup_edit(shellrc_env(h, "/bin/zsh"), .MacArm64, "/r/bin", .Some("/z"))) == "/z/.zshrc"
        assert shellrc_file(startup_edit(shellrc_env(h, "/usr/bin/fish"), .LinuxX64, "/r/bin", .None)) == "$h/.config/fish/conf.d/blood.fish"
        assert startup_edit(shellrc_env(h, "/bin/tcsh"), .LinuxX64, "/r/bin", .None) is .PrintOnly { .. }
        assert path_line("/bin/bash", "/r/bin") == "export PATH=\"/r/bin:$$PATH\""
        assert path_line("/usr/bin/fish", "/r/bin") == "fish_add_path -g /r/bin"
    }
}

test "bash on macOS uses the login file that exists" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let h = dir.path().clone()
        assert shellrc_file(startup_edit(shellrc_env(h, "/bin/bash"), .MacArm64, "/r/bin", .None)) == "$h/.bash_profile"
        std.sys.write_text("$h/.profile", "")?
        assert shellrc_file(startup_edit(shellrc_env(h, "/bin/bash"), .MacArm64, "/r/bin", .None)) == "$h/.profile"
        std.sys.write_text("$h/.bash_login", "")?
        assert shellrc_file(startup_edit(shellrc_env(h, "/bin/bash"), .MacArm64, "/r/bin", .None)) == "$h/.bash_login"
    }
}

test "a directory with unusual characters is never written to a file, and its line can be pasted" {
    provide { std.sys.Host } {
        for bin in ["/home/a b/bin", "/home/é/bin", "/home/$$x/bin", "/home/`x`/bin", "/home/\"q/bin"] {
            assert startup_edit(shellrc_env("/h", "/bin/bash"), .LinuxX64, bin, .None) is .PrintOnly { reason, .. } && !reason.is_empty()
        }
        assert path_line("/bin/bash", "/home/a b/bin") == "export PATH='/home/a b/bin':\"$$PATH\""
        assert path_line("/bin/bash", "/home/it's/bin") == "export PATH='/home/it'\\''s/bin':\"$$PATH\""
        assert path_line("/usr/bin/fish", "/home/a b/bin") == "fish_add_path -g '/home/a b/bin'"
    }
}

test "the edit is one marked block, added once" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let rc = dir.join(".bashrc")?
        std.sys.write_text(rc, "alias ll=ls")?
        let edit: StartupEdit = .Append { file: rc.clone(), line: path_line("/bin/bash", "/r/bin") }
        assert apply_startup_edit(edit, "/r/bin")?.changed
        let once = std.sys.Fs.read_text(rc)?
        assert once == "alias ll=ls\n# blood-install: /r/bin\nexport PATH=\"/r/bin:$$PATH\"\n"
        assert !apply_startup_edit(edit, "/r/bin")?.changed
        assert std.sys.Fs.read_text(rc)? == once
    }
}

test "a block for another root is reported and the new line still added" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let rc = dir.join(".bashrc")?
        std.sys.write_text(rc, "# blood-install: /old/bin\nexport PATH=\"/old/bin:$$PATH\"\n")?
        let done = apply_startup_edit(.Append { file: rc.clone(), line: path_line("/bin/bash", "/r/bin") }, "/r/bin")?
        assert done.changed && done.warning.contains("/old/bin")
        assert std.sys.Fs.read_text(rc)?.contains("/r/bin:")
    }
}

test "a startup file that is a symlink stays one" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.write_text("$t/dotfiles", "")?
        std.sys.Fs.symlink("$t/dotfiles", "$t/.bashrc")?
        assert apply_startup_edit(.Append { file: "$t/.bashrc", line: "export X=1" }, "/r/bin")?.changed
        assert std.sys.Fs.stat("$t/.bashrc")?.kind is .Symlink
        assert std.sys.Fs.read_text("$t/dotfiles")?.contains("export X=1")
    }
}

test "a file that cannot be opened is an error that names it" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let rc = dir.join("d")?
        std.sys.Fs.make_dir_all(rc)?
        let named = try { let _ = apply_startup_edit(.Append { file: rc.clone(), line: "x" }, "/r/bin")?; "" } catch { .Unwritable { path, .. } => path, _ => "" }
        assert named == rc
    }
}

test "a PATH entry counts when it resolves to the same directory" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("shellrc")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/r/bin")?
        std.sys.Fs.symlink("$t/r", "$t/link")?
        assert is_on_path("/usr/bin:$t/r/bin", "$t/r/bin") && is_on_path("$t/link/bin", "$t/r/bin")
        assert !is_on_path("/usr/bin::", "$t/r/bin")
    }
}
```

- [ ] **Step 2: Run them.** Expected: `startup_edit` is not bound.

- [ ] **Step 3: Implement.** The shell is the last path component of `env.shell`. A path is safe to write when every byte is in `[A-Za-z0-9_./+@-]`:

```blood
priv fn shellrc_is_plain(path: str) -> bool {
    for i in 0..path.len() {
        let c = path.byte(i)
        let letter = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
        if !letter && c != '_' && c != '.' && c != '/' && c != '+' && c != '@' && c != '-' { return false }
    }
    !path.is_empty()
}
```

Only fish gets the fish form; every other shell, known or not, gets the `export` form. `path_line` writes the plain form for such a path. For any other it single-quotes the directory and writes each `'` as `'\''`, which is only ever printed, never written to a file.

`startup_edit` answers `.PrintOnly` with an empty reason for an unknown shell or a missing home, and with the reason `<bin> has characters that are not safe in a startup file` for an unsafe path. fish uses `${xdg_config_home}` or `<home>/.config`.

`apply_startup_edit`:

- `.PrintOnly` changes nothing.
- `.Whole` creates the parent directories, does nothing when the file already holds the line, else writes `# blood-install: <bin>`, the line and a newline with `OpenHow.Truncate`.
- `.Append` reads the file (missing counts as empty). When some line equals `line` it does nothing. Else it opens with `OpenHow.Append` and writes the block in one `write_all`, with a newline in front when the file is not empty and does not end in one. A marker line naming another directory sets `warning` to `<file> already adds <other> to PATH`.

- [ ] **Step 4: Run the tests** (8 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Edit the shell startup file idempotently"`, then report.

---

### Task 8: Download shim

**Files:** Create `shim/install.sh`, `tests/shim_test.sh`.

**Interfaces:**
- Consumes: nothing in Blood.
- Produces: `shim/install.sh` with the placeholders `@REPO@`, `@TAG@`, `@SHA_LINUX_X86_64@`, `@SHA_LINUX_ARM64@`, `@SHA_MACOS_ARM64@`, and the asset name `blood-install-<host>.tar.gz` holding a file `blood-install` at its top level. Task 19 stamps and builds to these names.

No Blood build is needed. `shellcheck`, `dash` and `busybox` are not installed on this laptop; run each only when `command -v` finds it and say in the report which ones ran. CI runs all three. Report file: `t08-shim.md`.

- [ ] **Step 1: Write the failing test** `tests/shim_test.sh`

```sh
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
cat > "$tmp/pkg/blood-install" <<'BIN'
#!/bin/sh
printf 'args:%s\n' "$*"
printf 'dir:%s\n' "$(dirname -- "$0")"
[ "${1:-}" = "--boom" ] && exit 143
exit 0
BIN
chmod +x "$tmp/pkg/blood-install"
tar -czf "$tmp/asset.tar.gz" -C "$tmp/pkg" blood-install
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

run_cases() {
  : > "$tmp/curl.log"
  mkdir -p "$tmp/t"
  run() { PATH="$tmp/bin:$PATH" TMPDIR="$tmp/t" CURL_LOG="$tmp/curl.log" ASSET="$tmp/asset.tar.gz" $shell_cmd "$@"; }

  out=$(run "$tmp/good.sh" --version 0.0.19 --root "/a b" </dev/null) || fail "good run failed"
  printf '%s\n' "$out" | grep -q '^args:--version 0.0.19 --root /a b$' || fail "arguments changed: $out"
  used=$(printf '%s\n' "$out" | sed -n 's/^dir://p')
  [ ! -e "$used" ] || fail "temp directory left: $used"
  grep -q "^-q --proto =https --tlsv1.2 --max-redirs 5 .* -- https://github.com/own/er/releases/download/v9.9.9/blood-install-$host.tar.gz\$" "$tmp/curl.log" || fail "curl call: $(cat "$tmp/curl.log")"

  rc=0; run "$tmp/good.sh" --boom </dev/null >/dev/null || rc=$?
  [ "$rc" -eq 143 ] || fail "exit status not passed through: $rc"

  rc=0; err=$(run "$tmp/bad.sh" </dev/null 2>&1) || rc=$?
  [ "$rc" -eq 1 ] || fail "bad digest accepted"
  printf '%s\n' "$err" | grep -q 'SHA-256 mismatch' || fail "bad digest message: $err"
  printf '%s\n' "$err" | grep -q '^args:' && fail "bad digest still ran the binary"

  rc=0; err=$(run "$repo/shim/install.sh" </dev/null 2>&1) || rc=$?
  [ "$rc" -eq 1 ] && printf '%s\n' "$err" | grep -q 'not a released copy' || fail "unstamped shim ran: $err"

  lines=$(wc -l < "$tmp/good.sh")
  n=1
  while [ "$n" -lt "$lines" ]; do
    head -n "$n" "$tmp/good.sh" > "$tmp/cut.sh"
    : > "$tmp/curl.log"
    run "$tmp/cut.sh" </dev/null >/dev/null 2>&1 || :
    [ ! -s "$tmp/curl.log" ] || fail "a copy cut at line $n still ran"
    n=$((n + 1))
  done
  [ -z "$(ls -A "$tmp/t")" ] || fail "left in TMPDIR: $(ls -A "$tmp/t")"
  echo "ok: $shell_name"
}

for shell_name in sh dash "busybox sh"; do
  command -v "${shell_name%% *}" >/dev/null 2>&1 || { echo "skip: $shell_name not installed"; continue; }
  shell_cmd=$shell_name
  run_cases
done
```

- [ ] **Step 2: Run it:** `sh tests/shim_test.sh`. Expected: fails, `shim/install.sh` does not exist.

- [ ] **Step 3: Write** `shim/install.sh`

```sh
#!/bin/sh
# Downloads the blood-install binary of one release, checks its digest and runs it.
# The release job fills in the values between @ signs.
set -eu

die() { printf 'blood-install: %s\n' "$*" >&2; exit 1; }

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
    work=$(mktemp -d "$base/blood-install.XXXXXX" 2>/dev/null) || { work=""; continue; }
    if can_execute_in "$work"; then break; fi
    rm -rf "$work"
    work=""
  done
  [ -n "$work" ] || die "cannot run programs from $first or $second (mounted noexec?); set TMPDIR to a directory that allows it"

  name="blood-install-$host.tar.gz"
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

  tar -xzf "$work/$name" -C "$work" blood-install || die "failed to unpack archive: $name"

  # Piped into sh, stdin is this script, so the installer gets the terminal when there is one.
  # Not exec: the EXIT trap has to remove the temp directory.
  rc=0
  if (exec </dev/tty) 2>/dev/null; then
    "$work/blood-install" "$@" </dev/tty || rc=$?
  else
    "$work/blood-install" "$@" </dev/null || rc=$?
  fi
  exit "$rc"
}

main "$@"
```

The test's `sed` replaces every `@SHA_...@` with the one digest, which is enough because each run uses one host. Adjust the unstamped case if `@TAG@` ever matches `v*`.

- [ ] **Step 4: Run the test** (`ok: sh`, plus `ok` or `skip` for the others), and `shellcheck shim/install.sh tests/shim_test.sh` if installed.
- [ ] **Step 5: Commit** `git commit -s -m "Add the download shim and its test"`, then report.

---

# Wave 2

### Task 9: Downloads

**Files:** Create `src/fetch.blood`. Test `src/fetch_tests.blood`.

**Interfaces:**
- Consumes: `run_child(cmd, ChildRun { meter, limit_ms }) -> std.sys.Output fails { ChildError }`, `exit_number(status) -> u32`, `Meter { file, headers }`, `tag_from_redirect(url) -> Option<str>`, `tag_from_api(body) -> Option<str>`, `asset_url(repo, version, file) -> str`, `FetchError`.
- Produces:
  - `pub fn latest_tag(repo: str, env: [str]) -> str needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { FetchError }`; the tag as published, `v` included
  - `pub struct Download { repo: str, version: str, file: str, dir: str }`
  - `pub fn download_asset(d: Download, env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { FetchError }`; writes `<dir>/<file>` and `<dir>/headers`

`env` is the child's whole environment as `NAME=value`. Mirrors install.sh:196-241 without `gh`. Report file: `t09-fetch.md`.

Upstream's fake curls set the rules: exactly four calls for a full `latest` install, `-q` first, `--` second to last, the URL last. The fakes ignore `-D`, so the headers file may never exist.

- [ ] **Step 1: Write the failing tests.** They put a fake `curl` in a directory and pass `PATH` in `env`. If `spawn_io` looks up the program in the parent's `PATH` and not the one in `cmd.env`, the test will show it; then resolve `curl` against `env`'s `PATH` in `fetch_curl` before spawning.

```blood
namespace installer

priv fn fetch_fake_curl(dir: str, body: str) -> Vec<str> needs { std.sys.Fs } fails { std.sys.IoError, TreeError } {
    std.sys.write_text("$dir/curl", "#!/bin/sh\nfor a in \"$$@\"; do printf '%s ' \"$$a\"; done >> '$dir/log'; echo >> '$dir/log'\nout=''; url=''\nwhile [ $$# -gt 0 ]; do case \"$$1\" in -o) out=$$2; shift 2;; https://*) url=$$1; shift;; *) shift;; esac; done\n$body\n")?
    set_path_mode("$dir/curl", 0o755)?
    ["PATH=$dir:/usr/bin:/bin"]
}

test "latest comes from the redirect alone when it names a tag" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("fetch")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let env = fetch_fake_curl(t, "printf 'https://github.com/o/r/releases/tag/v0.0.17'")?
        assert latest_tag("o/r", env)? == "v0.0.17"
        assert std.sys.Fs.read_text("$t/log")? == "-q --proto =https --tlsv1.2 --max-redirs 5 -fsSLI --connect-timeout 30 --max-time 60 -o /dev/null -w %{url_effective} -- https://github.com/o/r/releases/latest \n"
    }
}

test "a redirect that exits nonzero is not trusted" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("fetch")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let env = fetch_fake_curl(dir.path(), "case $$url in *api*) printf '{\"tag_name\":\"v0.0.99\"}';; *) printf 'https://github.com/o/r/releases/tag/v0.0.17'; exit 22;; esac")?
        assert latest_tag("o/r", env)? == "v0.0.99"
    }
}

test "what curl printed reaches the user" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("fetch")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let env = fetch_fake_curl(t, "echo 'curl: (22) returned error: 403' >&2; exit 22")?
        let latest = try { let _ = latest_tag("o/r", env)?; "" } catch { .LatestUnresolved { detail, .. } => detail, _ => "" }
        assert latest == "curl: (22) returned error: 403"
        let asset = try { download_asset(Download { repo: "o/r", version: "0.0.9", file: "f", dir: t.clone() }, env)?; "" } catch { .DownloadFailed { tag, detail, .. } => "$tag $detail", _ => "" }
        assert asset == "v0.0.9 curl: (22) returned error: 403"
    }
}

test "an asset is downloaded with the hardened flags and a size limit" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("fetch")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let env = fetch_fake_curl(t, "printf data > \"$$out\"")?
        download_asset(Download { repo: "o/r", version: "0.0.9", file: "f.tar.gz", dir: t.clone() }, env)?
        assert std.sys.Fs.read_text("$t/f.tar.gz")? == "data"
        assert std.sys.Fs.read_text("$t/log")? == "-q --proto =https --tlsv1.2 --max-redirs 5 -fsSL --connect-timeout 30 --max-time 600 --retry 3 --retry-delay 2 --max-filesize 536870912 -D $t/headers -o $t/f.tar.gz -- https://github.com/o/r/releases/download/v0.0.9/f.tar.gz \n"
    }
}

test "a machine without curl gets its own error" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let missing = try { let _ = latest_tag("o/r", ["PATH=/nonexistent"])?; false } catch { .CurlMissing => true, _ => false }
        assert missing
    }
}
```

- [ ] **Step 2: Run them.** Expected: `latest_tag` is not bound.

- [ ] **Step 3: Implement.** `fetch_curl` is the only place that builds a curl command:

```blood
/// `-q` must come first: it stops a user's `.curlrc` from changing the flags that follow.
priv fn fetch_curl(flags: [str], url: str, env: [str], meter: Option<Meter>) -> std.sys.Output needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { FetchError } {
    let cmd = std.sys.command("curl")
    for a in ["-q", "--proto", "=https", "--tlsv1.2", "--max-redirs", "5"] { std.sys.arg(mut cmd, a) }
    for a in flags { std.sys.arg(mut cmd, a) }
    std.sys.arg(mut cmd, "--")
    std.sys.arg(mut cmd, url)
    cmd.env = .Some([e.clone() for e in env])
    try { run_child(cmd, ChildRun { meter })? } catch {
        .NotFound { .. } => fail .CurlMissing,
        .TimedOut { program } => fail .Io { detail: "$program did not finish in time" },
        .Io { detail } => fail .Io { detail },
        .Cancelled => fail .Cancelled,
    }
}
```

`latest_tag` makes the HEAD call, and uses its stdout only when `exit_number(status) == 0` and `tag_from_redirect` finds a tag. Otherwise it calls `https://api.github.com/repos/<repo>/releases/latest` with `-fsSL --connect-timeout 30 --max-time 60`, and fails with `LatestUnresolved` whose detail is that call's trimmed stderr.

`download_asset` removes `<dir>/headers` left by the previous asset, passes `Meter { file, headers }`, and on a nonzero exit removes the partial file and fails with `DownloadFailed`.

- [ ] **Step 4: Run the tests** (5 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Download releases through curl"`, then report.

---

### Task 10: Machine checks

**Files:** Create `src/checks.blood`. Test `src/checks_tests.blood`.

**Interfaces:**
- Consumes: `run_child`, `ChildRun`, `Host`, `HostEnv`, `CheckError`, `is_newer(a, b) -> bool`, `CHECKED_THROUGH`.
- Produces:
  - `pub enum Libc { Glibc, Musl, Unknown }`
  - `pub struct MachineFacts { libc: Libc, glibc: Option<str>, cpu_flags: Option<Vec<str>>, compiler: Option<str>, macos: Option<str>, has_xcode_tools: bool }`; `compiler` is `.None` when no compiler was found, `.Some("")` when its version could not be read
  - `pub fn probe_machine(host: Host, env: HostEnv) -> MachineFacts needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { CheckError }`
  - `pub fn judge_machine(facts: MachineFacts, host: Host, version: str) -> Vec<str> fails { CheckError }`: the warnings, or `Unmet`
  - `pub fn zsh_dotdir(env: HostEnv) -> Option<str> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter }`

`CheckError` gains no `Cancelled`: a cancelled probe counts as "cannot be determined", and the job's next checkpoint stops it. Report file: `t10-checks.md`.

- [ ] **Step 1: Write the failing tests**

```blood
namespace installer

priv fn checks_good() -> MachineFacts {
    MachineFacts { libc: .Glibc, glibc: .Some("2.39"), cpu_flags: .Some(["fpu", "avx2", "bmi2", "fma"]), compiler: .Some("18.1.3"), macos: .None, has_xcode_tools: false }
}

priv fn checks_verdict(facts: MachineFacts, host: Host, version: str) -> str {
    try { std.text.join(judge_machine(facts, host, version)?, "; ") } catch {
        .Unmet { reasons } => "fatal: ${std.text.join(reasons, "; ")}",
    }
}

test "a machine that meets every requirement has no warnings" {
    assert checks_verdict(checks_good(), .LinuxX64, "0.0.19") == ""
}

test "old glibc is fatal for a version the table was checked against and a warning after it" {
    let facts = checks_good()
    facts.glibc = .Some("2.26")
    assert checks_verdict(facts, .LinuxX64, "0.0.19") == "fatal: glibc 2.26 found; Blood 0.0.19 needs 2.27 or newer"
    assert checks_verdict(facts, .LinuxX64, "0.0.20").starts_with("glibc 2.26 found")
}

test "glibc 2.27 and 2.28 install with a note about native tests" {
    let facts = checks_good()
    facts.glibc = .Some("2.28")
    assert checks_verdict(facts, .LinuxX64, "0.0.19") == "glibc 2.28 found; native tests that need their own directory fail below 2.29"
}

test "a missing CPU feature is named" {
    let facts = checks_good()
    facts.cpu_flags = .Some(["avx2", "fma"])
    assert checks_verdict(facts, .LinuxX64, "0.0.19") == "fatal: the CPU lacks bmi2; Blood 0.0.19 needs avx2 bmi2 fma"
    facts.cpu_flags = .Some(["asimddp"])
    assert checks_verdict(facts, .LinuxArm64, "0.0.19") == "fatal: the CPU lacks atomics; Blood 0.0.19 needs asimddp atomics"
}

test "a musl host is fatal for every version" {
    let facts = checks_good()
    facts.libc = .Musl
    facts.glibc = .None
    assert checks_verdict(facts, .LinuxX64, "9.9.9") == "fatal: this system uses musl; Blood needs glibc 2.27 or newer"
}

test "what cannot be determined is a warning" {
    let facts = MachineFacts { libc: .Unknown, glibc: .None, cpu_flags: .None, compiler: .None, macos: .None, has_xcode_tools: false }
    let seen = checks_verdict(facts, .LinuxX64, "0.0.19")
    assert !seen.starts_with("fatal") && seen.contains("glibc version") && seen.contains("CPU features") && seen.contains("clang")
}

test "macOS problems only warn" {
    let facts = MachineFacts { libc: .Unknown, glibc: .None, cpu_flags: .None, compiler: .None, macos: .Some("14.6"), has_xcode_tools: false }
    assert checks_verdict(facts, .MacArm64, "0.0.19") == "macOS 14.6 found; Blood needs 15 or newer; the Xcode command line tools are missing; run xcode-select --install"
}

test "tool output is read the way each distribution prints it" {
    assert checks_ldd_version("ldd (Ubuntu GLIBC 2.39-0ubuntu8) 2.39\nCopyright") is .Some(v) && v == "2.39"
    assert checks_getconf_version("glibc 2.17\n") is .Some(v) && v == "2.17"
    assert checks_getconf_version("undefined\n") is .None
    assert checks_clang_version("Ubuntu clang version 18.1.3 (1ubuntu1)\nTarget: x") is .Some(v) && v == "18.1.3"
    assert checks_clang_version("gcc (GCC) 14.2") is .None
    let info = "processor\t: 0\nflags\t\t: fpu avx2 bmi2\n\nprocessor\t: 1\nflags\t\t: fpu\n"
    assert checks_cpu_words(info, "flags") is .Some(w) && w.contains("avx2") && w.len() == 3
}

test "zsh start-up noise is ignored and a hang does not stop the installer" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("checks")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let env = HostEnv { home: .Some(t.clone()), path: t.clone(), shell: "$t/zsh", blood_cc: .None, xdg_config_home: .None, entries: ["PATH=$t:/usr/bin:/bin"] }
        std.sys.write_text("$t/zsh", "#!/bin/sh\necho welcome\necho $t\n")?
        set_path_mode("$t/zsh", 0o755)?
        assert zsh_dotdir(env) is .Some(d) && d == t
        std.sys.write_text("$t/zsh", "#!/bin/sh\nsleep 60\n")?
        let started = std.perf.now_ns()
        assert zsh_dotdir(env) is .None
        assert std.perf.now_ns() - started < 8_000_000_000
    }
}
```

- [ ] **Step 2: Run them.** Expected: `judge_machine` is not bound.

- [ ] **Step 3: Implement the pure part.** Declare `checks_ldd_version`, `checks_getconf_version`, `checks_clang_version` and `checks_cpu_words(text, key)` as `priv fn ... -> Option<...>`. The version parsers accept a word only when it starts with a digit. `judge_machine` collects reasons and warnings:

```blood
priv const CHECKS_X64_FLAGS: [str; 3] = ["avx2", "bmi2", "fma"]
priv const CHECKS_ARM64_FLAGS: [str; 2] = ["asimddp", "atomics"]

/// The thresholds are facts about the versions up to `CHECKED_THROUGH`. For a newer Blood they
/// may be stale, so they only warn and the smoke test decides.
priv fn checks_place(text: str, version: str, mut reasons: Vec<str>, mut warnings: Vec<str>) {
    if is_newer(version, CHECKED_THROUGH) { warnings.push(text.clone()) } else { reasons.push(text.clone()) }
}
```

Compare versions as `major.minor` numbers, not text. The remaining texts, in the order they are added: `the glibc version could not be determined`, `the CPU features could not be determined`, `clang was not found; Blood needs clang 16 or newer to build programs`, `clang <v> found; Blood needs 16 or newer to build programs`, `the clang version could not be determined`. On macOS only the two macOS texts apply, and an unread version gives `the macOS version could not be determined`.

- [ ] **Step 4: Implement the probes.** Each runs through `run_child` with `limit_ms: .Some(5_000)` and `env.entries` as its environment; any failure, nonzero exit or `Cancelled` is "not determined".

- libc: the glibc loader is `/lib64/ld-linux-x86-64.so.2` or `/lib/ld-linux-aarch64.so.1`; the musl loader `/lib/ld-musl-x86_64.so.1` or `/lib/ld-musl-aarch64.so.1`. Glibc present means `.Glibc`, since a glibc host may also have musl installed (this laptop does). Only musl present means `.Musl`. Neither means `.Unknown`.
- glibc version: `getconf GNU_LIBC_VERSION`, then `ldd --version`.
- CPU: `std.sys.Fs.read_text("/proc/cpuinfo")`, key `flags` or `Features`.
- compiler: `env.blood_cc`, else `clang`, with `--version`. On macOS nothing is run, because `clang` without the tools opens an install dialog.
- macOS: `sw_vers -productVersion`; `xcode-select -p` exiting 0.

`zsh_dotdir` runs `zsh -c 'print -r -- ${ZDOTDIR:-$HOME}'` using the program in `env.shell`, takes the last non-empty stdout line, and answers it only when it is an absolute path to a directory. In a Blood string the script is `"print -r -- $${ZDOTDIR:-$$HOME}"`.

- [ ] **Step 5: Run the tests** (9 passed), `check`, `lint`.
- [ ] **Step 6: Commit** `git commit -s -m "Check the machine before installing"`, then report.

---

### Task 11: Unpack

**Files:** Create `src/unpack.blood`. Test `src/unpack_tests.blood`.

**Interfaces:**
- Consumes: `UnpackError`, `is_complete_toolchain(dir) -> bool`, `set_path_mode(path, mode)`, `create_private_dir`, `remove_protected_tree`, `io_text`.
- Produces:
  - `pub struct UnpackLimits { unpacked: u64 = 1_073_741_824, entries: u64 = 100_000 }`
  - `pub fn unpack_archive(fd: std.os.Fd, name: str, dest: str, limits: UnpackLimits) needs { std.sys.Fs, std.tasks.Tasks } fails { UnpackError }`; `dest` exists and is empty
  - `pub fn prepare_stage(stage: str, name: str) needs { std.sys.Fs } fails { UnpackError }`: execute bits, then completeness (install.sh:454-459)

`spike/q4/main.blood` is a working extractor; read it first. It unpacked the real release (240,353,280 bytes, 86 entries) identically to GNU tar, content, modes and mtimes. Report file: `t11-unpack.md`.

What to change from the spike:

- Read by offset with `std.sys.Fs.read_at`, because the descriptor has already been hashed.
- Map errors: `PathRejected` with `Absolute`, `DrivePrefix` or `ParentEscape` to the three path variants; `LinkRejected`, `UnsupportedType`, and any entry whose kind is not `Regular` or `Directory` to `UnsafeEntry`; every other tar or gzip error to `Damaged { name }`. The archive size cap on output is gzip's `max_out`.
- Mask file modes with `0o777`. Directory modes are `(mode & 0o777) | 0o500`.
- Create files with `.CreateNew`. A child may come before its directory entry, so `make_dir_all` stays for parents.
- Count entries and fail with `TooManyEntries` above the limit.
- Checkpoint (`std.tasks.sleep(std.time.millis(0))`, `Cancelled` to `UnpackError.Cancelled`) once per input chunk.
- Drop the printing.

- [ ] **Step 1: Write the failing tests.** `tar.Options.raw()` lets the writer produce names the reader must refuse.

```blood
namespace installer

priv struct UnpackEntry { header: tar.Header, body: Vec<u8> }

priv fn unpack_file(path: str, body: str, mode: u32) -> UnpackEntry {
    let header = tar.Header.file(path, body.len())
    header.mode = mode
    UnpackEntry { header, body: std.bytes.of_str(body) }
}

priv fn unpack_other(move header: tar.Header) -> UnpackEntry { UnpackEntry { header, body: [] } }

priv fn unpack_targz(entries: [UnpackEntry]) -> Vec<u8> fails { tar.Error } {
    let out: Vec<u8> = []
    let w = tar.Writer.with_options(tar.Options.raw())
    for e in entries { w.write_entry(e.header, e.body.view_of(), mut out)? }
    w.finish(mut out)?
    std.compress.gzip.compress(out.view_of())
}

/// Unpacks `bytes` into `<t>/out` and answers the error text, or "" on success.
priv fn unpack_result(t: str, bytes: Vec<u8>, limits: UnpackLimits) -> str needs { std.sys.Fs, std.tasks.Tasks } fails { std.sys.IoError } {
    std.sys.Fs.write("$t/a.tar.gz", bytes)?
    std.sys.Fs.make_dir_all("$t/out")?
    let fd = std.sys.Fs.open("$t/a.tar.gz", .Read)?
    defer std.sys.Fs.close_quiet(move fd)
    try { unpack_archive(fd, "a.tar.gz", "$t/out", limits)?; "" } catch { e => message(.Unpack(e)) }
}

test "each hostile entry is refused with its own message" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let entry_text = "archive contains unsafe non-regular entry (only files and directories are permitted)"
        let cases: Vec<(UnpackEntry, str)> = [
            (unpack_file("../x", "x", 0o644), "archive contains unsafe parent traversal path"),
            (unpack_file("/x", "x", 0o644), "archive contains unsafe absolute path"),
            (unpack_file("C:x", "x", 0o644), "archive contains unsafe drive-qualified path"),
            (unpack_other(tar.Header.symlink("in-root", "blood")), entry_text.clone()),
            (unpack_other(tar.Header.symlink("abs", "/bin/sh")), entry_text.clone()),
            (unpack_other(tar.Header.hardlink("hard", "first")), entry_text.clone()),
        ]
        for (hostile, want) in move cases {
            let dir = std.r#test.TempDir.with_prefix("unpack")?
            defer std.r#test.TempDir.close_quiet(move dir)
            let bytes = unpack_targz([unpack_file("first", "1", 0o644), hostile])?
            assert unpack_result(dir.path(), bytes, UnpackLimits {})? == want
        }
    }
}

test "duplicates, garbage and truncation are a damaged archive" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let whole = unpack_targz([unpack_file("a", "1", 0o644)])?
        let cut = whole.slice(0, whole.len() - 12)
        let twice = unpack_targz([unpack_file("a", "1", 0o644), unpack_file("a", "2", 0o644)])?
        for bytes in [twice, std.bytes.of_str("not-a-gzip-stream"), cut] {
            let dir = std.r#test.TempDir.with_prefix("unpack")?
            defer std.r#test.TempDir.close_quiet(move dir)
            assert unpack_result(dir.path(), bytes.clone(), UnpackLimits {})? == "failed to unpack archive: a.tar.gz"
        }
    }
}

test "modes lose their special bits and times keep their nanoseconds" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("unpack")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let file = unpack_file("ro/f", "x", 0o4755)
        file.header.mtime = 1_700_000_000
        file.header.mtime_nsec = 123_456_789
        let ro = tar.Header.dir("ro")
        ro.mode = 0o555
        ro.mtime = 1_600_000_000
        ro.mtime_nsec = 5
        assert unpack_result(t, unpack_targz([unpack_other(ro), file])?, UnpackLimits {})? == ""
        let f = std.sys.Fs.stat("$t/out/ro/f")?
        let d = std.sys.Fs.stat("$t/out/ro")?
        assert (f.mode & 0o7777) == 0o755 && f.modified.ns == 1_700_000_000_123_456_789
        assert (d.mode & 0o7777) == 0o555 && d.modified.ns == 1_600_000_000_000_000_005
        remove_protected_tree("$t/out")?
    }
}

test "a directory with no permissions can still be cleaned up" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("unpack")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let shut = tar.Header.dir("shut")
        shut.mode = 0
        assert unpack_result(t, unpack_targz([unpack_other(shut)])?, UnpackLimits {})? == ""
        remove_protected_tree("$t/out")?
        assert !std.sys.Fs.exists("$t/out")?
    }
}

test "the size and entry limits stop the unpack" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("unpack")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let big = unpack_targz([unpack_file("a", std.text.repeat("x", 100_000), 0o644)])?
        assert unpack_result(dir.path(), big, UnpackLimits { unpacked: 50_000 })? == "failed to unpack archive: a.tar.gz"
        let other = std.r#test.TempDir.with_prefix("unpack")?
        defer std.r#test.TempDir.close_quiet(move other)
        let many = unpack_targz([unpack_file("a", "", 0o644), unpack_file("b", "", 0o644), unpack_file("c", "", 0o644)])?
        assert unpack_result(other.path(), many, UnpackLimits { entries: 2 })?.contains("more than 100000 entries")
    }
}

test "a stage needs a regular blood and gets its execute bits" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("unpack")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let first = try { prepare_stage(t, "a.tar.gz")?; "" } catch { e => message(.Unpack(e)) }
        assert first == "a.tar.gz did not unpack a regular blood executable"
        std.sys.write_text("$t/blood", "x")?
        std.sys.write_text("$t/blood-dev", "x")?
        let second = try { prepare_stage(t, "a.tar.gz")?; "" } catch { e => message(.Unpack(e)) }
        assert second == "a.tar.gz did not unpack a complete toolchain (blood + std-store/sysroot.k2)"
        std.sys.Fs.make_dir_all("$t/std-store")?
        std.sys.write_text("$t/std-store/sysroot.k2", "k2")?
        prepare_stage(t, "a.tar.gz")?
        assert is_executable_file("$t/blood") && is_executable_file("$t/blood-dev")
    }
}
```

- [ ] **Step 2: Run them.** Expected: `unpack_archive` is not bound.

- [ ] **Step 3: Implement** from `spike/q4/main.blood`. Keep its shape: a private `Unpacker` struct holding the open file as `Option<std.os.Fd>`, `Unpacker.dispose` run from `defer`, one small converting function per codec call, and directory metadata applied last in reverse order. The mapping:

```blood
priv fn unpack_tar_error(e: tar.Error, name: str) -> UnpackError {
    match e {
        .PathRejected { fault, .. } => match fault {
            .Absolute => .UnsafeAbsolute,
            .DrivePrefix => .UnsafeDrive,
            .ParentEscape => .UnsafeParent,
            _ => .Damaged { name: name.clone() },
        },
        .LinkRejected { .. } | .UnsupportedType { .. } => .UnsafeEntry,
        _ => .Damaged { name: name.clone() },
    }
}
```

The feed loop after the offset change:

```blood
let at: u64 = 0
loop {
    unpack_checkpoint()?
    chunk.clear()
    let n = unpack_read(fd, at, mut chunk)?
    if n == 0 { break }
    at += n
    let produced = unpack_inflate(mut gz, chunk.view_of(), mut out, name)?
    r.push(out.view_of())
    unpack_drain(mut r, mut x, name)?
    while produced > 0 {
        out.clear()
        produced = unpack_inflate(mut gz, b"", mut out, name)?
        r.push(out.view_of())
        unpack_drain(mut r, mut x, name)?
    }
    out.clear()
}
```

`unpack_read` is `read_at`, `unpack_inflate` is `push_bounded` and answers the bytes it produced, `unpack_drain` runs the spike's `drain_tar` loop, and `unpack_checkpoint` is the zero sleep; each turns its one error type into `UnpackError`. After the loop, finish the gzip decoder and call `expect_end` on the reader, so that a truncated archive fails.

Reverse order is deepest first only if a parent is always listed before its children, and archives need not do that. Sort the pending directories by path length, longest first.

A clash where a file and a directory share a name fails with `Exists` or `NotDir` from the file system; report it as `Io`.

- [ ] **Step 4: Run the tests** (6 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Unpack archives into a private staging directory"`, then report.

---

### Task 12: Smoke test

**Files:** Create `src/smoke.blood`. Test `src/smoke_tests.blood`.

**Interfaces:**
- Consumes: `run_child`, `ChildRun`, `exit_number`, `SmokeError`.
- Produces:
  - `pub fn smoke_env(entries: [str], work: str) -> Vec<str>`
  - `pub struct SmokeRun { stage: str, version: str, work: str }`; `stage` and `work` are absolute physical paths
  - `pub fn smoke_test(run: SmokeRun, entries: [str], suspects: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { SmokeError }`

Mirrors install.sh:460-475. Report file: `t12-smoke.md`.

- [ ] **Step 1: Write the failing tests**

```blood
namespace installer

priv fn smoke_result(t: str, script: str, suspects: [str]) -> str needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { std.sys.IoError, TreeError } {
    std.sys.Fs.make_dir_all("$t/stage")?
    std.sys.Fs.make_dir_all("$t/work")?
    std.sys.write_text("$t/stage/blood", script)?
    set_path_mode("$t/stage/blood", 0o755)?
    let entries: Vec<str> = ["PATH=/usr/bin:/bin", "BLOOD_HOME=/bogus", "BLOOD_DB=/bogus", "BLOOD_STD_STORE=/bogus", "BLOOD_TOOLCHAIN=9.9.9", "BLOOD_CALLS=on", "TMPDIR=relative"]
    try { smoke_test(SmokeRun { stage: "$t/stage", version: "0.0.92", work: "$t/work" }, entries, suspects)?; "" } catch { e => message(.Smoke(e)) }
}

test "the child environment pins the toolchain and drops the caller's settings" {
    let env = smoke_env(["A=1", "BLOOD_DB=x", "BLOOD_HOME=x", "BLOOD_STD_STORE=x", "BLOOD_TOOLCHAIN=9", "BLOOD_TOOLCHAIN_AUTO=1", "BLOOD_CALLS=on", "TMPDIR=t", "BLOOD_DBX=keep"], "/w")
    let want: Vec<str> = ["A=1", "BLOOD_DBX=keep", "TMPDIR=/w", "BLOOD_TOOLCHAIN=local", "BLOOD_TOOLCHAIN_AUTO=0", "BLOOD_CALLS=off"]
    assert env == want
}

test "a good binary passes, with warnings on stderr and a build id" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("smoke")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let script = "#!/bin/sh\n[ \"$$TMPDIR\" = '$t/work' ] && [ \"$$(pwd)\" = '$t/work' ] && [ -z \"$${BLOOD_HOME:-}\" ] || exit 9\necho warning >&2\necho 'blood 0.0.92 (#abc)'\necho more\n"
        assert smoke_result(t, script, [])? == ""
    }
}

test "wrong or missing output is shown" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("smoke")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        assert smoke_result(t, "#!/bin/sh\nexit 0\n", [])? == "staged blood --version produced unexpected output: <empty>"
        assert smoke_result(t, "#!/bin/sh\necho blood 0.0.921\n", [])? == "staged blood --version produced unexpected output: blood 0.0.921"
    }
}

test "a crash gives the exit status, the output and the check that warned" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("smoke")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let start = "staged blood binary failed to run --version"
        assert smoke_result(t, "#!/bin/sh\necho illegal >&2\nexit 132\n", ["no avx2"])? == "$start (exit 132; incompatible CPU/libc or corrupt archive): illegal; likely cause: no avx2"
        assert smoke_result(t, "#!/bin/sh\necho on stdout\nkill -ILL $$$$\n", [])?.starts_with("$start (exit 132;")
        assert smoke_result(t, "#!/no/such/interpreter\n", [])?.starts_with("$start (exit 126;")
    }
}
```

- [ ] **Step 2: Run them.** Expected: `smoke_env` is not bound.

- [ ] **Step 3: Implement**

```blood
priv const SMOKE_REPLACED: [str; 7] = ["BLOOD_DB", "BLOOD_HOME", "BLOOD_STD_STORE", "BLOOD_TOOLCHAIN", "BLOOD_TOOLCHAIN_AUTO", "BLOOD_CALLS", "TMPDIR"]

pub fn smoke_env(entries: [str], work: str) -> Vec<str> {
    let out: Vec<str> = []
    for e in entries {
        let replaced = false
        for name in SMOKE_REPLACED { if e.starts_with("$name=") { replaced = true } }
        if !replaced { out.push(e.clone()) }
    }
    out.push("TMPDIR=$work")
    out.push("BLOOD_TOOLCHAIN=local")
    out.push("BLOOD_TOOLCHAIN_AUTO=0")
    out.push("BLOOD_CALLS=off")
    out
}
```

`smoke_test` runs `<stage>/blood --version` with `std.sys.in_dir(mut cmd, work)`. `ChildError.NotFound` and `ChildError.Io` become `RunFailed` with exit 126, because the staged file exists and so the system refused to start it (a `noexec` mount, a missing loader). A nonzero `exit_number` is `RunFailed` with trimmed stderr, or stdout when stderr is empty. The first stdout line must equal `blood <version>` or start with `blood <version> `. There is no time limit, as in install.sh; a cancel stops it.

- [ ] **Step 4: Run the tests** (4 passed), `check`, `lint`.
- [ ] **Step 5: Commit** `git commit -s -m "Run the staged binary before publishing"`, then report.

---

### Task 13: Publish and set default

**Files:** Create `src/publish.blood`, `src/default.blood`. Test `src/publish_tests.blood`, `src/default_tests.blood`.

**Interfaces:**
- Consumes: `acquire_lock(path, LockRule { directory_means_held, wait_ms }) -> std.os.Fd`, `is_complete_toolchain`, `is_from_repo`, `is_executable_file`, `set_path_mode`, `create_private_dir`, `remove_protected_tree`, `PublishError`, `DefaultError`.
- Produces, in `publish.blood`:
  - `pub struct Stage { dir: str, version: str, repo: str, digest: str }`
  - `pub fn seal_stage(s: Stage) needs { std.sys.Fs } fails { PublishError }` (install.sh:476-480)
  - `pub enum Published { Installed, AlreadyThere }`
  - `pub fn publish_stage(s: Stage, toolchains: str) -> Published needs { std.sys.Fs, std.tasks.Tasks, Reporter } fails { PublishError }` (install.sh:483-507)
- Produces, in `default.blood`:
  - `pub fn set_default(root: str, version: str) needs { std.sys.Fs, std.sys.Process, std.tasks.Tasks, Reporter } fails { DefaultError }` (install.sh:243-262 and 509-525)
  - `pub fn shadow_notes(root: str, home: Option<str>, path: str) -> Vec<str> needs { std.sys.Fs }`

Report file: `t13-publish-default.md`.

- [ ] **Step 1: Write the failing tests**

`src/publish_tests.blood`:

```blood
namespace installer

priv fn publish_fill(dir: str, repo: str) needs { std.sys.Fs } fails { std.sys.IoError, TreeError } {
    std.sys.Fs.make_dir_all("$dir/std-store")?
    std.sys.write_text("$dir/blood", "#!/bin/sh\n")?
    set_path_mode("$dir/blood", 0o755)?
    std.sys.write_text("$dir/std-store/sysroot.k2", "k2")?
    if !repo.is_empty() { std.sys.write_text("$dir/.source-repo", "$repo\n")? }
    set_path_mode("$dir/std-store", 0o555)?
}

priv fn publish_names(dir: str) -> Vec<str> needs { std.sys.Fs } fails { std.sys.IoError } {
    let names = [e.name.clone() for e in std.sys.Fs.list(dir)?]
    names.sort()
    names
}

test "sealing replaces receipts that came with the archive" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("publish")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        publish_fill("$t/s", "evil/repo")?
        set_path_mode("$t/s", 0o700)?
        seal_stage(Stage { dir: "$t/s", version: "0.0.9", repo: "o/r", digest: "abc" })?
        assert std.sys.Fs.read_text("$t/s/.source-repo")? == "o/r\n"
        assert std.sys.Fs.read_text("$t/s/.archive-sha256")? == "abc\n"
        assert (std.sys.Fs.stat("$t/s")?.mode & 0o777) == 0o755
        remove_protected_tree("$t/s")?
    }
}

test "a stage is moved into place and only the lock file stays beside it" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("publish")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        publish_fill("$t/.stage", "o/r")?
        let done = publish_stage(Stage { dir: "$t/.stage", version: "0.0.9", repo: "o/r", digest: "abc" }, t)?
        assert done is .Installed && is_complete_toolchain("$t/v0.0.9")
        assert publish_names(t)? == [".install-0.0.9.lock", "v0.0.9"]
        remove_protected_tree("$t/v0.0.9")?
    }
}

test "a complete install from the same repo is kept" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("publish")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        publish_fill("$t/.stage", "o/r")?
        publish_fill("$t/v0.0.9", "o/r")?
        std.sys.write_text("$t/v0.0.9/mark", "")?
        assert publish_stage(Stage { dir: "$t/.stage", version: "0.0.9", repo: "o/r", digest: "abc" }, t)? is .AlreadyThere
        assert std.sys.Fs.exists("$t/v0.0.9/mark")? && std.sys.Fs.exists("$t/.stage")?
        remove_protected_tree("$t/v0.0.9")?
        remove_protected_tree("$t/.stage")?
    }
}

test "an incomplete target, one from another repo and a symlink are replaced" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        for old in ["incomplete", "other", "symlink"] {
            let dir = std.r#test.TempDir.with_prefix("publish")?
            defer std.r#test.TempDir.close_quiet(move dir)
            let t = dir.path().clone()
            publish_fill("$t/.stage", "o/r")?
            if old == "incomplete" { std.sys.Fs.make_dir_all("$t/v0.0.9/std-store")? }
            if old == "other" { publish_fill("$t/v0.0.9", "x/y")? }
            if old == "symlink" { std.sys.Fs.symlink("/usr", "$t/v0.0.9")? }
            assert publish_stage(Stage { dir: "$t/.stage", version: "0.0.9", repo: "o/r", digest: "abc" }, t)? is .Installed
            assert is_complete_toolchain("$t/v0.0.9") && is_from_repo("$t/v0.0.9", "o/r")
            assert publish_names(t)? == [".install-0.0.9.lock", "v0.0.9"]
            remove_protected_tree("$t/v0.0.9")?
        }
    }
}
```

`src/default_tests.blood`:

```blood
namespace installer

priv fn default_toolchain(root: str, version: str, has_dev: bool) needs { std.sys.Fs } fails { std.sys.IoError, TreeError } {
    let dir = "$root/toolchains/v$version"
    std.sys.Fs.make_dir_all(dir)?
    std.sys.write_text("$dir/blood", "")?
    set_path_mode("$dir/blood", 0o755)?
    if has_dev {
        std.sys.write_text("$dir/blood-dev", "")?
        set_path_mode("$dir/blood-dev", 0o755)?
    }
}

test "the links are relative and a stale blood-dev goes away" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("default")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let r = dir.path().clone()
        default_toolchain(r, "0.0.99", true)?
        default_toolchain(r, "0.0.100", false)?
        set_default(r, "0.0.99")?
        assert std.sys.Fs.read_link("$r/default")? == "toolchains/v0.0.99"
        assert std.sys.Fs.read_link("$r/bin/blood")? == "../default/blood"
        assert std.sys.Fs.read_link("$r/bin/blood-dev")? == "../default/blood-dev"
        set_default(r, "0.0.100")?
        assert std.sys.Fs.read_link("$r/default")? == "toolchains/v0.0.100"
        assert std.sys.Fs.list("$r/bin")?.len() == 1
    }
}

test "a real file at any link path is left alone and default does not move" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        for taken in ["bin/blood", "bin/blood-dev", "default"] {
            let dir = std.r#test.TempDir.with_prefix("default")?
            defer std.r#test.TempDir.close_quiet(move dir)
            let r = dir.path().clone()
            default_toolchain(r, "0.0.99", true)?
            std.sys.Fs.make_dir_all("$r/bin")?
            std.sys.write_text("$r/$taken", "GUARD")?
            let refused = try { set_default(r, "0.0.99")?; "" } catch { .NotASymlink { path } => path, _ => "" }
            assert refused == "$r/$taken"
            assert std.sys.Fs.read_text("$r/$taken")? == "GUARD"
            assert taken == "default" || !std.sys.Fs.exists("$r/default")?
        }
    }
}

test "a symlinked bin directory is refused" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("default")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let r = dir.path().clone()
        default_toolchain(r, "0.0.99", false)?
        std.sys.Fs.make_dir_all("$r/elsewhere")?
        std.sys.Fs.symlink("elsewhere", "$r/bin")?
        let refused = try { set_default(r, "0.0.99")?; false } catch { .SymlinkedDir { .. } => true, _ => false }
        assert refused && std.sys.Fs.list("$r/elsewhere")?.is_empty()
    }
}

test "another blood ahead on PATH is named" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("default")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        for d in ["home/.local/bin", "r/bin", "other"] {
            std.sys.Fs.make_dir_all("$t/$d")?
            std.sys.write_text("$t/$d/blood", "")?
            set_path_mode("$t/$d/blood", 0o755)?
        }
        let home: Option<str> = .Some("$t/home")
        let old = shadow_notes("$t/r", home.clone(), "$t/r/bin")
        assert old == ["Note: $t/home/.local/bin/blood already exists and may shadow this install; remove it or put $t/r/bin first in PATH."]
        let ahead = shadow_notes("$t/r", .None, "$t/other:$t/r/bin")
        assert ahead == ["Note: $t/other/blood comes first on PATH and shadows $t/r/bin/blood."]
        assert shadow_notes("$t/r", .None, "$t/r/bin:$t/other").is_empty()
    }
}
```

- [ ] **Step 2: Run them.** Expected: names not bound.

- [ ] **Step 3: Implement `publish.blood`.** `seal_stage` removes both receipts, writes them with `.CreateNew`, each value followed by one newline, then sets mode 0755. `publish_stage`:

```blood
pub fn publish_stage(s: Stage, toolchains: str) -> Published needs { std.sys.Fs, std.tasks.Tasks, Reporter } fails { PublishError } {
    let version = s.version.clone()
    let target = "$toolchains/v$version"
    let lock = publish_lock("$toolchains/.install-$version.lock")?
    defer std.sys.Fs.close_quiet(move lock)
    if is_complete_toolchain(target) && is_from_repo(target, s.repo) { return .AlreadyThere }
    let aside = publish_move_aside(target, toolchains, version)?
    try { std.sys.Fs.rename(s.dir, target)? } catch {
        e => {
            if aside is .Some(old) { let _ = try std.sys.Fs.rename(old, target) }
            fail .Io { detail: io_text(e) }
        }
    }
    // The new toolchain is live. A leftover that cannot be deleted must not fail the install.
    if aside is .Some(old) { let _ = try remove_protected_tree(old) }
    .Installed
}
```

`publish_lock` calls `acquire_lock` with `directory_means_held: true` and wraps the error as `.Lock`. `publish_move_aside` answers `.None` when nothing is at `target` (`stat`, which does not follow a symlink); else it renames the target to an unused name `.old-<version>.<random>`, built like `create_private_dir`'s but without creating it.

- [ ] **Step 4: Implement `default.blood`.** Under `acquire_lock("$root/.default.lock", LockRule { directory_means_held: false })`, the lock the compiler takes for `blood update`:

1. Create `<root>/bin`. If it is a symlink, fail with `SymlinkedDir`.
2. Check all three link paths (`bin/blood`, `bin/blood-dev` when the toolchain has one, `default`): something there that is not a symlink fails with `NotASymlink`. Checking before the first swap keeps a refusal from leaving half the links changed.
3. Swap `bin/blood` to `../default/blood`, `bin/blood-dev` to `../default/blood-dev` when present, then `default` to `toolchains/v<version>`.
4. When the toolchain has no `blood-dev` and `bin/blood-dev` is a symlink, remove it.

The swap, from the spike:

```blood
/// The new link is made beside the old one and renamed over it, so the path is never missing.
priv fn default_swap(target: str, link: str) needs { std.sys.Fs, std.sys.Process } fails { std.sys.IoError } {
    let staged = "${link}.new-${std.sys.Process.pid()}"
    std.sys.Fs.symlink(target, staged)?
    errdefer { let _ = try std.sys.Fs.remove(staged) }
    std.sys.Fs.rename(staged, link)?
}
```

`shadow_notes` gives install.sh's note when `<home>/.local/bin/blood` is a regular file, then walks `path`: at the first entry holding an executable `blood`, it adds the second note when that file does not resolve to the same path as `<root>/bin/blood`. When both notes would name the same file, only the first is given.

- [ ] **Step 5: Run both test files** (4 and 4 passed), `check`, `lint`.
- [ ] **Step 6: Commit** `git commit -s -m "Publish the toolchain and swap the default links"`, then report.

---

### Task 14: Displays

**Files:** Create `src/ui_plain.blood`, `src/ui_tui.blood`. Test `src/ui_plain_tests.blood`, `src/ui_tui_tests.blood`.

**Interfaces:**
- Consumes: `Event`, `Step`, `STEPS`, `Step.label`, `Reporter`.
- Produces, in `ui_plain.blood`:
  - `pub fn say(line: str) needs { std.sys.Stdio }`: one stdout line, write errors dropped
  - `pub fn warn(text: str) needs { std.sys.Stdio }`: `blood-install: warning: <text>` on stderr
  - `pub layer PlainReporter: Reporter needs { std.sys.Stdio }`
- Produces, in `ui_tui.blood`:
  - `pub const FRAME_ROWS: u16 = 10`
  - `pub struct Terminal { stdin_tty: bool, stdout_tty: bool, rows: u16 }`
  - `pub fn wants_tui(plain: bool, console: Terminal, env: [str]) -> bool`; `env` is `HostEnv.entries`
  - `pub enum Msg { Report { event: Event }, Tick, Signal { code: u8 }, Finished { code: u8 } }`
  - `pub struct Screen`, with `pub code: u8`, `pub notices: Vec<str>`, `pub warnings: Vec<str>` and `pub fn Screen.new() -> Screen`
  - `pub fn draw(mut s: Screen, mut v: tui.View<Msg>)`, `pub fn update(mut s: Screen, move msg: Msg) -> tui.Action`, `pub fn on_event(mut s: Screen, ev: terminal.Event, _rx: [u8]) -> tui.Action`
  - `pub fn deliver(sink: std.sync.Sink<Msg>, waker: terminal.Waker, move msg: Msg) needs { std.tasks.Tasks, terminal.TermWakeSys }`
  - `pub layer TuiReporter(sink: std.sync.Sink<Msg>, waker: terminal.Waker): Reporter needs { std.tasks.Tasks, terminal.TermWakeSys }`

Read `spike/q2/main.blood` (display) and `spike/cancel/main.blood` (signals, Ctrl-C) first. Facts from the spikes: `.Quit` returns before rendering; `tui.run` returns 0 on every cancel, so the code has to be kept in the state; the TUI quits on Ctrl-C by itself. Report file: `t14-display.md`.

- [ ] **Step 1: Write the failing tests**

`src/ui_plain_tests.blood`:

```blood
namespace installer

test "plain output is lines without escape codes, warnings on stderr" {
    provide { std.sys.Stdio.Capture } {
        provide { PlainReporter } {
            Reporter.emit(.Started { step: .Verify })
            Reporter.emit(.Progress { received: 1, total: .None })
            Reporter.emit(.Notice { line: "Installed blood 0.0.9 to /r" })
            Reporter.emit(.Skipped { step: .Download, reason: "already installed" })
            Reporter.emit(.Waiting { reason: "waiting for another installer" })
            Reporter.emit(.Warned { message: "clang was not found" })
            Reporter.emit(.Failed { step: .Verify, error: .Cancelled })
        }
        assert std.sys.Stdio.Capture.stdout_text()? == "Verify...\nInstalled blood 0.0.9 to /r\nDownload: already installed\nwaiting for another installer\n"
        assert std.sys.Stdio.Capture.stderr_text()? == "blood-install: warning: clang was not found\n"
    }
}

test "a closed stdout does not stop the installer" {
    provide { std.sys.Stdio.BrokenPipe } { say("line") }
}
```

`src/ui_tui_tests.blood`:

```blood
namespace installer

priv fn tui_good() -> Terminal { Terminal { stdin_tty: true, stdout_tty: true, rows: 24 } }

test "the display needs a capable UTF-8 terminal with room for the frame" {
    let env: Vec<str> = ["TERM=xterm-256color", "LANG=en_US.UTF-8"]
    assert wants_tui(false, tui_good(), env)
    assert !wants_tui(true, tui_good(), env)
    assert !wants_tui(false, Terminal { stdin_tty: false, stdout_tty: true, rows: 24 }, env)
    assert !wants_tui(false, Terminal { stdin_tty: true, stdout_tty: false, rows: 24 }, env)
    assert !wants_tui(false, Terminal { stdin_tty: true, stdout_tty: true, rows: 9 }, env)
    assert !wants_tui(false, tui_good(), ["TERM=dumb", "LANG=en_US.UTF-8"])
    assert !wants_tui(false, tui_good(), ["LANG=en_US.UTF-8"])
    assert !wants_tui(false, tui_good(), ["TERM=xterm", "LANG=C"])
    assert !wants_tui(false, tui_good(), ["TERM=xterm", "LC_ALL=C", "LANG=en_US.UTF-8"])
    assert wants_tui(false, tui_good(), ["TERM=xterm", "LC_ALL=", "LC_CTYPE=C.utf8"])
}

priv fn tui_frame(events: Vec<Event>) -> str {
    let s = Screen.new()
    for e in move events { let _ = update(mut s, .Report { event: e }) }
    let app = tui.TestApp.new<Msg>(80, FRAME_ROWS)
    app.draw({ mut v => draw(mut s, mut v) })
    app.text()
}

test "finished, active and waiting steps each have a mark" {
    let text = tui_frame([.Started { step: .Resolve }, .Done { step: .Resolve }, .Started { step: .Check }])
    assert text.contains("✓ Resolve version") && text.contains("⠋ Check machine") && text.contains("  Download")
}

test "a download shows bytes and a percentage, or only bytes without a length" {
    let known = tui_frame([.Started { step: .Download }, .Progress { received: 62_914_560, total: .Some(125_829_120) }])
    assert known.contains("60 / 120 MiB") && known.contains("50%")
    let unknown = tui_frame([.Started { step: .Download }, .Progress { received: 62_914_560, total: .None }])
    assert unknown.contains("60 MiB") && !unknown.contains("%")
}

test "a lock wait, a skipped step and a failure are visible" {
    let text = tui_frame([.Skipped { step: .Download, reason: "already installed" }, .Started { step: .Publish }, .Waiting { reason: "waiting for another installer" }])
    assert text.contains("- Download (already installed)") && text.contains("waiting for another installer")
    assert tui_frame([.Started { step: .Verify }, .Failed { step: .Verify, error: .Cancelled }]).contains("✗ Verify")
}

test "messages that end the display leave their code behind" {
    let s = Screen.new()
    assert update(mut s, .Signal { code: 143 }) is .Quit && s.code == 143
    let k = Screen.new()
    let ctrl_c = terminal.Event.Key { code: 99, mods: terminal.MOD_CTRL, kind: terminal.KEY_PRESS }
    assert on_event(mut k, ctrl_c, []) is .Quit && k.code == 130
}

test "notices are kept for after the display closes" {
    let s = Screen.new()
    let _ = update(mut s, .Report { event: .Notice { line: "Installed" } })
    let _ = update(mut s, .Report { event: .Warned { message: "careful" } })
    assert s.notices == ["Installed"] && s.warnings == ["careful"]
}
```

`TestApp.draw`'s closure form is from `pkg/tui/harness.blood`; check it there and in `pkg/tui`'s own tests.

- [ ] **Step 2: Run them.** Expected: names not bound.

- [ ] **Step 3: Implement `ui_plain.blood`.** `Started` prints `<label>...` except for `.Download`, whose notice comes from the job. `Progress`, `Done` and `Failed` print nothing; `main` prints the error.

- [ ] **Step 4: Implement `ui_tui.blood`.** The locale is the first non-empty of `LC_ALL`, `LC_CTYPE`, `LANG`, and must contain `utf-8` or `utf8` in any case. `Screen` holds one private state per step (waiting, active, done, skipped with a reason, failed), a private `received`, `total`, `frame` and `detail`.

The frame is nine step rows and one detail row. The detail row is the progress bar with its text during a download, the waiting reason during a lock wait, and otherwise empty. Text from outside the program (reasons) goes through `v.text_untrusted`. `draw` runs up to four times per frame, so it must not change the state.

```blood
/// Never blocks for good: a cancelled job may be writing to an inbox nobody reads any more.
pub fn deliver(sink: std.sync.Sink<Msg>, waker: terminal.Waker, move msg: Msg) needs { std.tasks.Tasks, terminal.TermWakeSys } {
    let pending = msg
    loop {
        match sink.try_send(move pending) {
            .Ok(_) => break,
            .Err(.Closed { .. }) => return,
            .Err(.Full { item }) => { pending = item },
        }
        let cancelled = try { std.tasks.sleep(std.time.millis(20))?; false } catch { std.tasks.Cancelled {} => true }
        if cancelled { return }
    }
    let _ = waker.wake()
}

pub layer TuiReporter(sink: std.sync.Sink<Msg>, waker: terminal.Waker): Reporter needs { std.tasks.Tasks, terminal.TermWakeSys } {
    fn emit(move event: Event) {
        if event is .Progress { .. } {
            let _ = sink.try_send(.Report { event })
            let _ = waker.wake()
            return
        }
        deliver(sink, waker, .Report { event })
    }
}
```

`Sink.send` blocks and a cancel does not wake it, which is why `deliver` polls. Upstream has a layer with borrowed state built inside a fork (`pkg/http/client_cancel_tests.blood:740`), the use Task 16 makes of this one. If the borrowed `Sink` is refused as layer state, take `move sink` from `Sink.share` and register its release with `defer` in the layer.

`on_event` uses the spike's `is_ctrl_c` unchanged:

```blood
priv fn tui_is_ctrl_c(ev: terminal.Event) -> bool {
    if ev is terminal.Event.Key { code, mods, kind } {
        if kind == terminal.KEY_RELEASE { return false }
        let held = mods & (terminal.MOD_CTRL | terminal.MOD_ALT | terminal.MOD_SHIFT)
        return (held == terminal.MOD_CTRL && (code == 99 || code == 3)) || (held == 0 && code == 3)
    }
    false
}
```

- [ ] **Step 5: Run both test files** (2 and 6 passed), `check`, `lint`.
- [ ] **Step 6: Commit** `git commit -s -m "Add plain and inline terminal displays"`, then report.

---

# Wave 3

### Task 15: Install job

**Files:** Create `src/install.blood`. Test `src/install_tests.blood`.

**Interfaces:**
- Consumes: every `Produces` entry of Tasks 2 to 14 except the displays. Read those source files first; their signatures are final.
- Produces:
  - `pub struct Asking { is_interactive: bool }`
  - `pub fn make_plan(options: Options, env: HostEnv, asking: Asking) -> InstallPlan needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks } fails { Error }`; validates in the spec's order (root, repo, version, host) and leaves `edit_startup` true only for `PathChoice.Edit`
  - `pub fn path_question(plan: InstallPlan, options: Options, asking: Asking) -> Option<str> needs { std.sys.Fs }`: the prompt, or `.None` when nothing is to be asked
  - `pub fn run_install(plan: InstallPlan) -> Option<Error> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter }`

Report file: `t15-install.md`.

- [ ] **Step 1: Write the failing tests.** They install a synthetic archive with real tools; the end-to-end behaviour is covered in wave 4.

```blood
namespace installer

priv fn install_env(home: str) -> HostEnv {
    HostEnv { home: .Some(home.clone()), path: "/usr/bin:/bin", shell: "/bin/bash", blood_cc: .None, xdg_config_home: .None, entries: ["PATH=/usr/bin:/bin", "HOME=$home"] }
}

/// A release archive for this machine under `t`, whose `blood` prints `blood <version>`.
priv fn install_fixture(t: str, version: str) -> LocalArchive needs { std.sys.Fs, std.sys.Process, std.tasks.Tasks } fails { Error } {
    let name = archive_name(version, host_for(std.os.target(), std.os.host_arch_raw()) ?? .LinuxX64)
    let script = "mkdir -p p/std-store && printf '#!/bin/sh\\necho blood $version\\n' > p/blood && chmod +x p/blood && echo k2 > p/std-store/sysroot.k2 && chmod 555 p/std-store && tar -czf $name -C p blood std-store && chmod 755 p/std-store && rm -r p && { sha256sum $name 2>/dev/null || shasum -a 256 $name; } > sums-$version"
    let cmd = std.sys.command("sh")
    std.sys.arg(mut cmd, "-c")
    std.sys.arg(mut cmd, script)
    std.sys.in_dir(mut cmd, t)
    provide { SilentReporter } {
        try { let _ = run_child(cmd, ChildRun {})? } catch { _ => fail .Io { detail: "fixture" } }
    }
    LocalArchive { archive: "$t/$name", checksums: "$t/sums-$version" }
}

priv fn install_options(t: str, version: str, move local: LocalArchive) -> Options {
    Options { version: version.clone(), repo: "o/r", root: .Some("$t/r"), local: .Some(local), set_default: true, plain: true, path_choice: .Leave, skip_checks: true }
}

test "installing one version, then another, then the first again moves the default each time" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("install")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        for version in ["0.0.98", "0.0.99", "0.0.98"] {
            let options = install_options(t, version, install_fixture(t, version)?)
            let plan = make_plan(options, install_env(t), Asking { is_interactive: false })?
            assert run_install(plan) is .None
            assert std.sys.Fs.read_link("$t/r/default")? == "toolchains/v$version"
        }
        let names = [e.name.clone() for e in std.sys.Fs.list("$t/r/toolchains")? if e.name.starts_with(".stage") || e.name.starts_with(".download")]
        assert names.is_empty()
        remove_protected_tree("$t/r")?
    }
}

test "a wrong digest stops before anything is created" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("install")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let local = install_fixture(t, "0.0.99")?
        let zeros = std.text.repeat("0", 64)
        let name = archive_name("0.0.99", host_for(std.os.target(), std.os.host_arch_raw())?)
        std.sys.write_text(local.checksums, "$zeros  $name\n")?
        let plan = make_plan(install_options(t, "0.0.99", local), install_env(t), Asking { is_interactive: false })?
        assert run_install(plan) is .Some(.Verify { cause }) && cause is .Mismatch { .. }
        assert !std.sys.Fs.exists("$t/r")?
    }
}

priv fn install_refusal(options: Options, t: str) -> str needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks } {
    try { let _ = make_plan(options, install_env(t), Asking { is_interactive: false })?; "" } catch { e => message(e) }
}

test "input is refused in the order root, repo, version" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let options = Options { version: "x", repo: "bad", root: .Some("/"), local: .None, set_default: true, plain: true, path_choice: .Ask, skip_checks: true }
        assert install_refusal(options, "/h") == "toolchain root must not be '/'"
        options.root = .Some("/tmp/blood-install-none")
        assert install_refusal(options, "/h") == "invalid repository 'bad': expected owner/repo"
        options.repo = "o/r"
        assert install_refusal(options, "/h") == "invalid version 'x': expected X.Y.Z (e.g. 0.1.0)"
    }
}

test "the PATH question is asked only when the answer could change a file" {
    provide { std.sys.Host, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("install")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let options = Options { version: "0.0.99", repo: "o/r", root: .Some("$t/r"), local: .None, set_default: true, plain: true, path_choice: .Ask, skip_checks: true }
        let at_terminal = Asking { is_interactive: true }
        let plan = make_plan(options, install_env(t), at_terminal)?
        assert path_question(plan, options, at_terminal) is .Some(q) && q == "Add $t/r/bin to PATH in $t/.bashrc? [Y/n] "
        assert path_question(plan, options, Asking { is_interactive: false }) is .None
        options.set_default = false
        assert path_question(plan, options, at_terminal) is .None
    }
}
```

- [ ] **Step 2: Run them.** Expected: `make_plan` is not bound.

- [ ] **Step 3: Implement `make_plan` and `path_question`.** The zsh probe runs only when the startup file could be edited: `set_default`, and `.Edit`, or `.Ask` at a terminal. Otherwise `startup` is `.PrintOnly` with the line and an empty reason. The question is asked when the choice is `.Ask`, the session is interactive, `set_default` holds, `startup` is `.Append` or `.Whole`, and `is_on_path` is false.

`bin` is `"${physical_root(root)?}/bin"`. The root may not exist yet, which `resolve` accepts.

- [ ] **Step 4: Implement the job.** `step` is kept in a variable so that a failure can be reported against it:

```blood
pub fn run_install(plan: InstallPlan) -> Option<Error> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } {
    let step: Step = .Resolve
    try {
        install_steps(plan, mut step)?
        .None
    } catch {
        e => {
            if !is_cancelled(e) { Reporter.emit(.Failed { step, error: e.clone() }) }
            .Some(e)
        }
    }
}

/// Every step starts here. The zero-length sleep is what lets a cancel stop the job between steps.
priv fn install_begin(mut step: Step, next: Step) needs { std.tasks.Tasks, Reporter } fails { Error } {
    try { std.tasks.sleep(std.time.millis(0))? } catch { std.tasks.Cancelled {} => fail .Cancelled }
    step = next
    Reporter.emit(.Started { step: next })
}

priv fn install_steps(plan: InstallPlan, mut step: Step) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    let version = install_resolve(plan, mut step)?
    let suspects = install_check(plan, version, mut step)?
    let root = plan.root.clone()
    let target = "$root/toolchains/v$version"
    if is_complete_toolchain(target) && is_from_repo(target, plan.repo) {
        for s in [Step.Download, .Verify, .Unpack, .Smoke, .Publish] {
            Reporter.emit(.Skipped { step: s, reason: "already installed" })
        }
        Reporter.emit(.Notice { line: "blood $version is already installed at $target" })
    } else {
        install_fresh(plan, version, suspects, mut step)?
    }
    if plan.set_default {
        install_default(plan, version, mut step)?
        install_path(plan, mut step)?
    } else {
        Reporter.emit(.Skipped { step: .SetDefault, reason: "--no-default" })
        Reporter.emit(.Skipped { step: .Path, reason: "--no-default" })
    }
    install_closing_notes(plan)
}
```

`install_fresh` holds the cleanup, so its order matters. Defers run last to first: the stage goes, then the descriptor, then the work directory.

```blood
priv fn install_fresh(plan: InstallPlan, version: str, suspects: [str], mut step: Step) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    let name = archive_name(version, plan.host)
    match plan.local {
        .Some(local) => {
            Reporter.emit(.Skipped { step: .Download, reason: "local archive" })
            install_begin(mut step, .Verify)?
            let fd = install_open(local.archive)?
            defer std.sys.Fs.close_quiet(move fd)
            let digest = install_verify(fd, local.checksums, plan, version)?
            // Made only now: a bad checksum must leave nothing behind.
            let work = install_scratch(plan, ".download-$version.")?
            defer install_discard(work.clone())
            install_stage(plan, Stage { dir: "", version: version.clone(), repo: plan.repo.clone(), digest }, fd, work, suspects, mut step)?
        }
        .None => {
            install_begin(mut step, .Download)?
            let work = install_scratch(plan, ".download-$version.")?
            defer install_discard(work.clone())
            install_download(plan, version, work)?
            Reporter.emit(.Done { step: .Download })
            install_begin(mut step, .Verify)?
            let fd = install_open("$work/$name")?
            defer std.sys.Fs.close_quiet(move fd)
            let digest = install_verify(fd, "$work/SHA256SUMS.txt", plan, version)?
            install_stage(plan, Stage { dir: "", version: version.clone(), repo: plan.repo.clone(), digest }, fd, work, suspects, mut step)?
        }
    }
}
```

The other helpers, each one step and each converting one module's error with `catch { e => fail .Module(e) }`:

- `install_open`: `open_archive`.
- `install_resolve`: `latest` calls `latest_tag(plan.repo, plan.env.entries)`; then `check_version`.
- `install_check`: with `skip_checks`, `Skipped` with reason `--skip-checks` and no suspects. Else `judge_machine(probe_machine(..)?, plan.host, version)?`; each warning is emitted as `Warned`, and the list is returned as the suspects.
- `install_scratch`: `make_dir_all("<root>/toolchains")`, then `create_private_dir`.
- `install_download`: the notice `Downloading blood <version> (<host asset>) from <repo>...`, then `SHA256SUMS.txt`, then the archive.
- `install_verify`: `read_sums`, `listed_digest` (`.None` is `NoHostArchive`), `sha256_of`, compare (`Mismatch`), `Done`, return the digest.
- `install_stage`: `.Unpack` (scratch `.stage-<version>.`, `defer install_discard`, `unpack_archive`, `prepare_stage`); `.Smoke` with the resolved physical paths of stage and work; `seal_stage`; `.Publish`. Notices: `Installed blood <version> to <target>` or `blood <version> was installed concurrently at <target>`.
- `install_discard`: `remove_protected_tree`, errors dropped. After a publish the stage path is gone, which counts as success.
- `install_default`: `set_default`, then the notice `Set default toolchain to <version> (<root>/bin/blood)`.
- `install_path`, first match wins, and nothing here is a failure:
  1. `is_on_path` holds: `Skipped` with reason `already on PATH`, even with `--modify-path`.
  2. `edit_startup` is false: `Skipped` with reason `not changed`.
  3. `startup` is `.PrintOnly`: its reason, when not empty, as `Warned`; then `Skipped` with reason `add it by hand`.
  4. Otherwise `apply_startup_edit`. A change gives the notice `Added <bin> to PATH in <file>`. Its warning, or the text of a `ShellrcError`, is emitted as `Warned`; then `Done`.
- `install_closing_notes`: the lines of `shadow_notes`; when `set_default` holds and the root differs from `<home>/.blood`, `Note: blood update manages only $HOME/.blood; rerun this installer to update <root>.`; and when `is_on_path` is false, these notices: an empty line, `Add Blood to your PATH:`, `  <line>`, `Open a new terminal, or run the line above.`

- [ ] **Step 5: Run the tests** (4 passed), `check`, `lint`.
- [ ] **Step 6: Commit** `git commit -s -m "Run the install steps as one cancellable job"`, then report.

---

### Task 16: Main

**Files:** Modify `src/main.blood` (replace it). Test: the commands in Step 3; wave 4 tests the binary.

**Interfaces:**
- Consumes: `parse_command_line(args) -> Command`, `host_env() -> HostEnv`, `USAGE`, `make_plan`, `path_question`, `Asking`, `run_install(plan) -> Option<Error>`, `PlainReporter`, `say`, `warn`, `wants_tui`, `Terminal`, `FRAME_ROWS`, `Screen`, `Msg`, `draw`, `update`, `on_event`, `deliver`, `TuiReporter`, `message`, `exit_code`.
- Produces: the binary.

`spike/cancel/main.blood` has the working structure; this file follows its `run_plain`, `run_tui`, `forward_signal`, `wait_signal` and `poll_signal`. Report file: `t16-main.md`.

- [ ] **Step 1: Write `main` and its helpers**

```blood
pub fn main() -> u8 {
    provide { std.sys.Host, std.os.Libc, std.os.ExitCleanup, terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys, std.tasks.Tasks = std.tasks.PoolTasks } {
        // A reader that goes away (`| head -1`) must not kill an install halfway.
        // Children get the default back: `SpawnOptions.piped()` resets SIGPIPE for them.
        std.sys.Process.ignore_sigpipe()
        let command = try { parse_command_line(std.os.args())? } catch { e => return main_fail(.Input(e)) }
        match move command {
            .Help => { say(USAGE)  0 }
            .InstallerVersion => { say("blood-install $INSTALLER_VERSION")  0 }
            .Install { options } => main_install(options),
        }
    }
}
```

`main_install`:

1. `env = host_env()`; `Asking { is_interactive: is_tty(0) && is_tty(1) }`; `make_plan`, whose error goes through `main_fail`.
2. If `path_question` gives a prompt, write it, read one line with `std.sys.Stdio.read_in`, and set `plan.edit_startup`: true for an empty line that ended in a newline, false for end of input or any other text. The signal watcher is not open yet, so Ctrl-C at the prompt ends the program the ordinary way.
3. Open the watcher for `.Int`, `.Term`, `.Hup`. This must come before the first `fork`, because pool threads inherit the blocked mask.
4. Terminal rows: `std.os.term_winsize(1)`, 0 on failure. `wants_tui` picks `main_run_tui` or `main_run_plain`, both answering `Shown { code: u8, error: Option<Error> }`.
5. Close the watcher, print the error if there is one and it is not a cancel, return the code.

`main_fail(e)` writes `blood-install: <message>` to stderr and returns `exit_code(e)`.

The plain runner:

```blood
priv fn main_run_plain(plan: InstallPlan, w: std.sys.SignalWatcher) -> Shown needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.sys.Stdio, std.tasks.Tasks } {
    let done = std.sync.Channel.new<Option<Error>>(1)
    let sink = done.sink()
    let shown = Shown { code: 0, error: .None }
    scope {
        let job = fork { let _ = sink.try_send(main_plain_job(plan)) }
        loop {
            if main_poll_signal(w, 100) is .Some(s) {
                shown.code = main_signal_code(s)
                break
            }
            if done.try_recv() is .Ok(result) {
                shown = main_shown(move result)
                break
            }
        }
        std.tasks.Task.cancel(move job)
    }
    std.sync.Sink.release(move sink)
    std.sync.Channel.release(move done)
    main_prefer_signal(move shown, w)
}

/// A signal can arrive just before the failure it causes: curl is killed, and the job reports a
/// failed download before the next poll. One last look makes the exit code the signal's.
priv fn main_prefer_signal(move shown: Shown, w: std.sys.SignalWatcher) -> Shown needs { std.sys.Signals } {
    if shown.code != 1 { return shown }
    if main_poll_signal(w, 0) is .Some(s) { return Shown { code: main_signal_code(s), error: .None } }
    shown
}
```

The small helpers:

- `priv struct Shown { code: u8, error: Option<Error> }`.
- `main_plain_job(plan)` is `provide { PlainReporter } { run_install(plan) }`.
- `main_shown(result)` pairs the error with `exit_code` of it, or 0 for `.None`.
- `main_poll_signal(w, wait_ms) -> Option<std.sys.Signal>` is the spike's `poll_signal` with the time as a parameter.
- `main_signal_code(s) -> u8` is `128 + std.sys.Signal.number(s)`: 130, 143, 129.

Upstream case 16 depends on `main_prefer_signal`.

The TUI runner is the spike's `run_tui` with these differences:

- `RunConfig { alt_screen: false, inline_rows: FRAME_ROWS, mouse: false, title: "blood-install" }`, state `Screen.new()`, inbox capacity 256.
- The job task runs `provide { TuiReporter(job_sink, job_waker) } { run_install(plan) }`, sends the result to a one-slot channel, sleeps 200 ms, then `deliver`s `.Finished { code }`. The sleep lets the last frame be drawn, because `.Quit` returns without drawing. It ends early on a cancel.
- A third task sends `.Tick` every 100 ms with `try_send` and a wake, for the spinner, until its sleep fails with `Cancelled`.
- After the scope, take the result from the channel for `Shown.error`, but only when the code is not a signal's. Release every sink and both channels, close the wake channel.
- Then print `Screen.warnings` with `warn` and `Screen.notices` with `say`, in that order, and apply `main_prefer_signal`.
- `tui.run` fails to start with a nonzero status when it has no terminal. `wants_tui` rules that out; if it happens anyway, the job is cancelled and the result is `Io { detail: "the terminal display could not start; use --plain" }`.

- [ ] **Step 2:** `timeout 540 tools/blood.sh check`, `lint`, then build:

```sh
timeout 540 tools/blood.sh build installer.main -o build/blood-install
```

- [ ] **Step 3: Run it by hand** and put the output in the report. `$D` is `/home/novusedge/Projects/blood-installer/spike/dl`, which holds the real 0.0.19 release; `$R` is a fresh directory under `build/tmp`.

```sh
build/blood-install --installer-version; build/blood-install --help; build/blood-install --bogus; echo "rc=$?"
HOME=$R/home build/blood-install --plain --version 0.0.19 --root "$R/r" \
  --archive $D/blood-0.0.19-linux-x86_64.tar.gz --checksums $D/SHA256SUMS.txt; echo "rc=$?"
"$R/r/bin/blood" --version
tmux -L t16 new-session -d -x 80 -y 24 "HOME=$R/home build/blood-install --no-modify-path --version 0.0.19 --root $R/r2 --archive $D/blood-0.0.19-linux-x86_64.tar.gz --checksums $D/SHA256SUMS.txt; echo rc=\$?; sleep 20"
sleep 8; tmux -L t16 capture-pane -p; tmux -L t16 kill-server
```

Expected: `rc=1` with `unknown option: --bogus (run with --help)`; both installs `rc=0`; `blood 0.0.19 (...)`; every row of the frame marked, notices below it, no leftover `.stage-*` or `.download-*`. Remove `$R` afterwards (`chmod -R u+w` first).

- [ ] **Step 4: Commit** `git commit -s -m "Wire the installer binary with signal handling"`, then report.

---

# Wave 4

These tasks test and package the binary. Build it once in your worktree with `tools/blood.sh build installer.main -o build/blood-install`. When a test shows a fault in `src/`, do not fix it: record the failing case and its output in the report, mark the test with the reason it fails, and let the fix wave handle it, because another wave 4 task may be reading the same file.

### Task 17: Upstream test cases

**Files:** Create `tests/upstream/install_sh_test.sh` (vendored, unmodified), `tests/upstream/LICENSE` (upstream's), `tests/upstream/run.sh`.

**Interfaces:**
- Consumes: `build/blood-install`, `UPSTREAM_REF`.
- Produces: `tests/upstream/run.sh [BINARY]`, exit 0 when all kept cases pass.

Report file: `t17-upstream.md`.

- [ ] **Step 1: Vendor the test script and licence**

```sh
git -C /home/novusedge/Projects/blood-upstream show 9aed4b2:tools/install/install_sh_test.sh > tests/upstream/install_sh_test.sh
git -C /home/novusedge/Projects/blood-upstream show 9aed4b2:LICENSE > tests/upstream/LICENSE
git hash-object tests/upstream/install_sh_test.sh    # c1603afc8b3b064a608b0d0a034ae610e65ef54e
```

- [ ] **Step 2: Write `tests/upstream/run.sh`**

```bash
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
TMPDIR=$work SHELL=/bin/sh sh "$work/install_sh_test.sh"
echo "ok: 26 of 29 upstream cases"
```

- [ ] **Step 3: Run it:** `timeout 540 tests/upstream/run.sh`. Expected last line: `ok: 26 of 29 upstream cases`. The script stops at the first failure with a `FAIL:` line. To see the cases after it, cut the failing one in a scratch copy; do not change the vendored file.

- [ ] **Step 4: Repeat case 16 for the signal race:** run the whole script 10 times and record the result. It must pass 10 out of 10.

- [ ] **Step 5: Commit** `git commit -s -m "Run upstream's installer tests against the binary"`, then report.

---

### Task 18: End-to-end tests

**Files:** Create `tests/e2e/run.sh`, `tests/e2e/lib.sh`, `tests/e2e/install.sh`, `tests/e2e/cancel.sh`, `tests/e2e/display.sh`.

**Interfaces:**
- Consumes: `build/blood-install`; tmux, flock, curl fakes.
- Produces: `tests/e2e/run.sh [BINARY]`, which runs the three scripts and exits nonzero on the first failure.

No network. Report file: `t18-e2e.md`.

- [ ] **Step 1: Write `lib.sh`**

```bash
# Sourced by the end-to-end scripts. Needs $bin and $repo.
fail() { echo "FAIL: $*" >&2; exit 1; }

case "$(uname -sm)" in
    "Darwin arm64") host=macos-arm64 ;;
    "Linux x86_64") host=linux-x86_64 ;;
    "Linux aarch64") host=linux-arm64 ;;
    *) fail "unsupported host" ;;
esac

mkdir -p "$repo/build/tmp"
work=$(mktemp -d "$repo/build/tmp/e2e.XXXXXX")
cleanup() { chmod -R u+w "$work" 2>/dev/null || :; rm -rf "$work"; }
trap cleanup EXIT
export HOME="$work/home" SHELL=/bin/bash
mkdir -p "$HOME"
unset BLOOD_VERSION BLOOD_HOME BLOOD_TOOLCHAIN_REPO BLOOD_RELEASE_REPO ZDOTDIR XDG_CONFIG_HOME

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

# install VERSION ROOT [ARGS...]
install() {
    local v=$1 r=$2; shift 2
    "$bin" --plain --skip-checks --version "$v" --root "$r" \
        --archive "$work/blood-$v-$host.tar.gz" --checksums "$work/sums-$v" "$@"
}

no_scratch() { # ROOT
    [ -z "$(find "$1/toolchains" -maxdepth 1 \( -name '.stage-*' -o -name '.download-*' -o -name '.old-*' \) 2>/dev/null)" ] ||
        fail "scratch left in $1/toolchains"
}

make_release 0.0.98
make_release 0.0.99
```

- [ ] **Step 2: Write `install.sh`** with these cases, each a function called in order, each printing `ok: <name>`:

```bash
#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
bin=$(realpath "${1:-$repo/build/blood-install}")
. "$repo/tests/e2e/lib.sh"

rerun_moves_default() {
    install 0.0.98 "$work/r1" >/dev/null
    install 0.0.99 "$work/r1" >/dev/null
    install 0.0.98 "$work/r1" | grep -q 'already installed at' || fail "no already-installed notice"
    [ "$(readlink "$work/r1/default")" = toolchains/v0.0.98 ] || fail "default did not move back"
    no_scratch "$work/r1"
}

leftover_lock_file() {
    mkdir -p "$work/r2/toolchains"; : > "$work/r2/toolchains/.install-0.0.99.lock"
    install 0.0.99 "$work/r2" >/dev/null & local pid=$!
    for _ in $(seq 200); do kill -0 "$pid" 2>/dev/null || break; sleep 0.1; done
    ! kill -0 "$pid" 2>/dev/null || { kill "$pid"; fail "blocked by a leftover lock file"; }
    wait "$pid" || fail "failed with a leftover lock file"
}

lock_directory_blocks() {
    local lock="$work/r3/toolchains/.install-0.0.99.lock"
    mkdir -p "$lock"
    install 0.0.99 "$work/r3" > "$work/out3" & local pid=$!
    sleep 2
    kill -0 "$pid" || fail "did not wait for the lock directory"
    [ ! -e "$work/r3/toolchains/v0.0.99" ] || fail "published under a held lock"
    rmdir "$lock"
    wait "$pid" || fail "failed after the lock was released"
    grep -q 'waiting for another installer' "$work/out3" || fail "no waiting line"
}

two_at_once() {
    install 0.0.99 "$work/r4" > "$work/a4" & local a=$!
    install 0.0.99 "$work/r4" > "$work/b4" & local b=$!
    wait "$a" || fail "first of two failed"; wait "$b" || fail "second of two failed"
    [ "$("$work/r4/bin/blood")" = "blood 0.0.99" ] || fail "broken after two at once"
    no_scratch "$work/r4"
}

leftover_scratch_is_ignored() {
    mkdir -p "$work/r5/toolchains/.stage-0.0.99.1-1-0/x" "$work/r5/toolchains/.download-0.0.99.1-1-0"
    install 0.0.99 "$work/r5" >/dev/null
    [ -d "$work/r5/toolchains/.stage-0.0.99.1-1-0/x" ] || fail "touched another run's staging"
}

closed_stdout() {
    install 0.0.99 "$work/r6" | head -n 1 >/dev/null || :
    for _ in $(seq 50); do [ -L "$work/r6/default" ] && break; sleep 0.1; done
    [ "$("$work/r6/bin/blood")" = "blood 0.0.99" ] || fail "died when stdout closed"
    no_scratch "$work/r6"
}

unwritable_root() {
    [ "$(id -u)" -ne 0 ] || { echo "skip: running as root"; return; }
    mkdir -p "$work/r7"; chmod 555 "$work/r7"
    local rc=0 err
    err=$(install 0.0.99 "$work/r7" 2>&1 >/dev/null) || rc=$?
    [ "$rc" -eq 1 ] && printf '%s' "$err" | grep -q "^blood-install: $work/r7" || fail "unwritable root: rc=$rc $err"
    [ -z "$(ls -A "$work/r7")" ] || fail "left files in an unwritable root"
}

awkward_home() {
    local home="$work/höme dir"; mkdir -p "$home"
    local out; out=$(HOME="$home" "$bin" --plain --skip-checks --modify-path --version 0.0.99 \
        --archive "$work/blood-0.0.99-$host.tar.gz" --checksums "$work/sums-0.0.99" 2>/dev/null)
    [ ! -e "$home/.bashrc" ] || fail "wrote an unsafe path to .bashrc"
    local line; line=$(printf '%s\n' "$out" | sed -n 's/^  \(export PATH=.*\)$/\1/p')
    [ "$(PATH=/usr/bin:/bin; eval "$line"; command -v blood)" = "$home/.blood/bin/blood" ] || fail "printed line does not work: $line"
}

path_edit_once() {
    install 0.0.99 "$work/r8" --modify-path >/dev/null
    install 0.0.99 "$work/r8" --modify-path >/dev/null
    [ "$(grep -c "$work/r8/bin" "$HOME/.bashrc")" -eq 2 ] || fail "PATH block is not there exactly once"
    install 0.0.99 "$work/r9" --no-modify-path >/dev/null
    ! grep -q "$work/r9" "$HOME/.bashrc" || fail "--no-modify-path edited the file"
}

for t in rerun_moves_default leftover_lock_file lock_directory_blocks two_at_once leftover_scratch_is_ignored \
    closed_stdout unwritable_root awkward_home path_edit_once; do
    "$t"; echo "ok: $t"
done
```

- [ ] **Step 3: Write `cancel.sh`** (replaces upstream case 15). Same head as `install.sh`, then:

```bash
# cancel_during SIGNAL CODE: signals the installer while it waits for a lock another process holds.
cancel_during() {
    local r="$work/c$1"
    mkdir -p "$r/toolchains/.install-0.0.99.lock"
    install 0.0.99 "$r" >/dev/null 2>"$work/err" & local pid=$!
    for _ in $(seq 100); do ls -d "$r"/toolchains/.stage-* >/dev/null 2>&1 && break; sleep 0.05; done
    sleep 0.5
    kill -"$1" "$(pgrep -P "$pid" -f "$bin" || echo "$pid")"
    local rc=0; wait "$pid" || rc=$?
    [ "$rc" -eq "$2" ] || fail "$1 exited $rc, expected $2"
    [ ! -e "$r/toolchains/v0.0.99" ] || fail "$1: continued installing"
    [ -d "$r/toolchains/.install-0.0.99.lock" ] || fail "$1: removed a lock it did not own"
    no_scratch "$r"
}
cancel_during INT 130; echo "ok: SIGINT"
cancel_during TERM 143; echo "ok: SIGTERM"
cancel_during HUP 129; echo "ok: SIGHUP"
```

A shell starts background jobs with SIGINT ignored, and Blood's watcher must still see it. If INT is lost only for that reason, start the installer through `python3 -c` with `signal.signal(SIGINT, SIG_DFL)` before `execv`, and record it.

Then the cancelled download, where a child has to die too:

```bash
mkdir -p "$work/fakebin"
cat > "$work/fakebin/curl" <<'CURL'
#!/bin/sh
out=""
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2 ;; *) shift ;; esac; done
echo partial > "$out"
echo $$ > "$CURL_PID"
exec sleep 60
CURL
chmod +x "$work/fakebin/curl"
export CURL_PID="$work/curl.pid"
PATH="$work/fakebin:$PATH" "$bin" --plain --skip-checks --version 0.0.99 --root "$work/dl" >/dev/null 2>&1 & pid=$!
for _ in $(seq 100); do [ -s "$CURL_PID" ] && break; sleep 0.05; done
kill -TERM "$pid"
rc=0; wait "$pid" || rc=$?
[ "$rc" -eq 143 ] || fail "TERM during a download exited $rc"
! kill -0 "$(cat "$CURL_PID")" 2>/dev/null || fail "curl outlived the installer"
no_scratch "$work/dl"
echo "ok: download cancelled"
```

- [ ] **Step 4: Write `display.sh`** with tmux on a private socket. Same head as `install.sh`, then:

```bash
export LANG=C.UTF-8 LC_ALL=C.UTF-8
sock="e2e$$"
tm() { tmux -L "$sock" "$@"; }
trap 'tm kill-server 2>/dev/null || :; cleanup' EXIT

# start NAME ENV ARGS...: runs the installer in a new 80x24 pane, without --plain.
start() {
    dir="$work/pane-$1"; local env=$2; shift 2
    mkdir -p "$dir"
    cat > "$dir/run.sh" <<RUN
trap : INT
stty -g > "$dir/before"
env $env "$bin" --version 0.0.99 --skip-checks --root "$dir/r" --archive "$work/blood-0.0.99-$host.tar.gz" --checksums "$work/sums-0.0.99" $*
echo \$? > "$dir/rc"
stty -g > "$dir/after"
sleep 30
RUN
    tm kill-server 2>/dev/null || :
    tm new-session -d -x 80 -y 24 "bash $dir/run.sh"
    tm pipe-pane "cat > $dir/raw"
}
pane() { tm capture-pane -p; }
shows() { # TEXT: waits up to 10 seconds
    for _ in $(seq 100); do pane | grep -qF -- "$1" && return; sleep 0.1; done
    pane >&2; fail "the pane never showed: $1"
}
finished() { # EXIT_CODE
    for _ in $(seq 200); do [ -s "$dir/after" ] && break; sleep 0.1; done
    [ -s "$dir/after" ] || { pane >&2; fail "still running after 20 seconds"; }
    [ "$(cat "$dir/rc")" = "$1" ] || { pane >&2; fail "exit $(cat "$dir/rc"), expected $1"; }
    cmp -s "$dir/before" "$dir/after" || fail "terminal modes were not restored"
    [ "$(tm display -p '#{cursor_flag}')" = 1 ] || fail "the cursor stayed hidden"
    no_scratch "$dir/r"
}

start full "A=1" --no-modify-path; finished 0
shows "✓ Publish"; shows "✓ Set default"; shows "Installed blood 0.0.99 to"
echo "ok: final frame"

start mono "NO_COLOR=1" --no-modify-path; finished 0
! grep -aqE $'\x1b\\[([0-9;]*;)?(3[0-7]|38|4[0-7]|48|9[0-7])[;m]' "$dir/raw" || fail "colour despite NO_COLOR"
echo "ok: NO_COLOR"

mkdir -p "$work/pane-ctrlc/r/toolchains/.install-0.0.99.lock"
start ctrlc "A=1" --no-modify-path; shows "waiting for another installer"
tm send-keys C-c; finished 130
echo "ok: Ctrl-C"

start yes "A=1"; shows "[Y/n]"
! pane | grep -qF "Resolve version" || fail "the display started before the question"
tm send-keys Enter; finished 0
grep -qF "$dir/r/bin" "$HOME/.bashrc" || fail "Enter did not edit the file"
echo "ok: PATH question, yes"

start no "A=1"; shows "[Y/n]"; tm send-keys n Enter; finished 0
! grep -qF "$dir/r/bin" "$HOME/.bashrc" || fail "n still edited the file"
echo "ok: PATH question, no"
```

`pipe-pane` starts just after the program, so the first bytes can be missing from `raw`. The colour check needs only the frames that follow.

- [ ] **Step 5: Write `run.sh`** (`install.sh`, `cancel.sh`, `display.sh` in order, passing the binary) and run it: `timeout 540 tests/e2e/run.sh`. Then run `cancel.sh` 10 times; record the count.

- [ ] **Step 6: Commit** `git commit -s -m "Add end-to-end, cancel and display tests"`, then report.

---

### Task 19: Release build and workflows

**Files:** Create `tools/release-build.sh`, `tools/stamp-shim.sh`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `.github/workflows/network.yml`, `tests/network.sh`.

**Interfaces:**
- Consumes: the shim's placeholders and asset names (Task 8); `tests/shim_test.sh`, `tests/upstream/run.sh`, `tests/e2e/run.sh`; `LICENSE`, `THIRD-PARTY-NOTICES.md`, `UNICODE-LICENSE.txt` (Task 20, same wave: refer to them by name, and create empty local stand-ins for your own runs without committing them).
- Produces: `dist/blood-install-<host>.tar.gz`; `tools/stamp-shim.sh REPO TAG DIST OUT`.

Nothing is pushed or published. `actionlint` and `shellcheck` run only if installed. Report file: `t19-release.md`.

- [ ] **Step 1: Write `tools/release-build.sh`**

```bash
#!/usr/bin/env bash
# Builds the release archive for this machine into build/dist. BLOOD overrides the blood command.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
blood=${BLOOD:-blood}
mkdir -p build/dist build/pkg

case "$(uname -sm)" in
    "Linux x86_64") host=linux-x86_64 target=x86_64-unknown-linux-musl ;;
    "Linux aarch64") host=linux-arm64 target=aarch64-unknown-linux-musl ;;
    "Darwin arm64") host=macos-arm64 target="" ;;
    *) echo "unsupported build host" >&2; exit 1 ;;
esac

if [ -n "$target" ]; then
    # generic: the installer has to start on a CPU too old for Blood in order to say so.
    BLOOD_CPU=generic $blood build installer.main --target "$target" -o build/pkg/blood-install
    # Blood 0.0.19 can link static glibc for a musl target and report success (upstream #2374).
    if strings build/pkg/blood-install | grep -q GLIBC_; then
        echo "linked against glibc instead of musl; set BLOOD_MUSL_SYSROOT" >&2
        exit 1
    fi
else
    $blood build installer.main -o build/pkg/blood-install
fi
cp LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt build/pkg/
tar -czf "build/dist/blood-install-$host.tar.gz" -C build/pkg blood-install LICENSE THIRD-PARTY-NOTICES.md UNICODE-LICENSE.txt
ls -l "build/dist/blood-install-$host.tar.gz"
```

- [ ] **Step 2: Check it here, both ways.** This laptop shows the wrong-libc fault, so the guard can be tested for real:

```sh
BLOOD=tools/blood.sh tools/release-build.sh; echo "rc=$?"        # expected: rc=1, linked against glibc
BLOOD=tools/blood.sh BLOOD_MUSL_SYSROOT=/home/novusedge/Projects/blood-installer/spike/q7/sysroot tools/release-build.sh
file build/pkg/blood-install                                     # statically linked
tests/upstream/run.sh build/pkg/blood-install
```

`tools/blood.sh` starts a `systemd-run` scope, which keeps the caller's environment, so `BLOOD_CPU` and `BLOOD_MUSL_SYSROOT` reach the build. Record the binary's size.

- [ ] **Step 3: Write `tools/stamp-shim.sh REPO TAG DIST OUT`.** It computes the three digests from `DIST/blood-install-<host>.tar.gz`, replaces the five placeholders with `sed`, and fails when an archive is missing or an `@[A-Z0-9_]*@` remains in the output. Test it with three copies of the local archive, then run `sh OUT --help` against nothing: it should reach the download and fail there.

- [ ] **Step 4: Write `tests/network.sh BINARY`.** It installs `latest` into a temp root with `--plain`, checks that `<root>/bin/blood --version` prints the version `default` points at, and builds and runs a hello world with it when `clang` is present. It is never part of `run.sh`.

- [ ] **Step 5: Write the workflows.** Pin actions by commit, as upstream does: `actions/checkout@11d5960a326750d5838078e36cf38b85af677262` (v4.4.0), `actions/cache/restore` and `/save@0057852bfaa89a56745cba8c7296529d2fc39830` (v4.3.0), `actions/upload-artifact@ea165f8d65b6e75b540449e92b4886f43607fa02` (v4), `actions/download-artifact@d3f86a106a0bac45b974a628896c90dbdf5c8093` (v4). Runners: `ubuntu-24.04`, `ubuntu-24.04-arm`, `macos-15`.

Every job that builds gets Blood the same way, cached by version so it is downloaded once:

```yaml
      - uses: actions/cache@0057852bfaa89a56745cba8c7296529d2fc39830 # v4.3.0
        id: blood
        with:
          path: ~/.blood
          key: blood-0.0.19-${{ runner.os }}-${{ runner.arch }}
      - name: Install Blood at the pinned version
        if: steps.blood.outputs.cache-hit != 'true'
        run: |
          curl -fsSL "https://raw.githubusercontent.com/anomalyco/blood/$(cat UPSTREAM_REF)/tools/install/install.sh" -o "$RUNNER_TEMP/install.sh"
          sh "$RUNNER_TEMP/install.sh" --version 0.0.19
      - run: echo "$HOME/.blood/bin" >> "$GITHUB_PATH"
      - name: Install the Linux build tools
        if: runner.os == 'Linux'
        run: sudo apt-get update -qq && sudo apt-get install -yqq --no-install-recommends clang musl-dev binutils tmux dash busybox shellcheck
```

The version `0.0.19` appears in the cache key and the install line; define it once as `env: BLOOD_VERSION_PIN` at workflow level and use that. Do not name it `BLOOD_VERSION`, which the installer under test reads.

| Workflow | Trigger | Jobs |
|---|---|---|
| `ci.yml` | `push` to `main`, `pull_request`, `workflow_call` | `build` on the three runners: Blood, `blood check`, `blood lint`, `blood test`, `tools/release-build.sh`, then `tests/upstream/run.sh`, `tests/e2e/run.sh` and `tests/shim_test.sh` against `build/pkg/blood-install`; upload `build/dist`. `lint`: `shellcheck` on every script and `actionlint` downloaded at a pinned version with a checked digest |
| `release.yml` | tag `v*` | `ci` through `workflow_call`; `network` on the three runners with `tests/network.sh`; `publish`, which needs both |
| `network.yml` | daily `schedule`, `workflow_dispatch` | build and `tests/network.sh` on the three runners; on failure one job opens an issue, or comments on the open one titled `Daily network test failed` |

`permissions: contents: read` at the top of each; `publish` alone has `contents: write`, the issue job `issues: write`. macOS has no `tmux` by default: `brew install tmux` there. `publish` runs, in this order, so that `latest` never points at a release without its archives:

```sh
tools/stamp-shim.sh "$GITHUB_REPOSITORY" "$GITHUB_REF_NAME" build/dist build/dist/install.sh
gh release create "$GITHUB_REF_NAME" --draft --verify-tag --title "$GITHUB_REF_NAME" --generate-notes
gh release upload "$GITHUB_REF_NAME" build/dist/install.sh build/dist/blood-install-*.tar.gz
gh release edit "$GITHUB_REF_NAME" --draft=false --latest
```

It first checks that the tag equals `v` plus the `INSTALLER_VERSION` in `src/project.blood`.

- [ ] **Step 6: Check locally:** `bash -n` on every script, `shellcheck` and `actionlint` if installed. Without `actionlint`, read each workflow once more against the table and say so in the report.
- [ ] **Step 7: Commit** `git commit -s -m "Add release build, CI, release and network workflows"`, then report.

---

### Task 20: README and notices

**Files:** Create `README.md`, `LICENSE`, `THIRD-PARTY-NOTICES.md`, `UNICODE-LICENSE.txt`.

**Interfaces:** Consumes `build/blood-install --help` for the option list. Produces the three licence files Task 19 packs.

Report file: `t20-readme.md`.

- [ ] **Step 1: Licences.** `LICENSE` is the MIT text with `Copyright (c) 2026 the blood-installer authors`. `UNICODE-LICENSE.txt` is a copy of `/home/novusedge/.blood/toolchains/v0.0.19/UNICODE-LICENSE.txt`. `THIRD-PARTY-NOTICES.md` holds upstream's MIT licence for the linked `std` and package code, the parts of `/home/novusedge/.blood/toolchains/v0.0.19/THIRD-PARTY-NOTICES.md` that cover code this binary links (decide per entry, and list in the report what you left out and why), and musl's `COPYRIGHT` (`/usr/share/licenses/musl/COPYRIGHT`) marked as applying to the Linux archives.

- [ ] **Step 2: README**, under 120 lines, with these sections:

1. What it is, in two sentences. The first says it is unofficial and not affiliated with the Blood project.
2. Install: the one-line command with `OWNER/blood-installer`, the form with options, and how to download and read the script first.
3. What it does to the machine: the layout under `~/.blood`, the one startup-file block, and that it asks first.
4. Options and environment variables, as one table.
5. Requirements: the spec's machine check table, shortened.
6. Trust: the shim pins the binary's digest; the toolchain archive is checked against upstream's `SHA256SUMS.txt`, which arrives over the same connection.
7. Notes: `blood update` manages only `~/.blood`; GitHub's `latest` can be newer than the stable version `blood update` reads.
8. Uninstall by hand: `chmod -R u+w ~/.blood && rm -rf ~/.blood`, then delete the block that starts with `# blood-install:`.
9. Building from source, and the licence.

- [ ] **Step 3: Check** that every option in the README is in `--help` and the reverse, and that `OWNER/blood-installer` appears in no other tracked file: `git grep -l 'OWNER/blood-installer'` lists `README.md`, this plan and nothing else.
- [ ] **Step 4: Commit** `git commit -s -m "Add README and licence notices"`, then report.

---

# Wave 5

### Task 21: Review sweep (Opus)

**Files:** Create nothing in the repo. Report file: `t21-review.md`.

One read of `git diff main...build-v1` against the spec, this plan and install.sh. The reviewer runs no builds beyond single tests that confirm a finding. Each finding gets a file and line, the input that shows it, and a severity: blocks release, should fix, or note.

- [ ] Read all reports under `spike/reports/` first and collect the changes of form, the failing tests recorded in wave 4, and the "Blood issues".
- [ ] Check these by hand, because tests cover them least: every wait in the job observes a cancel (`grep` for `Process.run`, `run_status`, `.Exclusive)`, `.send(`); every descriptor and child is released on every path; each `defer` order; each error text against install.sh; no text from the network reaches the terminal unsanitised.
- [ ] Check spec coverage: one line per safety requirement naming its test.
- [ ] Merge the "Blood issues" from all reports into one list with duplicates removed, for the lead to raise with the owner.

### Task 22: Fix wave

**Files:** as the findings require.

- [ ] The lead groups the "blocks release" and "should fix" findings into at most three sets with disjoint files, and dispatches one Sonnet implementer per set with the brief, the contracts and its findings. Each fix starts with a test that fails.
- [ ] One commit per set, `git commit -s`, subject naming the behaviour that changed.
- [ ] Run every exit check once more. No second review.

### Task 23: Toolchain pin bump (possibly deferred)

Runs only when `git ls-remote --tags https://github.com/anomalyco/blood.git v0.0.20` shows the tag. Until then it stays open and blocks nothing.

**Files:** Modify `package.blood`, `package.lock`, `src/project.blood`, the workflow files, and any `src/` file the new version refuses.

- [ ] Read `releases/v0.0.20.md` upstream for breaking changes.
- [ ] Set `toolchain: "0.0.20"`, run `tools/blood.sh pkg lock`, and set `BLOOD_VERSION_PIN` in the workflows.
- [ ] Compare the glibc and CPU requirements in upstream's README and `docs/releasing.md` with the table in `src/checks.blood`; then set `CHECKED_THROUGH` to `0.0.20`.
- [ ] Run every exit check. Retest the faults listed under "Blood issues" and the three diagnostics in `spike/RESULT.md`, Q8, and record which still reproduce.
- [ ] Commit `git commit -s -m "Build with Blood 0.0.20"`.
