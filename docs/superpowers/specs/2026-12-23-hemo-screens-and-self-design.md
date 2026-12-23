# hemo screens, updates and self commands: design

Date: 2026-12-23. Status: approved by the owner on 2026-12-23. Plan: `docs/superpowers/plans/2026-12-23-hemo-screens-and-self.md`.

## Purpose

The second stage of `hemo`, the unofficial Blood installer. It adds three things to what `build-v1` does today:

- a summary screen with a Customize path, shown before anything is installed;
- the installed and latest versions on that screen, so the same command updates Blood;
- a permanent copy of `hemo` in `<root>/bin`, with `hemo self update` and `hemo self uninstall`.

It extends [the first spec](2026-12-23-blood-installer-design.md), called "the first spec" below. Everything there about validation, locks, cancelling, unpacking and publishing still holds, except where "Changes to the first spec" says otherwise. The first spec calls the tool `blood-install`; the binary and error prefix are now `hemo` and `hemo: `.

**Success.** On a terminal, `curl ... | sh` followed by Enter installs the latest Blood. A later bare `hemo` offers the update when there is one. Without a terminal, every command line that works today still installs the same toolchain with the same steps; it also leaves the permanent `hemo` and prints the 0.0.19 note where that applies.

## Out of scope

Removing Blood or old toolchains, choosing between installed toolchains (`blood toolchain` does both), a `hemo` update check on the summary, and `--native`.

## Entry paths

"Terminal" means that stdin and stdout are both terminals. "Display-capable" adds: `TERM` set and not `dumb`, a UTF-8 locale, at least 20 rows and 48 columns, and no `--plain`.

| Situation | Screens | Display | PATH choice when neither PATH option is given |
|---|---|---|---|
| display-capable | yes | TUI | the summary's line, preset to yes |
| display-capable, `-y` | no | TUI, opening on the install screen | yes |
| terminal, not display-capable | no | plain | the plain-text `[Y/n]` question, as today |
| not a terminal | no | plain | no edit; the line is printed, as today |
| `-y`, not display-capable or not a terminal | no | plain | yes |

`-y` means "accept what the summary would have proposed", with or without a terminal. `--no-modify-path` still wins over it.

### Keyboard under `curl ... | sh`

The shim already does what this needs, so it does not change. It runs the binary with stdin from `/dev/tty` when `(exec </dev/tty) 2>/dev/null` succeeds, and from `/dev/null` otherwise. The test opens the device, so it is false both without a controlling terminal and when the device cannot be opened. With `/dev/null` as stdin there are no screens, and the install runs as it does today. When stdout is redirected there are no screens either, even though stdin is the terminal.

`pkg/tui` reads descriptor 0 and has no option for another one (`Host.open_options` calls `host_open_fds(0, 1, ...)`). That is enough, because the shim makes `/dev/tty` descriptor 0. On Linux the prototype was driven this way in tmux: its keys worked, Ctrl-C exited 130 and the terminal modes were restored. macOS is not confirmed; see Spikes.

## Screens

One inline `tui.run` session covers the summary, the questions, the install and the finished frame. The frame reserves 22 rows on a terminal that has them and 20 on a shorter one. 20 rows hold every question and the install; the other two are for the result box on the finished frame. The theme's background and text colours are set to the terminal's own, because the stock dark theme paints a dark block.

### Banner and header

The summary shows the banner, drawn in `#dc1f3a` and plain under `NO_COLOR`:

```
 ▗▙▖   █▀▙ █   █▀█ █▀█ █▀▄
▟███▙  █▄▟ █▄▄ █▄█ █▄█ █▄▀
▜███▛  A stupidly fast language for building anything.
  hemo 0.1.0 · unofficial installer
```

The version comes from `INSTALLER_VERSION`. Every other screen, and the summary when the terminal is narrower than the banner's 54 columns, shows one line: `▲ Blood   hemo 0.1.0 · unofficial installer`. The label is part of both forms, because it tells the user that this is not upstream's installer. The 48-column minimum keeps it from being cut off.

### Options panel

The panel is titled "Current installation options" and is at most 70 columns wide. It stays on every screen, through the install and in the finished frame.

| Row | Shows |
|---|---|
| Version | see Update awareness; adds `from <repo>` when the repository is not `anomalyco/blood` |
| Location | the root, with the home directory written as `~`; a path too long for the row is shortened in the middle |
| Make default | `yes` or `no` |
| Add to PATH | `yes (<startup file>)`, `no`, `already on PATH`, or `by hand` when no startup file can be edited |

During Customize, `❯` marks the row being edited, `✓` an answered one and `·` one still to come. `*` marks a value that differs from its default: version `latest`, the root used without `--root`, yes, yes.

### Screens and keys

| Screen | Content | Keys |
|---|---|---|
| Summary | banner, panel, menu | Up and Down move, Enter picks, a digit picks directly, q or Esc cancels |
| Version, 1 of 4 | up to 5 visible rows that scroll: `latest`, the released versions, "Type a version" | Up, Down, Enter; Esc back; q cancels |
| Root, 2 of 4 | text field holding the current root, an error line under it | text, Enter; Esc back |
| Make default, 3 of 4 | yes or no | Left, Right or Space switch; Enter; Esc back; q cancels |
| Add to PATH, 4 of 4 | yes or no, and the file that would be edited | as above |
| Install | panel, the nine steps, the download row | none |
| Finished | the install screen's last frame, with the result box from 22 rows up, then the notices as plain lines | none; the program exits |

- Ctrl-C cancels on every screen. In a text field `q` is a letter.
- Enter on the last question returns to the summary with the first choice selected. Esc on the first question returns there too. Esc from a question discards an unconfirmed edit and keeps earlier answers.
- Question 1 is skipped with `--archive`, because the archive fixes the version. Question 4 is skipped when Make default is no, since there is then no `bin/` to add, and when the directory is already on `PATH` or no file can be edited. The "n of 4" numbers do not change.
- Keys typed during the install, other than Ctrl-C, are ignored, so a double Enter does no harm.
- Cancelling before Proceed prints `Cancelled. Nothing was changed.` and exits 130. Nothing has been written by then: the screens only read.

### Result box

After a successful install, a green box of the panel's width takes the place of the download row. It is drawn when the terminal has at least 22 rows; below that the last frame stays without a box.

```
╭──────────────────────────────────────────────────────────────────╮
│ ✓ Installed blood 0.0.20  in 8.8s                                │
│ Location  ~/.blood/toolchains/v0.0.20                            │
│ Next      source ~/.zshrc && blood --version                     │
╰──────────────────────────────────────────────────────────────────╯
```

- The first line reads `✓ blood 0.0.20 was already installed` when Publish was skipped.
- Next names a command that works in the user's current shell: `blood --version` when the directory is already on `PATH`, the line above when hemo has just edited a startup file, and otherwise the full path of the binary followed by `--version`. A path that a shell would split is quoted.
- The notices are printed below the frame in both cases, because they carry what the box does not: warnings, the PATH line and the 0.0.19 note.
- A failed or cancelled install shows no box.

### Summary menu

| Number | Choice | Shown |
|---|---|---|
| 1 | the first choice, see below | always, preselected |
| 2 | Customize installation | always |
| 3 | Cancel installation | always |
| 4 | Reinstall `<version>`, or Install `<version>` when the installed one is newer | only when the version is `latest`, known, and not newer than the installed one |

The fourth choice goes last so that numbers 1 to 3 never move when GitHub's answer arrives while the user is reading.

| Condition, first match wins | First choice |
|---|---|
| Customize was completed | Proceed with installation |
| version is `latest`, known, and not newer than the installed one | Nothing to do, exit (exit 0) |
| version is `latest`, known, and newer than the installed one | Update to `<version>` |
| no option differs from its default | Proceed with standard installation |
| otherwise | Proceed with installation |

Completing Customize always brings Proceed back. A user whose Blood is current can this way add the PATH line, or get the permanent `hemo`, without a download, because the install skips a toolchain that is already complete.

### What the options become

The screens edit an `Options` record, the one `options.blood` produces. Command-line options and environment variables set its starting values: `hemo --version 0.0.18` opens with 0.0.18, `--no-default` with no, `--modify-path` and `--no-modify-path` with yes and no on the PATH line. Options without a row (`--repo`, `--skip-checks`, `--archive`) pass through unchanged.

Proceed runs `make_plan` again on the final record and then `run_install`. The checks therefore apply to what is installed and not to what was true when the screen opened, and a failure there ends the program with the error and exit 1. If the latest version is known by then, the plan carries that exact version, so the version shown is the version installed. If it is not known, the plan carries `latest` and the Resolve step looks it up as today.

### Root field

The text goes to `make_plan`, which applies the same `resolve_root` rules as `--root`. Two things differ from the command line, because no shell has processed the text:

- `~` alone or a leading `~/` is replaced by the home directory. Any other leading `~` is refused with `only ~/ is understood here`.
- An empty field means `$HOME/.blood`, as `--root ""` does.

A refused root keeps the user on the question, with the error text on the line below the field. An accepted one also refreshes the installed version and the startup file, both of which depend on the root. While the check runs the line reads `checking...` and Enter is ignored.

## Update awareness

**Installed version.** `<root>/default` is read as a link. The version is `X.Y.Z` when the target is exactly `toolchains/vX.Y.Z`, that directory passes `is_complete_toolchain`, and its `.source-repo` names the repository in use. This is the form hemo, install.sh and `blood toolchain default` all write. The installed binary is not run. In every other case nothing counts as installed, including a root that has toolchains and no `default` link; Proceed then still skips the download if the version is there.

**Latest version.** One background task calls the existing `latest_tag` when the summary opens, unless `--archive` was given. "Latest" is GitHub's latest release, which skips pre-releases. The answer must pass `check_version` before it is shown or compared.

| Installed | Latest | Version row when the option is `latest` |
|---|---|---|
| none | waiting | `latest (checking...)` |
| none | 0.0.20 | `0.0.20 (latest)` |
| none | call failed | `latest (could not check)` |
| 0.0.19 | waiting | `installed 0.0.19, checking for updates` |
| 0.0.19 | 0.0.20 | `installed 0.0.19 → latest 0.0.20` |
| 0.0.19 | call failed | `installed 0.0.19, latest unknown` |
| 0.0.20 | 0.0.20 | `installed 0.0.20, the latest version` |
| 0.0.21 | 0.0.20 | `installed 0.0.21, newer than latest 0.0.20` |

With an exact version chosen, the row shows it, preceded by `installed X →` when another one is installed. A failed call is not retried and blocks nothing: Proceed stays available, and the Resolve step reports its own error in full if it fails too.

**Version list.** The first visit to the version question fetches `https://api.github.com/repos/<repo>/releases?per_page=20` through the hardened curl call, with `--max-time 60`. Until it answers, the list holds `latest` and "Type a version". Entries that are pre-releases, or whose tag is not `vX.Y.Z` or `X.Y.Z`, are dropped, so no other text from the reply reaches the terminal. When the call fails, a line says so, typing still works, and the next visit tries again. A typed version passes `check_version`, as `--version` does.

**Old toolchains** stay on disk after an update, as now.

**Reinstall** needs a small engine change. Today a complete toolchain from the same repository skips Download through Publish, and `publish_stage` keeps an existing one, so a reinstall would change nothing. A new `reinstall` field in `Options` and `InstallPlan`, set only by this menu choice, turns off both checks. Publishing then takes the path that exists for an incomplete target: under the install lock the old directory is renamed aside, the new one is renamed in, and the old one is restored if that fails.

## Signals and background work

The mechanism is the first spec's: a watcher opened before anything forks, work in forked tasks inside one `scope`, and a cancel that every wait observes.

| Task | Runs | Ends |
|---|---|---|
| job | root checks as asked, then the install | after the install, or on cancel |
| latest | one `latest_tag` call | after its message |
| versions | the list call, when asked | on cancel |
| signal watcher, ticker | as today | on cancel |

- The callback types of `tui.run` declare no effects, and a callback that waits would freeze the display, so the screens never touch the disk or the network. A key handler puts a request in its state (`Inspect`, `Versions` or `Install`), the closure in `session.blood` forwards it on a channel, and the task answers with a message.
- Each `Inspect` carries a number, and an answer whose number is not the latest is dropped. An answer that arrives after Esc therefore changes nothing.
- Every child goes through `run_child`, which has its own process group and is killed and reaped on cancel. Leaving the scope waits for that, so a signal or a cancel during either network call leaves no curl behind.
- When the TUI is used, with or without screens, the first `make_plan` also runs as a forked job under the watcher, because it can start `zsh`. A wrong option is still reported as a plain error with exit 1 before any screen opens.
- Text from outside is drawn with `text_untrusted` or printed through `sanitize`.

## The permanent `hemo`

After the PATH step of a successful install, hemo copies its own binary to `<root>/bin/hemo`. The path comes from `std.sys.Process.self_path`. The copy is created exclusively under a temporary name in `<root>/bin`, given mode 0755 and renamed into place. A failure is a warning, because Blood is installed by then.

| At `<root>/bin/hemo` | Action |
|---|---|
| nothing | install the copy; notice `Installed hemo 0.1.0 to <root>/bin/hemo` |
| the running binary itself | nothing |
| a regular file that answers `hemo X.Y.Z` to `--installer-version`, older | replace it; same notice |
| the same, equal version | nothing |
| the same, newer | keep it; notice that names its version |
| a regular file that answers anything else within 5 seconds, or does not answer | keep it; warning |
| a symlink, directory or other kind | keep it; warning |

With `--no-default` no copy is made, since that option creates no `bin/` directory. With a custom `--root` the copy goes into that root's `bin`.

**Default root of an installed copy.** When neither `--root` nor `BLOOD_HOME` is given and the running binary is `<X>/bin/hemo` with a real directory `<X>/toolchains`, the default root is `<X>`. Without this rule, `/opt/blood/bin/hemo` would show `~/.blood` as not installed and offer to install there. A copy anywhere else uses `$HOME/.blood` as today.

## `hemo self`

`self` is recognised only as the first argument. The next must be `update` or `uninstall`, and nothing may follow it. `-h` or `--help` in either place prints the usage text. Anything else is an error with exit 1: `self needs update or uninstall`, or the existing unknown-option message. All other arguments are parsed as today, so `hemo --plain self` is an unknown option.

Additions to the usage text:

```
usage: hemo [options]
       hemo self update       Replace this hemo with the newest release
       hemo self uninstall    Remove this hemo; Blood and startup files stay
  -y, --yes          Install with the given or default options, without screens
```

Both commands act on the running binary, and only when it is installed: a regular file `<X>/bin/hemo` beside a real `<X>/toolchains`. Any other copy, such as the temporary one the shim runs, is refused with exit 1: `this hemo runs from <path> and is not installed; run hemo to install it`. Output is plain lines in both cases, with no screens.

### `self update`

1. Validate the repository slug: `HEMO_REPO`, a constant in `project.blood`, or the environment variable of the same name, which exists for tests and is not in `--help`.
2. Resolve the latest tag with `latest_tag`. If it is not newer than `INSTALLER_VERSION`, print `hemo 0.1.0 is already the latest version` and exit 0.
3. Create a private directory `<X>/bin/.hemo-update.<random>`, removed on every exit path. Download `SHA256SUMS.txt` and `hemo-<os>-<arch>.tar.gz` into it with `download_asset`.
4. Compare the archive's SHA-256 with its entry before unpacking, on one descriptor, with the functions of `verify.blood`.
5. Unpack with `unpack_archive`, whose entry rules and limits apply. Run the new binary with `--installer-version`; it must print `hemo <version>`.
6. Set mode 0755, check that the target is still a regular file, and rename the new binary over it.
7. Print `Updated hemo 0.1.0 to 0.2.0 (<X>/bin/hemo)`.

The work runs as one job under the plain-mode signal loop. A signal before the rename leaves the old binary in place, and one after it leaves the new one. Two updates at once use separate directories, and the last rename wins.

**Trust.** The checksum file and the archive come from the same GitHub release over TLS. The comparison detects a damaged download and does not protect against someone who can replace both. Upstream's install.sh has the same model. The shim's digest is stamped into the script and is stronger, but it covers only the first run.

### `self uninstall`

It removes `<X>/bin/hemo` and nothing else, then prints:

```
Removed <X>/bin/hemo.
Blood is still installed in <X>. The README says how to remove it.
Startup files were not changed. A PATH line added by hemo is under "# hemo: <X>/bin".
```

## Note for Blood 0.0.19

When the version just installed or already present equals the constant `DEV_LINK_FAULT_VERSION`, `"0.0.19"`, the closing notes include one line, on terminals and in plain mode:

```
Note: Blood 0.0.19 needs --release for blood run and blood test: its dev-profile standard library does not link.
```

The test is equality, so no later release shows it. hemo writes no wrapper function into a startup file. The note comes before the PATH lines, which stay last.

## Exit codes

| Code | When |
|---|---|
| 0 | installed; "Nothing to do, exit"; `self` command done; hemo already the latest version |
| 1 | any error, including a refused `self` command |
| 130 | Cancel, q, Esc on the summary, Ctrl-C, SIGINT |
| 143, 129 | SIGTERM, SIGHUP |

## Changes to the first spec

| First spec | Now |
|---|---|
| Purpose, Output: tool and error prefix `blood-install` | `hemo` |
| Out of scope: uninstall | still true for Blood; `hemo self uninstall` removes hemo only |
| Behaviour: a complete toolchain skips Download through Publish | true unless Reinstall was chosen |
| Behaviour: `--root` defaults to `BLOOD_HOME`, then `$HOME/.blood` | an installed hemo puts its own root between the two |
| Display: one row per step, plain output when the terminal has fewer rows than the frame | the screens need 20 rows, was 10, and use 22 when the terminal has them; under 48 columns is plain too |
| Cancelling: the install is one forked job | the same job also checks roots; two network tasks run beside it |
| Options | adds `-y`, `--yes` and `self` |
| Downloads: a full install makes four curl calls | true in plain mode; the summary adds its own lookups |
| PATH edit: the question is asked in plain text before the display starts | only on a terminal without screens; otherwise the summary's line replaces it |
| Structure: `main` asks the PATH question; no module waits on the UI | `session.blood` tasks wait for requests from the screens; the install steps still wait on nothing |
| Build and release: no sums file | the release gains `SHA256SUMS.txt` |

## Structure

| File | Change |
|---|---|
| `screens.blood` (new) | the state of the summary and the questions: keys and answers in, a new state and at most one request out. No effects. `screens_options(s) -> Options` gives the result |
| `ui_screens.blood` (new) | draws the banner, header, panel, menu, questions and result box from that state |
| `session.blood` (new) | runs the TUI session: tasks, channels, signals. Takes over `main_run_tui` from `main.blood` |
| `installed.blood` (new) | `installed_version(root, repo) -> Option<str>` |
| `tool.blood` (new) | the running copy: `tool_root(path) -> Option<str>`, `place_tool(root)`, `remove_tool(path)` |
| `self_update.blood` (new) | `self_update(path, repo, env)` |
| `options.blood`, `plan.blood` | `-y`, `self`, the `reinstall` field, two new `Command` variants, and `tool_root` as the starting root when `BLOOD_HOME` is unset |
| `release.blood`, `fetch.blood` | parse and fetch the version list |
| `ui_tui.blood` | the step list is drawn under the panel; new size limits and theme |
| `install.blood` | three edits: honour `reinstall`, call `place_tool`, add the 0.0.19 note |
| `publish.blood` | one edit: honour `reinstall` |
| `errors.blood`, `project.blood` | one error enum for `tool` and `self_update`; the constants above |
| `main.blood` | choose the entry path, dispatch `self` |

`root`, `checks`, `child`, `verify`, `unpack`, `smoke`, `default`, `shellrc`, `locks`, `tree` and the shim do not change. The Resolve step reports the version it settled on as a new event, which the result box and the panel show and `ui_plain` ignores. The nine steps, their order and their locks do not change.

`release.yml` changes in two ways. It writes `SHA256SUMS.txt` over the three archives and uploads it to the draft with them, and it refuses to publish when `HEMO_REPO` differs from `$GITHUB_REPOSITORY`. The second check stops a release that still has the placeholder. The README gains the screens, `-y`, the permanent copy and `self`.

## Testing

**Unit tests.** `screens`: each key on each screen, the menu tables row by row, selection kept when the latest version arrives, preset options, skipped questions, stale answers dropped, `~` handling, options out. `ui_screens`: frames at 80x24 and 50x24, a control sequence in a root and in a repository name. `installed`: a valid link, a foreign target, an incomplete toolchain, another repository. `release`: a list with pre-releases, odd tags and broken JSON. `tool`: every row of the placement table, `tool_root`. `options`: `self` in and out of first place, `-y`.

**Terminal tests** in tmux, extending `tests/e2e/display.sh`, with a fake curl:

| Case | Asserts |
|---|---|
| bare Enter | installed, PATH line written, exit 0, terminal modes restored |
| customize, then proceed | the chosen root, version and answers took effect |
| customize, back to the summary, proceed | the defaults took effect |
| bad root | the error is shown, and a corrected root is accepted |
| cancel by menu, q, Esc and Ctrl-C | exit 130 and an untouched root and home |
| SIGINT, SIGTERM, SIGHUP with a hanging curl, on the summary and on the version question | exit code, no curl left, modes restored; once pinned to one CPU on Linux |
| update available; already current; reinstall | the menu text, `default` moved; exit 0 with no change; the directory was replaced |
| latest call fails | the row says so, a typed version installs |
| `-y`; `NO_COLOR`; 50 columns; 19 rows | no screens; no colour codes; one-line header; plain output |
| 22 rows; 21 rows | the result box; the last frame without it, and the notices in both |
| stdin from `/dev/tty` under a pipe | the shim's path reaches the summary |

**No terminal.** `tests/e2e/install.sh`, `cancel.sh`, `tests/network.sh` and the 26 upstream cases use `--plain` and stay as they are. They also guard the engine edits. One new case runs without `--plain` and with stdin from `/dev/null`.

**`self` tests.** The binary is copied to `<root>/bin/hemo`, and a fake curl in the style of `fetch_tests.blood` serves a release: updated, already current, wrong digest, missing entry, new binary that does not run, signal during the download, a copy outside a root, uninstall. Every failure must leave the old binary byte for byte and no `.hemo-update.*` directory.

**Existing tests that change.** The `full`, `mono` and `ctrlc` cases of `display.sh` need `-y`. Its three `[Y/n]` cases run under `--plain`. The row limit in `ui_tui_tests.blood` changes from 10 to 20.

An update from one real hemo release to the next can be tested only once two releases exist.

## Build order

**First, one shared commit:** the new `Options`, `InstallPlan` and `Command` members, the parser and usage text, the error enum, the constants, `tool_root` and the default-root rule that uses it, a `place_tool` that does nothing, its call in `install.blood`, and the dispatch in `main.blood` to a stub of each `self` command. After it the two lanes touch different files.

| Lane | Files |
|---|---|
| A: screens and update awareness | `screens`, `ui_screens`, `session`, `installed`, `ui_tui`, `release`, `fetch`, `main`, the `reinstall` and note edits in `install` and `publish`, `display.sh` |
| B: permanent command and `self` | `tool`, `self_update`, `release.yml`, a new `tests/e2e/self.sh` |

Lane B uses `latest_tag` and `download_asset` as they are now, so it does not wait for lane A. The README and the full test run come after both are merged.

## Spikes

The first is open and is checked by CI on macOS. The second is answered.

1. **macOS and `/dev/tty`.** Open. Blood waits for keys on macOS with `poll` and `kqueue`. Neither is known to work on the `/dev/tty` device there, as opposed to the real terminal device. Run the prototype with `</dev/tty` in a pseudo-terminal on the macOS CI runner. If it fails, the shim uses the terminal on stdout as stdin (`<&1`) when stdout is a terminal. The display in `build-v1` has the same exposure.
2. **Request channel.** Answered: yes. The key handler given to `tui.run` may capture the sink of a channel and call `try_send`, and a forked task receives the request. The evidence is in `spike/reports/spike-request-channel.md`, and the pattern with its limits is under "Request channel" in the plan.

## Open questions

Each has a recommendation, which the text above already follows.

| Question | Recommendation | Cost if wrong |
|---|---|---|
| What is the hemo repository slug? It does not exist yet. | Keep `HEMO_REPO = "OWNER/hemo"` until it does | one constant and the README; the release job catches a mismatch |
| May Reinstall change the install engine? Without that it downloads nothing. | Yes, two conditions | drop the choice and the field |
| Does `-y` edit the startup file, even without a terminal? The summary's default is yes, but today's default without a terminal is no. | Yes, `-y` accepts the summary's defaults | one condition; until then a script using `-y` gets an unwanted PATH line |
| Does `[Y/n]` stay on a terminal without screens? The design says both "removed on terminals" and "`--plain` behaves as today". | Keep it there, since no summary line replaces it | delete `path_question` and three tests |
| Should an installed hemo default to its own root? The design does not say. | Yes | one rule in `options.blood` |
| Should a CI job that has a pseudo-terminal skip the screens? It would wait for a key, as it waits at `[Y/n]` today. | No detection; the README tells CI users to pass `-y` | such a job hangs until its timeout; a check of `CI` is one line |
| Does 0.0.20 also need the `--release` note? Not checked. | Test it before the release that contains this work | the constant becomes a list |
