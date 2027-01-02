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

1. Imports Witness, from the shared manifest under `_modules/ps/DivergentCortex.Witness` when available and the bundled `Modules/DivergentCortex.Witness` manifest otherwise, then `Modules/DivergentCortex.Invoke-Runspaces`.
2. Loads `Private/Errors/Get-WindowsErrorCode.ps1`, creates the module's one `$SyncHash`, reads the manifest and starts the log.
3. Loads the other private and public functions, applies the `Write-Log` console default from `Config/Settings.psd1`, and registers the pool workers.
4. Exports the five commands and `$SyncHash`.

`DivergentCortex.Groundskeeper.psd1` lists the exports explicitly. If the manifest cannot be read or a function file fails to load, the loader logs an Error naming the file and exports no commands.

## Storage

### Catalog

`Config/StorageCatalog.psd1` holds what the module knows about places, not a list of what to scan. Each entry has a group:

- `Safe to clean` places are caches the owning program rebuilds.
- `Investigate` places are left alone unless the user names one with `Invoke-Groundskeeper -Path` or `-ItemId`.

`Read-KeeperCatalog` reads and checks the file. A missing or unreadable catalog is reported with a reason; a malformed entry is rejected with a Warning naming its Id while the valid entries load. `Expand-KeeperCatalogPath` expands `~` and environment variables. For tools such as pip and npm, `Resolve-KeeperToolFolder` asks the tool where its cache is, with a limited wait.

The catalog's `Review` block holds the thresholds for the scan signals. [The runbook](RUNBOOK.md#what-gets-listed) lists the signals and their defaults.

### Finding places

`Get-KeeperStorageFinding` scans the drives once and builds its list from three sources:

| Source | Function | Can it be cleaned? |
| --- | --- | --- |
| Catalog entries | `Get-KeeperCatalogPlace` | Yes, when `Safe to clean`, `Ready` and not in use; a named ID or path can be cleaned in either group |
| Known folder names and marker files such as `CACHEDIR.TAG` met during the scan | `Get-KeeperHitPlace` | No. A Safe hit is listed as `Found`; an Investigate rule is listed as `Investigate` |
| Large, old, backup-like, log, copy or crowded folders and files | `Get-KeeperFoundPlace` | Only when you name it, listed as `Investigate` |

When a folder matches both groups, `Investigate` wins. A safe match is refused when it is a drive root, the home folder or a folder that holds the home folder, when it lies inside an Investigate place, or when it contains one. Each byte is counted in one place only: a folder that holds listed places shows what is left over.

`Get-KeeperScanCoverage` compares the scan with the used space the drives report. Below 99 percent it names what can hold the rest, such as folders it could not open or deleted files still held open. `Get-KeeperInvestigation` scans one place and returns its largest folders, files and file types.

### Growth

Each default scan is saved to `scans.json`: the time, the used and scanned bytes and the 300 largest places. The last five are kept. The file is `Groundskeeper/scans.json` under `XDG_STATE_HOME`, `~/.local/state` or `%LOCALAPPDATA%`. `Get-KeeperGrowth` compares the newest saved scan with the current one and returns places that gained at least 1 MiB, fastest per day first.

### Scanning

The drives come from `Get-KeeperDriveSpace`: ready fixed drives only, leaving out memory and virtual filesystems such as tmpfs, proc, sysfs, overlay and squashfs, drives under 1 GiB, network drives and a mount that repeats another mount's format and size with free space within 256 MiB (a bind mount); a drive it cannot read is named in `Unreadable`. `Get-KeeperDirectoryScan` walks folders on the shared pool. It does not follow links and stays on one filesystem unless told otherwise. Anything it cannot read is counted and reported.

Sizes are the space used on disk. `Initialize-KeeperDiskNative` compiles a small helper that asks the filesystem for allocated blocks, with `statx` on Linux and `GetCompressedFileSizeW` on Windows. Sparse files count only their allocated blocks, and a hard link counts once. If the helper cannot load, the scan uses file lengths and sets `DiskSizeSource` to `FileLength`.

### In-use check

A place is in use when a running program holds it. On Linux `Get-KeeperActiveProcessPath` reads every `/proc/<pid>` folder: working directory, executable, open files, mapped files, command line and environment. Windows and macOS use a smaller `Get-Process` check (plus the command line on Windows) and report it as reduced. Reads the user may not make are counted in `Unreadable`.

When the process list cannot be read (`ProcessListUnreadable`) or the pooled scan is incomplete (`ProcessScanIncomplete`), every removable place is `Not checked` and nothing is offered for cleaning. Destination actions also refuse an irreversible removal when the scan was reduced, or when unreadable reads are relevant to the source; on Linux, unrelated unreadable reads are logged and passed over.

### Cleanup

`Invoke-KeeperStorageCleanup` previews by default. With `-Apply` it asks about each place. `-Force` skips ordinary Safe prompts. The report labels locations requiring review as `Investigate`. Each row comes back with its Status; with `-Apply` a handled place reports `Removed`, `Declined`, `In use`, `Failed`, `Already empty` or `Not removed`, followed by one `CleanupTotal` row and the drives measured after the work.

- With no selection it empties only ready Safe to clean places. A named catalog ID empties its folders. A literal path removes the named file or folder itself.
- Named paths and explicitly selected Investigate IDs require a separate YES, even with `-Force` or `-Confirm:$false`. A path can refer to an Investigate location without a catalog ID. A path through a linked parent folder is checked and removed at its real location; a link at the named location itself is refused.
- Before removing a place it checks again that the location exists and is not a link, is not a drive root, the home folder or a folder that holds it, and is not a mount point. Only a named target with `-Force` may be busy.
- On Linux it also refuses a place with another filesystem mounted inside it, or when the mount table cannot be read.
- A link inside a removed folder is removed as a link without being followed.
- It keeps catalog folders, removes literal paths in full, logs each confirmation decision and every removal, and names skipped, refused and failed places with the reason. The closing line says how much was freed and where the log is.
- If the place cannot be measured afterwards, it reports `FreedSizeUnknown` instead of guessing, or `PartiallyRemoved` when entries were left behind.

### Destination actions

`Invoke-Groundskeeper -Path` with `-BackupTo`, `-VerifyBackup`, `-Archive`, `-GoogleDrive` or `-Trash` sends each source through `Invoke-KeeperPathAction`.

- `Set-KeeperPathPlan` resolves the source and destination, refuses a link anywhere in either path or above it, a drive root, and a source that is or holds the home folder or a mounted filesystem, and checks overlap and an existing parent. `-Archive` picks the nearest `.archive` folder or Git root and refuses a source that holds `.archive` or `.git` entries. `-GoogleDrive` requires an rclone remote of type drive. `New-KeeperBackupPlan` measures every input first, refuses duplicate destinations and overlapping paths, and compares the combined bytes with the destination's free space.
- `Get-KeeperTransferTree` reads the source through `Read-KeeperTransferWorker` on the shared pool in waves, recording links with their targets and never following them. `Invoke-KeeperTransferBatch` accepts a batch only when the pool errors are empty, its own `Read-KeeperTransferWorker_Errors` queue is empty, every input has a Complete worker status, and one successful result came back per entry.
- `New-KeeperLocalBackup` writes a new copy at `<destination>.partial-<id>`, compares the entries and SHA-256 file digests, and publishes it by rename. `-VerifyBackup` runs the same comparison against an existing destination without writing. `New-KeeperProjectArchive` writes a private ZIP under a `HHmmss_fff/<relative>` prefix, reads every entry back against its digest and publishes it. `Send-KeeperVerifiedUpload` runs rclone with progress and compares each remote file's size and MD5; `Complete-KeeperDriveBatch` rechecks the whole batch before removing the first original. `Move-KeeperToTrash` runs `gio trash` on Linux or moves to the Recycle Bin on Windows and never falls back to permanent deletion.
- Unless `-KeepSource` is given, `Complete-KeeperVerifiedRemoval` rechecks both trees and the open-file evidence, renames the original to `<source>.verified-<id>`, checks it again, installs a symbolic link for a local backup and deletes the held original. Until that rename is committed, a failure restores the original; if the restore cannot be verified, the holding path is reported in `RecoveryPath`. A later cleanup failure leaves the held copy at the `.verified-<id>` path, names it in `Reason` and reports `CleanupIncomplete`. Project ZIP and Google Drive removal leave no link. When the operation removes the source, a busy source is refused even with `-Force`; a keep-source copy is allowed while the source is in use. Local backups and project ZIPs require PowerShell 7.3 or later.
- Each action emits one `PathAction` record with `Operation`, `Source`, `Destination`, `Status` (`Preview`, `Declined`, `Cancelled`, `Verified`, `Linked`, `Archived`, `Uploaded`, `Trashed`, `Failed` or `CleanupIncomplete`), `Verified`, `Reason`, `LogPath`, `SizeBytes`, `FileCount`, `RequiredBytes`, `AvailableBytes`, `Links`, `PartialPath`, `RecoveryPath`, `SourceRemoved` and `Duration`; a Google Drive transfer also emits one `DriveUploadFile` record per file.

During a Pester run, `Test-KeeperTestBoundary` makes every deleting function refuse any path outside `TestDrive`.

## HTML report

`Get-KeeperMapModel` turns a scan into a tree with sizes, file counts and cleanup marks. `Get-KeeperMap` prints it to the console. `Get-KeeperTreemapLayout` lays it out as a treemap, and `ConvertTo-KeeperHtmlReport` builds the page from the section builders (`Get-KeeperHtmlSummary`, `Get-KeeperHtmlCleanupList`, `Get-KeeperHtmlTreemap`, `Get-KeeperHtmlTree`, `Get-KeeperHtmlScanDetail`) with `Assets/report.css` and `Assets/report.js` inlined and every name escaped.

`Get-KeeperHtmlPage` scans once, reads the totals, drives and assets, and returns the page text; both the saved report and the live page start there. `Get-KeeperHtmlReport` writes the file. The saved page loads nothing from outside and runs no cleanup.

## Live page

`Show-Groundskeeper` serves the same page with buttons that clean. `New-KeeperLiveSession` listens on `127.0.0.1` only, on a random port unless `-Port` is given, and makes a random 24-byte key that every address must carry. The key is never logged.

`Resolve-KeeperLiveRequest` checks each request:

- The Host header must be the session's own address and port. An Origin header must match the session origin, and is required on a POST; a Sec-Fetch-Site header, when present, must say same-origin or none.
- The key must match, or the answer is 404.
- Only the page itself and `ping`, `plan`, `clean` and `close` exist.
- A POST must be JSON and at most 64 KB.
- The page sends place ids, never paths, and at most 100 at a time.

`plan` and `clean` check every place again, and `clean` goes through `Remove-KeeperStorageItem`, so all the cleanup checks above apply. The page is sent with a content security policy that blocks everything except its own inline code and calls back to the same address.

The session ends when the page closes it, on Ctrl+C, after 45 seconds without a ping, after 120 seconds if the page never loads, or after `-IdleMinutes` without a page load, plan, clean or close request.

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

The Windows reader runs in a separate Windows PowerShell 5.1 process and opens `\\.\PhysicalDrive<N>` with `[System.IO.File]::Open`. The surface scan has not been run on Windows and is expected to fail when it opens the disk.

### File read and small write

`Test-KeeperDriveRead` reads one file several times and compares SHA-256 digests. It works through the filesystem and cannot rule out cached data.

`Test-KeeperDriveWrite` creates one new file of random data, reads it back, compares it and removes it. It asks the system to skip its memory cache. Where the filesystem refuses, `CacheBypassed` is false and the message says a match does not prove the drive returned the data. The size limit is 1024 MiB, and 256 MiB must stay free.

### USB capacity

1. `Get-KeeperCapacityTarget` checks that the target is one writable USB filesystem on a USB disk, with a partition covering at least 95 percent of the disk and the filesystem at least 90 percent of it. `Test-KeeperDriveCapacity` then requires at least 90 percent of the disk to fit in test data.
2. `Get-KeeperVolumeContent` checks that the disk is empty, before approval and again before the first write. Only an empty `lost+found` is allowed.
3. `Write-KeeperCapacityData` fills the free space with random files of up to 1 GiB and keeps a digest of each 4 MiB block in memory.
4. `Wait-KeeperCapacityReconnect` waits for the disk to disappear and for the same disk to return. This stops the system answering from memory.
5. `Read-KeeperCapacityData` compares every block, and `Remove-KeeperCapacityData` removes the files.

Before each deletion the cleanup checks the disk, the file length, that it is not a link and that it still starts with the bytes that were written. Changed files are left alone. Only verified bytes count as covered.

### Results

Every media test returns the same fields; a health report returns one record per drive. `Reason` is a stable code for scripts, and `Message` is the sentence shown on screen: a check that sets its own keeps it, and `Complete-KeeperDriveRecord` fills the rest from the reason code or status. `DivergentCortex.Groundskeeper.Format.ps1xml` defines the short tables.

The [drive testing runbook](RUNBOOK.md#drive-testing) explains the choices and failures.

## Shared pool

Folder scans, process scans and transfer verification run on one pool. It can run five functions: `Read-KeeperTransferWorker`, `Get-WindowsErrorCode`, `Get-KeeperProcessReference`, `Read-KeeperProcessWorker` and `Read-KeeperDirectoryWorker`. They never call `Write-Log`. They return records, and `Read-KeeperTransferWorker` queues diagnostic lines in `$SyncHash.LogQueue`, which the pool's main thread relays to `Write-Log`.

`$SyncHash` stays readable after a scan. `InvokeRunspacePool_Errors` holds the failures, and `InvokeRunspacePool_Input`, `InvokeRunspacePool_Steps`, `InvokeRunspacePool_Results`, `InvokeRunspacePool_Progress` and `InvokeRunspacePool_WorkerStatus` hold the rest. A path transfer adds its own `Read-KeeperTransferWorker_*` keys to the same table. The pool closes when the module is removed.

## Progress

Long operations show `Write-Progress` on the main thread and close each bar with `-Completed`. The shared pool reports the processed count and an ETA for every run; a failing `Write-Progress` stops further progress calls for that run, logs a Warning and is recorded in `InvokeRunspacePool_Errors`. When `ExpectedBytes` is set, `Get-KeeperDirectoryScan` draws one bar for the whole scan with folders read, bytes found of the expected amount and the time left; it stays below 100 percent until the scan ends, and `Get-KeeperStorageFinding` passes the used space of the drives. Transfer verification reports tree reads with the entry count, and stream copying and hashing by bytes done, elapsed time and ETA, and `Invoke-KeeperPathAction` and `Complete-KeeperDriveBatch` report their phases. Drive tests draw bars for each surface read (one per disk on Linux), file read and write verification, capacity write, read and remove, and the reconnect wait.

## Native commands

`Invoke-KeeperNativeCommand` runs command-line programs for tool cache lookup (`Resolve-KeeperToolFolder`), SMART health and administrator reads (`Get-KeeperDriveHealth`, `Invoke-KeeperLinuxDiskRead`), the kernel log (`Get-KeeperDiskEvent`) and USB inventory (`Get-KeeperCapacityTarget`). It closes the program's standard input, captures standard output and standard error, and holds one `TimeoutSeconds` deadline across the exit wait and both output reads, so partial output is returned when the deadline passes. The default is 60 seconds; `Resolve-KeeperToolFolder` uses 20, `Get-KeeperCapacityTarget` 15, `Get-KeeperDriveHealth` and the kernel log access check 30, the kernel log read 60, and the administrator SMART read 120. It returns `Success`, `ExitCode`, `StandardOutput`, `StandardError`, `TimedOut`, `ElapsedMilliseconds` and `Reason`: `NativeCommandNotStarted` on a start failure, `NativeCommandFailed` on a non-zero exit, `NativeCommandTimedOut` when the deadline passes, and `NativeCommandWaitFailed` when the wait or a read throws. A timeout ends the program, and its children too on PowerShell 6 and later; a program that has already exited while a child holds its output open is left alone and the Warning says so. A start failure, a timeout and a non-zero exit each log one Warning naming the program and its elapsed time; the timeout and non-zero exit warnings include the redacted output tail from `Get-KeeperRedactedTail`, which flattens the output to one line, redacts credential values and keeps the last 400 characters.

## Logging

Witness writes to `logs/` in the module folder, or to the file named by `KEEPER_LOG_PATH`. Routine lines stay in the file unless `ConsoleLog` is `On` in `Config/Settings.psd1`. Lines a command marks for the host, such as step and completion lines and warnings, print on screen either way, as do drive warnings and reconnect instructions. Use `-Verbose` for detail.

Each public command logs intent and a verified outcome. `Get-Groundskeeper`, `Invoke-Groundskeeper`, `Show-Groundskeeper` and `Get-GroundskeeperDriveHealth` log a start line at Info when they begin, and `Test-GroundskeeperDrive` logs one for each read, surface, write-verification or capacity mode it starts. Success is logged only for an outcome the command established: `Get-Groundskeeper` after a report, investigation, tree or HTML report completes; `Get-GroundskeeperDriveHealth` after inventorying drives; `Show-Groundskeeper` when the session stops; `Test-GroundskeeperDrive` for a successful test; and `Invoke-Groundskeeper` for a completed catalog or path cleanup, a preview of them, or every destination path completing. A run that cannot finish logs Warning or Error and returns without Success: a missing or unreadable catalog, incomplete scan, failed history save, missing or unreadable target, failed inventory, unusable path, disabled operation or incomplete cleanup. `Invoke-Groundskeeper` logs Error when any destination path fails, Warning when a path is declined without a failure, and Info when a destination operation completes for fewer paths than requested.
