# Groundskeeper documentation

- [README](../README.md): install, see what can be cleaned, map a folder, clean, and the live page.
- [Architecture](ARCHITECTURE.md): the three commands, the storage catalog and cleanup, the on-disk size scan, the map and HTML report, the live page security model, the pooled process scan and diagnostics.
- [Runbook](RUNBOOK.md): what to check when a drive is full and no folder looks big (Linux and Windows), how to check reported sizes against `du`, and the Windows proof plan.
- [Storage catalog](../Config/StorageCatalog.psd1): the known places with their `Safe to clean` or `Investigate` group and the paths for Linux and Windows.
- [Settings](../Config/Settings.psd1): the default report folder and whether log lines also print on screen (`ConsoleLog`).
- [Report assets](../Assets/report.css): `report.css` and `report.js`, inlined into the HTML report; `report.js` also holds the live page client.
- [Changelog](CHANGELOG.md): verified changes.

## Public commands

- - `Public/Get-Groundskeeper.ps1`: the storage report, investigation, folder tree and HTML page.
- `Public/Invoke-Groundskeeper.ps1`: previews and runs cleanup of safe places.
- `Public/Show-Groundskeeper.ps1`: serves the report on loopback and cleans safe places after one confirmation.
- `Public/Get-GroundskeeperDriveHealth.ps1`: reports Windows or Linux drive health indicators, preserving unknown health.
- `Public/Test-GroundskeeperDrive.ps1`: selects repeated file reads, bounded write verification, full surface reads or empty USB capacity checks.

## Private helpers

- `Private/Catalog/`: catalog loading and validation, path expansion, tool cache discovery, and catalog place records.
- `Private/Cleanup/`: safe-place cleanup, its test boundary, and the Pester-only restriction on paths outside `TestDrive` or through a reparse point.
- `Private/DriveTesting/`: health inventory, file checks, whole-disk read scans, USB target validation, reconnect and capacity verification.
- `Private/Errors/Get-WindowsErrorCode.ps1`: maps exceptions or HRESULTs to Windows-style error codes for execution failures on either platform.
- `Private/Findings/`: catalog and scan findings, totals, investigation, coverage, scan history, and growth records.
- `Private/Live/`: loopback listener setup, request validation, and request handling.
- `Private/Reporting/`: settings, output formatting, storage map, treemap, and HTML report generation.
- `Private/Scanning/`: pooled directory and process scans, disk-size support, mounts, and free-space inventory.
- `Private/Utilities/`: bounded native-command execution and redacted output tails.

## Tests

- `Tests/Groundskeeper.Module.Tests.ps1`: module load, exports, the storage-only command surface and pool function registration.
- `Tests/Test-GroundskeeperMedia.Tests.ps1`: disposable surface and USB fixtures, corruption detection and cleanup safeguards.
- `Tests/Test-GroundskeeperDrive.Tests.ps1`: repeated reads, write opt-in, temporary-file cleanup, and unknown health values.
- `Tests/Get-KeeperStorageFinding.Tests.ps1`, `Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1`: catalog findings and the cleanup modes.
- `Tests/Read-KeeperCatalog.Tests.ps1`, `Tests/Resolve-KeeperToolFolder.Tests.ps1`: catalog validation and the tool folder lookup.
- `Tests/Get-KeeperHitPlace.Tests.ps1`, `Tests/Get-KeeperFoundPlace.Tests.ps1`, `Tests/Get-KeeperScanCoverage.Tests.ps1`, `Tests/Get-KeeperInvestigation.Tests.ps1`, `Tests/Get-KeeperScanHistory.Tests.ps1`: found places, the coverage line, `-Investigate`, and the scan history with the growth rows.
- `Tests/Get-KeeperDirectoryScan.Tests.ps1`, `Tests/Get-KeeperMap.Tests.ps1`, `Tests/Get-KeeperTreemapLayout.Tests.ps1`, `Tests/Get-KeeperHtmlReport.Tests.ps1`: scan, map, treemap and page.
- `Tests/Get-KeeperActiveProcessPath.Tests.ps1`: process scan completeness cases.
- `Tests/Show-Groundskeeper.Tests.ps1`: live page refusals, plan, clean, close and limits.
- `Tests/Groundskeeper.TestBoundary.Tests.ps1`: the test boundary guard in every deleting function.
- `Tests/Invoke-GroundskeeperTests.ps1`: the Pester 5 runner.
