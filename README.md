<p align="center">
  <img src="docs/images/groundskeeper-banner.png" alt="Divergent Cortex Groundskeeper: one man's preservation is another man's infestation" width="100%">
</p>

# DivergentCortex.Groundskeeper

_one man's preservation is another man's infestation_

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE) ![Platform](https://img.shields.io/badge/Platform-Linux%20%7C%20Windows-lightgrey) ![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-blue)

Groundskeeper is a PowerShell module that finds where your disk space went. It sorts what it finds into two groups: **Safe to clean**, caches the owning program rebuilds by itself, and **Investigate**, everything only you can judge. It removes nothing until you confirm, and it only touches Investigate when you name what goes.

It also checks drives: reported health, whether every byte can be read, and whether a USB stick holds as much as it claims.

## Review and clean in your browser

```powershell
Show-Groundskeeper
```

<img src="docs/images/live-page.png" alt="The Groundskeeper page: ten places with their size, age and what happens if they go, three caches ticked, and a confirmation listing them" width="100%">

Tick the places you want emptied, check the list it sends back, and confirm once. The page is served from your own machine to your own machine only, and it stops when you close the tab.

## See it in the terminal

```powershell
Get-Groundskeeper
```

<img src="docs/images/storage-table.png" alt="Get-Groundskeeper output: places grouped as Investigate and Safe to clean, largest first, with totals and free space" width="100%">

Every place says what it is and what happens if it goes. Folders and files nobody has named show up too when they are big, old or growing fast.

## Save a report

```powershell
Get-Groundskeeper -Html
```

<img src="docs/images/report-treemap.png" alt="Treemap from the HTML report, one tile per folder, sized by disk use" width="100%">

One self-contained HTML file with the cleanup list, a treemap and the folder tree. It loads nothing from the internet and changes nothing.

The home folder and drive in these pictures are made up. The output is the module's own.

## Install

```powershell
git clone https://github.com/DivergentCortex/Groundskeeper.git
Import-Module ./Groundskeeper/DivergentCortex.Groundskeeper.psd1
```

Keep `Modules/` beside the manifest. It includes Witness and the runspace pool for standalone use. A development checkout can also load Witness through `_modules/ps`. Verified local backups and project ZIPs require PowerShell 7.3 or later. Google Drive uses a configured rclone remote. On Linux, install `smartmontools` if you want drive health.

Run it from a normal session. When a drive check needs administrator rights, the module asks for them itself.

## Commands

| Command | What it does |
| --- | --- |
| `Show-Groundskeeper` | Opens the page where you review and confirm cleanup |
| `Get-Groundskeeper` | Lists what is using space. `-Investigate` looks inside one place, `-Tree` maps a folder, `-Html` saves a report |
| `Invoke-Groundskeeper` | Previews cleanup. `-Apply` empties eligible Safe places. Permanent removal of named paths and Investigate IDs requires YES for each item |
| `Get-GroundskeeperDriveHealth` | Shows the health each drive reports |
| `Test-GroundskeeperDrive` | Lets you pick a drive and check it |

`Get-Help <command> -Full` has the parameters, examples and risks.

## Choose a destination

These commands preview the action. Add `-Apply` to run it in the foreground. Check the displayed source and destination first.

```powershell
Invoke-Groundskeeper -Path ./data -BackupTo /mnt/backup/data -KeepSource
Invoke-Groundskeeper -Path ./data -VerifyBackup /mnt/backup/data -KeepSource
Invoke-Groundskeeper -Path ./data -GoogleDrive 'work:Reports'
Invoke-Groundskeeper -Path ./data -Archive
Invoke-Groundskeeper -Path ./data -Trash
```

For either local backup option, omitting `-KeepSource` replaces the original with a link to the verified copy when applied. **Google Drive removes verified originals on `-Apply` without leaving a link. Add `-KeepSource` to retain them.** For several local inputs, pass `-Path file1, folder2` and an existing destination directory. Groundskeeper checks combined space before copying and preserves links without following them. See the [runbook](docs/RUNBOOK.md) for verification, project archives and recovery.

## Before it deletes anything

- `Invoke-Groundskeeper` is a preview until you add `-Apply`.
- Groundskeeper rechecks each place and refuses links, drives, mount points and home directories; on Linux it also refuses a folder with another filesystem mounted inside it. Only `-Force` on a named target permits removal while busy. Permanent removal of a literal path or Investigate ID requires YES even with `-Force` or `-Confirm:$false`.
- A cleanup place keeps its folder and loses the contents. Plain `-Path` with `-Apply` permanently removes the named item. `-Trash` requests recoverable removal. `-Archive` keeps the original unless you add `-RemoveSource`. Links inside a removed folder are removed without being followed. Every confirmation and removal is logged.
- It refuses a whole drive, your home folder and any folder that holds it.
- AI models, git repositories, browser profiles and system stores are never listed as Safe to clean.

## Check a drive

```powershell
Test-GroundskeeperDrive
```

Pick a drive, then pick a check. Both choices only read:

- **Health** asks the drive for its warnings, wear and temperature.
- **Surface scan** reads every byte. It can take hours and it works the drive hard, so copy anything important off a failing drive first.

Two more tests write to the drive, so you have to name the path yourself. `-WriteVerify` writes one temporary file and reads it back. `-CapacityTest` fills an empty USB drive to catch fake capacity. **A faulty or counterfeit drive can lose existing data during either one.** Read the [drive testing runbook](docs/RUNBOOK.md#drive-testing) first.

## Platforms

| System | PowerShell | Status |
| --- | --- | --- |
| Linux | 7 | Developed and tested here |
| Windows | 5.1 and 7 | Written for it, not yet run on a real Windows machine. The surface scan is expected to fail when it opens the disk |

## Documentation

- [Runbook](docs/RUNBOOK.md): reading the results, drive tests, and what to do when a drive is full but no folder looks big
- [Architecture](docs/ARCHITECTURE.md): how the scan, cleanup, destinations, live page and drive tests work
- [Index](docs/INDEX.md): where each part lives and what it does
- [Changelog](docs/CHANGELOG.md)
- [Reporting a security problem](SECURITY.md)

## License

[MIT](LICENSE). Part of the [Divergent Cortex](https://github.com/DivergentCortex) modules, next to [Witness](https://github.com/DivergentCortex/Witness) and [Dowser](https://github.com/DivergentCortex/Dowser).
