# Blood v0.0.19 cancel spike

Program: `spike/cancel/main.blood` (manifest `spike/cancel/package.blood`, lock copied from q2).
Build, run from `spike/cancel/`: `../lim.sh blood build app.main -o ../cancel-out/app` (first build 33 s, 436 MiB).
Run: `app <plain|tui> <wait|run|lock|poll> <workdir>`.
Drivers: `spike/cancel-out/drive.sh <plain|tui|redir> <block> <INT|TERM|HUP|CTRLC>`, `matrix.sh` (many cases), `race.sh` (one case 30 times). Logs: `cancel-out/runs/<case>/log`.

| Q | Verdict |
|---|---|
| Q1 signal watcher | WORKS WITH CAVEAT |
| Q2 cancel reaches blocked task | wait and poll WORK; `run_status` and blocking lock DO NOT WORK |
| Q3 child cleanup | WORKS WITH CAVEAT (needs `own_group`) |
| Q4 directory and lock cleanup | WORKS |
| Q5 exit codes and terminal state | WORKS |
| Q6 Ctrl-C in TUI | WORKS |
| Q7 delivery under a pty | WORKS |
| Q8 uncancellable cases | two, both avoidable |
| Q9 bugs | one unhelpful diagnostic, one API trap |

## How every case was driven (Q7)

`drive.sh` starts `bash -c 'trap : INT; stty -g > tty.before; app ...; echo $? > rc; stty -g > tty.after; sleep 30'` in `tmux -L cancelspike new-session -d -x 80 -y 12`, waits 1 s, finds the app with `pgrep -f`, then:

- INT, TERM, HUP: `kill -INT|-TERM|-HUP <app pid>` (the process only, not the group).
- CTRLC: `tmux send-keys C-c`. In plain mode the tty sends SIGINT to the foreground group; in TUI raw mode it is a key event.
- redir: plain mode with `> stdout` on the app.
- lock and poll: `flock <workdir>/lock sleep 61.4343` runs as a holder, outside tmux.
- "HUNG" means no exit 3 s after delivery.

`script -qec` was not used.

## Q1. Signals watcher

Verdict: **WORKS WITH CAVEAT** (a watcher cannot be captured by `fork`).

API: `std.sys.Signals.open(Vec<std.sys.Signal>) -> SignalWatcher` (linear), `.wait(w, .Some(ns)) -> Option<Signal>`, `.try_recv(w)`, `w.close()`. There is no async or combinator form; the "race" is a loop that waits on the watcher with a timeout beside a forked job.

```blood
// main: open before the first fork, so pool threads inherit the blocked mask
let signals: Vec<std.sys.Signal> = [.Int, .Term, .Hup]
let w = std.sys.Signals.open(signals)?
// ... run either mode ...
w.close()?

// plain mode
let done = std.sync.Channel.new<u8>(1)
let sink = done.sink()
scope {
    let task = fork {
        let rc = job(dir.clone(), block.clone())
        let _ = sink.try_send(rc)
    }
    loop {
        if poll_signal(w, 100) is .Some(s) { code = (128 + std.sys.Signal.number(s)).to_u8()  break }
        if done.try_recv() is .Ok(rc) { code = rc  break }
    }
    std.tasks.Task.cancel(move task)
}                                            // scope exit joins the job, cleanup included
```

Coexistence with `pkg/terminal`: **the watcher wins while it is open; neither replaces the other.**

- Source: `std/rt/term_exit/signal.blood` (`te_scope`) installs `sigaction` handlers for HUP, INT, QUIT, TERM, TSTP where the disposition was `SIG_DFL`. The Linux watcher (`std/sys/signals.blood`) blocks the signals with `sigprocmask` and reads a `signalfd`. A blocked signal never reaches a handler.
- Running: in TUI mode `SigCgt=00000001080a44ff` (handlers installed) and every thread has `SigBlk=0000000000004003` (HUP, INT, TERM). INT, TERM and HUP went to the watcher and ran cleanup.
- QUIT is not watched, so in TUI mode it goes to term_exit: terminal restored, no installer cleanup (from source, not run).

In TUI mode the main thread is inside `tui.run`, so a second task watches. It cannot capture `w` (see Q9), so it opens its own watcher; `w` in `main` stays open to keep the mask on every thread.

```blood
let watcher = fork {
    if forward_signal() is .Some(code) {     // opens a watcher, waits in 50 ms slices, closes it
        let _ = sig_sink.try_send(.Signal { code })
        let _ = sig_waker.wake()
    }
}
```

The slice loop ends when the scope is cancelled: `std.tasks.sleep(std.time.millis(0))` fails `Cancelled`.

## Q2. What a cancel reaches

`std.tasks.Task.cancel` sets the cancel flag of the task's scope. Only code that checks the flag stops.

| Blocked in | Verdict | Observed | `defer` / `errdefer` |
|---|---|---|---|
| `child.try_wait` + `wait_within` loop | WORKS | exit 25-50 ms after the signal | ran |
| non-blocking lock poll + `std.tasks.sleep(100ms)` | WORKS | exit 25-52 ms | ran |
| `std.sys.Process.run_status` of `sleep 60` | DOES NOT WORK | HUNG on `kill -INT` (plain, TUI) and typed Ctrl-C (TUI), scratch left in place | not run within 3 s |
| `std.sys.Fs.lock(fd, .Exclusive)` | DOES NOT WORK | HUNG in all five cases; after the holder was killed it took the lock, **spawned the child**, then noticed the cancel | ran, late |

- `run_status` in plain mode exits on typed Ctrl-C only because the tty also signals the child (`run_status returned signal(2)`).
- In TUI mode the hang happens after the TUI has closed, so the user sees a dead prompt.
- `wait_within` answers `None` immediately on a cancelled scope without failing (`std/sys/process/capture.blood`, doc comment). A loop needs its own checkpoint or it spins:

```blood
fn watch_child(mut child: std.sys.IoChild) needs { std.tasks.Tasks } fails { std.sys.IoError, std.tasks.Cancelled } {
    while child.try_wait()? is .None {
        let _ = child.wait_within(200_000_000)?
        std.tasks.sleep(std.time.millis(0))?
    }
}
```

## Q3. Child cleanup

Verdict: **WORKS WITH CAVEAT** (spawn with `own_group`).

After every successful cancel `pgrep -fc '^sleep 60.4242$'` went from 1 to 0, for INT, TERM, HUP and TUI Ctrl-C.

```blood
let options = std.sys.SpawnOptions.piped()
options.own_group = true
let child = std.sys.spawn_io(cmd, options)?
child.close_stdin()
let watched: std.Result<(), bool> = try {
    watch_child(mut child)?
    .Ok(())
} catch {
    std.tasks.Cancelled {} => .Err(true),
    std.sys.IoError { .. } => .Err(false),
}
match watched {
    .Ok(_) => { let _ = child.close()? },     // std.sys.Output
    .Err(cancelled) => {
        child.abort()                          // kills the group and reaps
        if cancelled { fail std.tasks.Cancelled {} }
    },
}
```

Why `own_group`: without it a typed Ctrl-C in plain mode also hits the child, and the child's death races the cancel. In the `run_status` case (same group by construction), `./race.sh plain run CTRLC` showed 2 of 30 runs where the job read `signal(2)` as an ordinary return and **carried on to the next step** (`moved on; job: end 0`), with exit code still 130. `./race.sh plain wait CTRLC` without `own_group` was 30/30 clean, so the wait loop's window is smaller but the same design; with `own_group` it was also 30/30. A group kill from outside (`kill -- -pgid`) was not run.

`own_group` means a SIGKILLed installer orphans curl (from the semantics, not run).

## Q4. Directory and lock cleanup

Verdict: **WORKS**, including when run under an already cancelled scope (`Fs` calls ignore the flag).

After each successful cancel: `scratch/` (with `ro/` at mode 0555) gone, `flock -n lock true` succeeds, lock file still present.

```blood
fn chmod_path(path: str, mode: u32) needs { std.sys.Fs } fails { std.sys.IoError } {
    let fd = std.sys.Fs.open(path, .Read)?
    defer std.sys.Fs.close_quiet(move fd)
    std.sys.set_file_mode(fd, mode)?
}
fn unprotect(dir: str) needs { std.sys.Fs } fails { std.sys.IoError } {
    chmod_path(dir, 0o700)?
    for e in std.sys.Fs.list(dir)? {
        if e.kind == std.sys.FileKind.Dir {
            let name = e.name.clone()
            unprotect("$dir/$name")?
        }
    }
}
// cleanup: unprotect(scratch.clone())?  std.sys.Fs.remove_tree(scratch)?

// in the job, in this order, so defers run scratch-last
make_scratch(dir.clone())?
defer remove_scratch(dir.clone())
let fd = std.sys.Fs.open("$dir/lock", .ReadWriteCreate)?
defer std.sys.Fs.close_quiet(move fd)         // releases the lock
```

Poll lock:

```blood
loop {
    let got: bool = try {
        std.sys.Fs.lock(fd, .ExclusiveNonBlocking)?
        true
    } catch {
        std.sys.IoError { kind, path } => {
            if !(kind == std.sys.IoKind.WouldBlock) { fail std.sys.io(kind, path) }
            false
        },
    }
    if got { break }
    std.tasks.sleep(std.time.millis(100))?
}
```

Not tested: whether `remove_tree` fails without the chmod pass; a second signal during cleanup (by design it stays blocked and is dropped at `close`).

## Q5. Exit codes and terminal state

Verdict: **WORKS**.

| Delivery | plain | redir | TUI |
|---|---|---|---|
| INT | 130 | 130 | 130 |
| TERM | 143 | 143 | 143 |
| HUP | 129 | not run | 129 |
| typed Ctrl-C | 130 | not run | 130 |

`stty -g` identical before and after in every completed case; `tmux display -p '#{cursor_flag}'` = 1.

Exit code: no API needed. Keep the code in a variable (TUI: in `State`), let `tui.run` return and restore the terminal, leave the scope so cleanup finishes, close the watcher, then return it from `main() -> u8`. `tui.run` returned 0 in every cancel case, so its status does not say why it ended.

## Q6. Ctrl-C in the TUI

Verdict: **WORKS**.

`pkg/tui/engine/settle.blood` quits on an unhandled Ctrl-C by itself and returns 0, so `on_event` has to record the code.

```blood
fn is_ctrl_c(ev: terminal.Event) -> bool {
    if ev is terminal.Event.Key { code, mods, kind } {
        if kind == terminal.KEY_RELEASE { return false }
        let held = mods & (terminal.MOD_CTRL | terminal.MOD_ALT | terminal.MOD_SHIFT)
        return (held == terminal.MOD_CTRL && (code == 99 || code == 3)) || (held == 0 && code == 3)
    }
    false
}
fn on_event(mut s: State, ev: terminal.Event, _rx: [u8]) -> tui.Action {
    if is_ctrl_c(ev) { s.code = 130  return .Quit }
    .None
}
```

Both paths (this and `.Signal { code }` in `update`) end with `tui.run` returning, then:

```blood
status = tui.run(mut rt, mut state, config, wake, inbox, draw, update, on_event)
std.tasks.Task.cancel(move task)
std.tasks.Task.cancel(move watcher)
```

`tui`'s own matcher also handles non-Latin layouts through `key`/`us_key`; the excerpt does not. Only the plain tmux byte was tested.

## Q8. Uncancellable states and the design that avoids them

| Uncancellable | Use instead |
|---|---|
| `std.sys.Process.run` / `run_status` | `spawn_io` + the poll loop, output from `child.close()`. This includes the smoke test and version probes. |
| `Fs.lock(.Exclusive)` (and `.Shared`) | `.ExclusiveNonBlocking` in a loop with `std.tasks.sleep` |

Two more rules that follow from the flag being checked only at certain calls:

- CPU or file loops (hashing, gunzip, tar entries) need `std.tasks.sleep(std.time.millis(0))?` per iteration. Not exercised here.
- Checkpoint after any step that succeeded, before the next side effect (`std.tasks.sleep(std.time.millis(0))?`).

`cmd.timeout_ns` would bound `run_status`, but does not make it cancellable (not run).

## Q9. Bugs and misleading diagnostics

### 1. Fork capture rejection does not name the capture

`cancel-out/repro/forkwatch/` (`blood build p.main`):

```blood
let w = std.sys.Signals.open(signals)?
scope {
    let task = fork { poll(w) }          // fn poll(w: std.sys.SignalWatcher)
    std.tasks.Task.cancel(move task)
}
```

```
[access] rejected worker_violation: parallel callbacks can only read captures: pass the data workers need and keep pinned state on the caller. Generic captures and direct fork views must be Shareable; values moved across threads must be Portable (p:p.main) at main.blood:17:28 (expr 15)
17 |                 let task = fork { poll(w) }
```

It names neither `w`, its type, nor which of the listed rules failed. In a fork with several captures it points at the `{` only.

### 2. API trap: `wait_within` on a cancelled scope

Documented, but it reports cancellation as `None`, the same value as "still running", so the obvious loop from the first spike (`while child.try_wait()? is .None { wait_within }`) busy-spins after a cancel until the child exits (from the doc comment, not measured).

## Recommended mechanism

1. `main`: open a watcher for INT, TERM, HUP before anything forks; close it last; return the exit code from `main`.
2. Run the install as one forked job in a `scope`. It returns its result through a channel.
3. Plain: main loops on `Signals.wait(w, 100 ms)` and `done.try_recv()`.
4. TUI: a second fork opens its own watcher and posts `.Signal { code }` + wake; `on_event` maps Ctrl-C to code 130; both return `.Quit`.
5. Either way: `Task.cancel(job)` (and the watcher task); scope exit waits for cleanup.
6. Code is `128 + Signal.number(s)`, or 130 for the key, or the job's own result.
7. Job waits only through cancellable calls: `spawn_io` with `own_group`, `try_wait` + `wait_within` + `sleep(0)?`; lock by non-blocking poll; never `Process.run` or a blocking lock.
8. On `Cancelled`: `child.abort()`; `defer`s remove scratch (chmod dirs u+w, `remove_tree`) and close the lock fd.
9. Call `std.tasks.sleep(std.time.millis(0))?` between steps and inside long loops.
