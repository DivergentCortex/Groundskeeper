
# Scheduled cache retention preview

`keeper-cache-retention.service` runs `scripts/Invoke-KeeperScheduledRetention.ps1` and `keeper-cache-retention.timer` starts it every six hours (00:17, 06:17, 12:17 and 18:17, plus up to five minutes of random delay). These are user units: they run as you and write `logs/keeper.cache.retention_YYYYMMDD.log` in the Groundskeeper folder. Nothing in this repository installs or enables them.

## What a run does

Without `-Remove` the run only previews: it reads `Config/CacheRetentionRules.psd1`, names the plugin cache version folders that retention would remove, reports free space and removes nothing. The unit fails (non-zero exit) when a read failed or when free space is below the rule minimum (exit 112), so `systemctl --user status keeper-cache-retention.service` and `journalctl --user -u keeper-cache-retention.service` show the last outcome.

Removal is opt-in. To let the timer remove version folders, add `-Remove` to the end of `ExecStart` in the service file you copied. A removal run deletes only version folders that are not the installed version, are not held by a running process, are not the version a running seat started on (or the one before it), are not one of the newest two, are not symlinks or under a symlinked folder, and have had no file written in the last hour. Plugin updates stay a separate switch, `-UpdatePlugins`.

Try it by hand first, from the Groundskeeper folder:

```powershell
pwsh -NoProfile -File ./scripts/Invoke-KeeperScheduledRetention.ps1
```

## Install

The units assume Groundskeeper lives at `~/Groundskeeper` and PowerShell at `/usr/bin/pwsh`. Check with `command -v pwsh` and edit the `ExecStart` and `Documentation` paths in the service before copying it; the systemd user manager does not search your shell `PATH`.

```bash
mkdir -p ~/.config/systemd/user
cp deploy/systemd/keeper-cache-retention.service deploy/systemd/keeper-cache-retention.timer ~/.config/systemd/user/
systemd-analyze --user verify keeper-cache-retention.service keeper-cache-retention.timer
systemctl --user daemon-reload
systemctl --user enable --now keeper-cache-retention.timer
systemctl --user list-timers keeper-cache-retention.timer
```

A user timer only runs while you are logged in. To keep it running when you are not, run `loginctl enable-linger $USER` once.

## Run once now

```bash
systemctl --user start keeper-cache-retention.service
journalctl --user -u keeper-cache-retention.service -n 50
```

## Remove

```bash
systemctl --user disable --now keeper-cache-retention.timer
rm ~/.config/systemd/user/keeper-cache-retention.service ~/.config/systemd/user/keeper-cache-retention.timer
systemctl --user daemon-reload
```

## Change a rule

Edit `Config/CacheRetentionRules.psd1`; the next run reads it. `KeepNewest`, `QuietMinutes`, the plugin names and the free-space minimum are all in that file.
