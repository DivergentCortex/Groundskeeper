# Groundskeeper

Groundskeeper finds where this machine's storage went. It lists the places that hold space in two groups, **Investigate** (look before you act) and **Safe to clean** (rebuilds itself), and cleans only the places that are known to rebuild themselves, only when you confirm. It runs on Linux and Windows, in Windows PowerShell 5.1 and PowerShell 7, with no admin rights.

Groundskeeper is a storage tool and nothing else.

## Install

Clone the repository and import the manifest. Nothing else needs installing: the Witness logger (`DivergentCortex.Witness`) and runspace pool (`DivergentCortex.Invoke-Runspaces`) ship in the `Modules` folder and the module imports them from there.

```powershell
git clone https://github.com/DivergentCortex/Groundskeeper.git
Import-Module ./Groundskeeper/Groundskeeper.psd1
```

The folder scans run on the bundled runspace pool. After import the live pool state, including every scan input, step, result and failure, is readable in the exported `$SyncHash` variable. Set `KEEPER_LOG_PATH` to a writable file if the module directory is read-only.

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

```powershell
Get-GroundskeeperDriveHealth
Test-GroundskeeperDrive -Path ~/Downloads/archive.bin -Passes 3
Test-GroundskeeperDrive -Path /mnt/archive -WriteVerify -SizeMB 64 -Confirm
```

`Get-GroundskeeperDriveHealth` reports OS-provided drive status and reliability counters. Windows reads Storage data when available and falls back to disk inventory. Linux reads SMART data with `smartctl` when installed. Missing health data is `Unknown`, not a pass. The command does not start a long SMART self-test. Windows inventory alone cannot establish drive health. On Linux, review `SmartExitCode`, `CriticalWarning`, `MediaErrors`, `ReallocatedSectors`, `PendingSectors` and `OfflineUncorrectable` when available. `Warning` flags recorded errors or historical SMART warnings. A USB adapter can expose capacity and model while withholding SMART data.

The default `Test-GroundskeeperDrive` mode reads a nonempty regular file 2 to 10 times and compares SHA-256 digests and byte counts. It does not modify the file, scan raw sectors, or bypass operating-system and drive caches, so it checks repeat-read consistency rather than proving the physical media is healthy.

`-WriteVerify` requires an existing directory, creates one unique temporary file, writes random data, flushes and reads it back, compares digests, then removes the file. It never writes to a raw device or replaces an existing file. The default is 64 MiB, the allowed range is 1 to 1024 MiB, and the target volume must have at least the requested size plus 256 MiB free. PowerShell's `ShouldProcess` confirmation applies; use `-WhatIf` to preview. Select an existing directory on the mounted drive, including USB flash or external storage. The check queries available space there directly. Directory links and Windows junctions are refused. Cleanup runs on normal completion and handled failures. A forced process exit or unplugged drive can still leave the temporary file behind. A successful sample cannot establish the device's full usable capacity. During Pester runs, writes are confined to `TestDrive`, and paths through symbolic links or junctions are refused.

### Read the whole disk or verify an empty USB drive

```powershell
# Example paths. Check the device name and mount point first.
Test-GroundskeeperDrive -Path /dev/sdb -SurfaceScan
Test-GroundskeeperDrive -Path /media/usb -CapacityTest -WhatIf
```

`-SurfaceScan` requests read-only access to the whole disk (Windows example `\\.\PhysicalDrive2`). Raw access may require elevation. It reads through the reported capacity, stopping at the first failed range. Check `BytesRead`, `FailedRangeStart` and `FailedRangeBytes`. This tests readability. A controller that repeats data can still pass.

**Use only a disposable empty USB disk for capacity testing.** A counterfeit controller can overwrite earlier data even when writing a new file in free space. Avoid both write modes on suspect media containing anything valuable. Groundskeeper refuses capacity tests on populated roots, including hidden or system folders, and on ambiguous or multi-partition layouts. It never formats the drive. Run PowerShell from a different disk.

After checking the preview, `Test-GroundskeeperDrive -Path /media/usb -CapacityTest -EmptyDeviceConfirmed` asks for confirmation. It writes random blocks across at least 90% of the stated disk capacity, leaving a reserve. Follow the prompts to safely eject, wait for removal detection, then reconnect at the same path within ten minutes. Keep PowerShell open. Groundskeeper compares each block with its original SHA-256 digest. `SuspectedFalseCapacity` can also indicate failing media. A pass covers only `VerifiedBytes`. Check `UnverifiedBytes` for the remainder.

If disconnected, interrupted or unable to verify ownership, the test can leave files behind. Check `TemporaryFileRemoved` and `TestFilePrefix`. Cleanup never sweeps the directory.

## Map a folder

```powershell
Get-Groundskeeper -Tree -MaxDepth 2
Get-Groundskeeper -Html
Get-Groundskeeper -Html -OutFile ~/keeper.html
```

`-Tree` prints the folder largest first at every level with the cleanup places marked `[safe to clean]` or `[investigate]`. `-Html` writes one self-contained page: header totals, the cleanup list with a checkbox on every place that can be cleaned, a box that builds the `Invoke-Groundskeeper` command from the ticked places with a Copy button, a treemap, the collapsible folder tree, the drives and a note for everything the scan skipped. The page loads nothing from outside and runs nothing by itself.

Without `-OutFile` the report is a time-stamped file in the `reports` folder inside the Groundskeeper folder, created when missing, and the command prints the full path of the file and a link to it. The folder is the `ReportFolder` setting in `Config/Settings.psd1`: a relative name is taken from the Groundskeeper folder, and `~` or a full path also work. `-SettingsPath` reads a different settings file. `reports/` is ignored by git because a report lists real folders of the machine.

The same file holds `ConsoleLog`. It is `Off` by default: log lines go to the log file only and the screen shows results and progress. Set it to `On` to echo the log lines on screen too.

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

Every cleanup test runs against folders under the Pester `TestDrive`. While a test runs, a delete or an HTML write outside `TestDrive` is refused, so a test run cannot touch the machine it runs on.

```powershell
./Tests/Invoke-GroundskeeperTests.ps1 -PublicCommands
./Tests/Invoke-GroundskeeperTests.ps1
```

The test runner uses Pester 5. The full suite includes Linux process fixtures; process-reference coverage is reduced on Windows and macOS.

See the [documentation index](docs/INDEX.md) for the architecture, the drive-full runbook and the changelog. Groundskeeper is distributed under the [MIT license](LICENSE).
