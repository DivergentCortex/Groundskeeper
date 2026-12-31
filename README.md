# Groundskeeper

Groundskeeper finds where this machine's storage went. It lists the places that hold space in two groups, **Investigate** (look before you act) and **Safe to clean** (rebuilds itself), and cleans only the places that are known to rebuild themselves, only when you confirm. It also checks drive health, read errors and storage capacity on Linux and Windows.

Use PowerShell 7 on Linux or Windows, or Windows PowerShell 5.1. Start it from a normal session, not with sudo or as administrator. Folder scans, cleanup and the write tests run with your account's rights. Whole-disk scans and most health reports need administrator rights, and the module asks for them itself when a drive refuses your account.

## Install

Clone the repository and import the manifest. The Witness logger (`DivergentCortex.Witness`) and runspace pool (`DivergentCortex.Invoke-Runspaces`) ship in the `Modules` folder and the module imports them from there. Linux health checks use `smartctl` from smartmontools when available. USB capacity checks on Linux use `/usr/bin/lsblk` with JSON and MOUNTPOINTS support.

```powershell
git clone https://github.com/DivergentCortex/Groundskeeper.git
Import-Module ./Groundskeeper/Groundskeeper.psd1
```

The folder scans run on the bundled runspace pool. After import the live pool state, including every scan input, step, result and failure, is readable in the exported `$SyncHash` variable. Set `KEEPER_LOG_PATH` to a writable file if the module directory is read-only.

### Find the right command

| I want to | Start with |
| --- | --- |
| Find out what is using space | `Get-Groundskeeper` |
| Preview cleanup | `Invoke-Groundskeeper` |
| Review and confirm cleanup in a local browser | `Show-Groundskeeper` |
| See reported health for all drives | `Get-GroundskeeperDriveHealth` |
| Choose a drive and check it | `Test-GroundskeeperDrive` |

Use `Get-Help Test-GroundskeeperDrive -Full` for parameters, examples, results and risks. Substitute any command above or use `-Examples` for a shorter list.

## See what can be cleaned

```powershell
Get-Groundskeeper
```

With nothing after it, `Get-Groundskeeper` measures the places the storage catalog (`Config/StorageCatalog.psd1`) knows about and lists them largest first in two groups with a total each, then the free space of every drive:

- **Investigate**: places only a person can judge, such as downloads, trash, container images, models and unknown large folders. Groundskeeper never cleans these.
- **Safe to clean**: caches the owning program rebuilds or downloads again by itself.

Each place shows what it is, what happens if it goes, its size, how old its newest file is and its status. Nothing is changed.

On top of the catalog, the default report scans the whole drive and adds places the catalog does not name:

- **Large folders and files**: any folder over 5 percent of the used space (at least 2 GiB) and any file over 5 GiB, so a stray backup or a huge log folder shows up as Investigate.
- **Many small files**: a folder holding at least 100000 files that average under 64 KiB.
- **Large old files by kind**: big files nobody has touched for 180 days, grouped by extension into one row per kind, such as `Old .gguf files`.
- **Fastest growers**: each scan is saved to `scans.json` (the last 5 scans, in the user state folder or `%LOCALAPPDATA%\Groundskeeper`, or the file named by `-HistoryPath`). From the second scan the places that grew most show their change, percent and days.
- **Accounted for**: a line says what share of the used space the list explains, how much is unaccounted for and how many places could not be read.

AI models, git working trees, browser profiles and system-managed stores are never listed as Safe to clean. Progress shows a bar per scan wave and a whole-drive bar with an estimated time left.

```powershell
Get-Groundskeeper -Investigate ~/Downloads
Get-Groundskeeper -Investigate Downloads
```

`-Investigate` takes a catalog name or a path and lists what makes that place big: its largest folders and files and the reason each one is flagged.

## Check drive health and read stability

Run `Test-GroundskeeperDrive` in a terminal. Match the model and size, choose a number or **A** for all drives, then choose a check. **Q** or an empty answer cancels. Both menu choices are read-only.

- **H · Is my drive reporting problems?** Start here if unsure. The health report checks available warnings, wear and temperature. `Unknown` means there was too little information to judge.
- **S · Can my computer read the entire drive?** Use a surface scan to investigate copy errors. It stops at the first failed range. This can take hours and stress failing hardware. Recover important data first. The scan also checks the system log. If the drive's connection dropped or logged I/O errors during the scan, the scan fails even when every byte was read. On Linux, several drives are read at the same time. The Windows surface scan has not been proven yet and may fail to open the drive.

**Administrator rights.** When a drive refuses your account, the command asks once, then uses `sudo` on Linux or a UAC prompt on Windows. Only the disk reader runs as administrator, never the whole module. If you decline, the result says the drive was not checked. Running the whole module under `sudo` leaves log files owned by root, and later normal runs cannot write to them.

The screen shows a short table with a plain sentence for each result. Every field is still on the record: add `| Format-List *` to see them all.

For scripts, use an explicit command. With redirected input, the bare command returns inventory.

```powershell
Test-GroundskeeperDrive -List
Test-GroundskeeperDrive -All
Test-GroundskeeperDrive -All -SurfaceScan -WhatIf
Test-GroundskeeperDrive -Path ~/Downloads/archive.bin -Passes 3
```

`-All` defaults to health. The surface preview shows the selected disks without opening them for a scan. A file path checks whether repeated reads of that file return the same bytes. Neither a surface scan nor repeat reads establish the true capacity of a flash drive.

**Write tests require an explicit path.** `-WriteVerify` writes a temporary file and reads it back from the drive, or says so when the data may have come from memory instead. `-CapacityTest` fills most of an empty, disposable USB disk and requires safe ejection and reconnection. The only thing the disk may hold is the empty `lost+found` folder of a new ext4 drive. A faulty or counterfeit controller can corrupt existing data during either test. The picker and `-All` cannot start a write test.

See the [drive testing runbook](docs/RUNBOOK.md#drive-testing) for Linux and Windows paths, previews, safety checks, result fields and troubleshooting.

## Map a folder

```powershell
Get-Groundskeeper -Tree -MaxDepth 2
Get-Groundskeeper -Html
Get-Groundskeeper -Html -OutFile ~/keeper.html
```

`-Tree` prints the folder largest first at every level with the cleanup places marked `[safe to clean]` or `[investigate]`. `-Html` writes one self-contained page: header totals, the cleanup list with a checkbox on every place that can be cleaned, a box that builds the `Invoke-Groundskeeper` command from the ticked places with a Copy button, a treemap, the collapsible folder tree, the drives and a note for everything the scan skipped. The page loads nothing from outside and runs nothing by itself.

Without `-OutFile` the report is a time-stamped file in the `reports` folder inside the Groundskeeper folder, created when missing, and the command prints the full path of the file and a link to it. The folder is the `ReportFolder` setting in `Config/Settings.psd1`: a relative name is taken from the Groundskeeper folder, and `~` or a full path also work. `-SettingsPath` reads a different settings file. `reports/` is ignored by git because a report lists real folders of the machine.

The same file holds `ConsoleLog`. The default `Off` keeps routine log entries in the file. Drive safety warnings and reconnect instructions still appear on screen. Set it to `On` to echo routine entries too.

The scan reads each folder once on the shared pool. It does not follow links, stays on one filesystem by default and reports every link, other-filesystem folder and unreadable place it left out. `-Path` chooses the folder (the home folder by default), `-MaxDepth` the tree depth and `-Top` how many folders and large files each level lists before the rest fold into one line. `-CatalogPath` reads a different catalog file.

## Clean

```powershell
Invoke-Groundskeeper
Invoke-Groundskeeper -Apply
Invoke-Groundskeeper -Apply -Force
Invoke-Groundskeeper -Apply -ItemId 'NpmCache'
```

`Invoke-Groundskeeper` shows the same list and removes nothing. `-Apply` empties every Safe to clean place that is ready, asking about each one first; `-Apply -Force` does not ask. A place a running program has open is skipped and named, a place is checked again right before its delete (it still exists, is not a link, is not in use), only the contents of the known folders are removed and the folders stay, and every removal is logged. `-Force` without `-Apply` changes nothing.

## Clean from a live page

```powershell
Show-Groundskeeper
Show-Groundskeeper -Path ~ -MaxDepth 2 -NoBrowser
```

`Show-Groundskeeper` scans once and serves the HTML report from a small web server on your own machine, then opens it in your browser. Tick places, press Clean ticked places, check the list and total the server sends back, and confirm once. The server:

- listens on 127.0.0.1 only, on a random free port (`-Port` picks one), under a random key in the address that every request must carry;
- refuses a request with another Host or Origin, a wrong key, an unknown method or path, a body over 64 KB, or anything that is not JSON;
- receives place ids and never paths, accepts only Safe to clean places, and checks each again before it is emptied;
- never touches Investigate places and logs every removal (the key is never logged);
- stops when you press Finish, close the tab, press Ctrl+C, or leave it idle for 30 minutes (`-IdleMinutes`).

Anyone who has the address while it runs can use the page, so do not share it.

## Tests

Cleanup tests use Pester's `TestDrive`. The drive tests use disposable files and simulated device inventory, disconnection and corruption. Passing fixtures do not certify a physical drive.

```powershell
./Tests/Invoke-GroundskeeperTests.ps1 -PublicCommands
./Tests/Invoke-GroundskeeperTests.ps1
```

The test runner uses Pester 5. The full suite includes Linux process fixtures; process-reference coverage is reduced on Windows and macOS.

See the [documentation index](docs/INDEX.md) for the architecture, the drive testing and storage runbook and the changelog. Groundskeeper is distributed under the [MIT license](LICENSE).
