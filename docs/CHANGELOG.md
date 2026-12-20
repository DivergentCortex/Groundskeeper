# Changelog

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
