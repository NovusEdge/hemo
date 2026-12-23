# Blood v0.0.19 installer spike

All paths are relative to `/home/novusedge/Projects/blood-installer/spike/`.
Every `blood` command ran through `lim.sh` (3 GB cap, `BLOOD_JOBS=2`, prints wall time and cgroup peak). Nothing hit the cap; the highest peak was 1168 MiB (first musl build of a hello world).

**Read Q7 first:** on Arch, `--target x86_64-unknown-linux-musl` silently produces a static glibc binary unless `BLOOD_MUSL_SYSROOT` is set.

| Q | Verdict |
|---|---|
| Q1 packages from outside upstream | WORKS |
| Q2 inline TUI | WORKS |
| Q3 child process and env | WORKS |
| Q4 verify and unpack | WORKS |
| Q5 atomic symlink, file lock | WORKS |
| Q6 cpuinfo, tool versions | WORKS |
| Q7 static musl | WORKS WITH CAVEAT (x86_64), DOES NOT WORK (aarch64 on this host) |
| Q8 surprises | one link bug, three diagnostic problems |

## Q1. Dependencies from outside the upstream repo

Verdict: **WORKS**

```
../lim.sh blood new q2 --name app
# edit package.blood (below)
../lim.sh blood pkg lock
../lim.sh blood build app.main -o q2bin
```

Program: `q2/`. Working manifest, in full:

```
Package {
    name: "app"
    version: "0.1.0"
    entry: "app.main"
    ffi: Ffi {}
    deps: [
        Dep { name: "tui", source: .Blood, caps: [.Env], allow_ffi: true }
        Dep { name: "terminal", source: .Blood, caps: [.Env], allow_ffi: true }
    ]
}
```

- `source: .Blood` fetches `https://github.com/anomalyco/blood.git` at the compiler's tag.
- `package.lock` has 6 entries (ansi, fuzzy, terminal, tui, ui.doc, ui.tokens), each with url, version `0.1.0`, commit `2d107f137191b2c89b36998034017627a48fbf34` (upstream v0.0.19 HEAD), blake3 hash and path. `ref: "refs/tags/v0.0.19"` is recorded on the two direct deps only.
- `blood pkg add` without flags exits 3 with "authority approval required (no files modified)" and prints the `Dep`/`Grant` lines to paste.
- With both `tui` and `terminal` direct, a `grants:` entry for `terminal` is rejected (`q8/grant/g`): ``pkg: `terminal` exceeds its package.blood edge: a direct dependency's authority stays on its Dep edge, not a grant``. Put the authority on the `Dep` lines only.

| Measure | Value |
|---|---|
| lock, cold (empty XDG_CACHE_HOME) | 6.8 s, 17 MiB peak, 8.4 MB fetched |
| lock, git cached | 1.2 s |
| first build | 26.5 s, 351 MiB |
| cold build again (`.blood` and object cache removed) | 5.9 s, 371 MiB |
| no-change rebuild | 60 ms |
| relink after deleting the binary | 0.8 s |
| `.blood/` store | 109 MB |
| `q2bin` (glibc, default x86-64-v3, stripped) | 1,120,584 bytes |

## Q2. Inline TUI

Verdict: **WORKS**

```
script -qec './q2bin' /dev/null
./q2bin >plain.out
tmux -L spike new-session -d -x 80 -y 12 "./q2bin; echo rc=$?; sleep 3"; tmux -L spike capture-pane -p
```

Program: `q2/main.blood`.

- rc=0, `stty -g` identical before and after, cursor restored (`?25h`), no alternate screen. Earlier scrollback is preserved and the final frame stays in it.

```
✓ Download
⠋ Verify
  Unpack
██████████████████████████▋░░░░░░░░░░░░░░░░░░░░
```

- Without a TTY, `tui.run` returns in about 4 ms with a nonzero status and writes nothing. Check `std.sys.Stdio.is_tty(0) && std.sys.Stdio.is_tty(1)` first and print plain lines otherwise.
- `.Quit` returns before rendering, so the worker waits 200 ms after the last progress message before sending `.Done`.
- Ctrl-C was not tested.

```blood
fn run_tui() -> i32 needs { terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys, std.os.Libc, std.os.ExitCleanup, std.tasks.Tasks, std.sys.Env } {
    let config = tui.RunConfig { alt_screen: false, inline_rows: 4, mouse: false, title: "install" }
    let rt = tui.Runtime.new<Msg>(80, 4, ui.tokens.Theme.Dark, terminal.caps_from_env(), config)
    let wake = terminal.WakeChannel.open()
    let inbox = std.sync.Channel.new<Msg>(64)
    let sink = inbox.sink()
    let waker = wake.waker()
    let state = State {}
    let status: i32 = 0
    scope {
        let task = fork { try { worker(sink, waker)? } catch { std.tasks.Cancelled {} => () } }
        status = tui.run(mut rt, mut state, config, wake, inbox, draw, update, on_event)
        std.tasks.Task.cancel(move task)
    }
    std.sync.Sink.release<Msg>(move sink)
    std.sync.Channel.release(move inbox)
    terminal.WakeChannel.close(move wake)
    status
}

// worker side, per update:
let _ = sink.try_send(msg)
let _ = waker.wake()

// view and update signatures
fn draw(mut s: State, mut v: tui.View<Msg>)
fn update(mut s: State, move msg: Msg) -> tui.Action          // .Redraw | .Quit | .None
fn on_event(mut _s: State, _ev: terminal.Event, _rx: [u8]) -> tui.Action

v.col(tui.Box { width: .Fill }) { v =>
    v.text("$mark $name")                                     // mark: "✓" or tui.kit.spinner_glyph(frame, .Braille)
    v.progress(tui.ProgressOptions { permille: s.permille })
}

// main
provide { std.sys.Host, std.os.Libc, std.os.ExitCleanup, terminal.HostSys, terminal.TermWakeCtlSys, terminal.TermWakeSys, std.tasks.Tasks = std.tasks.PoolTasks } { ... }
```

## Q3. Child process, environment, working directory

Verdict: **WORKS**. There is a non-blocking API (`std.sys.spawn_io`), so no forked task is needed.

```
../lim.sh blood build q3.main -o q3bin
./q3bin download https://github.com/anomalyco/blood/releases/download/v0.0.19/blood-0.0.19-linux-x86_64.tar.gz ../dl/blood-0.0.19-linux-x86_64.tar.gz
BLOOD_DB=/nonexistent BLOOD_HOME=/nonexistent BLOOD_STD_STORE=/nonexistent ./q3bin smoke $HOME/.blood/bin/blood $PWD/cwd
```

Program: `q3/main.blood`.

- The archive download (125,343,511 bytes) took about 5.1 s, 26 size polls, exit code(0), 127 MiB peak.
- The child saw cwd `q3/cwd`, only `BLOOD_TOOLCHAIN=local` and `BLOOD_TOOLCHAIN_AUTO=0` of the `BLOOD_*` variables, and printed `blood 0.0.19 (#5e13f0cd, store vintage #c0ae8ad1)`.
- An `http://` URL gave `curl: (1) Protocol "http" is disabled` and exit code(1).
- The abort path was not exercised.

```blood
fn watch(mut child: std.sys.IoChild, out: str) -> u64 needs { std.sys.Fs, std.sys.Stdio } fails { std.sys.IoError } {
    let polls: u64 = 0
    while child.try_wait()? is .None {
        // stat `out` here and report progress
        polls += 1
        let _ = child.wait_within(200_000_000)?      // nanoseconds
    }
    polls
}

let cmd = std.sys.command("curl")
for a in ["-fsSL", "--proto", "=https", "-o"] { std.sys.arg(mut cmd, a) }
std.sys.arg(mut cmd, out)
std.sys.arg(mut cmd, url)
let child = std.sys.spawn_io(cmd, std.sys.SpawnOptions.piped())?
child.close_stdin()
let watched = try watch(mut child, out)              // must be bound before `match`
let polls = match move watched { .Ok(n) => n, .Err(e) => { child.abort()  fail e } }
let done = child.close()?                            // std.sys.Output { status, stdout, stderr }
done.status is .Code { code: 0 }                     // `==` with a struct literal needs parentheses in `if`
```

Environment: `cmd.env = .Some(list)` replaces the whole environment, so build the list from the parent's. `std.sys.in_dir` sets the directory.

```blood
let out: Vec<str> = []
for e in std.sys.Env.vars_bytes() {
    let key = e.key.clone().to_str()?                // fails std.Malformed
    let value = e.value.clone().to_str()?
    // skip the keys being dropped or overridden
    out.push("$key=$value")
}
out.push("BLOOD_TOOLCHAIN=local")

std.sys.in_dir(mut cmd, cwd)
cmd.env = .Some(out)
let done = std.sys.Process.run_status(cmd)?
```

## Q4. Verify and unpack

Verdict: **WORKS**

```
./q3bin download .../SHA256SUMS.txt ../dl/SHA256SUMS.txt
../lim.sh blood build q4.main -o q4bin
../lim.sh ./q4bin ../dl/blood-0.0.19-linux-x86_64.tar.gz ../dl/SHA256SUMS.txt $PWD/../q4-out
tar -xzf ../dl/blood-0.0.19-linux-x86_64.tar.gz -C ../q4-tarout
diff -r ../q4-out ../q4-tarout
(cd DIR && find . -printf '%p %m %T@\n' | sort)      # both, then diff
```

Program: `q4/main.blood`. Manifest: `Package { name: "q4" version: "0.1.0" entry: "q4.main" deps: [Dep { name: "tar", source: .Blood }] }`.

- SHA-256 matched.
- 86 entries (67 regular files, 19 directories). `diff -r` found nothing. Mode and mtime were identical on every entry; the only differing line was the destination directory itself, which the archive does not contain.
- Every entry in the real release has mtime 0.000000000, so a synthetic pax archive (`q4-synth/`) covered nanoseconds: modes 600/700/555/444, fractional mtimes, a read-only directory. Content, mode and mtime all matched GNU tar.
- A symlink entry was refused: `refused d/link: not a regular file or directory`, rc=1.
- Uncompressed size is 240,353,280 bytes. The gzip default `max_out` of 64 MiB fails with `Error.OutputTooLarge`; the program uses 1 GiB.

| Measure | Value |
|---|---|
| wall | 1.67 s |
| cgroup peak (includes page cache of the files) | 248 MiB |
| process max RSS | 14 MiB |
| first build | 12.8 s, 221 MiB |

```blood
// streaming SHA-256
let fd = std.sys.Fs.open(path, .Read)?
defer std.sys.Fs.close_quiet(move fd)
let hasher = std.crypto.Sha256.new()
let chunk = std.bytes.Bytes.with_capacity(CHUNK)
while std.sys.Fs.read_some_max(fd, mut chunk, CHUNK)? > 0 {
    hasher.update(chunk.view_of())
    chunk.clear()
}
std.enc.hex_str(hasher.finish())

// gzip into tar, bounded memory
let gz = std.compress.gzip.Decoder.with_options(std.compress.gzip.Options { max_out: MAX_UNPACKED })
let r = tar.Reader.with_options(tar.Options.extract())
// per input chunk:
let (_, produced) = gz.push_bounded(input, STEP_OUT, mut out)?
r.push(out.view_of())
// then call push_bounded with b"" until produced == 0, clearing `out` each time
// at end:
let _ = gz.finish(mut out)?
r.push(out.view_of())
r.expect_end()?

match r.next()? {
    .Entry(h) => ...,                        // h.path, h.kind, h.mode, h.size, h.mtime, h.mtime_nsec
    .Data { at, len } => write(r.buffer()[at..at + len]),
    .EntryEnd => ...,
    .NeedMore | .End => break,
}

// write and restore metadata
std.sys.Fs.make_dir_all(dir)?
let fd = std.sys.Fs.open(path, .CreateNew)?
std.sys.Fs.write_all(fd, data)?
std.sys.set_file_mode(fd, mode)?
let mtime: std.sys.FileTime = .At { value: std.time.Timestamp { ns: h.mtime * 1_000_000_000 + h.mtime_nsec.to_i64() } }
std.sys.Fs.set_times_fd(fd, .Omit, mtime)?
// directories: same two calls on an fd opened .Read, after all entries, deepest first
```

The program checks paths only through `tar.Options.extract()` and `.CreateNew`. Hostile path traversal was not tested.

## Q5. Atomic symlink replace and exclusive lock

Verdict: **WORKS**

```
../lim.sh blood build q5.main -o q5bin && ./q5bin
```

Program: `q5/main.blood`.

```
current -> v1
current -> v2
first descriptor: locked
second descriptor: refused Resource temporarily unavailable
flock(1) from another process while held: code(1)
```

```blood
let staged = "${link}.new-${std.sys.Process.pid()}"
std.sys.Fs.symlink(target, staged)?
errdefer { let _ = try std.sys.Fs.remove(staged) }
std.sys.Fs.rename(staged, link)?

let fd = std.sys.Fs.open(path, .ReadWriteCreate)?
defer std.sys.Fs.close_quiet(move fd)
std.sys.Fs.lock(fd, .ExclusiveNonBlocking)?          // held until fd closes; .Exclusive waits
```

`std.sys.Fs.with_lock(path, mode) { ... }` also exists (read in `std/sys/fs.blood`, not run).

## Q6. /proc/cpuinfo, ldd, clang

Verdict: **WORKS**

```
../lim.sh blood build q6.main -o q6bin && ./q6bin
```

```
cpuinfo stat len=0
flags line: 1051 bytes, avx2=true
glibc 2.44
clang 23.1.5
```

`std.sys.Fs.read_text` reads the zero-size procfs file correctly. Program: `q6/main.blood`.

```blood
for line in std.sys.Fs.read_text("/proc/cpuinfo")?.lines() {
    if line.starts_with("flags") { return line.clone() }
}

let cmd = std.sys.command(program)
std.sys.arg(mut cmd, "--version")
let out = std.sys.Process.run(cmd)?.stdout           // also fails std.sys.Nonzero
// ldd: last word of line one. clang: the word after "version".
```

## Q7. Static musl

Verdict: **WORKS WITH CAVEAT** for x86_64, **DOES NOT WORK** for aarch64 on this host.

```
mkdir -p q7/sysroot/usr/lib
ln -s /usr/lib/musl/lib q7/sysroot/usr/lib/x86_64-linux-musl
ln -s /usr/lib/musl/include q7/sysroot/usr/include
BLOOD_MUSL_SYSROOT=$PWD/q7/sysroot BLOOD_CPU=generic ../lim.sh blood build app.main --target x86_64-unknown-linux-musl -o ../q7/q2-musl
```

(The `include` link was added up front; a sysroot without it was not tried.)

| Program | glibc default | musl generic | after `strip` |
|---|---|---|---|
| q2 (TUI) | 1,120,584 | 1,173,072 | 1,173,072 |
| q3 (child) | 485,704 | 542,288 | 542,288 |
| q4 (unpack) | 428,360 | 489,032 | 489,032 |
| q5 | 473,416 | 534,096 | not measured |
| q6 | 473,416 | 530,000 | not measured |

- `file`: `ELF 64-bit LSB executable, x86-64, statically linked, stripped`. `ldd`: `not a dynamic executable`. No `GLIBC_` strings, no `ymm` instructions in q2 to q4.
- Release builds are already stripped.
- Reruns behaved the same: q2 under tmux and `script`, and redirected; q3 download and smoke; q4 extract compared equal to GNU tar in content, mode and mtime (1.69 s); q5 output identical.
- q6's musl binary printed the same four lines as the glibc build.

aarch64, `--target aarch64-unknown-linux-musl`:

```
error: native link failed for q4.main -> ../q7/q4-arm64
link aarch64-unknown-linux-musl: exited 1
missing musl CRT or static libc for aarch64-unknown-linux-musl: install musl-dev (Debian/Ubuntu) or set BLOOD_MUSL_SYSROOT to a musl sysroot containing usr/lib/aarch64-linux-musl/crt1.o and libc.a
```

Codegen got as far as the link. No aarch64 musl sysroot or `ld.lld` is installed (`qemu-aarch64` is), so a release job needs an aarch64 sysroot or a native arm64 runner.

## Q8. Surprises and bugs

### Bug 1: musl target silently links static glibc (Arch)

Repro: `q8/musl/` (hello world), with `musl` 1.2.6-2 and glibc 2.44 installed.

```
env -u BLOOD_MUSL_SYSROOT blood build p.main --target x86_64-unknown-linux-musl -o hello
ok: built p.main -> hello
$ file hello
hello: ELF 64-bit LSB executable, x86-64, version 1 (SYSV), statically linked, for GNU/Linux 4.4.0, stripped
$ strings hello | grep -c GLIBC_
7
```

No warning. 874,424 bytes, against 148,984 with a correct sysroot (0 `GLIBC_` strings).

Cause: `compiler/drive_core/toolchain/link_exec.blood:108-111`. With `BLOOD_MUSL_SYSROOT` empty and `/lib/ld-musl-x86_64.so.1` present (Arch ships it), `/usr/lib` is added to the search list. On Arch that directory holds glibc's `crt1.o` and `libc.a`, which pass the existence check.

For the installer's release build: set `BLOOD_MUSL_SYSROOT` or build where `/usr/lib/x86_64-linux-musl` exists, and fail CI if `strings` finds `GLIBC_`.

### Diagnostic 2: bare `e =>` over two error types

Repro: `q8/catchmulti/`. A `try` body raising enum `A` and enum `B`, caught by `e => std.sys.Stdio.write_out("caught ${e}\n")?`.

```
[check] rejected type_mismatch: a place this arm binds is used as a value but never raised — add `?` or `fail` where it is passed on (p.main) at main.blood:18:48 (expr 13)
18 |         e => std.sys.Stdio.write_out("caught ${e}\n")?,
```

The message does not say the problem is that two types are raised. With one type it compiles (`q8/catch/`). Workaround: convert each call's error in its own small function.

### Diagnostic 3: `errdefer` that consumes a value, then a fallible consume

Repro: `q8/errdefer/`.

```blood
let token = Token { n: 1 }           // linear
errdefer Token.drop_it(move token)
step()?
Token.finish(move token)?            // fails { Bad }
```

```
[access] rejected use_after_move: use of moved value `token` (moved at expr 5) — `.clone()` `token` before moving it (p:p.run) at main.blood:20:33 (expr 5)
20 |     errdefer Token.drop_it(move token)
 at main.blood:20:33 (expr 5): `token` moved here
20 |     errdefer Token.drop_it(move token)
```

Rejecting is right (if `finish` fails, the `errdefer` would use a consumed value), and the same code with an infallible `finish` passes. The message points only at the `errdefer`, never at the second consume, and suggests cloning a linear value. Hit with `IoChild.abort` then `child.close()?`.

### Diagnostic 4: syntax errors for two ambiguous forms

`q8/matchtry/` and `q8/ifstruct/` (both files now hold the parenthesized, passing form).

```
match try one() {            ->  syntax_error: expected a newline or ';' at main.blood:9:16   (points at the first arm)
if e == E.Code { code: 0 } { ->  syntax_error: expected a newline or ';' at main.blood:8:26
```

`match (try one()) {` and `e == (E.Code { code: 0 })` compile. The messages do not suggest parentheses.

### Other surprises

- Any symlink inside the package directory, at any depth, fails the build: `error: work/current: is a symbolic link, and a load reads only a package's own regular files`. Keep scratch output outside the package.
- An array literal of `str` parameters (`["-o", out, url]`) is rejected (`moved_read_param`); push arguments one at a time.
- A linear value held in a struct field needs an explicit destructuring `dispose` run from `defer`.
- `try f()` where `f` names two failure types is a `type_mismatch`; catch at the call.
- `terminal.caps_from_env()` needs `std.sys.Env`; the diagnostic says so.
- The earlier survey (newer dev commit) does not match v0.0.19: `spawn_io`/`IoChild` and `std.sys.set_file_mode` exist (no FFI needed), and `pkg/tui/README.md` has no "First program" or "Updates from a task" section.
