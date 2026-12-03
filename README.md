# thunderbird-installer

Install any version of Thunderbird from Mozilla.org.

Also check out [firefox-installer](https://github.com/tmiland/firefox-installer)

## What it installs

The script downloads the official Linux build of Thunderbird from Mozilla and
installs it into `/opt/<channel>`, with a launcher symlink in `/usr/local/bin`
and a desktop entry in `/usr/local/share/applications`:

| Channel | Option         | Install directory        | Command                  |
| ------- | -------------- | ------------------------ | ------------------------ |
| Stable  | `-l`           | `/opt/thunderbird`       | `thunderbird`            |
| ESR     | `-e`           | `/opt/thunderbird-esr`   | `thunderbird-esr`        |
| Beta    | `-b`           | `/opt/thunderbird-beta`  | `thunderbird-beta`       |

The channels are installed side by side. Installing a channel again replaces
only that channel, through a staging directory: if a step fails, the previous
install, launcher and desktop entry are restored.

### Supported platform

- Debian-family distributions (Debian, Ubuntu, Linux Mint, Pop!_OS, Devuan,
  PureOS) on **x86_64** only. Mozilla publishes no Linux arm64 or i686 builds
  of Thunderbird, so the script refuses to run on any other architecture.
- The automatic prerequisite installation uses `apt-get`. On other
  distributions the script installs nothing itself: it checks that the tools
  it needs (`gpg`, and `xz` or `bzip2` for the archive) are present and stops
  with an error naming any that are missing.

## Prerequisites

You need these before you run the script:

- `curl`
- `tar`
- `sudo` (or run as root); only the install and uninstall steps use it

The script installs the following with `apt-get` if they are missing:

- `gnupg` (provides `gpg`, used for signature verification)
- `xz-utils` (current releases are `.tar.xz` archives)
- `bzip2`, only when installing an older release that Mozilla publishes as
  `.tar.bz2` (before Thunderbird 135)
- `menu` and `debianutils` (menu integration)

## Installation

Download the script and run it as a file:

```bash
curl -sSL https://tmiland.github.io/thunderbird-installer/thunderbird_installer.sh \
     -o thunderbird_installer.sh && \
     chmod +x thunderbird_installer.sh && \
     ./thunderbird_installer.sh -h
```

Piping the script into a shell (`curl ... | bash`) is not supported. The script
only runs when executed as a file (it checks `BASH_SOURCE`), and it looks for
its `res/` desktop files next to itself. If `res/` is not next to the script,
the desktop entry is downloaded from this repository instead.

Examples:

```bash
./thunderbird_installer.sh -l                  # current stable release
./thunderbird_installer.sh -e                  # current ESR release
./thunderbird_installer.sh -b                  # current beta release
./thunderbird_installer.sh -l --lang nb-NO     # stable, Norwegian (Bokmål)
./thunderbird_installer.sh -l --dry-run        # show the plan, change nothing
```

## Usage

```text
Usage: thunderbird_installer.sh [options]

Install any version of Thunderbird from Mozilla.org.

Options:
  -h, --help                  Show this help and exit
      --version               Print the script version and exit
  -l, --thunderbird [ver]     Install Thunderbird release (optionally a specific version)
  -e, --esr [ver]             Install Thunderbird ESR
  -b, --beta [ver]            Install Thunderbird Beta
  -rl, --release [ver]        Install Thunderbird release channel
  -u, --uninstall             Uninstall Thunderbird
  -bp, --backup-profile [dest]
                              Back up the Thunderbird profile
      --lang <code>           Locale to install (default: en-US)
      --dry-run               Show what would be done without changing anything
                              (reads version metadata only; no downloads)
      --no-verify             Skip download verification
      --check                 Check upstream metadata, download URLs and the
                              signing key, then exit (needs network, no root)
```

Options can be given in any order. Behaviour of each one:

- `-l`, `-e`, `-b` install the current release of the stable, ESR or beta
  channel. With a version (`-l 128.0`) that exact version is installed.
- `-rl <version>` installs a specific version and works out the channel from
  the version string (`...esr` is ESR, `...bN` is beta, anything else is
  stable). `-rl` without a version lists the available versions and asks you to
  pick one; this needs an interactive terminal. On its own it lists stable
  versions; with `-e` or `-b` (`-e -rl`, `-rl -b`) it lists ESR or beta
  versions.
- `-u` removes an installed channel and **requires a channel option**:
  `-u -l`, `-u -e` or `-u -b`. It does not accept `-rl` or a version.
- `-bp [dest]` backs up your Thunderbird profile. `dest` defaults to
  `~/.thunderbird-backup`.
- `--lang <code>` selects the locale for an install (for example `de`,
  `fr`, `nb-NO`). Without it, an interactive terminal shows a numbered list
  and anything else installs `en-US`. Only valid with an install.
- `--dry-run` prints the commands that would run and changes nothing. It reads
  Mozilla's version metadata but downloads no archives, and it assumes the
  `.tar.xz` format (at install time the real archive name comes from Mozilla's
  latest-release redirect, or from `SHA512SUMS` for a specific version). The
  version it prints for a latest install is the metadata value; the installed
  version is the one the redirect resolves to. It also works with `-u` and
  `-bp`.
- `--no-verify` skips the signature check (see below). Only valid with an
  install.
- `--check` is a read-only canary for Mozilla's side of things: it checks the
  version metadata, that the latest-release redirect and archive URL answer
  HTTP 200 and match the metadata, that `SHA512SUMS` and `SHA512SUMS.asc` are
  published, and that the signing key can be fetched and matches the pinned
  fingerprint, for each channel. It does not download archives or verify a
  signature. It needs network access but no root, installs nothing, and exits
  non-zero if anything is wrong. It does not install prerequisites: `gpg` must
  already be installed for the key pin check. A GitHub workflow runs it weekly.
- `-h` and `--version` work offline and exit immediately.

## Verification

Every install downloads `SHA512SUMS` and its detached signature
`SHA512SUMS.asc` from Mozilla's release directory, and:

1. fetches Mozilla's release signing key and requires its **primary key
   fingerprint to equal the pinned value**
   `14F2 6682 D091 6CDD 81E3 7B6D 61B7 B526 D98F 0353`. The key file must
   contain exactly one primary key and no secret key;
2. verifies the `SHA512SUMS.asc` signature on `SHA512SUMS` with that key, using
   a throw-away GnuPG home so your own keyring is never touched;
3. checks the downloaded archive against its SHA-512 checksum in the signed
   `SHA512SUMS`. For a latest install the archive name (`.tar.xz` or
   `.tar.bz2`) comes from Mozilla's latest-release redirect; for a specific
   version it is looked up in `SHA512SUMS`.

When `SHA512SUMS` exists, the checksum check **always runs**. `--no-verify`
skips steps 1 and 2 (key pin and signature), prints a warning, and still
enforces the checksum, but that checksum then comes from an unauthenticated
file. The common reason to use it is that the signing key cannot be fetched
from the keyserver.

Only an HTTP 404 for `SHA512SUMS` counts as "this release has no `SHA512SUMS`".
Such a release aborts with "no verification metadata for <version>".
`--no-verify` also permits installing a release with no `SHA512SUMS`: the script
then tries `.tar.xz` and then `.tar.bz2`, and **no checksum exists at all**, so
nothing about the download is verified. Any other answer (a server error, rate
limiting, or no connection at all) aborts with "cannot fetch SHA512SUMS for
<version>: HTTP <status>; try again", with or without `--no-verify`, so a
temporary failure never skips verification.

After a successful install the script prints the version, locale and directory
that were actually installed, for example
`Installed Thunderbird 153.8.0esr (nb-NO) to /opt/thunderbird-esr`.

If any check fails, nothing is installed.

## Custom versions

```bash
./thunderbird_installer.sh -l 128.0.1          # a stable version
./thunderbird_installer.sh -e 115.14.0esr      # an ESR version
./thunderbird_installer.sh -b 129.0b3          # a beta version
./thunderbird_installer.sh -rl 128.0.1         # channel inferred from the version
./thunderbird_installer.sh -rl                 # pick from a list (interactive)
```

Old and new releases both work. Current releases are published as `.tar.xz`;
older ones (before Thunderbird 135) are `.tar.bz2`. For a specific version the
script takes the archive name from the signed `SHA512SUMS` of that release (for
the latest release it comes from Mozilla's redirect), installs `bzip2` or
`xz-utils` as needed, and fails with a clear error if the release has no
Linux x86_64 build in the requested locale.

## Uninstall

```bash
./thunderbird_installer.sh -u -l      # remove stable
./thunderbird_installer.sh -u -e      # remove ESR
./thunderbird_installer.sh -u -b      # remove beta
./thunderbird_installer.sh -u -l --dry-run   # list what would be removed
```

Only the whitelisted channel names are accepted. For the chosen channel the
script removes `/usr/local/bin/<channel>`,
`/usr/local/share/applications/<channel>.desktop`, `/opt/<channel>` and a
leftover `/opt/<channel>.previous`, and reports each path as `removed` or
`not installed`. It leaves your profile and the packages installed as
prerequisites alone.

## Backup your profile

```bash
./thunderbird_installer.sh -bp                    # to ~/.thunderbird-backup
./thunderbird_installer.sh -bp ~/mail-backups     # to a directory of your choice
./thunderbird_installer.sh -bp --dry-run          # show what would happen
```

The profile is read from `~/.thunderbird/profiles.ini` (if there is more than
one, you are asked which to back up) and written as
`<profile-dir-name>-<YYYY-MM-DD_HHMM>.tar.gz`. A copy of `profiles.ini` and, if
present, `installs.ini` is placed inside the profile first so the archive can
be restored on its own; this adds those files to the profile directory.

## Offline use

`-h` and `--version` need no network, no root and no prerequisites:

```bash
NO_NETWORK=1 ./thunderbird_installer.sh -h
NO_NETWORK=1 ./thunderbird_installer.sh --version
```

With `NO_NETWORK=1` set, anything that needs the network stops with an error
instead of trying.

## Test/advanced overrides

These environment variables exist for the test suite and advanced debugging.
They are not supported user features and may change:

- `THUNDERBIRD_INSTALL_DIR`, `BIN_DIR`, `APPLICATIONS_DIR`: install, launcher
  and desktop-entry locations (defaults `/opt`, `/usr/local/bin`,
  `/usr/local/share/applications`)
- `VERSIONS_FILE`, `RELEASES_FILE`: read Mozilla's version metadata from local
  files instead of the network
- `KEY_FILE`, `VERIFY_KEY_FPR`: use a local signing key and a different pinned
  fingerprint
- `OS_RELEASE_FILE`: read the distribution from another file than
  `/etc/os-release`
- `ARCH`: pretend to be another architecture; only honoured when `TBI_TEST=1`,
  and the real `uname -m` is always checked otherwise
- `DRY_RUN=1`: same as `--dry-run`

## Tests

```bash
bash tests/run_tests.sh
```

The suite runs with `NO_NETWORK=1` against local fixtures. CI
runs `bash -n`, `shellcheck -S warning` and the suite on every push to `main`
that changes the script, the tests or the workflows, and on every pull request.

## Donations
<a href="https://coindrop.to/tmiland" target="_blank"><img src="https://coindrop.to/embed-button.png" style="border-radius: 10px; height: 57px !important;width: 229px !important;" alt="Coindrop.to me"></img></a>

#### Disclaimer

*** ***Use at own risk*** ***

### License

[![MIT License Image](https://upload.wikimedia.org/wikipedia/commons/thumb/0/0c/MIT_logo.svg/220px-MIT_logo.svg.png)](https://tmiland.github.io/thunderbird-installer/blob/main/LICENSE)

[MIT License](https://tmiland.github.io/thunderbird-installer/blob/main/LICENSE)
