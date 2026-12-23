# blood-installer

An unofficial terminal installer for the [Blood](https://github.com/anomalyco/blood) toolchain, written in Blood. It is not affiliated with the Blood project.

## Install

```sh
curl -fsSL https://github.com/OWNER/blood-installer/releases/latest/download/install.sh | sh
```

With options:

```sh
curl -fsSL https://github.com/OWNER/blood-installer/releases/latest/download/install.sh | sh -s -- --no-modify-path
```

To read the script before running it:

```sh
curl -fsSLO https://github.com/OWNER/blood-installer/releases/latest/download/install.sh
less install.sh
sh install.sh
```

## What it changes

The toolchain goes under `~/.blood`:

- `toolchains/v<version>/`: the installed toolchain.
- `default`: a link to the version in use.
- `bin/blood` and, when the release has it, `bin/blood-dev`: links into `default`.
- Lock files in `~/.blood` and `~/.blood/toolchains`.

It adds `~/.blood/bin` to `PATH` with a block in one startup file, marked `# blood-install:`:

| Shell | File |
|---|---|
| bash on Linux | `~/.bashrc` |
| bash on macOS | the first of `~/.bash_profile`, `~/.bash_login`, `~/.profile` that exists, else `~/.bash_profile` |
| zsh | `.zshrc` in `$ZDOTDIR`, else in `~` |
| fish | `~/.config/fish/conf.d/blood.fish` (under `$XDG_CONFIG_HOME` if set) |

It asks before editing the file, and Enter, `y` and `yes` mean yes. With no terminal and no `--modify-path`, nothing is edited.
For other shells, or a path with characters outside `A-Za-z0-9_./+@-`, it prints the line for you to add.

## Options

| Option | Environment variable | Meaning |
|---|---|---|
| `--version VER` | `BLOOD_VERSION` | install exact `X.Y.Z` version, or `latest` (default) |
| `--repo OWNER/REPO` | `BLOOD_TOOLCHAIN_REPO`, then `BLOOD_RELEASE_REPO` | GitHub release repository (default `anomalyco/blood`) |
| `--root DIR` | `BLOOD_HOME` | toolchain root (default `~/.blood`) |
| `--archive FILE` | | install from a local `.tar.gz`; needs `--checksums` and an exact `--version` |
| `--checksums FILE` | | local `SHA256SUMS.txt` to verify `--archive` against |
| `--no-default` | | install into `toolchains/v<version>` only, with no links and no `PATH` edit |
| `--plain` | | plain line output even on a terminal |
| `--modify-path` | | edit the shell startup file without asking |
| `--no-modify-path` | | never edit the shell startup file |
| `--skip-checks` | | skip the machine checks |
| `--installer-version` | | print the installer's own version |
| `-h`, `--help` | | show help |

A command-line option overrides its environment variable. `BLOOD_CC` names the C compiler that the machine check looks at.
The install script unpacks the installer under `$TMPDIR`, or under `~/.cache` if programs cannot run there.

## Requirements

Supported: Linux x86_64, Linux arm64 and macOS arm64. macOS and arm64 have not been run yet.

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

## Notes

- `blood update` manages only an install under `~/.blood`, not one made with another `--root` or `BLOOD_HOME`.
- `latest` here is GitHub's latest release, which can be newer than the stable version `blood update` reads.

## Uninstall

```sh
chmod -R u+w ~/.blood && rm -rf ~/.blood
```

Then delete the block that starts with `# blood-install:` from your shell startup file.
For fish, the block is in `conf.d/blood.fish` under your fish config directory, and you can delete the whole file if the block is all it holds.

## Build from source

With Blood 0.0.19 and clang:

```sh
blood build installer.main -o build/blood-install
```

## Licence

MIT, see [LICENSE](LICENSE).
The binary also contains third-party code, listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md)
and [UNICODE-LICENSE.txt](UNICODE-LICENSE.txt).
