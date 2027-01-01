# Architecture

Groundskeeper exports five commands. Each public function reads its parameters, calls private helpers and returns records. The work is in feature folders under `Private/`, listed in the [index](INDEX.md#private-helpers).

| Command | Entry point in `Private/` |
| --- | --- |
| `Get-Groundskeeper` | `Get-KeeperStorageFinding`, `Get-KeeperInvestigation`, `Get-KeeperMap`, `Get-KeeperHtmlReport` |
| `Invoke-Groundskeeper` | `Invoke-KeeperStorageCleanup` for direct cleanup or `Invoke-KeeperPathAction` for an explicit destination |
| `Show-Groundskeeper` | `New-KeeperLiveSession`, `Invoke-KeeperLiveRequest` |
| `Get-GroundskeeperDriveHealth` | `Get-KeeperDriveHealth` |
| `Test-GroundskeeperDrive` | `Invoke-KeeperDriveSelection`, `Test-KeeperDriveRead`, `Test-KeeperDriveWrite`, `Test-KeeperDriveSurface`, `Test-KeeperDriveCapacity` |

## Loading

`DivergentCortex.Groundskeeper.psm1` does this once at import:

1. Imports `DivergentCortex.Invoke-Runspaces` from `Modules/`. Uses the shared Witness manifest under `_modules/ps` when available and the bundled `Modules/DivergentCortex.Witness` manifest in standalone installations.
2. Loads `Private/Errors/Get-WindowsErrorCode.ps1`, then the other private and public functions.
3. Creates the module's one `$SyncHash` and registers the functions the pool may run.
4. Exports the five commands and `$SyncHash`.

`DivergentCortex.Groundskeeper.psd1` lists the exports explicitly.

## Storage

### Catalog

`Config/StorageCatalog.psd1` holds what the module knows about places, not a list of what to scan. Each entry has a group:

- `Safe to clean` places are caches the owning program rebuilds.
- `Investigate` places are left alone unless the user names one with `Invoke-Groundskeeper -Path` or `-ItemId`.

`Read-KeeperCatalog` reads and checks the file. A missing or invalid file is reported with a reason. `Expand-KeeperCatalogPath` expands `~` and environment variables. For tools such as pip and npm, `Resolve-KeeperToolFolder` asks the tool where its cache is, with a limited wait.

### Finding places

`Get-KeeperStorageFinding` scans the drives once and builds its list from three sources:

| Source | Function | Can it be cleaned? |
| --- | --- | --- |
| Catalog entries | `Get-KeeperCatalogPlace` | Yes, when `Safe to clean`, `Ready` and not in use |
| Known folder names and `CACHEDIR.TAG` files met during the scan | `Get-KeeperHitPlace` | No, listed as `Found` |
| Large, old, backup-like or crowded folders and files | `Get-KeeperFoundPlace` | Only when you name it, listed as `Investigate` |

When a folder matches both groups, `Investigate` wins. A safe match is refused when it lies inside an Investigate place or contains one. Each byte is counted in one place only: a folder that holds listed places shows what is left over.

`Get-KeeperScanCoverage` compares the scan with the used space the drives report. Below 99 percent it names what can hold the rest, such as folders it could not open or deleted files still held open. `Get-KeeperInvestigation` scans one place and returns its largest folders, files and file types.

### Growth

Each default scan is saved to `scans.json`: the time, the used and scanned bytes and the 300 largest places. The last five are kept. The file is under `XDG_STATE_HOME` or `~/.local/state` on Linux and `%LOCALAPPDATA%` on Windows. `Get-KeeperGrowth` compares the newest saved scan with the current one and returns places that gained at least 1 MiB, fastest per day first.

### Scanning

`Get-KeeperDirectoryScan` walks folders on the shared pool. It does not follow links and stays on one filesystem unless told otherwise. Anything it cannot read is counted and reported.

Sizes are the space used on disk. `Initialize-KeeperDiskNative` compiles a small helper that asks the filesystem for allocated blocks, with `statx` on Linux and `GetCompressedFileSizeW` on Windows. Sparse files count only their allocated blocks, and a hard link counts once. If the helper cannot load, the scan uses file lengths and sets `DiskSizeSource` to `FileLength`.

### In-use check

A place is in use when a running program holds it. On Linux `Get-KeeperActiveProcessPath` reads every `/proc/<pid>` folder: working directory, executable, open files, mapped files, command line and environment. Windows and macOS use a smaller `Get-Process` check and report it as reduced.

If the scan is incomplete, it fails with `ProcessScanIncomplete` and nothing is offered for cleaning.

### Cleanup

`Invoke-KeeperStorageCleanup` previews by default. With `-Apply` it asks about each place. `-Force` skips ordinary Safe prompts. The report labels locations requiring review as `Investigate`.

- With no selection it empties only ready Safe to clean places. A named catalog ID empties its folders. A literal path removes the named file or folder itself.
- Named paths and explicitly selected Investigate IDs require a separate YES, even with `-Force` or `-Confirm:$false`. A path can refer to an Investigate location without a catalog ID.
- It checks again that the location exists and is not a link. Only a named target with `-Force` may be busy.
- It refuses a place with another drive mounted inside it, or when the mount list cannot be read.
- It keeps catalog folders, removes literal paths in full and logs every removal.
- If the place cannot be measured afterwards, it reports `FreedSizeUnknown` instead of guessing.

During a Pester run, `Test-KeeperTestBoundary` makes every deleting function refuse any path outside `TestDrive`.

## HTML report

`Get-KeeperMapModel` turns a scan into a tree with sizes, file counts and cleanup marks. `Get-KeeperMap` prints it to the console. `Get-KeeperTreemapLayout` lays it out as a treemap, and `ConvertTo-KeeperHtmlReport` builds the page with `Assets/report.css` and `Assets/report.js` inlined and every name escaped.

`Get-KeeperHtmlReport` writes the file. The saved page loads nothing from outside and runs no cleanup.

## Live page

`Show-Groundskeeper` serves the same page with buttons that clean. `New-KeeperLiveSession` listens on `127.0.0.1` only, on a random port unless `-Port` is given, and makes a random 24-byte key that every address must carry. The key is never logged.

`Resolve-KeeperLiveRequest` checks each request:

- The host and origin must be the session's own.
- The key must match, or the answer is 404.
- Only the page itself and `ping`, `plan`, `clean` and `close` exist.
- A POST must be JSON and at most 64 KB.
- The page sends place ids, never paths, and at most 100 at a time.

`plan` and `clean` check every place again, and `clean` goes through `Remove-KeeperStorageItem`, so all the cleanup checks above apply. The page is sent with a content security policy that blocks everything except its own inline code and calls back to the same address.

The session ends when the page closes it, on Ctrl+C, after 45 seconds without a ping, after 120 seconds if the page never loads, or after `-IdleMinutes` without a request.

## Drive checks

### Choosing a drive

`Invoke-KeeperDriveSelection` lists the drives before it asks for anything else. `Select-KeeperDriveTest` offers one drive or all of them, and only read-only checks. Write tests need an explicit path and cannot be started from the picker or with `-All`.

### Administrator rights

Every read is tried with your own rights first. When access is denied, `Request-KeeperDriveAccess` asks once. On Linux only `smartctl` or `dd` then runs through `sudo`. On Windows a separate reader starts through UAC. The module never restarts itself with administrator rights, and the write tests never ask for them.

Declining leaves the drive unchecked, not failed.

### Health

`Get-KeeperDriveHealth` uses Windows Storage counters, or `smartctl` on Linux. `Get-KeeperSmartAssessment` keeps failed queries, past warnings and current failures apart. A drive that gives no readable health data stays `Unknown`. No long self-test is started.

### Surface scan

`Test-KeeperDriveSurface` reads the whole disk and reports the first range that failed. On Linux each disk gets its own `dd` with 16 MiB direct reads, so several disks run at once and one failure does not stop the others.

Afterwards `Get-KeeperDiskEvent` looks in the system log for resets and I/O errors on that disk since the scan began. Any match turns a complete read into `ConnectionUnstable`. If the log cannot be read, the result says so.

The Windows reader opens the disk with a .NET Framework `FileStream`, which Microsoft documents as refusing device paths. Expect that scan to fail when it opens the disk.

### File read and small write

`Test-KeeperDriveRead` reads one file several times and compares SHA-256 digests. It works through the filesystem and cannot rule out cached data.

`Test-KeeperDriveWrite` creates one new file of random data, reads it back, compares it and removes it. It asks the system to skip its memory cache. Where the filesystem refuses, `CacheBypassed` is false and the message says a match does not prove the drive returned the data. The size limit is 1024 MiB, and 256 MiB must stay free.

### USB capacity

1. `Get-KeeperCapacityTarget` checks that the target is one USB filesystem covering almost the whole disk, with at least 90 percent of it testable.
2. `Get-KeeperVolumeContent` checks that the disk is empty, before approval and again before the first write. Only an empty `lost+found` is allowed.
3. `Write-KeeperCapacityData` fills the free space with random files of up to 1 GiB and keeps a digest of each 4 MiB block in memory.
4. `Wait-KeeperCapacityReconnect` waits for the disk to disappear and for the same disk to return. This stops the system answering from memory.
5. `Read-KeeperCapacityData` compares every block, and `Remove-KeeperCapacityData` removes the files.

Before each deletion the cleanup checks the disk, the file length, that it is not a link and that it still starts with the bytes that were written. Changed files are left alone. Only verified bytes count as covered.

### Results

Every check returns the same fields. `Reason` is a stable code for scripts, and `Message` is the sentence shown on screen, added by `Complete-KeeperDriveRecord`. `DivergentCortex.Groundskeeper.Format.ps1xml` defines the short tables.

The [drive testing runbook](RUNBOOK.md#drive-testing) explains the choices and failures.

## Shared pool

Folder and process scans run on one pool. It can run four functions: `Get-WindowsErrorCode`, `Get-KeeperProcessReference`, `Read-KeeperProcessWorker` and `Read-KeeperDirectoryWorker`. They never write to the log. They return records, and the main thread logs.

`$SyncHash` stays readable after a scan. `$SyncHash['InvokeRunspacePool_Errors']` holds the failures, and `_Results`, `_Input`, `_Steps`, `_Progress` and `_WorkerStatus` hold the rest. The pool closes when the module is removed.

## Logging

Witness writes to `logs/` in the module folder, or to the file named by `KEEPER_LOG_PATH`. Routine lines stay in the file unless `ConsoleLog` is `On` in `Config/Settings.psd1`. Drive warnings and reconnect instructions always appear on screen. Use `-Verbose` for detail.
