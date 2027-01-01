# mac-toolbox

Toolbox is a menu-bar app for looking after a Mac: disk, memory, battery and update status at a
glance, and a menu of maintenance scripts (caches, DNS, Homebrew, local databases, NAS, SSD sync).
Each menu item is a plain bash script, and you can add your own. Items for tools you don't have
(Homebrew, Docker, Postgres, LM Studio, Lightroom, a NAS…) stay hidden.

Needs macOS 13 or later, Apple silicon or Intel. Two optional parts:

- **Hotspot guard**: blocks all internet on the iPhone hotspot except the groups and apps you tick.
- **netgate**: skips internet-only launchd jobs while offline or on a hotspot. See `netgate/README.md`.

## Install

1. Download [Toolbox.dmg](https://github.com/AlessioGrespi/mac-toolbox/releases/latest/download/Toolbox.dmg)
   and open it.
2. Drag Toolbox to Applications, then eject the disk image.
3. Open Toolbox from Applications. The first time, macOS refuses, because the app is not notarised
   (see below). Click Done, not Move to Bin.
4. Go to System Settings > Privacy & Security, scroll down to the message about Toolbox and click
   **Open Anyway**. Confirm with your password. You only do this once per download.

Toolbox appears in the menu bar, not in the Dock. When it opens it puts its scripts in `~/.toolbox`.
No Xcode, Command Line Tools or Homebrew needed.

To update, quit Toolbox and repeat the steps with the new version. The scripts are updated when it
opens; your settings and your own scripts are kept.

**The app is ad-hoc signed and not notarised.** Apple has not checked it, and there is no developer
certificate behind it. If you would rather not allow it, build it from source. After an update macOS
may ask again for permissions you had already given it.

### With one command

```
curl -fsSL https://raw.githubusercontent.com/AlessioGrespi/mac-toolbox/main/get.sh | bash
```

This downloads the latest release, checks it against the SHA-256 published with it, installs it and
opens it. There is no Gatekeeper step, because macOS only applies it to files marked as downloaded
by a browser or similar, and `curl` doesn't mark them. The app goes to `~/Applications`, or replaces
the one in `/Applications` if you have it there. Run it again to update.

Keep one copy of the app: two different versions would each put their own scripts in `~/.toolbox`.

### Build from source

Needs Apple's Command Line Tools (`xcode-select --install`).

```
git clone https://github.com/AlessioGrespi/mac-toolbox.git
cd mac-toolbox
./install.sh
```

`install.sh --no-launch` only writes the files: it doesn't quit or open the app, or call launchctl.

## Configuration

Settings are in `~/.toolbox/config`, a shell file the installer creates once and never overwrites.
Everything is optional; `config.example` lists the common settings.

| Setting | Default | What it does |
|---|---|---|
| `NAS_URL`, `NAS_MOUNT` | empty | SMB share and where it mounts, e.g. `smb://nas.local/Share` and `/Volumes/Share`. Both are needed for the NAS, Lightroom backup and SSD sync items |
| `HOME_GATEWAYS` | empty | your home router's address, e.g. `192.168.1.1` (🌐 Network > Network info shows it). SSD sync only starts by itself on this network |
| `HOTSPOT_GATEWAYS` | `172.20.10.1` | gateway that means "iPhone hotspot" |
| `LR_BACKUP_DIR` | `Lightroom Catalogue Backups` on the NAS | where the Lightroom catalogue is backed up |
| `GITHUB_DIR` | `~/Documents/GitHub` | folder with your git repositories, for the worktree items |

The NAS login comes from your Keychain: connect once in Finder and save the password.

### Hotspot guard

Toolbox menu > 📶 Hotspot Guard > Install guard… (asks for your password, as it runs as root). It
needs Python from the Command Line Tools; without them the menu says to run `xcode-select --install`.

It blocks all internet on the iPhone hotspot except the ticked groups. Groups are domains/CIDRs/ports
(enforced by pf) or apps (`app:` entries in groups.conf, e.g. Safari, Chrome, Discord, Spotify,
Lightroom, Hermes): pf cannot see apps, so while blocking the guard points the system web proxy at
`hotspot-proxy` (127.0.0.1:8973), which checks which app opened each connection. The menu shows
which apps were refused in the last hour.

## Uninstall

```
bash ~/.toolbox/uninstall.sh            # keeps your settings and scripts in ~/.toolbox
bash ~/.toolbox/uninstall.sh --purge    # removes those too
```

This removes the app from `/Applications` or `~/Applications`. The hotspot guard and netgate have their own uninstallers; if
they are installed, the script prints the commands. Turn off Open at Login in the menu first.

## Layout

| Path (repo) | Installed to | What |
|---|---|---|
| `app/Toolbox.swift` | `Toolbox.app` in `/Applications` or `~/Applications` | the menu-bar app (draws menus, runs scripts); everything below is in its `Contents/Resources` |
| `bin/setup.sh` | stays in the app | sets up or updates `~/.toolbox`; run by the app when it opens and by `install.sh` |
| `bin/lib.sh` | `~/.toolbox/lib.sh` | shared settings + helpers; override in `~/.toolbox/config` |
| `bin/status.sh` | `~/.toolbox/status.sh` | status rows at the top of the menu (+ every `status.d/*.sh`) |
| `actions/<N Section>/<NN-id>.sh` | `~/.toolbox/actions/` | one script = one menu item (replaced on install) |
| — | `~/.toolbox/my-actions/` | your own scripts, same format, never touched by install |
| `hotspot/` | `/usr/local/libexec/toolbox/` (root) | hotspot guard daemon (pf) + per-app proxy |
| `ssd-sync/` | `~/.toolbox/ssd-sync/` | SSD → NAS sync on plug-in at home; started by the app (`status.d/ssd-sync.sh`), as macOS refuses launchd jobs access to external and network drives |
| `netgate/` | `~/.toolbox/netgate/`; its own installer adds `~/.local/bin/when-online` + LaunchAgent | separate tool, see `netgate/README.md` |
| `uninstall.sh` | `~/.toolbox/uninstall.sh` | removes all of the above |
| `install.sh`, `get.sh`, `scripts/` | not installed | installer, one-line installer, build scripts |

## Writing an action

Drop an executable-or-not `.sh` file into `~/.toolbox/my-actions/<N Section>/`. Folder and file names
sort the menu; a leading number and space/dash are stripped (`3 🧹 Disk & Clean-up` → `🧹 Disk & Clean-up`).
The **id** of a script is its file name without the `NN-` prefix and `.sh` (`10-mount-nas.sh` → `mount-nas`).
Scripts run with `/bin/bash`, cwd `$HOME`, env `TOOLBOX_DIR=~/.toolbox` and a PATH that includes Homebrew
and `~/.local/bin`. Start with `. "${TOOLBOX_DIR:-$HOME/.toolbox}/lib.sh"` for the helpers.

Header comments (first 30 lines, `# key: value`):

| key | meaning |
|---|---|
| `title` | menu text (default: the id) |
| `output` | `notify` (default: run quietly, notification with the last line), `window` (live output window), `none` (no output unless it fails), `menu` (dynamic items, see below) |
| `confirm` | ask this question first (OK / Cancel) |
| `admin` | `yes` = run as root via the macOS password / Touch ID prompt |
| `input` | `folder` or `path` = show a picker first, pass the choice as `$1` |
| `state` | bash test; exit 0 = show a checkmark (for toggles) |
| `when` | bash test; exit 0 = show the item, otherwise hide it |

`state` and `when` run with `lib.sh` already sourced, so `when: nas_mounted` works. Keep them fast (< 1 s).
On a Mac without the Command Line Tools, `git`, `python3`, `xcrun` and `swiftc` in `/usr/bin` open an
install dialog when run, so test with `have_git` or `have_devtools` instead of calling them.

### Dynamic menus (`output: menu`)

The app runs `bash script menu` on every refresh and shows the lines it prints, in place of the script:

```
header=<grey text>
sep=
item=<title>|<on|off|->|<notify|window|admin|none>|<argument>
```

Clicking an item runs `bash script <argument>` in that mode (`admin` = as root), then refreshes.

### Status rows (`bin/status.sh`, `status.d/*.sh`)

Each status script prints lines:

```
s=<id>|<ok|warn|crit|info>|<text>|<action id to run on click, or empty>
badge=<short text next to the menu-bar icon>
notify=<unique id>|<text>          # notified once per new id
```

The icon shows the number of warn+crit rows. Status must stay fast (< 2 s total); slow checks
(brew outdated, softwareupdate) refresh in the background into `~/.toolbox/state/`.

## Tests and releases

```
bash tests/check.sh          # everything; uses temporary homes, never your installed copy
scripts/build-release.sh     # dist/: Toolbox.dmg, mac-toolbox.zip and a .sha256 for each
```

Attach all four files to a GitHub release. `Toolbox.app/Contents/MacOS/Toolbox --setup-only` does
the set-up without showing the menu or calling launchctl; it follows `$HOME`, so you can try it in a
temporary folder. The app sets up `~/.toolbox` again when `~/.toolbox/build` differs from the stamp
in its Resources, a hash of the scripts, so any change to them counts as a new build.
