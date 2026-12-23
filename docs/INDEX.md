# Groundskeeper documentation

- [README](../README.md): install, see what can be cleaned, map a folder, clean, and the live page.
- [Architecture](ARCHITECTURE.md): the three commands, the storage catalog and cleanup, the on-disk size scan, the map and HTML report, the live page security model, the pooled process scan and diagnostics.
- [Runbook](RUNBOOK.md): what to check when a drive is full and no folder looks big (Linux and Windows), how to check reported sizes against `du`, and the Windows proof plan.
- [Storage catalog](../Config/StorageCatalog.psd1): the known places with their `Safe to clean` or `Investigate` group and the paths for Linux and Windows.
- [Report assets](../Assets/report.css): `report.css` and `report.js`, inlined into the HTML report; `report.js` also holds the live page client.
- [Changelog](CHANGELOG.md): verified changes.

## Public commands

- `Public/Get-Groundskeeper.ps1`: the storage report, the folder tree and the HTML page.
- `Public/Invoke-Groundskeeper.ps1`: previews and runs the cleanup of the safe places.
- `Public/Show-Groundskeeper.ps1`: serves the report on loopback and cleans the safe places after one confirmation.

## Storage, scan, map, HTML and live page helpers

- `Private/Get-KeeperStorageFinding.ps1`, `Private/Get-KeeperStorageTotal.ps1`: measure the catalog places and total them.
- `Private/Remove-KeeperStorageItem.ps1`, `Private/Invoke-KeeperStorageCleanup.ps1`: delete one safe place after re-checking it, and drive the preview, prompt and force modes.
- `Private/Test-KeeperTestBoundary.ps1`: keeps deletes inside the Pester TestDrive while a test runs.
- `Private/Get-KeeperDirectoryScan.ps1`, `Private/Read-KeeperDirectoryWorker.ps1`: one pooled walk of a folder that counts what it could not read.
- `Private/Initialize-KeeperDiskNative.ps1`: compiles the on-disk size reader for Linux or Windows and reports whether it loaded.
- `Private/Get-KeeperActiveProcessPath.ps1`, `Private/Get-KeeperProcessReference.ps1`, `Private/Get-KeeperProcessStartTime.ps1`: find the programs that hold a folder open; the first two feed the in-use status.
- `Private/Get-KeeperMapModel.ps1`, `Private/Get-KeeperMapNode.ps1`, `Private/Get-KeeperMap.ps1`, `Private/Get-KeeperTreemapLayout.ps1`: map model, nodes, console tree and treemap layout.
- `Private/Get-KeeperDriveSpace.ps1`, `Private/Get-KeeperMountPoint.ps1`, `Private/Format-KeeperAge.ps1`, `Private/Format-KeeperSize.ps1`: drive summary and display helpers.
- `Private/ConvertTo-KeeperHtmlReport.ps1`, `Private/Get-KeeperHtmlPage.ps1`, `Private/Get-KeeperHtmlReport.ps1`: build the page, assemble it with the assets, write it to a file.
- `Private/New-KeeperLiveSession.ps1`, `Private/Resolve-KeeperLiveRequest.ps1`, `Private/Invoke-KeeperLiveRequest.ps1`: listener and key, the per-request checks and actions, and the request pump with its limits.
- `Private/Get-WindowsErrorCode.ps1`: maps an exception or HRESULT to an exit code.

## Tests

- `Tests/Groundskeeper.Module.Tests.ps1`: module load, exports, the storage-only command surface and pool function registration.
- `Tests/Get-KeeperStorageFinding.Tests.ps1`, `Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1`: catalog findings and the cleanup modes.
- `Tests/Get-KeeperDirectoryScan.Tests.ps1`, `Tests/Get-KeeperMap.Tests.ps1`, `Tests/Get-KeeperTreemapLayout.Tests.ps1`, `Tests/Get-KeeperHtmlReport.Tests.ps1`: scan, map, treemap and page.
- `Tests/Get-KeeperActiveProcessPath.Tests.ps1`: process scan completeness cases.
- `Tests/Show-Groundskeeper.Tests.ps1`: live page refusals, plan, clean, close and limits.
- `Tests/Groundskeeper.TestBoundary.Tests.ps1`: the test boundary guard in every deleting function.
- `Tests/Invoke-GroundskeeperTests.ps1`: the Pester 5 runner.
