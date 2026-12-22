# netgate

Stops internet-only launchd jobs from running (and failing noisily) while the Mac is offline, behind
a captive portal or on the iPhone hotspot. Each job's `ProgramArguments` is prefixed with
`when-online --label <label> --`, which checks the network and either `exec`s the real command or
logs one line and exits 0. Jobs on a calendar schedule (`StartCalendarInterval`) also get
`--catchup`: a missed run leaves a marker, and the `com.alessio.netgate` LaunchAgent runs it once
the Mac is back online (it checks every 5 minutes and on every network change).

"Online" = a default route exists, the default gateway is not the iPhone hotspot (`172.20.10.1`)
and `http://captive.apple.com/hotspot-detect.html` answers "Success".

## Install

From a checkout; if you used the one-line installer, the same files are in `~/.toolbox/netgate/`.
There are no built-in jobs: list yours in `~/.config/netgate/labels` (one label per line, `#` for
comments) or name them on the command line.

```
./netgate/install.sh --dry-run   # print what it would do
./netgate/install.sh             # copy to ~/.local/bin, load the LaunchAgent, wrap the jobs
netgate status
./netgate/uninstall.sh           # unwrap everything and remove it
```

With no jobs listed, the installer sets up the tools and wraps nothing. Each plist is backed up to
`~/.config/netgate/backups/` first. `KeepAlive` jobs (always-on services) are refused. A job that is running at install time is not reloaded; the
change applies when it is next loaded (log out/in, reboot, or `netgate uninstall X && netgate install X` later).

## Add a job

```
netgate install com.example.myjob
```

Add it to `~/.config/netgate/labels` too if a plain `netgate install` should cover it.
`netgate uninstall com.example.myjob` takes it off again; `netgate uninstall` unwraps every job.

## Allow a job on the hotspot

Add its label (one per line) to `~/.config/netgate/hotspot-ok`. Other hotspot gateways can be set
in `~/.config/netgate/config`:

```
HOTSPOT_GATEWAYS="172.20.10.1 192.168.43.1"
```

## Logs

`~/Library/Logs/netgate.log`: one line per skipped run (`<date> skipped <label>: <reason>`) and per
catch-up. `netgate status` shows the last skip per job; the Toolbox menu has
🔋 System > Offline job gate (netgate), and a status row appears when runs were skipped in the last 24 h.
