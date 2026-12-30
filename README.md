# hemo

[![BloodPkg](https://bloodpkg.org/badge/novusedge/hemo.svg)](https://bloodpkg.org/pkg/novusedge/hemo/)

An unofficial terminal installer for the [Blood](https://github.com/anomalyco/blood) toolchain, written in Blood. It is not affiliated with the Blood project.

![hemo installing Blood 0.0.21: the options summary, the menu, the install steps and the result](docs/demo.gif)

The recording plays the download faster than it ran.

## Install

```sh
curl -fsSL https://github.com/NovusEdge/hemo/releases/latest/download/install.sh | sh
```

On a terminal this opens a summary that shows the version, the install location, whether that version becomes the default, and what happens to `PATH`.
The menu under it has these choices:

- Proceed. On a new machine it is selected, so Enter installs the latest Blood with the settings shown.
- Customize installation, which asks for the version, the location, the default and the `PATH` edit.
- Cancel installation. `q`, Esc and Ctrl-C cancel too.

Nothing is changed before you choose to proceed.
The summary needs a terminal for input and output, at least 20 rows and 48 columns, a UTF-8 locale, `TERM` set to something other than `dumb`, and no `--plain`.
Without those, the install starts in plain lines.

In a script or CI job, pass `-y`. A job that has a pseudo-terminal would otherwise wait for a key.

```sh
curl -fsSL https://github.com/NovusEdge/hemo/releases/latest/download/install.sh | sh -s -- -y
```

With other options:

```sh
curl -fsSL https://github.com/NovusEdge/hemo/releases/latest/download/install.sh | sh -s -- --no-modify-path
```

To read the script before running it:

```sh
curl -fsSLO https://github.com/NovusEdge/hemo/releases/latest/download/install.sh
less install.sh
sh install.sh
```

## What it changes

The toolchain goes under `~/.blood`:

- `toolchains/v<version>/`: the installed toolchain.
- `default`: a link to the version in use.
- `bin/blood` and, when the release has it, `bin/blood-dev`: links into `default`.
- `bin/hemo`: a copy of the installer, for later updates. A newer `hemo` or another program already at that path is kept.
- Lock files in `~/.blood` and `~/.blood/toolchains`.

With `--no-default`, only `toolchains/v<version>/` and the lock files are written.

It adds `~/.blood/bin` to `PATH` with a block in one startup file, marked `# hemo:`:

| Shell | File |
|---|---|
| bash on Linux | `~/.bashrc` |
| bash on macOS | the first of `~/.bash_profile`, `~/.bash_login`, `~/.profile` that exists, else `~/.bash_profile` |
| zsh | `.zshrc` in `$ZDOTDIR`, else in `~` |
| fish | `~/.config/fish/conf.d/blood.fish` (under `$XDG_CONFIG_HOME` if set) |

Whether it edits the file depends on how it runs, unless `--modify-path`, `--no-modify-path` or `-y` decides:

- With the summary, the "Add to PATH" line shows the file and starts at yes. Proceeding makes the edit, and Customize can turn it off.
- On a terminal without the summary, such as with `--plain`, it asks `[Y/n]`, and Enter, `y` and `yes` mean yes.
- Without a terminal, nothing is edited.

`-y` means yes, with or without a terminal. `--no-modify-path` overrides it.
For other shells, or a path with characters outside `A-Za-z0-9_./+@-`, it prints the line for you to add.

## Options

| Option | Environment variable | Meaning |
|---|---|---|
| `--version VER` | `BLOOD_VERSION` | install exact `X.Y.Z` version, or `latest` (default) |
| `--repo OWNER/REPO` | `BLOOD_TOOLCHAIN_REPO`, then `BLOOD_RELEASE_REPO` | GitHub release repository (default `anomalyco/blood`) |
| `--root DIR` | `BLOOD_HOME` | toolchain root (default: the root this `hemo` is installed in, else `~/.blood`) |
| `--archive FILE` | | install from a local `.tar.gz`; needs `--checksums` and an exact `--version` |
| `--checksums FILE` | | local `SHA256SUMS.txt` to verify `--archive` against |
| `--no-default` | | install into `toolchains/v<version>` only, with no links, no `PATH` edit and no copy of `hemo` |
| `-y`, `--yes` | | install with the given or default options, without the summary |
| `--plain` | | plain line output even on a terminal |
| `--modify-path` | | edit the shell startup file without asking |
| `--no-modify-path` | | never edit the shell startup file |
| `--skip-checks` | | skip the machine checks |
| `--installer-version` | | print the installer's own version |
| `-h`, `--help` | | show help |

A command-line option overrides its environment variable. `BLOOD_CC` names the C compiler that the machine check looks at.
The install script unpacks the installer under `$TMPDIR`, or under `~/.cache` if programs cannot run there.

## Update

To update Blood, run `hemo` again, or `~/.blood/bin/hemo` if that directory is not on your `PATH`.
The summary shows the installed and the latest version. Its first choice is "Update to `<version>`" when there is a newer one.
When you have the latest, it is "Nothing to do, exit", and a fourth choice reinstalls that version.
Older toolchains stay on disk.

To update `hemo` itself:

```sh
hemo self update
```

It replaces the installed `hemo` with the newest release of `NovusEdge/hemo`, if that is newer.
It works only on the copy in a root's `bin`, not on one you built or unpacked elsewhere.

## Requirements

Supported: Linux x86_64, Linux arm64 and macOS arm64. macOS on Intel is not built or tested.

Releases currently carry binaries for Linux x86_64 and Linux arm64.
macOS arm64 has no prebuilt binary for now, because CI does not build it at the moment.
You can [build from source](#build-from-source) there, but CI does not test that.

On Linux x86_64 and Linux arm64, CI builds `hemo` and runs its unit tests, most of the test cases for Blood's install script and the end to end tests.
No one has run `hemo` by hand on macOS or on an arm64 machine.

`curl` is required.

| Platform | Needs | If missing |
|---|---|---|
| Linux | glibc 2.27 or newer (musl systems are not supported) | stops |
| Linux | glibc 2.29 or newer | warns: native tests that need their own directory fail |
| Linux x86_64 | CPU with `avx2`, `bmi2`, `fma` | stops |
| Linux arm64 | CPU with `asimddp`, `atomics` | stops |
| Linux | clang 16 or newer (`$BLOOD_CC` or `clang`) | warns |
| macOS | 15 or newer | the install script stops |
| macOS | Xcode command line tools | warns |

The glibc and CPU limits were taken from Blood 0.0.19.
When you install a newer Blood, they only warn, and the installed `blood --version` run decides.

## What is verified

- The install script holds the SHA-256 of the installer's release archive, and checks it before unpacking and running it.
- The toolchain archive is checked against the release's `SHA256SUMS.txt` before it is unpacked.
  That file arrives over the same connection as the archive, so it detects a damaged download
  and does not protect against someone who can replace both.
- `hemo self update` checks the new archive against that release's `SHA256SUMS.txt` before unpacking it, with the same limit:
  it detects damage, not someone who can replace both files.

## Notes

- Blood 0.0.19 needs `--release` for `blood run` and `blood test`, because its dev-profile standard library does not link.

- `blood update` manages only an install under `~/.blood`, not one made with another `--root` or `BLOOD_HOME`.
- `latest` here is GitHub's latest release, which can be newer than the stable version `blood update` reads.

## Uninstall

To remove only `hemo`:

```sh
hemo self uninstall
```

Blood and your startup files stay as they are.

To remove Blood, along with the `hemo` inside its directory:

```sh
chmod -R u+w ~/.blood && rm -rf ~/.blood
```

Then delete the block that starts with `# hemo:` from your shell startup file.
For fish, the block is in `conf.d/blood.fish` under your fish config directory, and you can delete the whole file if the block is all it holds.

## Build from source

With Blood 0.0.21 and clang, in a clone of this repository:

```sh
blood pkg fetch
blood build installer.main -o build/hemo
```

The first command gets the packages `hemo` depends on. A new clone does not have them, and the build stops without them.

## Licence

MIT, see [LICENSE](LICENSE).
The binary also contains third-party code, listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
and [UNICODE-LICENSE.txt](UNICODE-LICENSE.txt).
