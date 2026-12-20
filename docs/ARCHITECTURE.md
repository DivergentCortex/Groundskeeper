# Architecture

Groundskeeper exports two commands. `Get-Groundskeeper` assesses installed custom plugins, cache retention and storage. `Invoke-Groundskeeper` previews the configured operations unless `-Apply` is set.

## Plugin source of truth

Claude installations come from the configured environment's plugin registry. Codex lists its installed plugins and registered marketplaces through its CLI. A configured provider name identifies an environment, not a unique installation store. When enabled providers share a store, a combined assessment uses the first provider in name order and scans the store once.

Groundskeeper matches installed plugin IDs to registered marketplaces and reads each selected catalog once per invocation. The available version comes from the registered plugin source: Claude uses its Claude manifest, while Codex prefers the portable manifest and then compatibility manifests. This is the version available from the resolved marketplace, not a claim about unseen upstream revisions. An unlisted installation stays visible without an update recommendation. A differing version that cannot be ordered safely is not an automatic update.

Maintenance uses the same provider selection and version evidence. Application requires a readable process scan, no matching agent seat, and no process references to the configured cache root. After an update, the verified count requires a unique installation in the same provider, marketplace and scope with the expected version.

## Assessment records

Health records carry one plugin, cache metric, or storage rule. Provider, marketplace and plugin fields identify the installation. Rule, path and mount identify storage. Numbers remain numeric and unresolved values remain null. The default view groups by Section without modifying pipeline objects.

Maintenance reports a summary record with the operation mode, outcome counters and exit code. The scheduled entry point uses the same public command, and selects plugin and cache application independently.

## Logging

The module imports Witness through the project-relative dependency path. Witness logs routine operation records to the configured log. Normal interactive output is the administrative report; use `-Verbose` or `-Debug` for diagnostics.
