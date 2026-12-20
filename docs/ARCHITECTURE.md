# Architecture

Groundskeeper exports two commands. `Get-Groundskeeper` assesses installed custom plugins, cache retention and storage. `Invoke-Groundskeeper` previews the configured operations unless `-Apply` is set.

## Plugin source of truth

Claude installations come from the configured environment's plugin registry. Codex lists its installed plugins and registered marketplaces through its CLI. A configured provider name identifies an environment, not a unique installation store. When enabled providers share a store, a combined assessment uses the first provider in name order and scans the store once.

Groundskeeper matches installed plugin IDs to registered marketplaces and reads each selected catalog once per invocation. The available version comes from the registered plugin source: Claude uses its Claude manifest, while Codex prefers the portable manifest and then compatibility manifests. This is the version available from the resolved marketplace, not a claim about unseen upstream revisions. An unlisted installation stays visible without an update recommendation. A differing version that cannot be ordered safely is not an automatic update.

Maintenance uses the same provider selection and version evidence. Application requires a readable process scan, no matching agent seat, and no process references to the configured cache root. After an update, the verified count requires a unique installation in the same provider, marketplace and scope with the expected version.

Gemini and Grok are inventory-only providers (`InventoryOnly` in the provider config). Gemini keeps each plugin as an unlinked directory copy under its plugin root; the reader lists the directories that hold a manifest, takes a version only when the manifest records one, and labels a copy whose manifest name differs from its folder as a duplicate. Grok is read through its own installed listing, and a failing or non-JSON listing is a failed inventory, never an empty one. Neither provider has a catalog the reader trusts, so no row can report a latest version or an update, and maintenance skips them.

## Clutter

A Clutter rule names a folder, a name pattern, a kind (File or Directory) and a minimum age. The report enumerates the matching entries once, sizes folders recursively, dates a folder by its newest file, ignores links, and counts entries older than the minimum age. Targets of the links in `KeepTargetOf` are protected, and an unresolvable protecting link fails the rule closed. The report is measurement only and no removal path exists.

## Assessment records

Health records carry one plugin, cache metric, storage rule, or clutter measurement. All sections share one property set: provider, marketplace and plugin identify an installation, rule, path and mount identify storage and cache rules, and numbers stay numeric with unresolved values null. Each record is typed for its section (`Groundskeeper.PluginHealthRow`, `CacheHealthRow`, `StorageHealthRow`, `ClutterHealthRow`) above the shared `Groundskeeper.HealthReportRow`, so each section has its own table view and sizes print in GiB while `Value` keeps the raw bytes. Views never modify pipeline objects.

Maintenance reports a summary record with the operation mode, outcome counters and exit code. The scheduled entry point uses the same public command, and selects plugin and cache application independently.

## Version mismatch between providers

Claude and Codex register the same marketplace folder, so a mismatch comes from the plugin manifest each reads, not from different marketplaces. Claude reads `.claude-plugin/plugin.json`; Codex prefers the root `plugin.json`. When a plugin bumps one and not the other, the two providers report different available versions until the marketplace source is corrected.

## Logging

The module imports Witness through the project-relative dependency path. Witness logs routine operation records to the configured log. Normal interactive output is the administrative report; use `-Verbose` or `-Debug` for diagnostics.
