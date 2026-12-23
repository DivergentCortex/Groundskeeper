
# Groundskeeper documentation

- [README](../README.md): install, configure, assess, and maintain.
- [Architecture](ARCHITECTURE.md): the three commands, the storage catalog and cleanup, the directory scan, map and HTML report, the live page security model, provider ownership, version authority, health records and their one table view, the pooled process scan and version sizing, cache version records (orphan and retired handling), and diagnostics.
- [Configuration example](../Config/CacheRetentionRules.psd1): provider homes, cache rules (including `RetiredPlugins`), and disk thresholds.
- [Storage catalog](../Config/StorageCatalog.psd1): cleanup places with their `Safe to clean` or `Your call` group and the paths for Linux and Windows.
- [Report assets](../Assets/report.css): `report.css` and `report.js`, inlined into the HTML report; `report.js` also holds the live page client.
- [Scheduled retention](../deploy/systemd/README.md): example Linux user units.
- [Changelog](CHANGELOG.md): verified changes.

## Private helpers added for cache records

- `Private/Register-KeeperPoolWorker.ps1`: registers the pool worker functions at import.
- `Private/Test-KeeperOrphanOnlyFolder.ps1`: true when a version folder holds only the `.orphaned_at` marker.
- `Private/Get-KeeperCodexInstalledCachePath.ps1`: cache folders of the plugins `codex plugin list` reports installed.
- `Private/Get-KeeperReasonText.ps1`: reason codes to plain sentences for the health report.
- `Private/Invoke-KeeperNativeCommand.ps1`: runs a provider CLI with closed standard input, captured output (partial output kept on a timeout) and a time limit; used by the codex, grok and agy readers.
- `Private/Get-KeeperRedactedTail.ps1`: flattens and redacts the tail of program output for a log line.
- `Private/Get-KeeperCodexPluginList.ps1`: asks Codex for its plugin list once per run and shares the answer.
- `Private/Format-KeeperClutterSection.ps1`: orders the clutter rows (failed first, largest first) and adds the closing total row.
- `Private/Test-KeeperPluginContentCurrent.ps1`: compares an unversioned installed plugin copy with its marketplace source by file hash; used by the Gemini reader.
- `Tests/Get-KeeperGeminiPluginInventory.Tests.ps1`: loaded, built-in, unloaded, version, content-verified and content-stale Gemini cases.
- `Tests/Invoke-KeeperNativeCommand.Tests.ps1`: output, exit, argument, environment, timeout, held-open output and start-failure cases.
- `Tests/Get-Groundskeeper.Progress.Tests.ps1`: provider timing lines, per-provider row results, plugin status, disk, clutter and stage progress bars.
- `Tests/Get-Groundskeeper.Scoping.Tests.ps1`: per-section scoping, the shared Codex list and the clutter report order and total.
- `Tests/Get-KeeperRedactedTail.Tests.ps1`: whitespace, credential redaction and tail length cases.
- `Tests/Get-KeeperActiveProcessPath.Tests.ps1`: process scan completeness cases.
- `Tests/Get-KeeperCacheVersionStatus.Tests.ps1`: status, orphan, retired and plan cases.

## Storage, map, HTML and live page

- `Public/Show-Groundskeeper.ps1`: serves the report on loopback and cleans the safe items after one confirmation.
- `Private/Get-KeeperStorageFinding.ps1`, `Private/Get-KeeperStorageTotal.ps1`: measure the catalog places and total them.
- `Private/Remove-KeeperStorageItem.ps1`, `Private/Invoke-KeeperStorageCleanup.ps1`: delete one safe item after re-checking it, and drive the preview, prompt and force modes.
- `Private/Test-KeeperTestBoundary.ps1`: keeps deletes inside the Pester TestDrive while a test runs.
- `Private/Get-KeeperDirectoryScan.ps1`, `Private/Read-KeeperDirectoryWorker.ps1`: one pooled walk of a folder that counts what it could not read.
- `Private/Get-KeeperMapModel.ps1`, `Private/Get-KeeperMapNode.ps1`, `Private/Get-KeeperMap.ps1`, `Private/Get-KeeperTreemapLayout.ps1`: map model, nodes, console tree and treemap layout.
- `Private/Get-KeeperDriveSpace.ps1`, `Private/Get-KeeperMountPoint.ps1`, `Private/Format-KeeperAge.ps1`: drive summary and display helpers.
- `Private/ConvertTo-KeeperHtmlReport.ps1`, `Private/Get-KeeperHtmlPage.ps1`, `Private/Get-KeeperHtmlReport.ps1`: build the page, assemble it with the assets, write it to a file.
- `Private/New-KeeperLiveSession.ps1`, `Private/Resolve-KeeperLiveRequest.ps1`, `Private/Invoke-KeeperLiveRequest.ps1`: listener and key, the per-request checks and actions, and the request pump with its limits.
- `Tests/Get-KeeperStorageFinding.Tests.ps1`, `Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1`: catalog findings and the cleanup modes.
- `Tests/Get-KeeperDirectoryScan.Tests.ps1`, `Tests/Get-KeeperMap.Tests.ps1`, `Tests/Get-KeeperTreemapLayout.Tests.ps1`, `Tests/Get-KeeperHtmlReport.Tests.ps1`: scan, map, treemap and page.
- `Tests/Show-Groundskeeper.Tests.ps1`: live page refusals, plan, clean, close and limits.
- `Tests/Groundskeeper.TestBoundary.Tests.ps1`: the test boundary guard in every deleting function.
- `Tests/Get-KeeperClutterReport.Tests.ps1`, `Tests/Get-KeeperGrokPluginInventory.Tests.ps1`: clutter report and Grok inventory cases.
