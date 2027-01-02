# Groundskeeper documentation

- [README](../README.md) shows the live page, the storage list and the HTML report, and covers installation.
- [Storage reports](RUNBOOK.md#storage-reports) explains what gets listed, the settings and the cleanup options.
- [Architecture](ARCHITECTURE.md) describes the five public commands, disk access, test file ownership, storage scans, cleanup and destination actions, the live page, progress, bounded native commands and diagnostics.
- [Drive testing runbook](RUNBOOK.md#drive-testing) explains health, surface scans, file tests, USB verification and failure results.
- [Storage runbook](RUNBOOK.md#drive-full-no-folder-looks-big) covers missing disk space, comparisons with `du` and Windows verification.
- [Storage catalog](../Config/StorageCatalog.psd1): the known places with their `Safe to clean` or `Investigate` group and the paths for Linux and Windows.
- [Settings](../Config/Settings.psd1): the default report folder and whether log lines also print on screen (`ConsoleLog`).
- [Report assets](../Assets/report.css): `report.css` and `report.js`, inlined into the HTML report; `report.js` also holds the live page client.
- `docs/images/`: the README banner and screenshots. The folders shown in them are made up.
- [Changelog](CHANGELOG.md): what changed in each version.

## Module and repository files

- `DivergentCortex.Groundskeeper.psd1`: module manifest. Declares the five exported commands, the format file and the exported `$SyncHash`; `ModuleVersion` is the newest slot in `docs/CHANGELOG.md`.
- `DivergentCortex.Groundskeeper.psm1`: module loader. Imports Witness and `DivergentCortex.Invoke-Runspaces`, loads `Private/` and `Public/`, registers the pool workers and exports the five commands and `$SyncHash`.
- `DivergentCortex.Groundskeeper.Format.ps1xml`: table views for `Groundskeeper.StorageRow`, `Groundskeeper.Drive`, `Groundskeeper.DriveHealth` and `Groundskeeper.DriveTest`.
- `Modules/DivergentCortex.Witness/`: bundled copy of the Witness logging module used when `_modules/ps` is absent. `Public/Write-Log.ps1`, `Public/Initialize-Log.ps1` and `Public/Finalize-Log.ps1` write the log; `Invoke-WitnessTests.ps1` runs its Pester suite.
- `Modules/DivergentCortex.Invoke-Runspaces/`: bundled runspace pool. `README.md`, `CONTRACT.md` and `OWNERSHIP.md` describe it; `Public/Invoke-RunspacePool.ps1` and `Public/Register-RunspaceFunction.ps1` are the entry points.
- `LICENSE`: MIT license.
- `SECURITY.md`: how to report a vulnerability privately.
- `CHANGELOG.md`: symbolic link at the repository root to `docs/CHANGELOG.md`; it holds no separate content.

## Public commands

After import, use `Get-Command -Module DivergentCortex.Groundskeeper` to list commands and `Get-Help <command> -Full` to see choices, examples, output and limitations. For example, run `Get-Help Test-GroundskeeperDrive -Full`.

- `Public/Get-Groundskeeper.ps1`: the storage report, investigation, folder tree and HTML page.
- `Public/Invoke-Groundskeeper.ps1`: previews and runs cleanup of safe places, named paths and destination actions (`-BackupTo`, `-VerifyBackup`, `-Archive`, `-GoogleDrive`, `-Trash`).
- `Public/Show-Groundskeeper.ps1`: serves the report on loopback and cleans safe places after one confirmation.
- `Public/Get-GroundskeeperDriveHealth.ps1`: reports Windows or Linux drive health indicators, preserving unknown health.
- `Public/Test-GroundskeeperDrive.ps1`: offers a read-only drive picker, repeated file reads, bounded write verification, full surface reads or empty USB capacity checks.

## Private helpers

- `Private/Catalog/`: catalog loading and validation, path expansion, tool cache discovery, and catalog place records.
- `Private/Cleanup/`: storage cleanup, destination actions and the Pester test boundary. `Invoke-KeeperStorageCleanup.ps1` previews and applies cleanup, `Remove-KeeperStorageItem.ps1` rechecks and deletes one place, and `Test-KeeperTestBoundary.ps1` confines a Pester run to its TestDrive. `Invoke-KeeperPathAction.ps1` coordinates named operations, `TransferVerification.ps1` checks source trees and hashes streams, `VerifiedRemoval.ps1` handles local copies and ZIPs, and `NativeDestinations.ps1` handles rclone and system Trash.
- `Private/DriveTesting/`: the drive picker. The tests sit in subfolders.
  - `Access/`: administrator rights, sudo and UAC approval.
  - `Health/`: drive inventory, SMART and Windows health counters.
  - `Surface/`: whole-disk read scans and the system log check for resets.
  - `Capacity/`: USB target validation, reconnect and capacity verification.
  - `ReadWrite/`: file reads, the bounded write test and its cleanup.
- `Private/Errors/Get-WindowsErrorCode.ps1`: maps exceptions or HRESULTs to Windows-style error codes for execution failures on either platform.
- `Private/Findings/`: catalog and scan findings, totals, investigation, coverage, scan history, and growth records.
- `Private/Live/`: loopback listener setup, request validation, and request handling.
- `Private/Reporting/`: settings, output formatting, drive result records and their plain text, storage map, treemap, and HTML report generation.
- `Private/Scanning/`: pooled directory and process scans, disk-size support, mounts, and free-space inventory.
- `Private/Utilities/`: bounded native-command execution and redacted output tails.

## Tests

- `Tests/Groundskeeper.Module.Tests.ps1`: module load, exports, rendered help, parameter descriptions, the storage-only command surface, the console log default, pool function registration, and public command preview and early-exit logging outcomes.
- `Tests/Test-GroundskeeperMedia.Tests.ps1`: helper syntax, Witness output, drive selection, disposable surface and USB fixtures, corruption detection and cleanup safeguards.
- `Tests/Test-GroundskeeperDrive.Tests.ps1`: repeated reads, write opt-in, temporary-file cleanup, and unknown health values.
- `Tests/Request-KeeperDriveAccess.Tests.ps1`: asking for administrator access, refusal, and which programs may run elevated.
- `Tests/Update-KeeperSmartRecord.Tests.ps1`: SMART answers, including values the drive did not report.
- `Tests/Get-KeeperDiskEvent.Tests.ps1`: resets and I/O errors in the system log, and a log that cannot be read.
- `Tests/Get-KeeperVolumeContent.Tests.ps1`: the empty-drive check and the `lost+found` rule.
- `Tests/Complete-KeeperDriveRecord.Tests.ps1`: plain text for every reason code and the short tables.
- `Tests/Get-KeeperStorageFinding.Tests.ps1`, `Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1`: catalog findings and the cleanup modes.
- `Tests/Invoke-Groundskeeper.PathActions.Tests.ps1`: disposable file operations, failure handling and local rclone transport.
- `Tests/Read-KeeperCatalog.Tests.ps1`, `Tests/Resolve-KeeperToolFolder.Tests.ps1`: catalog validation and the tool folder lookup.
- `Tests/Get-KeeperHitPlace.Tests.ps1`, `Tests/Get-KeeperFoundPlace.Tests.ps1`, `Tests/Get-KeeperScanCoverage.Tests.ps1`, `Tests/Get-KeeperInvestigation.Tests.ps1`, `Tests/Get-KeeperScanHistory.Tests.ps1`: found places, the coverage line, `-Investigate`, and the scan history with the growth rows.
- `Tests/Get-KeeperDirectoryScan.Tests.ps1`, `Tests/Get-KeeperMap.Tests.ps1`, `Tests/Get-KeeperTreemapLayout.Tests.ps1`, `Tests/Get-KeeperHtmlReport.Tests.ps1`: scan, map, treemap and page.
- `Tests/Get-KeeperActiveProcessPath.Tests.ps1`: process scan completeness cases.
- `Tests/Show-Groundskeeper.Tests.ps1`: live page refusals, plan, clean, close and limits.
- `Tests/Groundskeeper.TestBoundary.Tests.ps1`: the test boundary guard in every deleting function.
- `Tests/Invoke-GroundskeeperTests.ps1`: the Pester 5 runner.
