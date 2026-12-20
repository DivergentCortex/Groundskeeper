# Changelog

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
