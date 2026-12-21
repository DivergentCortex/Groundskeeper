# Architecture

Groundskeeper exports two commands. `Get-Groundskeeper` assesses installed custom plugins, cache retention and storage. `Invoke-Groundskeeper` previews the configured operations unless `-Apply` is set.

## Plugin source of truth

Claude installations come from the configured environment's plugin registry. Codex lists its installed plugins and registered marketplaces through its CLI. A configured provider name identifies an environment, not a unique installation store. When enabled providers share a store, a combined assessment uses the first provider in name order and scans the store once.

Groundskeeper matches installed plugin IDs to registered marketplaces and reads each selected catalog once per invocation. The available version comes from the registered plugin source: Claude uses its Claude manifest, while Codex prefers the portable manifest and then compatibility manifests. This is the version available from the resolved marketplace, not a claim about unseen upstream revisions. An unlisted installation stays visible without an update recommendation. A differing version that cannot be ordered safely is not an automatic update.

Maintenance uses the same provider selection and version evidence. Application requires a readable process scan, no matching agent seat, and no process references to the configured cache root. After an update, the verified count requires a unique installation in the same provider, marketplace and scope with the expected version.

Gemini and Grok are inventory-only providers (`InventoryOnly` in the provider config). Gemini is the Antigravity CLI: the reader asks `agy plugin list --json` which plugins are loaded and enabled, lists the built-in plugins (swarm) as Built in, and returns a folder under the plugin root that the CLI does not list as an Unloaded copy, because the loader skips it. Antigravity writes an installed plugin's `plugin.json` with only its name, so a copy has no version to compare; when the registered marketplace source has a version, `Test-KeeperPluginContentCurrent` compares the source's skills, agents, commands, hooks, `.mcp.json` and `hooks.json` files by SHA-256 with the installed copy (files the installer adds are allowed). Identical content reports the source version as installed (`ContentMatchesSource`); anything else is a Stale copy. Grok is read through its own installed listing, and a failing or non-JSON listing is a failed inventory, never an empty one. Maintenance skips both providers.

## Clutter

A Clutter rule names a folder, a name pattern, a kind (File or Directory) and a minimum age. The report enumerates the matching entries once, sizes folders recursively, dates a folder by its newest file, ignores links, and counts entries older than the minimum age. Targets of the links in `KeepTargetOf` are protected, and an unresolvable protecting link fails the rule closed. The report is measurement only and no removal path exists.

## Assessment records

Health records carry one plugin, one cached version, one storage rule, or one clutter measurement. All sections share one property set: provider, marketplace and plugin identify an installation or a cached version, rule, path and mount identify storage and cache rules, `SizeBytes` holds the size of a cached version or the stale bytes of a clutter rule, and numbers stay numeric with unresolved values null. A cache record is one cached version with a status (`Current`, `Protected` or `Removal candidate`) and a reason that names who protects it, built by `Get-KeeperCacheVersionStatus` from the retention plan and the process holders; one `Cache summary` row per rule totals the versions and the bytes the candidates free.

Each record lists `Groundskeeper.HealthReportRow` first and its section type after it (`PluginHealthRow`, `CacheHealthRow`, `StorageHealthRow`, `ClutterHealthRow`). PowerShell builds a table only for the first record type in an output stream, so one shared type with one view grouped by `Section` is what prints every section as a titled table; the view shows sizes in MiB and GiB while the records keep raw bytes. `Get-KeeperHealthReport` emits the rows of a section together so each group header prints once. Views never modify pipeline objects.

Maintenance reports a summary record with the operation mode, outcome counters and exit code. The scheduled entry point uses the same public command, and selects plugin and cache application independently.

## Version mismatch between providers

Claude and Codex register the same marketplace folder, so a mismatch comes from the plugin manifest each reads, not from different marketplaces. Claude reads `.claude-plugin/plugin.json`; Codex prefers the root `plugin.json`. When a plugin bumps one and not the other, the two providers report different available versions until the marketplace source is corrected.

## Process scan and the shared pool

Cache retention proves a version unused by reading every `/proc/<pid>` folder (working directory, executable, descriptors, mapped files, command line and environment). That per-process work runs on the shared `psrunspaces` pool: `Register-KeeperPoolWorker` registers the pool worker functions at module load (a refused or failed registration fails the import), and `Get-KeeperActiveProcessPath` passes the process folders to `Invoke-RunspacePool` with the module's own `$SyncHash`. Workers never call `Write-Log`; they return one record per process (program name, seat agent id from `SYNAPSE_AGENT_ID`, held paths, unreadable reads, seat start time) and the main thread logs. The main thread reads `InvokeRunspacePool_Errors` and the processed count, and an incomplete scan fails closed with the reason `ProcessScanIncomplete`, which keeps every version; the scan also requires every chunk in `InvokeRunspacePool_WorkerStatus` to be `Complete`. The pool shows `Write-Progress` with a percentage and an estimated time left. Windows and macOS keep the serial `Get-Process` reduced check.

`$SyncHash` is exported as a module variable, so `$SyncHash['InvokeRunspacePool_Results']`, `_Errors`, `_Input`, `_Steps`, `_Progress` and `_WorkerStatus` stay readable from the console after a scan, and the pool closes when the module is removed.

## Cache version records

`Invoke-KeeperCacheRetention` measures every version folder on the same pool (`Measure-KeeperCacheWorker`); a folder that cannot be sized is kept as Unmeasured with reason `MeasureIncomplete`. Plugin status reads stay serial: they are a handful of provider inventories and external CLI calls (about 2 seconds in total), a bounded provider count rather than an estate-sized collection, so they do not need the pool. Every provider CLI call that reads an inventory (`codex plugin list` and `codex plugin marketplace list` for status and for cache folders, `grok plugin list`, `agy plugin list`) runs through `Invoke-KeeperNativeCommand`, which waits at most 60 seconds for the exit and the output together. A program still running at the deadline is ended (with the processes it started on PowerShell 7, the program alone on Windows PowerShell 5.1); a program that exited while a child it started still holds its output is not ended, because nothing is left to end, and the Warning says it gave up waiting and left it alone. Either way the Warning names the command, so a hung provider command fails that provider's inventory instead of stalling the report. The commands that change a provider (`marketplace upgrade`, `plugin add`, `plugin update` in `Invoke-KeeperProviderPluginUpdate`) are not time-limited: ending an install part way would leave a half-written plugin, so an update waits for the provider. `Get-KeeperPluginStatus` logs each provider's outcome and elapsed time at Info and shows a `Write-Progress` bar per provider with an estimated time left. `Get-KeeperHealthReport` shows a three-stage bar (plugin status; cache, storage and clutter scans; report rows), and `Invoke-KeeperCacheRetention` shows bars with an estimated time left for the disk checks and for the Clutter rules, which are measured one after another on the main thread.

`Get-KeeperCacheVersionPlan` and `Get-KeeperCacheVersionStatus` turn each folder into one record with Status `Current`, `Protected` or `Removal candidate`:

- A folder that holds only Claude's `.orphaned_at` marker (written when a version is uninstalled) is not an install. It takes no newest-version slot, is never inferred as loaded, and shows as a removal candidate.
- A plugin a rule lists in `RetiredPlugins` is no longer published. Its versions get no newest-version or seat-start protection, so they show as removal candidates once no process holds them. Names match exactly and case-sensitively, because the cache holds `MyelinDrite` and `myelindrite` as separate plugins. Nothing is removed without `-Remove`.
- An installed version is always kept, even for a retired plugin. Claude reads `installed_plugins.json`; Codex has no such file, so `Get-KeeperCodexInstalledCachePath` reads `codex plugin list --json` and keeps the `<marketplace>/<plugin>/<version>` folder of each installed plugin. When that inventory cannot be read, every Codex version is kept and the failure is counted.
- Seat start times only infer which versions a seat could have loaded, so a reason reads "may be in use" and names each holder as `seat <agent id> pid N`, or `<program> pid N (no seat id in its environment)` for a process whose environment carries no `SYNAPSE_AGENT_ID` (headless runs scrub it).
- `Get-KeeperReasonText` turns reason codes into sentences for the health report; text it does not know passes through unchanged.

`Groundskeeper.Format.ps1xml` sizes the one `HealthReportRow` table to its content (`AutoSize`), grouped by `Section`; the Size column carries sizes only and counts go in the Reason.

## Logging

The module imports Witness through the project-relative dependency path. Witness logs routine operation records to the configured log. Normal interactive output is the administrative report; use `-Verbose` or `-Debug` for diagnostics.
