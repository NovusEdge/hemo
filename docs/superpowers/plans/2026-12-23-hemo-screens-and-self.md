# hemo Screens, Updates and Self Commands Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. Project overrides: no per-task review gates, one Opus sweep at the end (Task 14), tasks run in parallel waves in separate worktrees.

**Goal:** `hemo` opens with a summary and Customize screens that show the installed and latest Blood versions, leaves a permanent copy of itself in `<root>/bin`, and gains `hemo self update` and `hemo self uninstall`.

**Architecture:** The screens are a pure state machine (`screens.blood`) drawn by `ui_screens.blood`. `session.blood` runs the one `tui.run` session and the forked tasks behind it, and forwards requests from the key handler over channels. The install engine keeps its nine steps and gains one call after them, `place_tool`. The `self` commands run as a job under the plain-mode signal loop.

**Tech Stack:** Blood 0.0.19 (`std`, `pkg/tar`, `pkg/tui`, `pkg/terminal`), curl as a child process, POSIX sh for the shim, bash and tmux for end-to-end tests, GitHub Actions.

**Spec:** `docs/superpowers/specs/2026-12-23-hemo-screens-and-self-design.md`, which extends `docs/superpowers/specs/2026-12-23-blood-installer-design.md` ("the first spec").

**Scope:** ends at a branch that passes every exit check. Creating the GitHub repository, pushing, publishing a release and filing upstream issues are not part of it.

## Waves

| Wave | Tasks | Lane | Entry check | Exit check (lead, once, on `build-v1`) |
|---|---|---|---|---|
| 0 | 1 shared contracts | both | clean tree on `build-v1` | full exit check; e2e prints 19 `ok:` lines |
| 1 | 2 screens state, 3 installed version and version list, 4 install display, 5 reinstall and closing notes | 1 | wave 0 merged | full exit check; 19 e2e lines |
| 1 | 6 permanent copy, 7 release checksums | 2 | wave 0 merged | same run |
| 2 | 8 drawing the screens | 1 | wave 1 merged | full exit check; 19 e2e lines |
| 2 | 9 `self update` | 2 | wave 1 merged | same run |
| 3 | 10 session and `main` | both | wave 2 merged | full exit check without `blood-lint.json`; 19 e2e lines |
| 4 | 11 screens end to end, 12 `self` end to end, 13 README | both | wave 3 merged | full exit check; `ok:` lines from all four e2e scripts |
| 5 | 14 review sweep (Opus), 15 fix wave, 16 final exit check | both | wave 4 merged | full exit check, once more |

Tasks in one wave touch disjoint files and can run at the same time. Nothing in a wave uses a function, helper or script that another task of the same wave creates.

### Who owns each shared file

| File | Wave 0 | Wave 1 | Wave 2 | Wave 3 | Wave 4 |
|---|---|---|---|---|---|
| `src/plan.blood`, `errors.blood`, `project.blood`, `options.blood`, `ui_plain.blood` | 1 | | | | |
| `src/main.blood` | 1 | | | 10 | |
| `src/ui_tui.blood` | 1 | 4 | | 10 (deletions) | |
| `src/install.blood` | 1 | 5 | | | |
| `src/publish.blood` | | 5 | | | |
| `src/release.blood`, `fetch.blood` | | 3 | | | |
| `src/tool.blood` | 1 | 6 | | | |
| `src/self_update.blood` | 1 (stub) | | 9 | | |
| `blood-lint.json` | 1 creates | | | 10 deletes | |
| `tests/e2e/display.sh` | 1 | | | | 11 |
| `tests/e2e/run.sh`, `install.sh` | | | | | 12 |

### How the lead runs a wave

1. Per task: `git -C /home/novusedge/Projects/blood-installer worktree add .worktrees/s2-tNN -b s2-tNN build-v1`, with the task number as `NN`. Each task needs its own worktree, because a syntax error in any file of the package fails every `blood` command in that tree.
2. Dispatch a Sonnet implementer with the whole "Implementer brief" section, the "Shared contracts" section, the "Global Constraints" section and the one task.
3. At wave exit, cherry-pick each task's commit onto `build-v1`, run the exit check, then `git worktree remove .worktrees/s2-tNN` and `git branch -D s2-tNN`. Each worktree holds a `.blood/` store of about 110 MB.

`tools/blood.sh` limits building by itself: it takes one of two machine-wide slots and caps the command at 3 GB. A third implementer waits for a slot.

### Full exit check

```sh
cd /home/novusedge/Projects/blood-installer
timeout 540 tools/blood.sh check
timeout 540 tools/blood.sh lint > build/lint.txt 2>&1; echo "lint exit $?"; grep -c 'warning lint\[' build/lint.txt
timeout 590 tools/blood.sh test
timeout 590 tools/blood.sh build installer.main -o build/hemo
timeout 590 tests/upstream/run.sh build/hemo
timeout 590 tests/e2e/install.sh build/hemo
timeout 590 tests/e2e/cancel.sh build/hemo
timeout 590 tests/e2e/display.sh build/hemo
timeout 590 tests/e2e/self.sh build/hemo      # from wave 4 on, when Task 12 has created it
sh tests/shim_test.sh
BLOOD=tools/blood.sh BLOOD_MUSL_SYSROOT=/home/novusedge/Projects/blood-installer/spike/q7/sysroot tools/release-build.sh
```

| Command | Passing |
|---|---|
| `check` | `ok: check` |
| `lint` | `lint exit 0` and a count of `0`. Lines with `advice lint[` inside `tar.`, `terminal.` and `fuzzy.` come from the packages and are expected, as are those for the stubs of Task 1 until wave 2 is merged |
| `test` | `failed=0 skipped=0 refused=0`, and `passed` is at least 128 plus the tests added so far |
| `build` | `ok: built installer.main -> build/hemo` |
| upstream | last line `ok: 26 of 29 upstream cases` |
| e2e | exit 0 from each script and one `ok:` line per case. Run each script as its own call: `display.sh` alone can need up to 9 minutes after Task 11, so one bound over all of them can end a run in which every case passes. From wave 4 on, `install.sh` prints 10 lines, `cancel.sh` 4, `self.sh` 11, and `display.sh` the count in Task 11's report |
| shim | exit 0 |
| release build | exit 0 and an `ls` line for `build/dist/hemo-linux-x86_64.tar.gz` |

## Global Constraints

- Every Blood command goes through `tools/blood.sh` (3 GB memory cap, two build slots). Never run `blood` directly and never pass `--release` or `--dev`: the wrapper adds `--release` to `test`. Build with `tools/blood.sh build installer.main -o build/hemo`.
- `blood lint` exits 0 with no warning at every wave exit.
- The first spec's safety rules hold for every new screen and `self` command: input is validated where it enters, every wait observes a cancel, locks are taken as before, no half-installed tree is ever visible, and network text is sanitised before it reaches the terminal.
- No `Process.run`, no `run_status`, no blocking file lock, no parked `Channel.recv` or `Sink.send` in a task.
- No test reaches the network. A fake curl in the style of `src/fetch_tests.blood` answers instead.
- No sleeps in tests, no assertless tests, no catch arm that swallows an error.
- Nothing large in `/tmp`, which is RAM-backed. Scratch goes under `build/`.
- Commits: one per task, `git commit -s`, no `Co-Authored-By`, no AI attribution. Nobody pushes.
- Simplest code that is correct: no abstraction with one user, no speculative option, a comment only for a fact the code cannot show.
- Exact limits: screens need 20 rows and 48 columns; the result box needs 22 rows; the banner needs 54 columns; the panel is at most 70 columns.

## Owner rulings the plan follows

| Question | Ruling |
|---|---|
| Repository slug | `HEMO_REPO` stays `OWNER/hemo`. The release job refuses to publish while it does not match the real repository |
| Reinstall | a `reinstall` path in `install.blood` and `publish.blood`, as small as is correct, with every existing safety property |
| `-y` | edits the startup file even without a terminal, unless `--no-modify-path` is given |
| Plain `[Y/n]` question | stays only on terminals that get no screens |
| Custom root | an installed `hemo` defaults to its own root |
| CI pseudo-terminals | no detection; the README documents `-y` |
| Result box | kept, from 22 rows up; the spec is amended |
| 0.0.19 note | keyed to exactly `0.0.19`; see the release checklist |

## Spec clarifications

1. **Request channel.** The spec's second spike is answered: a `tui.run` key handler can hand a request to a forked task. The pattern and its limits are under "Request channel" in Shared contracts, and no task repeats the spike.
2. **macOS and `/dev/tty`.** This machine cannot run it. The plan assumes that reading keys from `/dev/tty` works there as on Linux. The check is the `pipe` case of Task 11, which `ci.yml` runs on `macos-15`. If it fails there, the shim passes `<&1` when stdout is a terminal, as the spec says.
3. **`blood-lint.json`.** A public function that has tests and no production caller is the lint warning `unwired_export`. `screens`, `ui_screens`, `installed` and the version list are in that state until Task 10 calls them. Task 1 adds `{"allow":["unwired_export"]}` for waves 0 to 2 and Task 10 deletes the file, so the rule judges the finished program.
4. **The resolved version** reaches the display as a new event, `Resolved { version }`. The result box needs it, and the panel uses it when the latest version was not known at Proceed.
5. **`Settled` message.** `.Quit` returns without drawing, so the job first sends `Settled { code }`, which draws the last frame, and 200 ms later `Finished { code }`.
6. **With `-y`** the panel stands above the steps as well. Its Version row reads `checking` until Resolve is done, and no separate latest-version lookup runs.
7. **Short version texts.** Below 64 columns the full Version text does not fit, and cutting `installed 0.0.19 → latest 0.0.20` would show `0.0.1`, another version. The row then uses the short form from Task 2.
8. **While a root is being checked** every key except Esc and Ctrl-C is ignored, not only Enter. Otherwise the accepted root could differ from the text on the screen.
9. **Own root equal to `$HOME/.blood`.** The own-root rule is skipped then, so messages keep the path as the user knows it when the home directory is behind a symlink.
10. **Listing error.** `FetchError` gains `ListUnavailable`. The screen shows only that the list could not be loaded.
11. **Existing tests that change.** Task 1: the three calls of `parse_command_line` in `options_tests.blood`, the `Terminal` literals in `ui_tui_tests.blood`, and all six cases of `display.sh` (`-y` or `--plain`; the pane is read with its scrollback). Task 4: the row limit and the frame helper in `ui_tui_tests.blood`. No upstream case, no case in `install.sh` or `cancel.sh`, and no other unit test changes. The 128 unit tests, the 26 upstream cases, `install.sh` and `cancel.sh` were run against the assembled engine code of Tasks 1, 5, 6 and 9 and passed.

## Review Focus

Each line is pinned by a test in the task named.

1. A path pasted into the root field, with a trailing newline or an escape sequence in it: the text lands in the field on one line and nothing is submitted. Tasks 2 and 11.
2. A terminal of 48 to 63 columns: no version number is ever cut into a different one. Task 8.
3. An offline machine: the summary works at once, Proceed reports curl's own error with exit 1, and nothing is left under the root. Task 11.
4. A root with a space in its name: the command in the result box can be pasted into a shell. Task 8.
5. `<root>/bin` that cannot be written: the install still succeeds with a warning. Task 6. A `hemo` binary deleted while `self update` runs: the update refuses instead of writing to a wrong place. Task 9 tests the refusal, and Task 12 a download that fails after the deletion.

---

# Implementer brief

Paste this section into every dispatch.

You are implementing one task in a small Blood program. You have not used Blood before.

**Read first:** `/home/novusedge/Projects/blood-upstream/skills/blood/SKILL.md`, then `references/traps.md` beside it. The upstream checkout is read-only, stays at tag v0.0.19, and holds the source of `std/` and `pkg/`. For an API question, run `tools/blood.sh show --docs <symbol>` or grep that checkout. Then read the spec sections your task names, and every file listed under "Files" and "Consumes". Both the spec and this plan are in your worktree under `docs/superpowers/`; when your task refers to a table in another task, read it there.

**About the code in this plan.** Code marked *compiled* passed `check` on 0.0.19 in a scratch copy of the whole program. Other fragments were written from signatures. When the compiler refuses a line, change its form and keep the signature, the behaviour and the test. Before using a `pkg/tui` call that is not in this plan or in `src/`, find it in `/home/novusedge/Projects/blood-upstream/pkg/tui`. Report a signature that cannot work instead of changing it, since another task relies on it.

**Commands.** Work only in your worktree, `/home/novusedge/Projects/blood-installer/.worktrees/s2-tNN`. The shell's directory resets between calls, so start each command with `cd <worktree> &&` or use absolute paths.

```sh
timeout 540 tools/blood.sh test src/<file>_tests.blood      # while iterating: only your tests
timeout 540 tools/blood.sh test src/<file>_tests.blood -k "text in the test name"
timeout 540 tools/blood.sh check
timeout 540 tools/blood.sh lint                              # once, before the commit
```

`tools/blood.sh` is the only way to run Blood. It may wait for a build slot; if a call times out while waiting, run it again. Never run two commands at once, and never pass `--release` or `--dev`. `blood test` exits 2 when no test matches. Do not run the full suite; the lead does that at wave exit.

**Waiting.** Run long commands in the foreground with a bound, as above. Never end your turn while a command is running. Stop anything you started before you report. Do not dispatch subagents.

**Files.** Read with the Read tool and change files with Edit or Write, never with `sed -i` or a heredoc. Scratch files go under `build/` in your worktree, never in `/tmp`.

**Compiler traps:**

- A bare `e =>` arm over a body that raises two error types is refused with a misleading `type_mismatch`. Give each foreign call its own small function that converts one error type. `try f()` as a value also needs `f` to raise one type.
- `["-o", out, url]` with `str` parameters is refused (`moved_read_param`). Use `.clone()` on each, or push one at a time.
- `match try f() {` and `if x == E.V { a: 1 } {` are syntax errors. Bind first, or add parentheses.
- A `-> str` function that returns a slice such as `path[a..b]` compiles, but its callers are refused with `view_escapes`. `.clone()` the slice.
- Moving one field out of a struct and then using the struct is refused (`use_after_move`). Copy a string field with `"${s.field}"` or `.clone()`.
- Closures cannot be stored in a variable or a field. Write the literal in the argument position.
- A linear value (`std.os.Fd`, `IoChild`, `Sink`, `Channel`, `SignalWatcher`) needs an explicit release on every path, usually from `defer`.
- `fork` cannot capture a `SignalWatcher`. A forked task reaches only shareable services, and `std.sys.Env` is not one: read the environment in `main` and pass it as data.
- No `+` on `str`; use interpolation. `"$name"` interpolates, so a literal dollar is `$$`.
- Write `pub` or `priv` on every item. A `priv` item can be used by the other files of this package.
- A name exists once per package, private helpers and test helpers included. Start private names with your file's word (`screens_`, `tool_`), in tests too.
- `std.bytes.Span` has the fields `off` and `len`.

**Lint rules that fail the build:** `silent_catch` (a catch-all arm that returns a plain value, such as `_ => false`), `empty_catch_swallow` (an arm that returns `""`), `sleep_in_test`, `assertless_test`. For the first two, name the error variant in the arm, or use a private helper that returns `Option<YourError>` through `e => .Some(e)` and assert with `is`.

**Style.** Match the files around yours. A comment states a fact the code cannot show. No banners, no narration. Names say what a value means to the caller. Return early.

**Tests** sit beside the file as `src/<file>_tests.blood` and start with `namespace installer`. Each title is a sentence about behaviour. Tests that need modes, symlinks or a child process use a real directory:

```blood
provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
    let dir = std.r#test.TempDir.with_prefix("tool")?
    defer std.r#test.TempDir.close_quiet(move dir)
    let t = dir.path().clone()
    ...
}
```

These test helpers exist already and can be called from your tests: `fetch_fake_curl(dir, body) -> Vec<str>`, `install_env(home, path)`, `install_fixture(t, version, body)`, `install_options(t, version, local)`, `install_leftovers(root)`, `publish_fill(dir, repo)`, `publish_names(dir)`, `tree_toolchain(dir)`, `options_of(args)`, `options_error(args)`.

**Finish.** Commit once in your worktree with `git commit -s` and the subject the task gives. No co-author or AI attribution lines. Do not push. Then write your findings to the task's report file under `/home/novusedge/Projects/blood-installer/spike/reports/`, before you reply: what you built, test output, every change of form from this plan, and a "Blood issues" heading with a minimal reproduction and exact output for each compiler or library fault you met. File nothing upstream. Reply in at most ten lines.

Every task has the same rhythm: write the tests, run them and see them fail (`unbound_name` for the function under test), implement, run them and see them pass, `check` and `lint`, commit, report. The steps below name what is particular to the task.

---

# Shared contracts

Task 1 creates these unless a later task is named. Every task uses them unchanged. All of this section is *compiled*, the request channel in the spike's own program.

`src/project.blood`, added:

```blood
/// The repository hemo's own releases come from. The release workflow refuses to publish while
/// this is not the repository it runs in.
pub const HEMO_REPO: str = "OWNER/hemo"

/// Its dev-profile standard library does not link, so `blood run` and `blood test` need --release.
pub const DEV_LINK_FAULT_VERSION: str = "0.0.19"
```

`src/plan.blood`, changed members:

```blood
pub enum Event {
    Started { step: Step }
    /// The version Resolve settled on.
    Resolved { version: str }
    // the other variants are unchanged
}

pub struct Options {
    // the existing fields are unchanged
    /// What `root` is when no `--root` is given.
    default_root: Option<str> = .None
    assume_yes: bool = false
    reinstall: bool = false
}

pub enum Command { Install { options: Options }, Help, InstallerVersion, SelfUpdate, SelfUninstall }

/// What the disk says about one root. The screens never read it themselves.
pub struct RootFacts {
    /// As install.sh prints it: normalised, not resolved.
    root: str
    installed: Option<str>
    startup: StartupEdit
    on_path: bool
}

pub struct InstallPlan {
    // the existing fields are unchanged
    reinstall: bool = false
}
```

`src/errors.blood`, added:

| Enum and variant | Text |
|---|---|
| `InputError.SelfNeedsCommand` | `self needs update or uninstall` |
| `FetchError.ListUnavailable { repo: str, detail: str }` | `could not list the releases of {repo}`, then `: {detail}` when not empty |
| `ToolError.NotInstalled { path: str }` | `this hemo runs from {path} and is not installed; run hemo to install it` |
| `ToolError.NotAFile { path: str }` | `{path} is no longer an installed hemo; it was left alone` |
| `ToolError.WrongVersion { expected: str }` | `the downloaded hemo does not run or is not version {expected}` |
| `ToolError.Io { detail: str }` | `{detail}` |
| `ToolError.Cancelled` | `cancelled` |

`Error` gains `Tool { cause: ToolError }`, and `is_cancelled` is true for `.Tool(.Cancelled)`.

`src/options.blood`:

```blood
/// `own_root` is the root the running hemo is installed in, when it is.
pub fn parse_command_line(args: [str], own_root: Option<str>) -> Command needs { std.sys.Env } fails { InputError }
```

`src/ui_tui.blood`:

```blood
@derive(Copy)
pub struct Terminal { stdin_tty: bool, stdout_tty: bool, rows: u16, cols: u16 }

pub enum Msg {
    Report { event: Event }
    Tick
    Signal { code: u8 }
    /// The install is over; the last frame is drawn from this, before `Finished` ends the display.
    Settled { code: u8 }
    Finished { code: u8 }
    /// `.None` when the lookup failed.
    Latest { version: Option<str> }
    Versions { found: Option<Vec<str>> }
    Inspected { number: u64, facts: RootFacts }
    Refused { number: u64, text: str }
}
```

`src/ui_tui.blood`, from Task 4:

```blood
pub const SCREEN_ROWS: u16 = 20
pub const SCREEN_COLS: u16 = 48
pub const BOXED_ROWS: u16 = 22
pub fn frame_rows(console: Terminal) -> u16
pub struct InstallResult { version: str, took_ms: u64, was_present: bool, added_path: bool }
pub fn Screen.result(s: Screen) -> Option<InstallResult>
pub fn draw_steps(s: Screen, mut v: tui.View<Msg>)      // nine rows
pub fn draw_detail(s: Screen, mut v: tui.View<Msg>)     // one row
```

`src/tool.blood`:

```blood
pub fn tool_root(path: str) -> Option<str> needs { std.sys.Fs }
pub fn running_tool() -> str needs { std.sys.Process, std.sys.Fs } fails { ToolError }
pub fn place_tool(root: str, env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ToolError }
pub fn remove_tool(path: str) -> str needs { std.sys.Fs } fails { ToolError }                       // answers the root
// from Task 6
pub fn tool_version(path: str, env: [str]) -> Option<str> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ToolError }
pub fn tool_make_runnable(path: str) needs { std.sys.Fs } fails { ToolError }
```

`src/self_update.blood`:

```blood
pub fn self_update(path: str, repo: str, env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error }
```

`src/install.blood`, one helper whose signature Task 1 changes so that `self_update` can use it:

```blood
pub fn install_matching_digest(fd: std.os.Fd, sums: str, name: str, version: str, host: Host) -> str needs { std.sys.Fs, std.tasks.Tasks } fails { Error }
```

`src/installed.blood`, `src/release.blood` and `src/fetch.blood`, from Task 3:

```blood
pub fn installed_version(root: str, repo: str) -> Option<str> needs { std.sys.Fs }
pub fn versions_from_api(body: [u8]) -> Option<Vec<str>>
pub fn release_versions(repo: str, env: [str]) -> Vec<str> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { FetchError }
```

`src/screens.blood`, from Task 2:

```blood
@derive(Eq, Show, Copy)
pub enum Place { Summary, Version, Root, SetDefault, AddPath, Installing }

pub enum Request {
    Inspect { number: u64, options: Options }
    Versions
    Install { options: Options }
}

@derive(Eq, Show, Copy)
pub enum Choice { Proceed, Exit, Customize, Cancel, Reinstall }

@derive(Eq, Show, Copy)
pub enum Mark { None, Current, Answered, Pending }

pub struct PanelRow {
    label: str
    value: str
    /// For a terminal too narrow for `value`.
    short: str
    mark: Mark
    is_changed: bool
}

pub struct Screens {
    pub place: Place
    /// The exit status when the screens end the program without an install.
    pub code: Option<u8>
    pub facts: RootFacts
    /// The home directory, empty when unknown.
    pub home: str
    /// The marked row of `screens_menu` or of `screens_version_choices`.
    pub selected: u64
    /// Whether keys go to `typed` on the version question.
    pub is_typing: bool
    pub typed: tui.TextInputState
    pub root: tui.TextInputState
    /// The answer being given on the two yes/no questions.
    pub is_yes: bool
    /// The line under a question: a refusal, or what is being waited for.
    pub note: str
    // private fields as the task needs them
}

pub fn Screens.new(options: Options, move facts: RootFacts, home: str) -> Screens
pub fn screens_start_install(mut s: Screens)
pub fn screens_event(mut s: Screens, ev: terminal.Event, rx: [u8]) -> tui.Action
pub fn screens_take_request(mut s: Screens) -> Option<Request>
pub fn screens_latest(mut s: Screens, move version: Option<str>)
pub fn screens_versions(mut s: Screens, move found: Option<Vec<str>>)
pub fn screens_inspected(mut s: Screens, number: u64, move facts: RootFacts)
pub fn screens_refused(mut s: Screens, number: u64, move text: str)
pub fn screens_options(s: Screens) -> Options
pub fn screens_rows(s: Screens) -> Vec<PanelRow>
pub fn screens_menu(s: Screens) -> Vec<Choice>
pub fn screens_choice_label(s: Screens, choice: Choice) -> str
pub fn screens_version_choices(s: Screens) -> Vec<str>
pub fn screens_home_form(path: str, home: str) -> str
```

`src/ui_screens.blood`, from Task 8:

```blood
/// The whole frame for every place. `tui.run` may call it several times for one frame.
pub fn draw_screens(mut s: Screens, install: Screen, mut v: tui.View<Msg>)
```

`src/session.blood`, from Task 10:

```blood
pub fn run_session(options: Options, env: HostEnv, console: Terminal) -> u8 fails { std.sys.IoError }   // full `needs` row in Task 10
```

### Request channel

A spike built and drove this on 0.0.19 (`/home/novusedge/Projects/blood-installer/spike/reports/spike-request-channel.md`, source beside it). The sink is a local beside `scope`, the handler sends on it, and a forked task polls the channel and answers through the TUI's inbox:

```blood
    let requests = std.sync.Channel.new<Request>(1)
    let request_sink = requests.sink()
    scope {
        let worker = fork { serve(requests, inbox, waker) }
        status = tui.run(mut rt, mut state, config, wake, inbox, draw, update, { (mut s, ev, _rx) -> tui.Action => on_key(mut s, ev, request_sink) })
        std.tasks.Task.cancel(move worker)
    }
    std.sync.Sink.release(move request_sink)
```

```blood
/// Polls, because a task parked in `recv` cannot be cancelled.
priv fn serve(requests: std.sync.Channel<Request>, inbox: std.sync.Channel<Msg>, waker: terminal.Waker) needs { std.tasks.Tasks, terminal.TermWakeSys } {
    let sink = inbox.sink()
    while pause(20) {
        if requests.try_recv() is .Ok(.Fetch { number }) {
            if !pause(500) { break }
            let _ = sink.try_send(.Result { number })
            let _ = waker.wake()
        }
    }
    std.sync.Sink.release(move sink)
}
```

`serve`, `on_key`, `pause` and `.Fetch` are the spike's names. Task 10 has the program's version of each: `session_job` and `session_list_versions` serve, `session_event` and `session_forward` handle a key, and `main_pause` waits.

- The closure is a literal at the `tui.run` call. It cannot be bound with `let`, stored or returned. With parenthesised parameters it needs an explicit return type; `{ mut s, ev, rx => ... }` needs none.
- Only `on_event` is proven to capture a sink. `draw` and `update` were not tried, so they are plain named functions here and never need one.
- `screens.blood` never sees a sink. It leaves a request in its state, and `session_forward`, a named function that takes the sinks as parameters, sends it from the closure in `session.blood`.
- A task polls with `try_recv` and a cancellable pause. It does not park in `recv`.
- `Task.cancel` only sets a flag, and `scope` waits for the task. Every network call in a task therefore goes through `run_child`, which observes the cancel and kills curl. Otherwise `q` would hang until curl returned. The `quit-hang` cases of Task 11 test this.

---

# Wave 0

### Task 1: Shared contracts

**Files:**
- Modify: `src/project.blood`, `src/plan.blood`, `src/errors.blood`, `src/options.blood`, `src/ui_plain.blood`, `src/ui_tui.blood`, `src/install.blood`, `src/main.blood`
- Create: `src/tool.blood`, `src/self_update.blood` (stub), `blood-lint.json`
- Test: `src/options_tests.blood`, `src/errors_tests.blood`, `src/tool_tests.blood` (new), `src/ui_tui_tests.blood`, `tests/e2e/display.sh`

**Interfaces:**
- Consumes: the code on `build-v1`.
- Produces: everything under "Shared contracts" that names no later task.

Spec sections: "What the options become", "The permanent `hemo`", "`hemo self`", "Build order". Report file: `s2-t01-contracts.md`. The behaviour visible to a user after this task is `-y`, the `self` parsing and the own-root default; the rest is structure.

- [ ] **Step 1: Write the failing tests.** In `options_tests.blood`, pass `.None` as the second argument in the three existing calls of `parse_command_line`, then add:

```blood
test "self is a command only as the first argument" {
    provide { std.sys.Env.Empty } {
        assert parse_command_line(["self", "update"], .None)? is .SelfUpdate
        assert parse_command_line(["self", "uninstall"], .None)? is .SelfUninstall
        assert parse_command_line(["self", "--help"], .None)? is .Help
        assert parse_command_line(["self", "update", "-h"], .None)? is .Help
        assert options_error(["self"]) is .Some(.SelfNeedsCommand)
        assert options_error(["self", "remove"]) is .Some(.SelfNeedsCommand)
        assert options_error(["self", "update", "now"]) is .Some(.UnknownOption { option }) && option == "now"
        assert options_error(["--plain", "self"]) is .Some(.UnknownOption { option }) && option == "self"
    }
}

test "yes edits the startup file unless that was refused" {
    provide { std.sys.Env.Empty } {
        for flag in ["-y", "--yes"] {
            let o = options_of([flag.clone()])?
            assert o.assume_yes && o.path_choice == PathChoice.Edit
        }
        assert options_of(["-y", "--no-modify-path"])?.path_choice == PathChoice.Leave
        assert options_of(["--no-modify-path", "-y"])?.path_choice == PathChoice.Leave
        assert !options_of([])?.assume_yes
    }
}

priv fn options_roots(args: [str], own: str) -> (str, str) needs { std.sys.Env } fails { InputError } {
    match parse_command_line(args, .Some(own.clone()))? {
        .Install { options } => (options.root ?? "none", options.default_root ?? "none"),
        _ => fail .UnknownOption { option: "not an install" },
    }
}

test "an installed hemo starts from its own root, after --root and BLOOD_HOME" {
    provide { std.sys.Env.Empty } {
        assert options_roots([], "/opt/blood")? == ("/opt/blood", "/opt/blood")
        assert options_roots(["--root", "/r"], "/opt/blood")? == ("/r", "/opt/blood")
        assert options_roots(["--root", ""], "/opt/blood")? == ("none", "/opt/blood")
    }
    let map = options_env([("BLOOD_HOME", "/env")])?
    provide { std.sys.Env.Fixed(move map) } {
        assert options_roots([], "/opt/blood")? == ("/env", "/env")
    }
}
```

  In `src/tool_tests.blood`:

```blood
namespace installer

test "an installed copy names its root, and any other path names none" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("tool")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/x/bin")?
        std.sys.write_text("$t/x/bin/hemo", "x")?
        assert tool_root("$t/x/bin/hemo") is .None
        std.sys.Fs.make_dir_all("$t/x/toolchains")?
        assert tool_root("$t/x/bin/hemo") is .Some(root) && root == "$t/x"
        std.sys.write_text("$t/x/bin/other", "x")?
        assert tool_root("$t/x/bin/other") is .None
        assert tool_root("$t/x/bin/hemo (deleted)") is .None
        std.sys.Fs.make_dir_all("$t/y/toolchains")?
        std.sys.Fs.make_dir_all("$t/y/bin")?
        std.sys.Fs.symlink("$t/x/bin/hemo", "$t/y/bin/hemo")?
        assert tool_root("$t/y/bin/hemo") is .None
    }
}

test "a toolchains link does not make a root" {
    provide { std.sys.Host } {
        let dir = std.r#test.TempDir.with_prefix("tool")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        std.sys.Fs.make_dir_all("$t/x/bin")?
        std.sys.Fs.make_dir_all("$t/real")?
        std.sys.write_text("$t/x/bin/hemo", "x")?
        std.sys.Fs.symlink("$t/real", "$t/x/toolchains")?
        assert tool_root("$t/x/bin/hemo") is .None
    }
}
```

  In `errors_tests.blood`, add one test that checks the text of every new variant from the table above, and that `exit_code(.Tool { cause: .Cancelled })` is 130 and `exit_code(.Tool { cause: .NotInstalled { path: "/x" } })` is 1.

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/options_tests.blood`. Expected: `argument_arity_mismatch` and unknown variants.

- [ ] **Step 3: Contracts.** Write the members and texts from "Shared contracts" into `project`, `plan`, `errors` and `ui_tui`. Add the arms the compiler asks for: `.Resolved { .. } => ()` in `PlainReporter` and in `tui_apply`, and in `update` `.Settled { .. } | .Latest { .. } | .Versions { .. } | .Inspected { .. } | .Refused { .. } => ()`. In `ui_tui_tests.blood` add `cols: 80` to each `Terminal` literal.

- [ ] **Step 4: `options.blood`** (*compiled*). Add the parameter, and at the top of the function:

```blood
    if !args.is_empty() && args[0] == "self" { return options_self(args)? }
    let default_root = std.sys.Env.var_non_empty("BLOOD_HOME")
    if default_root is .None { default_root = own_root.clone() }
```

  The `Options` literal takes `root: default_root.clone(), default_root,`. The option loop gains `else if arg == "-y" || arg == "--yes" { options.assume_yes = true }`. After the loop:

```blood
    if options.assume_yes && options.path_choice == .Ask { options.path_choice = .Edit }
```

```blood
/// `self` commands take no options besides help.
priv fn options_self(args: [str]) -> Command fails { InputError } {
    if args.len() < 2 { fail .SelfNeedsCommand }
    let name = args[1].clone()
    if name == "-h" || name == "--help" { return .Help }
    if name != "update" && name != "uninstall" { fail .SelfNeedsCommand }
    if args.len() > 2 {
        if args[2] == "-h" || args[2] == "--help" { return .Help }
        fail .UnknownOption { option: args[2].clone() }
    }
    if name == "update" { return .SelfUpdate }
    .SelfUninstall
}
```

  `USAGE` gains the spec's two `hemo self` lines under `usage: hemo [options]` and the `-y, --yes` line before `--plain`, verbatim from the spec's "`hemo self`" section. The `--root` line's default becomes `(default: BLOOD_HOME, the root this hemo is installed in, or $$HOME/.blood; note: ...)`.

- [ ] **Step 5: `tool.blood`** (*compiled*). `place_tool` and `remove_tool` are stubs that Task 6 replaces.

```blood
namespace installer

const TOOL_TAIL: str = "/bin/hemo"

/// `<X>` when `path` is an installed copy: the regular file `<X>/bin/hemo` beside a real
/// directory `<X>/toolchains`.
pub fn tool_root(path: str) -> Option<str> needs { std.sys.Fs } {
    if !path.ends_with(TOOL_TAIL) { return .None }
    let root = path[0..path.len() - TOOL_TAIL.len()].clone()
    if root.is_empty() || !tool_is(path, .File) || !tool_is("$root/toolchains", .Dir) { return .None }
    .Some(root)
}

/// The running binary. macOS reports the path it was started by, which can be a symlink.
pub fn running_tool() -> str needs { std.sys.Process, std.sys.Fs } fails { ToolError } {
    try {
        std.sys.Fs.resolve(std.sys.Process.self_path()?)?
    } catch {
        e => fail .Io { detail: "cannot find the running hemo: ${io_text(e)}" },
    }
}

/// Does nothing yet.
pub fn place_tool(_root: str, _env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ToolError } {}

pub fn remove_tool(_path: str) -> str needs { std.sys.Fs } fails { ToolError } {
    fail .Io { detail: "hemo self uninstall is not in this build" }
}

priv fn tool_is(path: str, kind: std.sys.FileKind) -> bool needs { std.sys.Fs } {
    try { std.sys.Fs.stat(path)?.kind == kind } catch { std.sys.IoError { .. } => false }
}
```

  `self_update.blood` holds the contract's signature with the body `fail .Io { detail: "hemo self update is not in this build" }`. `lint` prints `unused_needs` and `unused_fails` advice for the stubs, which is expected and does not fail it.

- [ ] **Step 6: `install.blood`** (*compiled*). In `install_steps`, call `install_tool(plan)?` right after `install_path(plan, mut step)?`, inside the `if plan.set_default` branch, and add:

```blood
/// Blood is installed by now, so only a cancel stops the job here.
priv fn install_tool(plan: InstallPlan) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    try { place_tool(plan.root, plan.env.entries)? } catch {
        ToolError.Cancelled => fail .Cancelled,
        e => Reporter.emit(.Warned { message: "could not install hemo itself: ${message(.Tool { cause: e })}" }),
    }
}
```

  Change `install_matching_digest` to the contract's signature: `name` becomes a parameter, the line that computed it goes away, and `install_verify` passes `archive_name(version, plan.host)`.

- [ ] **Step 7: `main.blood`.** The `Terminal` literal gains `cols`. `main` calls `parse_command_line(std.os.args(), main_own_root())` and dispatches the two commands:

```blood
/// The root an installed hemo belongs to. `.None` when that is `$$HOME/.blood`, the default anyway:
/// messages then keep the spelling the user knows, not the resolved one.
priv fn main_own_root() -> Option<str> needs { std.sys.Process, std.sys.Fs, std.sys.Env } {
    let path = try { running_tool()? } catch { ToolError.Io { .. } | ToolError.NotInstalled { .. } | ToolError.NotAFile { .. } | ToolError.WrongVersion { .. } | ToolError.Cancelled => return .None }
    let .Some(root) = tool_root(path) else { return .None }
    let home = std.sys.Env.var_non_empty("HOME") ?? ""
    let usual = (try physical_root("$home/.blood")).ok() ?? ""
    if root == usual { return .None }
    .Some(root)
}

/// Runs without a signal watcher until `session.blood` lands.
priv fn main_self_update() -> u8 needs { std.sys.Process, std.sys.Fs, std.sys.Stdio, std.sys.Env, std.tasks.Tasks } {
    let path = try { running_tool()? } catch { e => return main_fail(.Tool { cause: e }) }
    let repo = std.sys.Env.var_non_empty("HEMO_REPO") ?? HEMO_REPO.clone()
    try {
        provide { PlainReporter } { self_update(path, repo, host_env().entries)? }
        0
    } catch {
        e => main_fail(e),
    }
}

priv fn main_self_uninstall() -> u8 needs { std.sys.Process, std.sys.Fs, std.sys.Stdio } {
    try {
        let path = running_tool()?
        let root = remove_tool(path)?
        say("Removed $path.")
        say("Blood is still installed in $root. The README says how to remove it.")
        say("Startup files were not changed. A PATH line added by hemo is under \"# hemo: $root/bin\".")
        0
    } catch {
        e => main_fail(.Tool { cause: e }),
    }
}
```

- [ ] **Step 8: `blood-lint.json`** at the repository root: `{"allow":["unwired_export"]}`.

- [ ] **Step 9: `tests/e2e/display.sh`.** Add `-y` before `--no-modify-path` in the `full`, `mono` and `ctrlc` cases. Add `--plain` to the arguments of `enter`, `y` and `no`. Read the pane with its scrollback, because the closing notices push a taller frame off a 24-row pane:

```bash
# -J joins wrapped lines: the paths here are longer than the pane is wide. -S - adds the scrollback.
pane() { tm capture-pane -p -J -S -; }
```

- [ ] **Step 10: Prove it.**

```sh
timeout 540 tools/blood.sh test src/options_tests.blood
timeout 540 tools/blood.sh test src/tool_tests.blood
timeout 540 tools/blood.sh test src/errors_tests.blood
timeout 540 tools/blood.sh test src/ui_tui_tests.blood
timeout 540 tools/blood.sh check && timeout 540 tools/blood.sh lint
timeout 590 tools/blood.sh build installer.main -o build/hemo && timeout 300 tests/e2e/display.sh build/hemo
build/hemo self; build/hemo --help
```

  Expected: each test run ends in `failed=0`; six `ok:` lines from `display.sh`; `hemo: self needs update or uninstall`; the usage text with the new lines.

- [ ] **Step 11: Commit.** `git commit -s -m "Add options, errors and stubs for screens and self commands"`

---

# Wave 1

### Task 2: Screens state

**Files:** Create `src/screens.blood`. Test `src/screens_tests.blood`.

**Interfaces:**
- Consumes: `Options`, `RootFacts`, `StartupEdit`, `PathChoice` (`plan.blood`); `check_version`, `is_newer`, `trim_root_tail`, `message`; `tui_is_ctrl_c` is not needed, because the session handles Ctrl-C before it calls `screens_event`.
- Produces: the `screens.blood` contract.

Spec sections: "Screens" (all of it), "Update awareness", "Signals and background work" (numbered requests). The file has no `needs` anywhere. Report file: `s2-t02-screens.md`. For the feel of the flow, read `on_event`, `on_summary_key` and `next_screen` in `/home/novusedge/Projects/blood-installer/.worktrees/demo/src/demo.blood`; do not copy its structure.

**Rules, beyond the spec's tables:**

- *Start.* `place` is `.Summary`. The yes/no answers start from `options.set_default` and `options.path_choice != .Leave`. The default root is `trim_root_tail(options.default_root ?? "$home/.blood")`.
- *Summary keys.* Up and Down stop at the ends. Enter picks the marked row and a digit picks its row when that row exists. `q` or Esc cancels.
- *Cancel* sets `code` to 130 and answers `.Quit`. *Exit* sets it to 0 and answers `.Quit`. *Proceed* and *Reinstall* set `place` to `.Installing` and request `.Install { options: screens_options(s) }`; Reinstall first turns the reinstall flag on.
- *Version question.* The choices are `latest`, the known versions, then `Type a version`. On entry the marked row is the current answer; an answer that is not in the list marks the last row and fills `typed`. Entering requests `.Versions` when the list is unasked or failed. When the list arrives, a mark on the last row stays on the last row. Enter on the last row sets `is_typing`; Enter then passes the text to `check_version`, and a refusal puts `message(.Release { cause })` in `note`. Esc while typing goes back to the list. `note` reads `loading the list...` while it is fetched and `could not load the list of versions; type one instead` when that failed.
- *Root question.* The field starts with `screens_home_form(facts.root, home)`. On Enter: empty text gives `root: .None`; `~` alone or `~/rest` gets `home` in front; another leading `~` sets `note` to `only ~/ is understood here`; `~` with an empty `home` sets it to the text of `RootError.HomeUnset`. An accepted text requests `.Inspect` with the next number and sets `note` to `checking...`. Until the answer comes, every key but Esc is ignored. `screens_inspected` with the awaited number stores the facts, resets the field and moves on. `screens_refused` with that number puts its text in `note`. Any other number changes nothing.
- *Yes/no questions.* Left, Right and Space switch `is_yes`; Enter stores it.
- *Next and back.* The order is Version, Root, SetDefault, AddPath. Version is skipped when `options.local` is set. AddPath is skipped when Make default is no, when `facts.on_path`, or when `facts.startup` is `.PrintOnly`. After the last question the place is `.Summary`, `selected` is 0 and Customize counts as completed. Esc on the first question returns to the summary without that. Esc clears `note`, the awaited number and the unconfirmed edit.
- *Letters.* `q` cancels everywhere except on the root question and while typing a version. Key releases are ignored, and so are digits and letters with Ctrl or Alt held.
- *Paste.* On the root question and while typing a version, the text goes to `TextInputState.paste`, which keeps one line and drops control bytes. It never submits. A paste during a root check is ignored.
- *Installing.* Every event answers `.None`.
- *`screens_options`* (*compiled* in this form):

```blood
    Options {
        version: screens_exact_version(s),
        root: .Some(s.facts.root.clone()),
        set_default: s.set_default,
        path_choice: if s.wants_path { .Edit } else { .Leave },
        reinstall: s.wants_reinstall,
        ..s.options.clone()
    }
```

  `screens_exact_version` is the latest version when the option is `latest` and that version is known, otherwise the option.

**Version row.** `X` is the installed version, `Y` the latest, `V` an exact choice. ` from <repo>` is appended to both forms when the repository is not `DEFAULT_REPO`.

| Option | Installed | Latest | `value` | `short` |
|---|---|---|---|---|
| `latest` | none | waiting | `latest (checking...)` | same |
| `latest` | none | Y | `Y (latest)` | same |
| `latest` | none | failed | `latest (could not check)` | same |
| `latest` | X | waiting | `installed X, checking for updates` | `X, checking...` |
| `latest` | X | newer Y | `installed X → latest Y` | `X → Y` |
| `latest` | X | failed | `installed X, latest unknown` | `X, latest unknown` |
| `latest` | X | equal | `installed X, the latest version` | `X (latest)` |
| `latest` | X | older Y | `installed X, newer than latest Y` | `X, newer than Y` |
| V | none or V | any | `V` | same |
| V | X | any | `installed X → V` | `X → V` |

**Other rows.** `short` equals `value`. Location: `screens_home_form(facts.root, home)`. Make default: `yes` or `no`. Add to PATH: `no` when Make default is no or the answer is no; `already on PATH` when `facts.on_path`; `by hand` for `.PrintOnly`; otherwise `yes (<file>)` with the file in home form. Marks are `.None` on the summary and while installing.

**`is_changed`,** the `*` of the panel:

| Row | True when |
|---|---|
| Version | the version option is not `latest` |
| Location | `facts.root` differs from the default root of *Start* |
| Make default | the answer is no |
| Add to PATH | the user's own answer is no and the question applies, which means that none of the conditions that skip AddPath under *Next and back* holds |

- [ ] **Step 1: Write the failing tests.** Helpers:

```blood
namespace installer

priv fn screens_facts(installed: str = "", on_path: bool = false) -> RootFacts {
    RootFacts {
        root: "/home/u/.blood",
        installed: if installed.is_empty() { .None } else { .Some(installed.clone()) },
        startup: .Append { file: "/home/u/.zshrc", line: "x" },
        on_path,
    }
}

priv fn screens_base() -> Options {
    Options { version: "latest", repo: "anomalyco/blood", root: .None, local: .None, set_default: true, plain: false, path_choice: .Ask, skip_checks: false }
}

priv fn screens_at(installed: str = "") -> Screens { Screens.new(screens_base(), screens_facts(installed), "/home/u") }

priv fn screens_press(mut s: Screens, code: u32) -> tui.Action {
    screens_event(mut s, terminal.Event.Key { code, mods: 0, kind: terminal.KEY_PRESS }, [])
}

priv fn screens_type(mut s: Screens, text: str) {
    for i in 0..text.len() { let _ = screens_press(mut s, text.byte(i).to_u32()) }
}

priv fn screens_labels(s: Screens) -> Vec<str> { [screens_choice_label(s, c) for c in screens_menu(s)] }
```

  Tests, by title, each with the assertions named:

| Title | Asserts |
|---|---|
| `Enter on the summary asks for the install with everything on` | request is `.Install`; its options have `root` `/home/u/.blood`, `set_default`, `path_choice == .Edit`, no `reinstall`; `place == .Installing` |
| `q, Esc and the third choice cancel with 130` | three fresh states, each `.Quit` and `code == .Some(130)` |
| `the first choice follows what is installed and what is latest` | labels[0] for: nothing known `Proceed with standard installation`; installed 0.0.19 and latest 0.0.20 `Update to 0.0.20`; equal `Nothing to do, exit`; installed newer `Nothing to do, exit`; `--no-default` `Proceed with installation` |
| `a current version adds a fourth choice and moves none of the others` | labels before and after `screens_latest`; `Reinstall 0.0.20` for equal, `Install 0.0.20` for installed 0.0.21; keys 2 and 3 still mean Customize and Cancel |
| `the mark stays where it is when the latest version arrives` | Down, then `screens_latest`; `selected == 1` |
| `Nothing to do exits with 0, and Reinstall sets the flag` | codes and `reinstall` in the request |
| `every version text has its short form` | the table above, row by row, `value` and `short` |
| `a repository that is not the default is named` | `from o/r` at the end of the Version row |
| `Customize asks four questions and comes back with Proceed` | places in order with Enter on each and `screens_inspected` for the root; `screens_labels(s)[0] == "Proceed with installation"`; `selected == 0` |
| `question marks follow the place` | on the root question the marks are Answered, Current, Pending, Pending |
| `Esc goes back one question and drops only the edit in hand` | change the version, go to the root, type, Esc twice; the version stays, the root text is back |
| `an archive has no version question` | Customize opens the root question, and Esc there returns to the summary |
| `the PATH question is skipped when it has no effect` | Make default no; `on_path`; `.PrintOnly`; three cases, each back on the summary |
| `preset options show as answers` | version 0.0.18, `set_default` false, `.Leave`, nothing installed: Version `0.0.18` changed, Location `~/.blood` not changed, Make default `no` changed, Add to PATH `no` not changed, because the question does not apply. A second state with `.Leave` and `facts.root` `/opt/b`, the rest as in `screens_base`: Version `latest (checking...)` not changed, Location `/opt/b` changed, Make default `yes` not changed, Add to PATH `no` changed |
| `the list arrives while Type a version is marked` | the mark stays on the last row; choices are `latest`, the versions, `Type a version` |
| `a typed version is checked` | `1.2` leaves a note and stays; `v0.0.18` moves on and the options say `0.0.18` |
| `the list is asked for again after a failure` | `.Versions` on the first visit, none on the second while waiting, again after `.None` |
| `a tilde means the home directory only before a slash` | `~`, `~/b`, empty, `~bob`; the `Inspect` options' root and the note |
| `only the awaited answer counts` | an answer after Esc and one with an old number leave place and facts alone |
| `a refused root stays on the question with the reason` | `note` holds the text and a second Enter sends the next number |
| `keys during a check do nothing but Esc` | text and request unchanged after letters and Enter |
| `q is a letter in a text field` | the root text gets `q`, no quit |
| `a pasted path lands on one line and submits nothing` | `rx` holds `/opt/a b\n` and then `/x\u{1b}[31my`; no request; no newline or escape byte in `s.root.text()` |
| `keys during the install do nothing` | Enter, `q` and Esc answer `.None` |

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/screens_tests.blood`
- [ ] **Step 3: Implement.** One function per place for its keys (`screens_on_summary`, `screens_on_version`, `screens_on_root`, `screens_on_yes_no`), one `screens_advance` and one `screens_back`. Paste reads its text as `std.text.from_utf8_lossy(rx[span.off..span.off + span.len])`; a text field gets keys through `handle_key(tui.KeyEvent { code, mods, kind })`, whose `.Submit` and `.Cancel` are Enter and Esc.
- [ ] **Step 4: Run them and see them pass,** then `check` and `lint`.
- [ ] **Step 5: Commit.** `git commit -s -m "Add the state of the summary and customize screens"`

### Task 3: Installed version and version list

**Files:** Create `src/installed.blood`, `src/installed_tests.blood`. Modify `src/release.blood` (append), `src/fetch.blood` (one function before `download_asset`). Test `src/release_tests.blood`, `src/fetch_tests.blood`.

**Interfaces:**
- Consumes: `is_semver`, `check_version`, `is_complete_toolchain`, `is_from_repo`, `fetch_curl`, `FetchError.ListUnavailable`.
- Produces: `installed_version`, `versions_from_api`, `release_versions`.

Spec section: "Update awareness". Report file: `s2-t03-versions.md`.

- [ ] **Step 1: Write the failing tests.** `installed_tests.blood` builds a root with `publish_fill("$t/toolchains/v0.0.19", "o/r")` and a `default` link. Titles: `the default link of a complete toolchain names the installed version`; `a link that is not exactly toolchains/vX.Y.Z counts as nothing` (an absolute target, `toolchains/v0.0.19/`, `toolchains/0.0.19`, `toolchains/v../x`, a plain directory named `default`, no link); `an incomplete toolchain and one from another repository count as nothing`.

  In `release_tests.blood`:

```blood
test "the release list keeps plain releases in order" {
    let body = "[{\"tag_name\":\"v0.0.20\",\"prerelease\":false,\"draft\":false,\"assets\":[{\"tag_name\":\"x\"}]},{\"tag_name\":\"v0.0.21-rc1\",\"prerelease\":false},{\"tag_name\":\"0.0.19\"},{\"tag_name\":\"v0.0.18\",\"prerelease\":true},{\"tag_name\":\"\\u001b[31m\"}]"
    assert versions_from_api(std.bytes.of_str(body)) is .Some(v) && v == ["0.0.20", "0.0.19"]
}

test "a reply that is not a release list is no list" {
    assert versions_from_api(std.bytes.of_str("{\"message\":\"rate limited\"}")) is .None
    assert versions_from_api(std.bytes.of_str("[{\"tag_name\":")) is .None
    assert versions_from_api(std.bytes.of_str("[]")) is .Some(v) && v.is_empty()
}
```

  In `fetch_tests.blood`, with `fetch_fake_curl`: `the version list is fetched with the hardened flags` compares the whole log line, `-q --proto =https --tlsv1.2 --max-redirs 5 -fsSL --connect-timeout 30 --max-time 60 -- https://api.github.com/repos/o/r/releases?per_page=20 `; `a list that cannot be fetched or read says so` asserts `.ListUnavailable` with curl's stderr as `detail` for exit 22, and with an empty `detail` for the body `{}`.

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement** (*compiled*).

```blood
namespace installer

/// The version `<root>/default` selects, when it is a complete toolchain from `repo`. Only the
/// link text hemo, install.sh and `blood toolchain default` write counts.
pub fn installed_version(root: str, repo: str) -> Option<str> needs { std.sys.Fs } {
    let target = try { std.sys.Fs.read_link("$root/default")? } catch { std.sys.IoError { .. } => return .None }
    if !target.starts_with("toolchains/v") { return .None }
    let version = target[12..].clone()
    let dir = "$root/toolchains/v$version"
    if !is_semver(version) || !is_complete_toolchain(dir) || !is_from_repo(dir, repo) { return .None }
    .Some(version)
}
```

  Appended to `release.blood`:

```blood
/// The release versions in a releases-list reply, in its order. Pre-releases and tags that are
/// not `vX.Y.Z` or `X.Y.Z` are left out; `.None` when the body is not such a list.
pub fn versions_from_api(body: [u8]) -> Option<Vec<str>> {
    let versions: Vec<str> = []
    try {
        let list = std.json.Cursor.new(body)
        while list.next_elem()? is .Some(release) {
            if release.bool_or("prerelease", false)? || release.bool_or("draft", false)? { continue }
            let tag = release.opt_str("tag_name")? ?? ""
            if release_version_of(tag) is .Some(version) { versions.push(version) }
        }
        .Some(versions)
    } catch {
        std.json.Bad { .. } => .None,
    }
}

priv fn release_version_of(tag: str) -> Option<str> {
    try { .Some(check_version(tag)?) } catch { ReleaseError.BadVersion { .. } | ReleaseError.BadRepo { .. } | ReleaseError.UnsupportedHost { .. } => .None }
}
```

  In `fetch.blood`:

```blood
/// The newest release versions, for the version question.
pub fn release_versions(repo: str, env: [str]) -> Vec<str> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { FetchError } {
    let api = "https://api.github.com/repos/$repo/releases?per_page=20"
    let reply = fetch_curl(["-fsSL", "--connect-timeout", "30", "--max-time", "60"], api, env, .None)?
    if exit_number(reply.status) == 0 {
        if versions_from_api(std.bytes.of_str(reply.stdout)) is .Some(versions) { return versions }
    }
    fail .ListUnavailable { repo: repo.clone(), detail: reply.stderr.trim().clone() }
}
```

- [ ] **Step 4: Run the three test files and see them pass,** then `check` and `lint`.
- [ ] **Step 5: Commit.** `git commit -s -m "Read the installed version and the list of releases"`

### Task 4: Install display

**Files:** Modify `src/ui_tui.blood`. Test `src/ui_tui_tests.blood`.

**Interfaces:**
- Consumes: `Terminal.cols`, `Msg.Settled`, `Event.Resolved` from Task 1.
- Produces: the Task 4 part of the `ui_tui.blood` contract.

`main.blood` still uses `FRAME_ROWS` and `draw` until Task 10, so both stay. Report file: `s2-t04-display.md`.

- [ ] **Step 1: Change and add tests.** In the capability test, the refused height is 19 instead of 9, and two lines are new: 47 columns is refused, 48 columns with 20 rows is accepted. `tui_frame` draws into a 10-row `TestApp` through the new functions:

```blood
    let app = tui.TestApp.new<Msg>(80, 10)
    app.draw({ mut v => v.col(tui.Box { width: .Fill }) { v =>
        draw_steps(s, mut v)
        draw_detail(s, mut v)
    } })
```

  New tests:

```blood
test "the frame grows by the result box where there is room" {
    assert frame_rows(Terminal { stdin_tty: true, stdout_tty: true, rows: 21, cols: 80 }) == 20
    assert frame_rows(Terminal { stdin_tty: true, stdout_tty: true, rows: 22, cols: 80 }) == 22
    assert frame_rows(Terminal { stdin_tty: true, stdout_tty: true, rows: 60, cols: 80 }) == 22
}

priv fn tui_settled(move events: Vec<Event>, code: u8) -> Option<InstallResult> {
    let s = Screen.new()
    for e in move events { let _ = update(mut s, .Report { event: e }) }
    assert update(mut s, .Settled { code }) is .Redraw
    s.result()
}

test "a settled install knows its version and what it changed" {
    let fresh = tui_settled([.Started { step: .Resolve }, .Resolved { version: "0.0.20" }, .Done { step: .Publish }, .Done { step: .Path }], 0)
    assert fresh is .Some(r) && r.version == "0.0.20" && !r.was_present && r.added_path
    let repeat = tui_settled([.Started { step: .Resolve }, .Resolved { version: "0.0.20" }, .Skipped { step: .Publish, reason: "already installed" }, .Skipped { step: .Path, reason: "already on PATH" }], 0)
    assert repeat is .Some(r) && r.was_present && !r.added_path
}

test "a startup file that could not be edited does not count as added" {
    let r = tui_settled([.Started { step: .Resolve }, .Resolved { version: "0.0.20" }, .Warned { message: "could not edit" }, .Done { step: .Path }], 0)
    assert r is .Some(done) && !done.added_path
}

test "a failed or cancelled install has no result" {
    assert tui_settled([.Started { step: .Resolve }], 1) is .None
    assert tui_settled([.Started { step: .Resolve }], 130) is .None
}
```

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/ui_tui_tests.blood`
- [ ] **Step 3: Implement** (*compiled*).

```blood
/// The tallest question needs this many rows, and the version label this many columns.
pub const SCREEN_ROWS: u16 = 20
pub const SCREEN_COLS: u16 = 48

/// Header, panel, nine steps and the result box.
pub const BOXED_ROWS: u16 = 22

/// A terminal too short for the result box keeps the smaller frame.
pub fn frame_rows(console: Terminal) -> u16 { if console.rows >= BOXED_ROWS { BOXED_ROWS } else { SCREEN_ROWS } }

/// What the finished frame says about a successful install.
pub struct InstallResult { version: str, took_ms: u64, was_present: bool, added_path: bool }

priv fn tui_result(s: Screen) -> InstallResult {
    InstallResult {
        version: s.version.clone(),
        took_ms: (std.perf.now_ns() - s.started_ns) / 1_000_000,
        was_present: tui_step(s, .Publish) is .Skipped { .. },
        added_path: tui_step(s, .Path) is .Done && s.warnings.is_empty(),
    }
}

priv fn tui_step(s: Screen, step: Step) -> TuiStep {
    for i in 0..STEPS.len() { if STEPS[i] == step { return s.steps[i].clone() } }
    .Waiting
}

/// Set once the install has settled with success.
pub fn Screen.result(s: Screen) -> Option<InstallResult> { s.result.clone() }

pub fn draw_steps(s: Screen, mut v: tui.View<Msg>) {
    for i in 0..STEPS.len() { tui_step_row(s, i, mut v) }
}

/// The row under the steps: a lock wait, or how far the download is.
pub fn draw_detail(s: Screen, mut v: tui.View<Msg>) { tui_detail_row(s, mut v) }
```

  `wants_tui` refuses `console.rows < SCREEN_ROWS || console.cols < SCREEN_COLS`. `Screen` gains `priv version: str`, `priv started_ns: u64` and `priv result: Option<InstallResult>`, starting as `""`, `0` and `.None`. In `tui_apply`, `.Started` stores `std.perf.now_ns()` when the step is `.Resolve`, and `.Resolved` stores the version. In `update`, `.Settled { code } => if code == 0 { s.result = .Some(tui_result(s)) }`. `draw` calls `draw_steps` and `draw_detail`.

- [ ] **Step 4: Run them and see them pass,** then `check` and `lint`.
- [ ] **Step 5: Commit.** `git commit -s -m "Size the display for the screens and record the install result"`

### Task 5: Reinstall and closing notes

**Files:** Modify `src/install.blood`, `src/publish.blood`. Test `src/install_tests.blood`, `src/publish_tests.blood`.

**Interfaces:**
- Consumes: `Options.reinstall`, `InstallPlan.reinstall`, `Event.Resolved`, `DEV_LINK_FAULT_VERSION`.
- Produces: `Stage` with `replace: bool = false`. No public signature changes; the private `install_closing_notes` gains a parameter.

Spec sections: "Update awareness" (Reinstall), "Note for Blood 0.0.19". Report file: `s2-t05-engine.md`.

These are the only edits to the engine. The lock, the rename aside, the rename in and the restore stay as they are, so a reinstall gets the same guarantees as replacing an incomplete toolchain.

- [ ] **Step 1: Write the failing tests.** In `publish_tests.blood`:

```blood
test "a complete toolchain is replaced only when asked" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("publish")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        publish_fill("$t/.stage", "o/r")?
        publish_fill("$t/v0.0.9", "o/r")?
        std.sys.write_text("$t/v0.0.9/mark", "")?
        assert publish_stage(Stage { dir: "$t/.stage", version: "0.0.9", repo: "o/r", digest: "abc", replace: true }, t)? is .Installed
        assert !std.sys.Fs.exists("$t/v0.0.9/mark")? && is_complete_toolchain("$t/v0.0.9")
        assert publish_names(t)? == [".install-0.0.9.lock", "v0.0.9"]
        remove_protected_tree("$t/v0.0.9")?
    }
}
```

  and `a reinstall that cannot be moved in brings the old toolchain back`: as the existing test `the old target comes back when the stage cannot be moved in`, with a complete target from the same repository and `replace: true`.

  In `install_tests.blood`:

| Title | Asserts |
|---|---|
| `a reinstall runs every step again and replaces the directory` | install 0.0.99, write a `mark` file into `toolchains/v0.0.99` (its directory is writable), install again with `reinstall: true` in the options; `mark` is gone; the recorder shows `done Publish`; `install_leftovers` is empty |
| `a failed reinstall leaves the working toolchain in place` | the second archive's body is `exit 3`; the result is `.Some(.Smoke { .. })`; `mark` and `default` are still there |
| `only 0.0.19 gets the note about release builds, before the PATH lines` | a layer that appends each `.Notice` line to a file; for 0.0.19 the note's index is lower than that of `Add Blood to your PATH:`; for 0.0.99 no line contains `needs --release` |
| `the resolved version is reported before the step is done` | the recorder layer sees `Resolved { version: "0.0.99" }` between `Started` and `Done` of `.Resolve` |

- [ ] **Step 2: Run them and see them fail.**
- [ ] **Step 3: Implement** (*compiled*). In `publish.blood`:

```blood
pub struct Stage {
    dir: str
    version: str
    repo: str
    digest: str
    /// Publish over a complete toolchain from the same repository too.
    replace: bool = false
}
```

```blood
    if !s.replace && is_complete_toolchain(target) && is_from_repo(target, s.repo) { return .AlreadyThere }
```

  In `install.blood`: `make_plan` sets `reinstall: options.reinstall`; the skip condition in `install_steps` starts with `!plan.reinstall &&`; the `Stage` literal gets `replace: plan.reinstall`; `install_resolve` emits `.Resolved { version: version.clone() }` just before its `.Done`.

  `install_closing_notes` takes only `plan: InstallPlan` on `build-v1`. Add a second parameter, `version: str`; its `needs` row stays. It has one call site, the last line of `install_steps`, which becomes `install_closing_notes(plan, version)` with the `version` that `install_resolve` returned there. In its body, right before the `is_on_path` check, add:

```blood
    if version == DEV_LINK_FAULT_VERSION {
        Reporter.emit(.Notice { line: "Note: Blood $version needs --release for blood run and blood test: its dev-profile standard library does not link." })
    }
```

- [ ] **Step 4: Run both test files and see them pass,** then `check` and `lint`.
- [ ] **Step 5: Commit.** `git commit -s -m "Add reinstall and the note for Blood 0.0.19"`

### Task 6: Permanent copy

**Files:** Modify `src/tool.blood`. Test `src/tool_tests.blood`.

**Interfaces:**
- Consumes: `running_tool`, `tool_root`, `tool_is` from Task 1; `run_child`, `exit_number`, `is_semver`, `is_newer`, `unused_path`, `set_path_mode`, `remove_protected_tree`, `INSTALLER_VERSION`.
- Produces: `place_tool`, `remove_tool`, `tool_version`, `tool_make_runnable`.

Spec section: "The permanent `hemo`". Report file: `s2-t06-tool.md`. In a test under `std.sys.Host` the running binary is the test binary, so `place_tool` copies that.

- [ ] **Step 1: Write the failing tests.** `place_tool(t, ["PATH=/usr/bin:/bin"])` with `$t/bin` made first. A fake existing hemo is a script written with mode 0755.

| Title | Setup | Asserts |
|---|---|---|
| `a missing hemo is installed and announced` | empty `bin` | executable regular file, mode 0755, one entry in `bin`, one notice `Installed hemo 0.1.0 to $t/bin/hemo` |
| `an older hemo is replaced` | script prints `hemo 0.0.1` | content changed, one entry in `bin`, same notice |
| `the same version is left alone without a word` | prints `hemo $INSTALLER_VERSION` | content unchanged, no event |
| `a newer hemo is kept and named` | prints `hemo 9.0.0` | unchanged, a notice that contains `9.0.0` |
| `a file that is no hemo is kept with a warning` | prints `mine`; exits 3; is not executable | unchanged, one warning, three times |
| `a hemo that does not answer is given up on` | body `exec /bin/sleep 60` | unchanged, one warning, and the call returns, which takes 5 seconds |
| `a link or a directory at the place is kept` | a symlink to a file outside, then a directory | the target's bytes unchanged, one warning each |
| `a bin directory that cannot be written is an error and leaves nothing` | mode 0555 on `bin`, restored in a `defer` | `.Some(.Io { .. })`, `bin` empty |
| `the running binary is not copied over itself` | `tool_is_same_file(running_tool()?, stat)` with the `Fs.stat` of the running binary, then with that of a copy `place_tool` made | true, then false |
| `removing takes only the installed file` | `$t/x/bin/hemo` beside `toolchains` and `bin/blood` | answers `$t/x`; `hemo` is gone; the others stay; a path outside a root gives `.NotInstalled` |

  Record events with a layer that appends `notice <line>` or `warned <message>` to a file, as `InstallRecorder` in `install_tests.blood` does.

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/tool_tests.blood`
- [ ] **Step 3: Implement** (*compiled*, and a run of the first two rows passed). Replace the two stubs with:

```blood
/// Leaves a copy of the running binary at `<root>/bin/hemo`, unless something newer or foreign is
/// there. `<root>/bin` exists.
pub fn place_tool(root: str, env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ToolError } {
    let own = running_tool()?
    let target = "$root$TOOL_TAIL"
    if tool_stat(target)? is .Some(found) {
        if !(found.kind is .File) {
            Reporter.emit(.Warned { message: "$target is not a regular file; hemo was not installed there" })
            return
        }
        if tool_is_same_file(own, found) { return }
        let .Some(version) = tool_version(target, env)? else {
            Reporter.emit(.Warned { message: "$target is not a hemo that runs; it was left alone" })
            return
        }
        if version == INSTALLER_VERSION { return }
        if is_newer(version, INSTALLER_VERSION) {
            Reporter.emit(.Notice { line: "Kept hemo $version at $target; this one is $INSTALLER_VERSION" })
            return
        }
    }
    tool_copy(own, "$root/bin", target)?
    Reporter.emit(.Notice { line: "Installed hemo $INSTALLER_VERSION to $target" })
}

/// What `path` answers to `--installer-version`; `.None` when that is not a hemo's answer.
pub fn tool_version(path: str, env: [str]) -> Option<str> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { ToolError } {
    let cmd = std.sys.command(path)
    std.sys.arg(mut cmd, "--installer-version")
    cmd.env = .Some([e.clone() for e in env])
    let answer = try { run_child(cmd, ChildRun { limit_ms: .Some(5_000) })? } catch {
        ChildError.Cancelled => fail .Cancelled,
        ChildError.NotFound { .. } | ChildError.TimedOut { .. } | ChildError.Io { .. } => return .None,
    }
    let line = answer.stdout.trim()
    if exit_number(answer.status) != 0 || !line.starts_with("hemo ") { return .None }
    let version = line[5..].clone()
    if !is_semver(version) { return .None }
    .Some(version)
}

/// Removes an installed copy and answers the root it was in.
pub fn remove_tool(path: str) -> str needs { std.sys.Fs } fails { ToolError } {
    let .Some(root) = tool_root(path) else { fail .NotInstalled { path: path.clone() } }
    try { std.sys.Fs.remove(path)? } catch {
        e => fail .Io { detail: io_text(e) },
    }
    root
}

priv fn tool_copy(own: str, bin: str, target: str) needs { std.sys.Fs } fails { ToolError } {
    let fresh = tool_unused(bin)?
    let placed = try tool_copy_through(own, fresh, target)
    if placed is .Err(e) {
        tool_discard(fresh)?
        fail e
    }
}

/// The copy refuses an existing `fresh`, so nothing planted at that name is written through.
priv fn tool_copy_through(own: str, fresh: str, target: str) needs { std.sys.Fs } fails { ToolError } {
    try { let _ = std.sys.Fs.copy_file_with(own, fresh, std.sys.CopyOptions { overwrite: .FailIfExists })? } catch {
        e => fail .Io { detail: io_text(e) },
    }
    tool_make_runnable(fresh)?
    try { std.sys.Fs.rename(fresh, target)? } catch {
        e => fail .Io { detail: io_text(e) },
    }
}

pub fn tool_make_runnable(path: str) needs { std.sys.Fs } fails { ToolError } {
    try { set_path_mode(path, 0o755)? } catch {
        TreeError.Io { detail } => fail .Io { detail: detail.clone() },
    }
}

priv fn tool_discard(path: str) needs { std.sys.Fs } fails { ToolError } {
    try { remove_protected_tree(path)? } catch {
        TreeError.Io { detail } => fail .Io { detail: detail.clone() },
    }
}

priv fn tool_unused(bin: str) -> str needs { std.sys.Fs } fails { ToolError } {
    try { unused_path(bin, ".hemo-new.")? } catch {
        TreeError.Io { detail } => fail .Io { detail: detail.clone() },
    }
}

priv fn tool_stat(path: str) -> Option<std.sys.Stat> needs { std.sys.Fs } fails { ToolError } {
    try { .Some(std.sys.Fs.stat(path)?) } catch {
        e => {
            if e.kind is .NotFound { return .None }
            fail .Io { detail: io_text(e) }
        }
    }
}

priv fn tool_is_same_file(own: str, other: std.sys.Stat) -> bool needs { std.sys.Fs } {
    try {
        let id = std.sys.Fs.stat(own)?.file_id()
        id is .Some(_) && id == other.file_id()
    } catch { std.sys.IoError { .. } => false }
}
```

- [ ] **Step 4: Run them and see them pass,** then `check`, `lint`, and `timeout 540 tools/blood.sh test src/install_tests.blood`, whose installs now place a copy.
- [ ] **Step 5: Commit.** `git commit -s -m "Leave a permanent hemo in the root's bin directory"`

### Task 7: Release checksums

**Files:** Modify `.github/workflows/release.yml`.

**Interfaces:**
- Consumes: `HEMO_REPO` in `src/project.blood`, on one line of the form `pub const HEMO_REPO: str = "..."`.
- Produces: the release asset `SHA256SUMS.txt`, one `<64 hex>  hemo-<os>-<arch>.tar.gz` line per archive, which `self update` reads with `listed_digest`.

Spec section: the paragraph on `release.yml` in "Structure". Report file: `s2-t07-release.md`.

- [ ] **Step 1: The repository check.** Add this as the first `run` step of the `publish` job, right after the checkout:

```yaml
      - name: Check that HEMO_REPO names this repository
        run: |
          repo=$(sed -n 's/^pub const HEMO_REPO: str = "\(.*\)"$/\1/p' src/project.blood)
          if [ "$repo" != "$GITHUB_REPOSITORY" ]; then
            echo "HEMO_REPO in src/project.blood is '$repo', but this is $GITHUB_REPOSITORY: hemo self update would look in the wrong place" >&2
            exit 1
          fi
```

- [ ] **Step 2: The sums file.** In "Publish the release", after the `tools/stamp-shim.sh` line and before `gh release create`:

```yaml
          (cd build/dist && sha256sum hemo-*.tar.gz > SHA256SUMS.txt)
          [ "$(wc -l < build/dist/SHA256SUMS.txt)" -eq 3 ]
```

  and add `build/dist/SHA256SUMS.txt` to the `gh release upload` line, before the archives. GitHub runs these steps with `bash -e`, so the count check stops a release that lacks a platform.

- [ ] **Step 3: Prove both steps here.** Nothing on this machine runs the workflow, so run the step bodies by hand from the worktree:

```sh
cd /home/novusedge/Projects/blood-installer/.worktrees/s2-t07
sed -n 's/^pub const HEMO_REPO: str = "\(.*\)"$/\1/p' src/project.blood
mkdir -p build/dist-check && for h in linux-x86_64 linux-arm64 macos-arm64; do echo "$h" > "build/dist-check/hemo-$h.tar.gz"; done
(cd build/dist-check && sha256sum hemo-*.tar.gz > SHA256SUMS.txt) && wc -l < build/dist-check/SHA256SUMS.txt && cat build/dist-check/SHA256SUMS.txt
```

  Expected: `OWNER/hemo`, then `3`, then three lines with two spaces between digest and name. Run the first check's body once with `GITHUB_REPOSITORY=OWNER/hemo` (exit 0) and once with `GITHUB_REPOSITORY=x/hemo` (exit 1 and the message). `actionlint` and `shellcheck` are not installed here; the `lint` job of `ci.yml` runs them.

- [ ] **Step 4: Commit.** `git commit -s -m "Publish checksums and refuse a release under another repository name"`

---

# Wave 2

### Task 8: Drawing the screens

**Files:** Create `src/ui_screens.blood`. Test `src/ui_screens_tests.blood`.

**Interfaces:**
- Consumes: the `screens.blood` contract; `Screen.result`, `draw_steps`, `draw_detail`, `BOXED_ROWS`; `shellrc_word` and `shellrc_shell_name` from `shellrc.blood`; `tui.kit`.
- Produces: `draw_screens`.

Spec section: "Screens", with "Result box". Report file: `s2-t08-ui-screens.md`. The look is the prototype's mode 4: read `draw_options`, `draw_summary`, `draw_question` and `draw_finished` in `/home/novusedge/Projects/blood-installer/.worktrees/demo/src/demo.blood`, and the first banner in `demo_banners.blood`. Take the look from there and the content from the spec.

**Layout, top to bottom:**

| Place | Rows |
|---|---|
| Summary | banner 4 (header 1 when `v.width() < 54`), panel 7, blank, menu 3 or 4, blank, key hints |
| Version | header, panel 7, blank, title `1 of 4  Which version?`, 5 list rows, `note`, blank, hints: 18 |
| Root | header, panel 7, blank, title `2 of 4  Where should it go?`, field 3, `note`, blank, hints: 16 |
| SetDefault, AddPath | header, panel 7, blank, title `3 of 4  Make it the default toolchain?` or `4 of 4  Add blood to your PATH?`, the file for question 4, yes and no, blank, hints |
| Installing | header, panel 7, nine steps, then the detail row, or the result box when `install.result()` is set and `v.height() >= BOXED_ROWS` |

The list shows 5 rows and scrolls so that the marked one is visible. While `is_typing`, the last row holds the `typed` field without a border. Everything that comes from the user, the disk or the network goes through `text_untrusted` or a text input: root, repository, startup file, versions, notes.

The key hints are dim, start two columns in, and fit in 48 columns:

| Place | Hints |
|---|---|
| Summary | `↑↓ choose   Enter confirm   q cancel` |
| Version | `↑↓ choose   Enter next   Esc back   q cancel` |
| Version while `is_typing`, Root | `Enter next   Esc back   Ctrl-C cancel` |
| SetDefault, AddPath | `←→ switch   Enter next   Esc back   q cancel` |
| Installing | none |

These pieces are *compiled*:

```blood
priv fn screen_red() -> tui.Color { tui.Color.hex(0xdc1f3a) }
priv fn screen_green() -> tui.Color { tui.Color.hex(0x3fb950) }

/// The full version texts need this many columns; cutting one could show another version.
priv const SCREEN_WIDE_COLS: u16 = 64

priv fn screen_header(mut v: tui.View<Msg>) {
    v.row(tui.Box {}) { v =>
        v.text("▲ Blood", foreground: screen_red(), bold: true)
        v.text("   hemo $INSTALLER_VERSION · unofficial installer", dim: true)
    }
}

priv fn screen_panel(rows: [PanelRow], mut v: tui.View<Msg>) {
    let is_wide = v.width() >= SCREEN_WIDE_COLS
    v.col(tui.Box { width: .Fill, max_width: 70, border: .Rounded, border_color: screen_red(), padding: .x(1) }) { v =>
        v.text("Current installation options", bold: true)
        for row in rows {
            v.row(tui.Box { width: .Fill }) { v =>
                let glyph = match row.mark { .Current => "❯ ", .Answered => "✓ ", .Pending => "· ", .None => "  " }
                v.text("$glyph${row.label}", width: .fixed(16))
                // The version comes first in its row and the repository last.
                v.text_untrusted(if is_wide { row.value } else { row.short }, width: .Fill, cut: if row.label == "Version" { .Right } else { .Middle }, bold: row.mark is .Current)
                if row.is_changed { v.text(" *") }
            }
        }
    }
}

priv fn screen_result(first: str, took: str, location: str, next: str, mut v: tui.View<Msg>) {
    v.col(tui.Box { width: .Fill, max_width: 70, border: .Rounded, border_color: screen_green(), padding: .x(1) }) { v =>
        v.row(tui.Box { width: .Fill }) { v =>
            v.text(first, foreground: screen_green(), bold: true)
            v.text("  in $took", dim: true)
        }
        for (name, value) in [("Location  ", location.clone()), ("Next      ", next.clone())] {
            v.row(tui.Box { width: .Fill }) { v =>
                v.text(name, dim: true, width: .fixed(10))
                v.text_untrusted(value, width: .Fill, cut: .Middle)
            }
        }
    }
}

priv fn screen_root_field(mut field: tui.TextInputState, mut v: tui.View<Msg>) {
    tui.text_input_themed(mut v, "root", mut field, "", width: .fixed(48), border: .Rounded, padding: .x(1), border_color: screen_red())
}
```

**Result box texts.** First line: `✓ Installed blood X` or `✓ blood X was already installed`. `took` is seconds with one decimal, `8.8s`. Location: `<root>/toolchains/vX` in home form. Next, first match wins:

| Condition | Next |
|---|---|
| Make default is no | `<root>/toolchains/vX/blood --version` |
| `facts.on_path` | `blood --version` |
| `result.added_path` | `source <startup file> && blood --version` |
| otherwise | `<root>/bin/blood --version` |

A path in Next is written as `~/rest` when it is under the home directory and `shellrc_word(rest)` leaves `rest` unchanged, and as `shellrc_word(path)` otherwise. Put this in `priv fn screen_next_command(options: Options, facts: RootFacts, result: InstallResult, home: str) -> str`, called with `screens_options(s)`, `s.facts` and `s.home`.

- [ ] **Step 1: Write the failing tests** with `tui.TestApp.new<Msg>(cols, rows)`, `.draw({ mut v => draw_screens(mut s, install, mut v) })` and `.text()`. The helpers `screens_at`, `screens_press` and `screens_facts` exist in `screens_tests.blood`.

| Title | Asserts |
|---|---|
| `every place fits in 20 rows at 80 and at 50 columns` | for all six places, the hint text (or `PATH` for Installing) is present and the panel's four labels are |
| `the banner gives way to the header below 54 columns` | `█▀▙` at 54, not at 53; `unofficial installer` in both, and at 48 |
| `no version is ever cut into another one` | for widths 48 to 80 and each row of Task 2's version table with 0.0.19 and 0.0.20: every `0.0.` in the frame is followed by `19`, `20` or `21` |
| `control sequences in a root and a repository are not drawn` | root `/r\u{1b}[31mx`, repository `o/r\u{1b}]0;t\u{7}`; no byte 27 or 7 in `text()` |
| `a long root is shortened in the middle` | both ends of a 120-character path are visible at 80 columns |
| `the marked row stays visible in a long list` | 20 versions, mark at 0, 10 and the last; the marked text is in the frame |
| `a refusal is shown under its question` | `s.note` text in the frame |
| `the result box needs 22 rows` | with a settled install: `✓ Installed blood 0.0.20`, `Location` and `Next` at 22 rows; at 20 rows none of them, and `✓ Publish` in both |
| `a repeat says the version was already installed` | first line of the box |
| `the next command can be pasted` | `screen_next_command` for the four conditions; for a root `/opt/my blood` the answer is `'/opt/my blood/bin/blood' --version` |
| `without colour the frame has no colour codes` | `tui.TestApp.new_mono`, no `38;` in `ansi_str()` |

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/ui_screens_tests.blood`
- [ ] **Step 3: Implement,** one private function per place.
- [ ] **Step 4: Run them and see them pass,** then `check` and `lint`.
- [ ] **Step 5: Commit.** `git commit -s -m "Draw the summary, the questions and the result box"`

### Task 9: `self update`

**Files:** Modify `src/self_update.blood`. Create `src/self_update_tests.blood`.

**Interfaces:**
- Consumes: `tool_root`, `tool_version`, `tool_make_runnable`; from `install.blood` the converters `install_check_repo`, `install_check_version`, `install_latest`, `install_host`, `install_asset`, `install_open`, `install_matching_digest`, `install_checkpoint`, `install_discard`; `create_private_dir`, `unpack_archive`, `UnpackLimits`, `Host.asset`.
- Produces: `self_update`.

Spec section: "`self update`". Report file: `s2-t09-self-update.md`.

- [ ] **Step 1: Write the failing tests.** The fixture is *compiled*, and the first two tests passed:

```blood
namespace installer

priv fn update_file(path: str, text: str) needs { std.sys.Fs } fails { std.sys.IoError, TreeError } {
    std.sys.write_text(path, text)?
    set_path_mode(path, 0o755)?
}

/// An installed copy at `<t>/x` and a fake curl that serves the files in `<t>/release`.
priv fn update_fixture(t: str, tag: str) -> Vec<str> needs { std.sys.Fs } fails { std.sys.IoError, TreeError } {
    std.sys.Fs.make_dir_all("$t/x/bin")?
    std.sys.Fs.make_dir_all("$t/x/toolchains")?
    std.sys.Fs.make_dir_all("$t/release")?
    update_file("$t/x/bin/hemo", "old")?
    let _ = fetch_fake_curl(t, "case $$url in */latest) printf 'https://github.com/o/hemo/releases/tag/$tag';; *) /bin/cp \"$t/release/$${url##*/}\" \"$$out\";; esac")?
    ["PATH=$t"]
}

/// A release archive whose `hemo` is a script that answers `answer`.
priv fn update_release(t: str, answer: str) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { std.sys.IoError, TreeError, ChildError, Error } {
    let name = "hemo-${Host.asset(install_host()?)}.tar.gz"
    update_file("$t/hemo", "#!/bin/sh\necho '$answer'\n")?
    let cmd = std.sys.command("tar")
    for a in ["-czf", "$t/release/$name", "-C", t.clone(), "hemo"] { std.sys.arg(mut cmd, a) }
    assert exit_number(run_child(cmd, ChildRun {})?.status) == 0
    let fd = install_open("$t/release/$name")?
    defer std.sys.Fs.close_quiet(move fd)
    let digest = update_digest(fd)?
    std.sys.write_text("$t/release/SHA256SUMS.txt", "$digest  $name\n")?
}

priv fn update_digest(fd: std.os.Fd) -> str needs { std.sys.Fs, std.tasks.Tasks } fails { Error } {
    try { sha256_of(fd)? } catch { e => fail .Verify { cause: e } }
}

priv fn update_refusal(path: str, env: [str]) -> Option<Error> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } {
    try {
        self_update(path, "o/hemo", env)?
        .None
    } catch {
        e => .Some(e),
    }
}

test "a newer release replaces the binary and leaves no scratch" {
    provide { std.sys.Host, SilentReporter, std.tasks.Tasks = std.tasks.PoolTasks } {
        let dir = std.r#test.TempDir.with_prefix("update")?
        defer std.r#test.TempDir.close_quiet(move dir)
        let t = dir.path().clone()
        let env = update_fixture(t, "v9.0.0")?
        update_release(t, "hemo 9.0.0")?
        self_update("$t/x/bin/hemo", "o/hemo", env)?
        assert std.sys.Fs.read_text("$t/x/bin/hemo")? == "#!/bin/sh\necho 'hemo 9.0.0'\n"
        assert is_executable_file("$t/x/bin/hemo")
        assert std.sys.Fs.list("$t/x/bin")?.len() == 1
    }
}
```

  The refusals share one shape: the error, then `read_text("$t/x/bin/hemo") == "old"`, then one entry in `$t/x/bin`. One test each:

| Title | Setup | Error |
|---|---|---|
| `a binary that answers another version is refused` | the release answers `hemo 8.0.0` for tag v9.0.0 | `.Tool(.WrongVersion { expected: "9.0.0" })` |
| `a binary that does not run is refused` | the script is `exit 3` | the same |
| `an archive that does not match its digest is refused before it is unpacked` | one byte appended to the archive after the sums were written | `.Verify(.Mismatch { .. })` |
| `a release without this machine's archive in its sums is refused` | sums that name another file | `.Verify(.NoHostArchive { .. })` |
| `a failed download is refused` | no file in `release` | `.Fetch(.DownloadFailed { .. })` |
| `an odd tag is refused` | tag `v9.0` | `.Release(.BadVersion { .. })` |
| `a bad repository name is refused before curl runs` | repository `a b`; no `log` file from curl | `.Release(.BadRepo { .. })` |

  And two without a refusal: `the newest version already installed changes nothing` (tag `v$INSTALLER_VERSION`, notice `hemo 0.1.0 is already the latest version`, no archive URL in curl's log) and `a copy outside a root is refused` (path `$t/hemo`, `.Tool(.NotInstalled { .. })`, no `log` file).

  One more calls `update_swap` directly, because a deletion between the download and the rename cannot be timed from outside: `a binary deleted during the update is not put back`. Setup: `update_fixture(t, "v9.0.0")`, `update_file("$t/fresh", "new")`, then `std.sys.Fs.remove("$t/x/bin/hemo")`. `update_swap("$t/fresh", "$t/x/bin/hemo")` fails with `.Tool(.NotAFile { path })` and that path, `$t/x/bin` is empty, and `$t/fresh` is still there. The fresh file has to exist, since without the check in `update_swap` the rename would then succeed and the test would fail.

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/self_update_tests.blood`
- [ ] **Step 3: Implement** (*compiled*).

```blood
namespace installer

/// Replaces the installed hemo at `path` with the newest release of `repo`, when that is newer.
/// Everything before the rename works in a private directory, so a failure or a cancel leaves
/// the old binary as it was.
pub fn self_update(path: str, repo: str, env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    let .Some(root) = tool_root(path) else { fail .Tool { cause: .NotInstalled { path: path.clone() } } }
    install_check_repo(repo)?
    let version = install_check_version(install_latest(repo, env)?)?
    if !is_newer(version, INSTALLER_VERSION) {
        Reporter.emit(.Notice { line: "hemo $INSTALLER_VERSION is already the latest version" })
        return
    }
    let work = update_scratch("$root/bin", ".hemo-update.")?
    defer install_discard(work)
    let fresh = update_fetch(work, repo, version, env)?
    update_check(fresh, version, env)?
    install_checkpoint()?
    update_swap(fresh, path)?
    Reporter.emit(.Notice { line: "Updated hemo $INSTALLER_VERSION to $version ($path)" })
}

/// The unpacked binary of `version`, whose archive matched its digest.
priv fn update_fetch(work: str, repo: str, version: str, env: [str]) -> str needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    let host = install_host()?
    let name = "hemo-${Host.asset(host)}.tar.gz"
    Reporter.emit(.Notice { line: "Downloading hemo $version from $repo..." })
    install_asset(Download { repo: repo.clone(), version: version.clone(), file: "SHA256SUMS.txt", dir: work.clone() }, env)?
    install_asset(Download { repo: repo.clone(), version: version.clone(), file: name.clone(), dir: work.clone() }, env)?
    let fd = install_open("$work/$name")?
    defer std.sys.Fs.close_quiet(move fd)
    let _ = install_matching_digest(fd, "$work/SHA256SUMS.txt", name, version, host)?
    let dest = update_scratch(work, "new.")?
    update_unpack(fd, name, dest)?
    "$dest/hemo"
}

priv fn update_check(fresh: str, version: str, env: [str]) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    try {
        tool_make_runnable(fresh)?
        if tool_version(fresh, env)? is .Some(v) && v == version { return }
        fail ToolError.WrongVersion { expected: version.clone() }
    } catch {
        e => fail .Tool { cause: e },
    }
}

priv fn update_swap(fresh: str, path: str) needs { std.sys.Fs } fails { Error } {
    if tool_root(path) is .None { fail .Tool { cause: .NotAFile { path: path.clone() } } }
    try { std.sys.Fs.rename(fresh, path)? } catch {
        e => fail .Io { detail: io_text(e) },
    }
}

priv fn update_scratch(parent: str, prefix: str) -> str needs { std.sys.Fs } fails { Error } {
    try { create_private_dir(parent, prefix)? } catch {
        TreeError.Io { detail } => fail .Io { detail: detail.clone() },
    }
}

priv fn update_unpack(fd: std.os.Fd, name: str, dest: str) needs { std.sys.Fs, std.tasks.Tasks } fails { Error } {
    try { unpack_archive(fd, name, dest, UnpackLimits {})? } catch {
        e => fail .Unpack { cause: e },
    }
}
```

- [ ] **Step 4: Run them and see them pass,** then `check` and `lint`.
- [ ] **Step 5: Commit.** `git commit -s -m "Add hemo self update"`

---

# Wave 3

### Task 10: Session and main

**Files:** Create `src/session.blood`. Modify `src/main.blood`, `src/ui_tui.blood` (deletions only). Delete `blood-lint.json`. Test `src/session_tests.blood`, `src/main_tests.blood` (unchanged, must still pass).

**Interfaces:**
- Consumes: everything above.
- Produces: `run_session`; `PlainWork` and `main_supervise(move work: PlainWork)` in `main.blood`.

Spec sections: "Entry paths", "Signals and background work", "Exit codes". Report file: `s2-t10-session.md`. This is the only task that wires the lanes together.

- [ ] **Step 1: Write the failing tests** in `src/session_tests.blood`. The signal loop and `tui.run` need a terminal, so they are Task 11's; these cover what does not:

| Title | Asserts |
|---|---|
| `a first look finds the installed version and the startup file` | `session_facts` on a root made with `publish_fill` and a `default` link, with `path_choice: .Leave` and `set_default: false`: `installed` is `.Some("0.0.99")`, `startup` is `.Append` |
| `a refused root becomes a message with its number` | `session_answer(7, ...)` with root `/`: `.Refused { number: 7, text }`, text `toolchain root must not be '/'` |
| `requests go to the task that serves them` | `session_forward` with a `.Versions` request puts one item on the list channel and none on the job channel, and the reverse for `.Install`; it is empty after one call |
| `the resolved version reaches the panel` | `session_update` with `.Report { event: .Resolved { version: "0.0.99" } }`: `screens_rows(s.screens)[0].value` is `0.0.99 (latest)` |

- [ ] **Step 2: Run them and see them fail.** `timeout 540 tools/blood.sh test src/session_tests.blood`

- [ ] **Step 3: `session.blood`** (*compiled*, then driven in tmux; `draw_screens` stood for a simpler drawing).

```blood
namespace installer

pub struct Session { screens: Screens, install: Screen }

priv enum FirstLook {
    Ready { facts: RootFacts }
    Refused { error: Error }
    Stopped { code: u8 }
}

/// The display-capable path: a first look at the root, then the screens, or with `-y` the install
/// screen at once. The watcher opens before the first `fork`: pool threads inherit the blocked mask.
pub fn run_session(options: Options, env: HostEnv, console: Terminal) -> u8 needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.sys.Stdio, std.sys.Env, terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys, std.os.Libc, std.os.ExitCleanup, std.tasks.Tasks } fails { std.sys.IoError } {
    let signals: Vec<std.sys.Signal> = [.Int, .Term, .Hup]
    let w = std.sys.Signals.open(signals)?
    let shown = match session_first_look(options, env, w) {
        .Ready { facts } => session_run_tui(options, move facts, env, console, w),
        .Refused { error } => main_shown(.Some(error)),
        .Stopped { code } => session_cancelled(code),
    }
    main_close_watcher(move w)
    if shown.error is .Some(e) {
        if !is_cancelled(e) { let _ = main_fail(e) }
    }
    shown.code
}

priv fn session_cancelled(code: u8) -> Shown needs { std.sys.Stdio } {
    say("Cancelled. Nothing was changed.")
    Shown { code, error: .None }
}

/// A forked job, because `make_plan` can start zsh and a signal has to end that too.
priv fn session_first_look(options: Options, env: HostEnv, w: std.sys.SignalWatcher) -> FirstLook needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.tasks.Tasks } {
    let done = std.sync.Channel.new<FirstLook>(1)
    let sink = done.sink()
    let look = FirstLook.Stopped { code: 130 }
    scope {
        let job = fork { let _ = sink.try_send(session_look(options, env)) }
        loop {
            if main_poll_signal(w, 100) is .Some(s) {
                look = .Stopped { code: main_signal_code(s) }
                break
            }
            if done.try_recv() is .Ok(got) {
                look = got
                break
            }
        }
        std.tasks.Task.cancel(move job)
    }
    std.sync.Sink.release(move sink)
    std.sync.Channel.release(move done)
    look
}

priv fn session_look(options: Options, env: HostEnv) -> FirstLook needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks } {
    try { .Ready { facts: session_facts(options, env)? } } catch { e => .Refused { error: e } }
}

/// Asks for the startup file whatever the PATH choice is, since the user can still change it.
priv fn session_facts(options: Options, env: HostEnv) -> RootFacts needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks } fails { Error } {
    let asked = Options { set_default: true, path_choice: .Edit, ..options.clone() }
    let plan = make_plan(asked, env, Asking { is_interactive: true })?
    RootFacts {
        installed: installed_version(plan.root, plan.repo),
        on_path: is_on_path(env.path, install_bin(plan.root)),
        startup: plan.startup.clone(),
        root: plan.root.clone(),
    }
}

/// Runs in a callback of `tui.run`, which must not wait. Both channels have more room than the
/// screens can fill, since a second request is made only after the first is answered or dropped.
priv fn session_forward(mut s: Session, jobs: std.sync.Sink<Request>, lists: std.sync.Sink<bool>) {
    let .Some(request) = screens_take_request(mut s.screens) else { return }
    if request is .Versions {
        let _ = lists.try_send(true)
        return
    }
    let _ = jobs.try_send(move request)
}

priv fn session_event(mut s: Session, ev: terminal.Event, rx: [u8]) -> tui.Action {
    // Ctrl-C, on every screen.
    if on_event(mut s.install, ev, rx) is .Quit { return .Quit }
    screens_event(mut s.screens, ev, rx)
}

priv fn session_update(mut s: Session, move msg: Msg) -> tui.Action {
    match move msg {
        .Latest { version } => screens_latest(mut s.screens, move version),
        .Versions { found } => screens_versions(mut s.screens, move found),
        .Inspected { number, facts } => screens_inspected(mut s.screens, number, move facts),
        .Refused { number, text } => screens_refused(mut s.screens, number, move text),
        other => {
            if other is .Report { event: .Resolved { version } } { screens_latest(mut s.screens, .Some(version.clone())) }
            return update(mut s.install, move other)
        }
    }
    .Redraw
}

priv fn session_draw(mut s: Session, mut v: tui.View<Msg>) {
    draw_screens(mut s.screens, s.install, mut v)
}

/// Root checks until the user proceeds, then the install.
priv fn session_job(requests: std.sync.Channel<Request>, env: HostEnv, inbox: std.sync.Channel<Msg>, waker: terminal.Waker) -> Option<Error> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, terminal.TermWakeSys } {
    let sink = inbox.sink()
    defer std.sync.Sink.release(move sink)
    while session_next(requests) is .Some(request) {
        match request {
            .Inspect { number, options } => deliver(sink, waker, session_answer(number, options, env)),
            .Install { options } => return session_install(options, env, sink, waker),
            .Versions => (),
        }
    }
    .Some(.Cancelled)
}

/// The next request, or `.None` once the scope is cancelled. It polls, because a parked `recv`
/// does not see a cancel.
priv fn session_next(requests: std.sync.Channel<Request>) -> Option<Request> needs { std.tasks.Tasks } {
    loop {
        if requests.try_recv() is .Ok(request) { return .Some(request) }
        if !main_pause(20) { return .None }
    }
}

priv fn session_answer(number: u64, options: Options, env: HostEnv) -> Msg needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks } {
    try { .Inspected { number, facts: session_facts(options, env)? } } catch { e => .Refused { number, text: message(e) } }
}

priv fn session_install(options: Options, env: HostEnv, sink: std.sync.Sink<Msg>, waker: terminal.Waker) -> Option<Error> needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, terminal.TermWakeSys } {
    try {
        let plan = make_plan(options, env, Asking { is_interactive: true })?
        provide { TuiReporter(sink, waker) } { run_install(plan) }
    } catch {
        e => .Some(e),
    }
}

/// `.Quit` returns without drawing, so the pause lets the settled frame be painted first.
priv fn session_finish(code: u8, inbox: std.sync.Channel<Msg>, waker: terminal.Waker) needs { std.tasks.Tasks, terminal.TermWakeSys } {
    let sink = inbox.sink()
    deliver(sink, waker, .Settled { code })
    if main_pause(200) { deliver(sink, waker, .Finished { code }) }
    std.sync.Sink.release(move sink)
}

priv fn session_latest_version(repo: str, env: [str]) -> str needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, Reporter } fails { Error } {
    install_check_version(install_latest(repo, env)?)?
}

priv fn session_ask_latest(repo: str, env: [str], inbox: std.sync.Channel<Msg>, waker: terminal.Waker) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, terminal.TermWakeSys } {
    let version: Option<str> = .None
    provide { SilentReporter } { version = (try session_latest_version(repo, env)).ok() }
    let sink = inbox.sink()
    deliver(sink, waker, .Latest { version })
    std.sync.Sink.release(move sink)
}

priv fn session_list_versions(asked: std.sync.Channel<bool>, repo: str, env: [str], inbox: std.sync.Channel<Msg>, waker: terminal.Waker) needs { std.sys.Process, std.sys.Fs, std.tasks.Tasks, terminal.TermWakeSys } {
    let sink = inbox.sink()
    loop {
        if asked.try_recv() is .Ok(_) {
            let found: Option<Vec<str>> = .None
            provide { SilentReporter } { found = (try release_versions(repo, env)).ok() }
            deliver(sink, waker, .Versions { found })
        }
        if !main_pause(20) { break }
    }
    std.sync.Sink.release(move sink)
}

priv fn session_run_tui(options: Options, move facts: RootFacts, env: HostEnv, console: Terminal, w: std.sys.SignalWatcher) -> Shown needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.sys.Stdio, std.sys.Env, terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys, std.os.Libc, std.os.ExitCleanup, std.tasks.Tasks } {
    let rows = frame_rows(console)
    let config = tui.RunConfig { alt_screen: false, inline_rows: rows, mouse: false, title: "hemo" }
    let rt = tui.Runtime.new<Msg>(console.cols, rows, ui.tokens.Theme.Dark, terminal.caps_from_env(), config)
    // The stock theme paints a dark block behind everything.
    let theme = rt.theme()
    theme.base = tui.Color.default()
    theme.sunken = tui.Color.default()
    theme.text = tui.InkPen {}
    rt.set_theme(theme)
    let state = Session { screens: Screens.new(options, move facts, env.home ?? ""), install: Screen.new() }
    if options.assume_yes { screens_start_install(mut state.screens) }
    // An archive fixes the version, and with -y the Resolve step looks it up.
    let asks_latest = options.local is .None && !options.assume_yes

    let wake = terminal.WakeChannel.open()
    let inbox = std.sync.Channel.new<Msg>(256)
    let requests = std.sync.Channel.new<Request>(8)
    let lists = std.sync.Channel.new<bool>(8)
    let done = std.sync.Channel.new<Option<Error>>(1)
    let request_sink = requests.sink()
    let list_sink = lists.sink()
    let done_sink = done.sink()
    session_forward(mut state, request_sink, list_sink)
    // The channel itself is not Shareable; a `Waker` is a copy of the handle the tasks need.
    let waker = wake.waker()
    let status: i32 = 0
    scope {
        let job = fork {
            let result = session_job(requests, env, inbox, waker)
            let code: u8 = match result {
                .Some(e) => exit_code(e),
                .None => 0,
            }
            let _ = done_sink.try_send(move result)
            session_finish(code, inbox, waker)
        }
        let latest = fork { if asks_latest { session_ask_latest(options.repo, env.entries, inbox, waker) } }
        let versions = fork { session_list_versions(lists, options.repo, env.entries, inbox, waker) }
        let watcher = fork { main_forward_signal(inbox, waker) }
        let ticker = fork { main_tick(inbox, waker) }
        status = tui.run(mut rt, mut state, config, wake, inbox, session_draw, session_update, { mut s, ev, rx =>
            let action = session_event(mut s, ev, rx)
            session_forward(mut s, request_sink, list_sink)
            action
        })
        std.tasks.Task.cancel(move job)
        std.tasks.Task.cancel(move latest)
        std.tasks.Task.cancel(move versions)
        std.tasks.Task.cancel(move watcher)
        std.tasks.Task.cancel(move ticker)
    }
    let shown = Shown { code: state.screens.code ?? state.install.code, error: .None }
    let was_installing = state.screens.place is .Installing
    if status != 0 {
        shown = main_shown(.Some(.Io { detail: "the terminal display failed; use --plain" }))
    } else if shown.code == 1 {
        if done.try_recv() is .Ok(result) { shown.error = result }
    } else if shown.code != 0 && !was_installing {
        shown = session_cancelled(shown.code)
    }
    std.sync.Sink.release(move done_sink)
    std.sync.Sink.release(move list_sink)
    std.sync.Sink.release(move request_sink)
    std.sync.Channel.release(move done)
    std.sync.Channel.release(move lists)
    std.sync.Channel.release(move requests)
    std.sync.Channel.release(move inbox)
    terminal.WakeChannel.close(move wake)
    for warning in state.install.warnings { warn(warning) }
    for notice in state.install.notices { say(notice) }
    main_prefer_signal(move shown, w)
}
```

  The closure in `tui.run` has to stay a literal in the argument position, and inside `tui.run` only it uses the two sinks; see "Request channel" in Shared contracts. The one call of `session_forward` before the scope sends the request that `-y` leaves in the state.

- [ ] **Step 4: `main.blood`** (*compiled*). Delete `main_run_tui`, `main_tui_job` and `main_tui_finish`. Keep `main_forward_signal`, `main_wait_signal`, `main_tick` and `main_pause`, which `session.blood` calls. The plain job now does one of two things, so its channel carries `PlainWork`:

```blood
priv fn main_install(options: Options) -> u8 needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.sys.Stdio, std.sys.Env, terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys, std.os.Libc, std.os.ExitCleanup, std.tasks.Tasks } {
    let env = host_env()
    let console = main_console()
    try {
        if wants_tui(options.plain, console, env.entries) { return run_session(options, env, console)? }
        main_install_plain(options, env, console)?
    } catch {
        e => main_fail(.Io { detail: io_text(e) }),
    }
}

priv fn main_install_plain(options: Options, env: HostEnv, console: Terminal) -> u8 needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.sys.Stdio, std.tasks.Tasks } fails { std.sys.IoError } {
    let asking = Asking { is_interactive: console.stdin_tty && console.stdout_tty }
    let plan = try { make_plan(options, env, asking)? } catch { e => return main_fail(e) }
    // Asked before the watcher opens, so Ctrl-C at the prompt ends the program the ordinary way.
    if path_question(plan, options, asking) is .Some(prompt) {
        plan.edit_startup = main_ask(prompt)
    }
    main_supervise(.Install { plan })?
}

priv fn main_console() -> Terminal needs { std.sys.Stdio, std.os.Libc } {
    let console = Terminal { stdin_tty: std.sys.Stdio.is_tty(0), stdout_tty: std.sys.Stdio.is_tty(1), rows: 0, cols: 80 }
    if main_window() is .Some(size) {
        console.rows = size.rows
        console.cols = size.cols
    }
    console
}

/// What the plain-mode job does.
priv enum PlainWork {
    Install { plan: InstallPlan }
    SelfUpdate { path: str, repo: str, env: Vec<str> }
}

/// The watcher opens before the first `fork`: pool threads inherit the blocked mask.
priv fn main_supervise(move work: PlainWork) -> u8 needs { std.sys.Signals, std.sys.Process, std.sys.Fs, std.sys.Stdio, std.tasks.Tasks } fails { std.sys.IoError } {
    let signals: Vec<std.sys.Signal> = [.Int, .Term, .Hup]
    let w = std.sys.Signals.open(signals)?
    let shown = main_run_plain(move work, w)
    main_close_watcher(move w)
    if shown.error is .Some(e) {
        if !is_cancelled(e) {
            let _ = main_fail(e)
        }
    }
    shown.code
}

priv fn main_plain_job(handoff: std.sync.Channel<PlainWork>) -> Option<Error> needs { std.sys.Process, std.sys.Fs, std.sys.Stdio, std.tasks.Tasks } {
    try {
        let work = main_received_work(handoff)?
        provide { PlainReporter } {
            match work {
                .Install { plan } => run_install(plan),
                .SelfUpdate { path, repo, env } => {
                    self_update(path, repo, env)?
                    .None
                }
            }
        }
    } catch {
        e => .Some(e),
    }
}
```

  `main_received_plan` becomes `main_received_work(handoff: std.sync.Channel<PlainWork>) -> PlainWork`, `main_hand_over` and `main_run_plain` take `move work: PlainWork`, and the missing-item text is `the job got no work`. `main_self_update` now runs under the signal loop:

```blood
    try {
        main_supervise(.SelfUpdate { path, repo, env: host_env().entries })?
    } catch {
        e => main_fail(.Io { detail: io_text(e) }),
    }
```

- [ ] **Step 5: Deletions.** Remove `FRAME_ROWS` and `draw` from `ui_tui.blood`, and `blood-lint.json` from the repository.

- [ ] **Step 6: Prove it.**

```sh
timeout 540 tools/blood.sh test src/session_tests.blood
timeout 540 tools/blood.sh test src/main_tests.blood
timeout 540 tools/blood.sh test src/ui_tui_tests.blood
timeout 540 tools/blood.sh check && timeout 540 tools/blood.sh lint
timeout 590 tools/blood.sh build installer.main -o build/hemo
timeout 300 tests/e2e/display.sh build/hemo && timeout 300 tests/e2e/cancel.sh build/hemo && timeout 300 tests/e2e/install.sh build/hemo
```

  Expected: `lint` exits 0 without a `warning lint[` line although the allow file is gone; 6, 4 and 9 `ok:` lines. If `lint` names an export without a caller, make it `priv` or delete it in the file that holds it; do not restore the allow file. The `mono` case needs colour in the coloured run, which now comes from the red header and panel.

- [ ] **Step 7: Look at it once.** Run `build/hemo` in tmux at 80x24 with `HOME` set to a directory under `build/`, and with a fake `curl` first on `PATH` that exits 6. Walk through Customize, go back with Esc, and cancel. Put the captured frames in the report.

- [ ] **Step 8: Commit.** `git commit -s -m "Open with the summary screen and run self update under the signal loop"`

---

# Wave 4

### Task 11: Screens end to end

**Files:** Modify `tests/e2e/display.sh`.

**Interfaces:**
- Consumes: `lib.sh` (`make_release`, `install`, `no_scratch`, `fail`, `$work`, `$host`, `$rc_file`); `build/hemo`.
- Produces: the terminal cases of the spec's "Testing" section.

Do not change `lib.sh`, `run.sh` or `install.sh`; Task 12 owns the last two. Report file: `s2-t11-display.md`. A failing case that shows a fault in the program is not yours to fix in `src/`: keep the case, record it in the report, and tell the lead. If `enter-all` or `box-22` fails only now and then because the result box is missing, the display loop was stalled for longer than the 200 ms pause in `session_finish` (`src/session.blood`). Report that too; the lead raises the pause.

- [ ] **Step 1: The fixture.** Append after the existing helpers:

```bash
# net NAME LATEST: a curl for one pane that serves the test releases. Files beside it change what it
# does: `offline` makes every call fail, `hang` makes it wait, `nolatest` fails only the lookup.
net() {
    dir="$work/pane-$1"
    mkdir -p "$dir/net" "$dir/home"
    printf '%s' "$2" > "$dir/net/latest"
    printf '[{"tag_name":"v0.0.99"},{"tag_name":"v0.0.98"},{"tag_name":"v0.0.97","prerelease":true}]' > "$dir/net/list"
    cat "$work/sums-0.0.98" "$work/sums-0.0.99" > "$dir/net/SHA256SUMS.txt"
    ln -sf "$work"/blood-0.0.9[89]-"$host".tar.gz "$dir/net/"
    cat > "$dir/net/curl" <<'NET'
#!/bin/sh
here=$(dirname "$0")
[ ! -e "$here/offline" ] || { echo "curl: (6) Could not resolve host: github.com" >&2; exit 6; }
echo $$ >> "$here/curl.pids"
[ ! -e "$here/hang" ] || exec sleep 60
out='' url=''
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2;; -D) shift 2;; https://*) url=$1; shift;; *) shift;; esac; done
case "$url" in
    */releases/latest) [ ! -e "$here/nolatest" ] || exit 22; printf 'https://github.com/anomalyco/blood/releases/tag/v%s' "$(cat "$here/latest")" ;;
    *per_page=20) cat "$here/list" ;;
    *) cat "$here/${url##*/}" > "$out" ;;
esac
NET
    chmod +x "$dir/net/curl"
}

# open NAME COLSxROWS PREFIX ARGS...: runs hemo as a user would, in its own home. PREFIX goes before
# the binary (`env NO_COLOR=1`, `taskset -c 0`), or is empty.
open() {
    local name=$1 size=$2 prefix=$3; shift 3
    dir="$work/pane-$name"
    cat > "$dir/run.sh" <<RUN
trap : INT
while [ ! -e "$dir/go" ]; do sleep 0.05; done
stty -g > "$dir/before"
sh -c 'echo \$\$ > "$dir/pid"; exec env HOME="$dir/home" PATH="$dir/net:$PATH" $prefix "$bin" --skip-checks $*'
echo \$? > "$dir/rc"
stty -g > "$dir/after"
sleep 30
RUN
    tm kill-server 2>/dev/null || :
    sock="e2e$$-$name"
    tm new-session -d -x "${size%x*}" -y "${size#*x}" "bash $dir/run.sh"
    tm pipe-pane "cat > $dir/raw"
    : > "$dir/go"
}
keys() { tm send-keys "$@"; }
root_of() { echo "$work/pane-$1/home/.blood"; }
untouched() { [ -z "$(ls -A "$work/pane-$1/home")" ] || fail "$1: something was written"; }
# curls N: waits up to 10 seconds until N curls have started.
curls() {
    for _ in $(seq 100); do
        [ ! -e "$dir/net/curl.pids" ] || [ "$(wc -l < "$dir/net/curl.pids")" -lt "$1" ] || return 0
        sleep 0.1
    done
    fail "fewer than $1 curls started"
}
no_curl() {
    local p
    while read -r p; do ! kill -0 "$p" 2>/dev/null || fail "curl $p is still running"; done < "$dir/net/curl.pids"
}
```

  `finished` calls `no_scratch "$dir/r"`, and these cases install under `$dir/home/.blood`, so give `finished` an optional second argument for the root, default `$dir/r`. The capability check of `sgr_colour` keeps working on `raw`.

- [ ] **Step 2: The cases.** Each prints one `ok:` line. `shows` waits for text, so no case sleeps before a key.

| Name | Drive | Asserts |
|---|---|---|
| `enter-all` | 80x24, wait for `0.0.99 (latest)`, Enter | exit 0; `default` names v0.0.99; the PATH line is in `$dir/home/$rc_file`; `bin/hemo` runs and prints its version; the pane shows `Installed blood 0.0.99` and `Next` |
| `customize` | 2, choose 0.0.98 with Down, Enter; clear the field with C-u, type `~/other`, Enter; Enter; at question 4 Space, Enter; Enter on Proceed | `$dir/home/other/default` names v0.0.98; no PATH line; `$dir/home/.blood` absent |
| `customize-back` | 2, then Esc, then Enter | the defaults took effect |
| `bad-root` | 2, Enter, C-u, `/`, Enter; wait for `must not be '/'`; C-u, `~/ok`, Enter through to Proceed | installed under `ok` |
| `paste-root` | on the root question, C-u, then `tm set-buffer` with a path that ends in a newline and `tm paste-buffer -p` | the pane shows the path, still on question 2; Enter goes on |
| `cancel-menu`, `cancel-q`, `cancel-esc`, `cancel-ctrlc` | 3; q; Esc; C-c | exit 130, `Cancelled. Nothing was changed.`, `untouched` |
| `quit-hang-q`, `quit-hang-ctrlc` | touch `hang`; wait for `latest (checking...)` and `curls 1`, so that the latest-version call is running; set `SECONDS=0`; q, or C-c | exit 130 with `SECONDS` at most 3 after `finished 130`; `no_curl`; `Cancelled. Nothing was changed.`; `untouched` |
| `quit-hang-list` | the same, but press 2 first, wait for `Which version?` and `curls 2`, so that the list call is running too; q | same |
| `sig-INT`, `sig-TERM`, `sig-HUP` on the summary, and again on the version question | touch `hang`; `curls 1`, or for the question 2, `Which version?` and `curls 2`; `kill -SIG "$(cat "$dir/pid")"` | 130, 143, 129; `no_curl`; modes restored; `untouched` |
| `sig-one-cpu` | Linux with `taskset` only: `sig-TERM` with prefix `taskset -c 0` | same |
| `update` | after `net update 0.0.99`, `install 0.0.98 "$(root_of update)"`, then `open` | the menu shows `Update to 0.0.99`; Enter; `default` names v0.0.99 and v0.0.98 is still there |
| `current` | 0.0.99 preinstalled | `Nothing to do, exit`; Enter; exit 0; `find` of the root with sizes and times is the same before and after |
| `reinstall` | 0.0.99 preinstalled plus a file `mark` in its directory; 4 | exit 0, `mark` gone, `no_scratch` |
| `no-latest` | touch `nolatest` | `latest (could not check)`; Customize, `Type a version`, `0.0.98`; installs it |
| `offline` | touch `offline`; Enter | exit 1; `Could not resolve host` on the pane; no `toolchains/v*`; `no_scratch` |
| `yes` | `-y` | the summary's menu never appears in `raw`; exit 0; PATH line written |
| `mono-screens` | prefix `env NO_COLOR=1`, cancel with q | no `sgr_colour` in `raw`, and `enter-all`'s `raw` has it |
| `narrow` | 50x24 | `▲ Blood`, no `█▀▙`; Enter installs |
| `short` | 80x19 with `--no-modify-path` | plain lines, no panel, exit 0 |
| `box-22`, `box-21` | 100x22 and 100x21, Enter | the box line `✓ Installed blood` in the first; not in the second, which shows `✓ Publish`; the notices in both |
| `pipe` | the pane runs `sh` with the script on a pipe and `</dev/tty` on the binary, as `shim/install.sh` does: `echo x \| sh -c 'exec ... "$bin" ... </dev/tty'` | the summary appears and q exits 130 |

  `install` takes its root and archive from `lib.sh` and writes the receipt for `anomalyco/blood`, which is what `installed_version` compares.

- [ ] **Step 3: Run it three times.** `timeout 590 tests/e2e/display.sh build/hemo`. Expected: exit 0 and the same `ok:` lines each time, no process left (`pgrep -f "$work"` prints nothing). If the script needs more than 9 minutes, say so in the report. State the number of `ok:` lines there as well; the lead compares it at the exit checks of waves 4 and 5.
- [ ] **Step 4: Commit.** `git commit -s -m "Test the summary and customize screens in tmux"`

### Task 12: `self` end to end

**Files:** Create `tests/e2e/self.sh` (mode 755). Modify `tests/e2e/run.sh` (add `self` to the list), `tests/e2e/install.sh` (one case).

**Interfaces:**
- Consumes: `lib.sh`, `build/hemo`, the `HEMO_REPO` environment variable.
- Produces: the `self` cases of the spec's "Testing" section.

Report file: `s2-t12-self.md`. As in Task 11, a fault in the program goes into the report, not into `src/`.

- [ ] **Step 1: The fixture.**

```bash
#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)
bin=$(realpath "${1:-$repo/build/hemo}")
. "$repo/tests/e2e/lib.sh"

current=$("$bin" --installer-version | cut -d' ' -f2)
name="hemo-$host.tar.gz"

# fixture NAME TAG [BODY]: an installed copy in $root and a curl that serves release TAG, whose hemo
# is a shell script with BODY. NAME ends up in PATH, so it has no colon.
fixture() {
    root="$work/$1/r" net="$work/$1/net"
    mkdir -p "$root/bin" "$root/toolchains" "$net/pkg"
    cp "$bin" "$root/bin/hemo"
    printf '#!/bin/sh\n%s\n' "${3:-echo hemo ${2#v}}" > "$net/pkg/hemo"
    tar -czf "$net/$name" -C "$net/pkg" hemo
    printf '%s  %s\n' "$(sha "$net/$name")" "$name" > "$net/SHA256SUMS.txt"
    printf '%s' "$2" > "$net/tag"
    cat > "$net/curl" <<'NET'
#!/bin/sh
here=$(dirname "$0")
out='' url=''
while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift 2;; -D) shift 2;; https://*) url=$1; shift;; *) shift;; esac; done
echo "$url" >> "$here/log"
case "$url" in
    */releases/latest) printf 'https://github.com/o/hemo/releases/tag/%s' "$(cat "$here/tag")" ;;
    *.tar.gz) echo $$ > "$here/curl.pid"; [ ! -e "$here/hang" ] || exec sleep 60; cat "$here/${url##*/}" > "$out" ;;
    *) cat "$here/${url##*/}" > "$out" ;;
esac
NET
    chmod +x "$net/curl"
}
# self_exec replaces the shell, so that `self_exec ... &` leaves hemo's own pid in $!.
self_exec() { exec env HEMO_REPO=o/hemo PATH="$net:$PATH" "$root/bin/hemo" self "$@"; }
self() ( self_exec "$@" )
# kept NAME: the installed binary is byte for byte the old one, and no scratch is left.
kept() {
    cmp -s "$bin" "$root/bin/hemo" || fail "$1: the old hemo changed"
    [ "$(ls -A "$root/bin")" = hemo ] || fail "$1: left $(ls -A "$root/bin")"
}
```

- [ ] **Step 2: The cases.**

| Name | Setup | Asserts |
|---|---|---|
| `updated` | tag v9.0.0 | exit 0; output has `Updated hemo $current to 9.0.0`; `$root/bin/hemo --installer-version` prints `hemo 9.0.0`; mode 755; only `hemo` in `bin` |
| `already current` | tag `v$current` | exit 0; `is already the latest version`; the log has one URL; `kept` |
| `wrong digest` | a byte appended to the archive | exit 1; `SHA-256 mismatch`; `kept` |
| `missing entry` | sums that name `other.tar.gz` | exit 1; `kept` |
| `new hemo does not run` | body `exit 3` | exit 1; `does not run`; `kept` |
| `signal during the download` | touch `hang`; `self_exec update &`; wait until `$net/curl.pid` is not empty; `kill -INT`, `-TERM`, `-HUP` in three rounds | 130, 143, 129; curl gone; `kept` |
| `copy outside a root` | run `$bin` itself with `self update` and `self uninstall` | exit 1; `is not installed`; `$bin` still there |
| `deleted while running` | start `self update` with `hang`, remove `$root/bin/hemo`, then remove `hang` and kill the sleeping curl so that the download fails | exit 1; nothing at `$root/bin/hemo`; `bin` is empty |
| `uninstall` | `touch "$root/bin/blood"` | exit 0; the three lines of the spec; `hemo` gone; `blood` and `toolchains` stay |
| `own root` | an installed copy in `$root`; run it with `--plain --skip-checks --version 0.0.99 --archive ... --checksums ...` and no `--root` | installed into `$root`; `$HOME/.blood` absent |
| `usage` | `self`, `self remove`, `self update x`, `--plain self` | exit 1 and the texts from the spec |

- [ ] **Step 3: The case without a terminal,** in `install.sh`, named `no_terminal_no_plain`: run `"$bin" --skip-checks --version 0.0.99 --root "$work/nt" --archive ... --checksums ... </dev/null` without `--plain`, with stdout to a file. Exit 0, plain lines, no escape byte in the file, no line that names `$work/nt/bin` in `$HOME/$rc_file`, `$work/nt/bin/hemo` present. Then the same with `-y` and the fresh root `$work/nt-yes`: `$HOME/$rc_file` has a line that names `$work/nt-yes/bin`. The assertions name the case's own root because all cases of `install.sh` share one `$HOME`, and `path_edit_once` writes a PATH block for another root into that file.

- [ ] **Step 4: Run them three times.** `timeout 590 tests/e2e/self.sh build/hemo && timeout 300 tests/e2e/install.sh build/hemo`. Expected: 11 and 10 `ok:` lines each time.
- [ ] **Step 5: Commit.** `git commit -s -m "Test self update, self uninstall and installs without a terminal"`

### Task 13: README

**Files:** Modify `README.md`.

**Interfaces:** Consumes the usage text (`build/hemo --help`) and the behaviour as built. Report file: `s2-t13-readme.md`.

- [ ] **Step 1: Edits.** Plain sentences, no marketing, no em dashes.
  - *Install:* what the summary screen offers, that Enter accepts it, and that nothing is changed before Proceed. Say that a script or CI job passes `-y`, because a job with a pseudo-terminal would otherwise wait for a key.
  - *What it changes:* add `bin/hemo`, a copy of the installer for later updates, and that `--no-default` leaves it out. Replace the paragraph on the PATH question with the three cases: the summary's line, the `[Y/n]` question on a terminal without screens, and no edit without a terminal unless `--modify-path` or `-y` is given.
  - *Options:* a row for `-y`, `--yes`; the `--root` default with the own-root rule. Every option in `--help` has a row and the reverse.
  - *Update,* a new section: run `hemo` again to update Blood, `hemo self update` to update hemo, and that old toolchains stay on disk.
  - *What is verified:* `hemo self update` compares the archive with the release's `SHA256SUMS.txt`, with the same limit as the toolchain check: it detects damage, not someone who can replace both files.
  - *Notes:* Blood 0.0.19 needs `--release` for `blood run` and `blood test`.
  - *Uninstall:* `hemo self uninstall` removes only hemo; the existing commands remove Blood.
- [ ] **Step 2: Check it against the program.** `diff <(build/hemo --help | grep -oE -- '--?[a-z][a-z-]*' | sort -u) <(grep -oE -- '\`--?[a-z][a-z-]*' README.md | tr -d '\`' | sort -u)`. Explain every difference in the report.
- [ ] **Step 3: Commit.** `git commit -s -m "Document the screens, -y and the self commands"`

---

# Wave 5

### Task 14: Review sweep (Opus)

**Files:** Changes nothing in the repository. Report file: `s2-t14-review.md`.

One read of `git diff af41fa5..build-v1` against the spec, the first spec's safety rules and this plan. The reviewer runs no builds beyond single tests that confirm a finding. Each finding has a file and line, the input that shows it, and a severity: blocks release, should fix, or note.

- [ ] Read the reports `s2-t01` to `s2-t13` first. Collect the changes of form, the failing cases and the "Blood issues".
- [ ] Check by hand what tests cover least: every wait in `session.blood`, `tool.blood` and `self_update.blood` observes a cancel; every channel, sink, descriptor and child is released on every path; the order of `defer`s in `self_update`; no text from the network, a typed field or an existing `bin/hemo` reaches the terminal unsanitised.
- [ ] Check that a reinstall cannot leave the root without a working toolchain, at each point where it can stop.
- [ ] Check the texts and exit codes against the spec, and the panel and result box against `spike/reports/tui-demo.md`, mode 4.
- [ ] Go through the "Spec coverage" table below and confirm each row with a test name.
- [ ] Look for code that can go: a helper with one caller that hides nothing, an unused field, a comment that restates its line.

### Task 15: Fix wave

**Files:** as the findings require.

- [ ] The lead groups the "blocks release" and "should fix" findings into at most three sets with disjoint files, and dispatches one Sonnet implementer per set with the brief, the contracts and its findings. Each fix starts with a test that fails.
- [ ] One commit per set, `git commit -s`, subject naming the behaviour that changed. No second review.

### Task 16: Final exit check (lead)

- [ ] `git -C /home/novusedge/Projects/blood-installer status --short` prints nothing, and `test ! -e /home/novusedge/Projects/blood-installer/blood-lint.json` succeeds.
- [ ] Run the full exit check once with `build/hemo`, then upstream and e2e again with the static binary, `build/pkg/hemo`, which is what a release ships.
- [ ] `git -C /home/novusedge/Projects/blood-installer log af41fa5..build-v1 --format=%B | grep -ciE 'co-authored|generated with'` prints 0.
- [ ] Remove the worktrees and branches of this plan.

## Release checklist (not part of this plan's work)

- Set `HEMO_REPO` in `src/project.blood` and `OWNER/hemo` in `README.md` to the real repository. The release job refuses to publish until the first is done.
- Read the macOS CI job, above all the `pipe` case of `display.sh`. If keys from `/dev/tty` do not arrive there, change the shim to `<&1` as the spec describes, before a release.
- When Blood 0.0.20 exists: install it, run `blood run` and `blood test` without `--release` on a hello world. If they fail to link, 0.0.20 needs the note too, and `DEV_LINK_FAULT_VERSION` becomes a list.
- After the second hemo release: run `hemo self update` from the first to the second on each platform. It cannot be tested before two releases exist.

## Spec coverage

| Spec section | Tasks |
|---|---|
| Entry paths, `-y` | 1, 4, 10, 11, 12 |
| Keyboard under a pipe | 11 (`pipe`), release checklist for macOS |
| Banner, header, panel, theme | 8, 10 |
| Screens and keys, menu, options out, root field | 2, 8, 11 |
| Result box | 4, 8, 11 |
| Installed version, latest version, version list | 3, 2, 10, 11 |
| Reinstall | 5, 2, 11 |
| Signals and background work | 10, 11, 12 |
| Permanent `hemo` | 6, 1 (call), 12 |
| Default root of an installed copy | 1, 12 |
| `self` parsing and usage | 1, 12 |
| `self update`, trust | 9, 10 (signals), 12, 13 |
| `self uninstall` | 6, 1, 12 |
| Note for 0.0.19 | 5 |
| Exit codes | 2, 10, 11, 12 |
| `release.yml` | 7 |
| README | 13 |
| Existing tests that change | 1, 4 |
| Spikes | request channel answered ("Request channel" in Shared contracts), its cancel tested in 11; macOS in CI (clarification 2) |
