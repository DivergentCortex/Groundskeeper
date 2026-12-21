# Changelog

## [2026.12.21.037] - Gemini plugin copies are verified current by content, because Antigravity writes no version
Gemini plugin copies are verified current by content, because Antigravity writes no version

Antigravity writes an installed plugin's plugin.json with only the plugin name, so no Gemini copy can ever show a version. Test-KeeperPluginContentCurrent now compares the marketplace source's skills, agents, commands, hooks, .mcp.json and hooks.json files by SHA-256 with the installed copy, skipping .git, .remember, cache and node_modules folders and allowing files the installer adds. Get-KeeperGeminiPluginInventory uses it when the copy has no version and the source has one: identical content reports the source version as installed (reason ContentMatchesSource), differing content is ContentDiffersFromSource, a source with nothing to compare is NoComparableContent, and the health report shows the last two as Stale copy. Get-KeeperRegisteredPluginVersion returns the resolved SourceRoot. ARCHITECTURE.md describes the loader-based Gemini reader in place of the retired directory-scan description. Tests: Gemini inventory 12 of 12 (content-verified and content-stale fixtures added), full suite 136 of 136.

## [2026.12.21.036] - Native command runner logs its kill and release steps, names what it did at the deadline, and plugin status times shared-store providers
Native command runner logs its kill and release steps, names what it did at the deadline, and plugin status times shared-store providers

Invoke-KeeperNativeCommand now starts the program, waits for it, ends it and releases its handle as four separate steps. Each step logs its attempt at Verbose and its outcome (a kill is Info), and a failure to end or release logs a Warning with the exception type and line. A failure while waiting or reading is a distinct reason, NativeCommandWaitFailed, and ends a program that is still running instead of leaving it behind. The timeout Warning now says whether the program was ended or left alone because it had already exited while a child kept its output open. Get-KeeperPluginStatus logs the elapsed time at Info for a provider that shares an installation store. Get-KeeperHealthReport takes the stage bar to 100 percent before it closes. ARCHITECTURE.md states the PowerShell 7 versus 5.1 kill behavior and the held-output case. Tests: native runner 12 of 12, progress 10 of 10, full suite 134 of 134.

## [2026.12.21.035] - Pester coverage for the progress bars, per-provider timing and held-open output
Pester coverage for the progress bars, per-provider timing and held-open output

Get-Groundskeeper.Progress.Tests.ps1 mocks Write-Progress and Write-Log and asserts the plugin status bar (position, percent, estimate from the second provider, completion), the per-provider Info and Warning lines with elapsed milliseconds, the disk-check and clutter bars reaching n of n and closing, and the three-stage assessment bar on id 1. Invoke-KeeperNativeCommand tests add a program that exits while a child holds its output open (ends at the limit, not at the child's end) and the elapsed time in the start-failure warning. Two runner comments were shortened. Full Pester suite 130 of 130.

## [2026.12.21.034] - Bounded native waits and progress rework: per-provider plugin timing, disk and stage progress, runner hardening
Bounded native waits and progress rework: per-provider plugin timing, disk and stage progress, runner hardening

The native command runner now shares one deadline across the exit wait and the output reads, ends the whole process tree on timeout where PowerShell 7 allows it, and reports elapsed time on a start failure. Get-KeeperPluginStatus logs one Info line per provider with its elapsed milliseconds (Warning with the reason on failure). Invoke-KeeperCacheRetention shows a disk-check progress bar and its clutter bar now reaches n of n. Get-KeeperHealthReport shows a three-stage assessment bar. ARCHITECTURE no longer claims update commands are time-limited. Full Pester suite 119 of 119 after these edits.

## [2026.12.21.033] - Document the bounded provider commands and the progress bars
Document the bounded provider commands and the progress bars

ARCHITECTURE.md describes Invoke-KeeperNativeCommand (60 second limit, Warning on a timeout) and the progress bars in Get-KeeperPluginStatus and for the Clutter rules; INDEX.md lists the new helper and its tests.

## [2026.12.21.032] - Bound provider command waits and show progress during plugin status and clutter scans
Bound provider command waits and show progress during plugin status and clutter scans

Provider command-line calls (codex marketplace list, codex plugin list for status and for cache folders, grok plugin list, agy plugin list) now run through the new private Invoke-KeeperNativeCommand. It starts the program with output captured, waits up to 60 seconds, ends a program that does not finish and returns Success, ExitCode, StandardOutput, StandardError, TimedOut, ElapsedMilliseconds and Reason. A timeout, a non-zero exit or a start failure logs one Warning that names the program and its elapsed time, so a hung provider CLI is a bounded wait with a visible reason instead of a silent stall. Get-KeeperPluginStatus shows a Write-Progress bar per provider with an ETA and ends with -Completed, and its completion line carries elapsed_ms. Invoke-KeeperCacheRetention shows a progress bar with an ETA across the Clutter rules. Pester: 119 of 119 pass, including 7 new tests for the runner (output, stderr split, exit code, argument and environment handling, a hanging program ended at its limit, a program that cannot start).

## [2026.12.20.031] - Retired plugin list confirmed against the marketplace ruling
Corrects [2026.12.20.030].

Retired plugin list confirmed against the marketplace ruling

Slot 2026.12.20.030 said the retired list was pending confirmation. It is now confirmed. The operator ruling relayed by Marauder (inbox 180861) says the marketplace ships cortex-toolbox, myelindrite, liber-aerie and caledon only, so cortex-valhalla, warden, cortex-codex and career-vulture are retired. The operator review (inbox 181094 item 8) also names the stray 5.5 GiB 'MyelinDrite local' folder, which is why the RetiredPlugins list carries the capital-M name 'MyelinDrite'. The shipped lowercase myelindrite plugin is not retired: the match is case-exact, and a Codex plugin that 'codex plugin list' reports installed keeps its version, so career-vulture 2026.11.29.841 stays Current and kept while Codex reports it installed. No change to Config/CacheRetentionRules.psd1 was needed. Nothing is removed without -Remove.

## [2026.12.20.030] - Docs describe the case-exact retired match and the Codex installed inventory
Docs describe the case-exact retired match and the Codex installed inventory
The architecture and index docs and the Invoke-KeeperCacheRetention help state that retired plugin names match exactly, that an installed version is always kept (Claude from installed_plugins.json, Codex from codex plugin list), and that an unreadable inventory keeps every version. The retired list in the Codex rule (cortex-valhalla, warden, cortex-codex, career-vulture, MyelinDrite) comes from the operator review and is pending confirmation against the marketplace ruling; career-vulture stays kept while Codex reports it installed. Module version 2026.12.20.030.

## [2026.12.20.029] - Retired plugin matching is case-exact and Codex installed versions are protected
Retired plugin matching is case-exact and Codex installed versions are protected
A plugin the rule lists in RetiredPlugins now matches the folder name exactly, so the retired MyelinDrite plugin no longer marks the live lowercase myelindrite install as retired. Codex has no installed_plugins.json, so Get-KeeperCodexInstalledCachePath reads codex plugin list and the cache folder of every installed plugin is kept (Installed), including an installed plugin that is also listed as retired such as career-vulture; when the inventory cannot be read every Codex version is kept and the failure is counted. The Invoke-KeeperCacheRetention help now says every non-link version is sized on the pool. Pester covers the side-by-side MyelinDrite and myelindrite folders, an installed retired plugin, and the Codex inventory success, failure and empty cases.

## [2026.12.20.028] - Cache record and retention documentation matches the code
Cache record and retention documentation matches the code
The architecture and index docs now describe Register-KeeperPoolWorker, the WorkerStatus Complete requirement in the process scan, pooled version sizing, why plugin status reads stay serial, orphan-only and retired-plugin handling, the "may be in use" holder wording, plain-word reasons and the content-sized table view. The Get-KeeperCacheVersionPlan and Get-KeeperRetentionRule help now state that a retired plugin gets no seat-start inference and that RetiredPlugins is a rule entry.

## [2026.12.20.027] - Health report reasons are plain words, the table sizes to its content and one-off warnings print once
Health report reasons are plain words, the table sizes to its content and one-off warnings print once
- Get-KeeperReasonText turns every internal reason code (RegisteredSourceManifest, UnversionedCopy, NoRootPluginJson, ShipsWithAntigravity and the rest) into a sentence; Get-KeeperHealthReport applies it to plugin, unloaded copy, storage and clutter reasons, and the status "Stale (unversioned copy)" is now "Stale copy".
- The health table view uses AutoSize with no fixed widths, so the Item and Status columns fit their content, and the Size column shows only sizes. Counts moved into the reason text, for example "4334 stale entries under this folder".
- The retention warning says which problem it found: "finished with 1 failure(s)" or "finished with 1 disk threshold breach(es)", or both.
- A staged copy that lags its source is warned about once per run, not once per provider, using a marker in the shared catalog cache.
- The CodexPluginCache rule lists RetiredPlugins (cortex-valhalla, warden, cortex-codex, career-vulture, MyelinDrite). A retired plugin is protected only by an observed process hold or an unreadable state, never by a seat start-time inference, so its versions show as removal candidates. Nothing is removed without -Remove.

## [2026.12.20.026] - Cache version reasons say only what was observed; orphan marker folders and retired plugins are labeled
Cache version reasons say only what was observed; orphan marker folders and retired plugins are labeled
- A seat inferred from its start time is now reported as "may be in use: seat X started while this version was the newest or the one before it, so it could have loaded it"; the old text claimed a load that was never observed.
- A holder with no seat id in its environment (for example a headless codex run whose identity is scrubbed by design) is named "codex pid N (no seat id in its environment)".
- A version folder that holds only Claude's .orphaned_at marker is flagged OrphanOnly: it takes no Newest slot, is never inferred as loaded, and is reported as an orphaned marker folder that is not a real install.
- A VersionedCache rule can list RetiredPlugins. Their versions get no Newest or order protection, so they show as removal candidates once no process holds them, and a held one says it is kept only for its protector. Nothing is removed without -Remove.
- Get-KeeperRetentionRule carries RetiredPlugins on every rule shape and rejects a name that is not a single folder name. Tests/Get-KeeperCacheVersionStatus.Tests.ps1 grows to 12 tests that build an orphan folder and a retired plugin.

## [2026.12.20.025] - Per-version cache sizing runs on the shared pool and the process scan checks chunk completion
Per-version cache sizing runs on the shared pool and the process scan checks chunk completion
- Invoke-KeeperCacheRetention sizes every version folder through Invoke-RunspacePool (worker Measure-KeeperCacheWorker, activity Measuring cache versions), reads the sizes back by path, and keeps a folder as Unmeasured when the pool returned no size for it.
- Register-KeeperPoolWorker replaces Register-KeeperProcessWorker and registers the process scan worker and the sizing worker together; a registration record with Status Refused or Failed counts as a failure. Measure-KeeperCacheCandidate no longer calls Write-Log, because it now also runs inside the pool.
- Get-KeeperActiveProcessPath treats the scan as incomplete (ProcessScanIncomplete, every folder in use) unless every InvokeRunspacePool_WorkerStatus value is Complete, no worker error was recorded and one reference came back per process folder.
- Tests/Get-KeeperActiveProcessPath.Tests.ps1 covers the complete scan and the four incomplete cases; the Groundskeeper suite passes 100 of 100.

## [2026.12.20.024] - The process scan runs on the shared runspace pool and each health section prints as one titled table
The process scan runs on the shared runspace pool and each health section prints as one titled table

Get-KeeperActiveProcessPath hands the /proc folders to Invoke-RunspacePool with the module's own SyncHash; Read-KeeperProcessWorker returns one record per process and the main thread builds the holders and seats, logs a Warning for a seat whose start time cannot be read, and treats worker failures or a short result count as ProcessScanIncomplete so every version is kept. The scan logs Info intent before it starts and Success at the end with processes scanned, held paths, seats matched, unreadable reads skipped and duration_ms. On this machine the scan of about 1400 processes takes 2.5 to 4.9 s instead of 8.5 s and the full Pester suite runs in about 77 s instead of 178 s.

The health view orders its columns Provider, Item, Version, Available, Status, Size, Reason so Status stays visible in an 80 column console, and Get-KeeperHealthReport emits the rows of each section together so each section prints one table instead of repeating a header. README, ARCHITECTURE and INDEX describe the cache records, the single view, the pool scan and the exported SyncHash; the manifest version is 2026.12.20.024.

## [2026.12.20.023] - One table view for every health section, and the process reader runs on the shared pool
One table view for every health section, and the process reader runs on the shared pool

Every health row now shares the type Groundskeeper.HealthReportRow listed first, with one view grouped by Section, so Plugin, Cache, Storage and Clutter each print as a titled table instead of lists after the first record type. Columns: Provider, Item, Version, Available, Size, Status, Reason; storage free space and minimum show in GiB, cache and clutter sizes in MiB or GiB, while the records keep raw bytes. The health tests assert the per-version cache records (one removal candidate, one protected, one summary row), the single table view and the new Get-KeeperCacheVersionStatus reasons.

Get-KeeperProcessReference and Get-KeeperProcessStartTime no longer log, so they can run inside pool runspaces; the start time failure reason now travels in SeatStartReason. Register-KeeperProcessWorker registers them, Get-WindowsErrorCode and Read-KeeperProcessWorker with the psrunspaces pool at module load. The module imports psrunspaces, owns one synchronized SyncHash exported as the variable SyncHash (manifest VariablesToExport), and the manifest lists it.

## [2026.12.20.022] - Cache health lists one record per cached version and names who holds it
Cache health lists one record per cached version and names who holds it

Get-KeeperProcessReference now returns the program name and the SYNAPSE_AGENT_ID value of each process (that one variable only), Get-KeeperActiveProcessPath returns Holders, Get-KeeperSeatVersionHold returns HeldBy, and Get-KeeperCacheVersionPlan puts "seat <agent id> pid <n>" on each version a process holds or a seat loaded at start. Invoke-KeeperCacheRetention measures every non-link version, not only removal candidates. Get-KeeperCacheVersionStatus turns a row into Current, Protected or Removal candidate with a reason that names its protector. Get-KeeperHealthReport emits one Cache health row per version plus one summary row per rule, one Clutter health row per rule, and a Storage reason that says what to do; New-KeeperHealthRow carries SizeBytes and every row is typed Groundskeeper.HealthReportRow first.

## [2026.12.20.021] - Gemini reader follows the Antigravity loader, and Available reports what a fresh install delivers
Gemini reader follows the Antigravity loader, and Available reports what a fresh install delivers

Groundskeeper.psm1 no longer sets a Write-Log default that turned console output off, and imports Witness globally so shared module functions resolve the same Write-Log. Get-KeeperAntigravityPluginList runs `agy plugin list --json` and Get-KeeperGeminiPluginInventory reports that list: manifest version against the registered marketplace source manifest, a copy with no version whose source has one as Stale (unversioned copy), built-in plugins such as swarm as Built in, and folders the loader does not list as Unloaded copy clutter rows. Get-KeeperManifestVersion is the one manifest reader. Get-KeeperRegisteredPluginVersion now notices a marketplace entry served from ./staged/<name>, compares it with plugins/<name>, and reports SourceVersion and StagedCopyStale; the health report shows Status Stale staged copy with the source version in Reason. Pester suite 87 of 87.

## [2026.12.20.020] - Review rework: retire the shared health view, ignore the root changelog link, document the rule provider
Review rework: retire the shared health view, ignore the root changelog link, document the rule provider

The generic health table view is removed: every row carries a section type that selects its own view first, so the shared view could never be chosen. The rule provider is documented in the README, the clutter reader resolves link chains with Get-Item alone so a loop or an unreadable link fails the rule closed, the root CHANGELOG.md link is ignored so it cannot be added back, and ModuleVersion is set to 2026.12.20.020 to match this slot.

## [2026.12.20.019] - Review rework: provider on every rule, 5.1-safe clutter reader, fail-closed Grok inventory, logged refresh failures
Review rework: provider on every rule, 5.1-safe clutter reader, fail-closed Grok inventory, logged refresh failures

Every retention rule now carries a Provider (its own entry, else the provider its name starts with, else Custom), and the health report and the flat cache records read it from the rule instead of each guessing from the rule name. A rule file that cannot be loaded now reports an assessment failure on the cache, clutter and storage sections instead of storage alone.

The clutter reader no longer uses EnumerationOptions or ResolveLinkTarget: entries are enumerated and measured with calls that exist on Windows PowerShell 5.1 and links are followed one hop at a time. A protecting link that cannot be read now fails the rule closed instead of being treated as absent; a link that does not exist protects nothing.

The Grok reader treats a machine with no grok program as an empty inventory, and fails closed when the listing is not a JSON list or an entry has no plugin name.

Plugin maintenance now logs a failed refresh-state read, a missing provider program and a thrown refresh at Warning, records them as failures, and restores the config directory variable without suppressing errors.

Tests assert record count and type names across a view, the provider on custom rules, the rule-load failure on all three sections, Grok list shape and absent program, and link chains.

## [2026.12.20.018] - Groundskeeper: document providers, clutter and the version-authority cause, and set the module version
Groundskeeper: document providers, clutter and the version-authority cause, and set the module version

- README describes the managed and inventory-only providers, the report-only clutter rules and how KeepTargetOf protects the binary a launcher points at. ARCHITECTURE explains why Claude and Codex can report different available versions from one marketplace (each reads a different plugin manifest).
- The rule file comments describe the Clutter fields and InventoryOnly in short notes.
- Groundskeeper.psd1 sets ModuleVersion to this slot and adds the gemini and grok tags.

## [2026.12.20.017] - Groundskeeper: per-section health views, clutter section, and start and completion logging for the public commands
Groundskeeper: per-section health views, clutter section, and start and completion logging for the public commands

- Health rows are built by the new private New-KeeperHealthRow with one shared fifteen-property set and a type per section (PluginHealthRow, CacheHealthRow, StorageHealthRow, ClutterHealthRow) above the shared HealthReportRow. Groundskeeper.Format.ps1xml gives each section its own table view: storage and cache sizes print in GiB, MiB or KiB while Value keeps the raw bytes, plugins show unrecorded for a provider that keeps no version, and cache rows name their rule.
- Cache health is reported per rule (Claude and Codex plugin caches separately) instead of one aggregate, so the Target column is no longer empty. Invoke-KeeperCacheRetention returns CacheRuleNames and ClutterChecks in its summary and reports Clutter rules without removing anything.
- Get-Groundskeeper gains a Clutter switch and reports Inventory only for Gemini and Grok rows. Get-Groundskeeper and Invoke-Groundskeeper log Info at start and Success, or Warning on failure, at completion with totals. Gemini and Grok are accepted by every provider parameter.
- The shipped rule file test checks the three rule types by count, and the README, ARCHITECTURE and rule-file comments describe the providers, the clutter report and the version-authority cause of a Claude and Codex mismatch.

## [2026.12.20.016] - Groundskeeper: clutter report and Gemini and Grok installed-plugin readers
Groundskeeper: clutter report and Gemini and Grok installed-plugin readers

- Added Get-KeeperClutterReport, which counts the entries a Clutter rule matches, the ones older than MinAgeDays by their newest file and the bytes they hold, protects the targets of links named in KeepTargetOf, and fails closed when a protecting link cannot be resolved. It reports only and never removes.
- Added Get-KeeperGeminiPluginInventory, which lists the plugin copies under the Gemini plugin root with the manifest version when recorded and labels a copy whose manifest name differs from its folder as a duplicate.
- Added Get-KeeperGrokPluginInventory, which maps the output of grok plugin list --json and fails with the native exit code or InstalledInventoryUnavailable instead of reading a broken listing as empty.
- Neither reader can report a latest version or an update.
- Get-KeeperProviderPluginStatus dispatches Gemini and Grok to these readers; Get-KeeperPluginStatus and Invoke-KeeperPluginMaintenance accept both providers, and Invoke-KeeperPluginMaintenance leaves inventory-only providers alone.

## [2026.12.20.015] - Groundskeeper: clutter rule type, inventory-only providers, and repo hygiene groundwork
Groundskeeper: clutter rule type, inventory-only providers, and repo hygiene groundwork

- Added the Clutter rule type to Get-KeeperRetentionRule (Path, Pattern, EntryKind, MinAgeDays, KeepTargetOf), validated so a bad kind, a missing pattern or a pattern holding a separator is rejected. Every rule object now carries the same property set.
- Get-KeeperLifecycleConfig exposes PluginRoot and InventoryOnly for each provider.
- Config/CacheRetentionRules.psd1 gains Gemini and Grok as inventory-only providers and report-only clutter rules for Raven security state, session-env, file-history, .claude.json temp files, the Gemini stale snapshot and old Grok binaries.
- .gitignore ignores /.reviews/; the root CHANGELOG.md link to docs/CHANGELOG.md is untracked so one public changelog remains.
- Added Pester files for the clutter report, the Gemini inventory and the Grok inventory, plus health-section, inventory-only and public-logging cases in Groundskeeper.Tests.ps1. The readers, views and command logging land in the following entries.

## [2026.12.16.014] - Require post-update verification in the selected provider scope
Require post-update verification in the selected provider scope

Carry the configured provider home into application and inventory read-back. Only a unique installation in the selected scope at the expected version counts as updated. Document standalone Witness setup and both public workflows.

## [2026.12.16.013] - Preview the same updates shown by assessment
Preview the same updates shown by assessment

Plugin preview uses the configured provider inventory, skips shared installation stores and does not take an apply lock. The read-only live demonstration exposes proposal and update totals. Keep only the canonical Witness import, explicitly export no aliases, and document provider ownership and version authority.

## [2026.12.16.012] - Show authoritative managed plugin health in the default assessment
Show authoritative managed plugin health in the default assessment

Join installed custom plugins to registered marketplace catalogs and use the matching Claude or Codex source manifest. Count each shared Claude installation store once. Keep managed plugin, cache, and identified storage rows as pipeline objects, and display them in a grouped four-column view. Routine diagnostics remain in Witness logs unless verbose or debug output is requested.

## [2026.12.16.011] - Provide a read-only installed assessment demonstration
Provide a read-only installed assessment demonstration

AssessInstalled runs the unmodified assessment against the actual environment without applying maintenance. Canonical Witness import no longer emits a warning about its command verbs.

## [2026.12.16.010] - Resolve plugin versions from registered marketplace sources
Resolve plugin versions from registered marketplace sources

Read the local catalog once per resolved path and apply the provider manifest precedence. The fixture exercises different Claude and Codex source versions and a missing catalog entry.

## [2026.12.16.009] - Use canonical Witness and demonstrate the public workflow
Use canonical Witness and demonstrate the public workflow

Load Witness through the project-relative dependency path for module and scheduled execution. Read the Groundskeeper version from its packaging manifest. The public test checks the loaded Witness version and source hash. A disposable workflow demonstrates assessment, cache preview and apply without accessing real cache roots.

## [2026.12.16.008] - Protect active and disabled provider environments
Protect active and disabled provider environments

Plugin application skips a provider with an active seat or process-held cache paths and refuses application when protection configuration or process inspection is unavailable. Explicit selection no longer bypasses the enabled-provider setting. Preview stays available, and WhatIf cannot refresh a marketplace.

## [2026.12.16.007] - Run public command tests separately from cache fixtures
Run public command tests separately from cache fixtures

The PublicCommands switch runs the public Pester fixture without starting long-lived cache-holder processes. The suite also checks that an active provider prevents plugin mutation.

## [2026.12.16.006] - Keep storage rule identity in assessment records
Keep storage rule identity in assessment records

Storage rows expose their rule, path, mount and minimum free byte count. PowerShell callers can filter multiple storage thresholds by rule name without unpacking a report object.

## [2026.12.16.005] - Forward confirmation controls in cache fixture tests
Forward confirmation controls in cache fixture tests

Pass explicit WhatIf and Confirm values through the fixture proxy. Dry runs skip candidates without an input prompt, and explicit noninteractive removal remains limited to disposable fixtures.

## [2026.12.16.004] - Add public command regression coverage
Add public command regression coverage

Verify storage rule identity and numeric free space through the PowerShell pipeline. Cover invalid provider binding and both safeguards that prevent provider-scoped maintenance from applying unscoped cache rules.

## [2026.12.16.003] - Constrain provider-scoped maintenance
Constrain provider-scoped maintenance

A named provider now selects plugin maintenance only. Combining a named provider with an explicit cache operation is rejected before maintenance. Select cache roots through a rules file instead.

## [2026.12.16.002] - Separate scheduled cache retention from plugin updates
Separate scheduled cache retention from plugin updates

The scheduled runner now previews cache rules by default and limits Remove to cache maintenance. Updating plugins requires a separate UpdatePlugins switch. Conflicting switches fail before maintenance, and the runner preserves the highest operation exit code.

## [2026.11.23.1] - 2026-11-23

- Initial standalone release, extracted from the Dowser module.
- Prunes stale plugin cache versions by rule, keeps anything a running process or agent seat depends on, and reports low free disk space.
- Preview by default. Deleting needs -Remove and honors -WhatIf and -Confirm.
