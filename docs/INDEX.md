
# Groundskeeper documentation

- [README](../README.md): install, configure, assess, and maintain.
- [Architecture](ARCHITECTURE.md): provider ownership, version authority, health records and their one table view, the pooled process scan and version sizing, cache version records (orphan and retired handling), and diagnostics.
- [Configuration example](../Config/CacheRetentionRules.psd1): provider homes, cache rules (including `RetiredPlugins`), and disk thresholds.
- [Scheduled retention](../deploy/systemd/README.md): example Linux user units.
- [Changelog](CHANGELOG.md): verified changes.

## Private helpers added for cache records

- `Private/Register-KeeperPoolWorker.ps1`: registers the pool worker functions at import.
- `Private/Test-KeeperOrphanOnlyFolder.ps1`: true when a version folder holds only the `.orphaned_at` marker.
- `Private/Get-KeeperCodexInstalledCachePath.ps1`: cache folders of the plugins `codex plugin list` reports installed.
- `Private/Get-KeeperReasonText.ps1`: reason codes to plain sentences for the health report.
- `Private/Invoke-KeeperNativeCommand.ps1`: runs a provider CLI with captured output and a time limit; used by the codex, grok and agy readers.
- `Private/Test-KeeperPluginContentCurrent.ps1`: compares an unversioned installed plugin copy with its marketplace source by file hash; used by the Gemini reader.
- `Tests/Get-KeeperGeminiPluginInventory.Tests.ps1`: loaded, built-in, unloaded, version, content-verified and content-stale Gemini cases.
- `Tests/Invoke-KeeperNativeCommand.Tests.ps1`: output, exit, argument, environment, timeout, held-open output and start-failure cases.
- `Tests/Get-Groundskeeper.Progress.Tests.ps1`: provider timing lines, plugin status, disk, clutter and stage progress bars.
- `Tests/Get-KeeperActiveProcessPath.Tests.ps1`: process scan completeness cases.
- `Tests/Get-KeeperCacheVersionStatus.Tests.ps1`: status, orphan, retired and plan cases.
