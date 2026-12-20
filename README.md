# Groundskeeper

Groundskeeper answers which registered custom plugins need updating, which cache versions can be removed, and whether configured storage is below its free-space threshold.

## Install

Import the Groundskeeper manifest from the module directory. A standalone checkout needs the current Witness dependency in the layout below:

```powershell
git clone https://github.com/DivergentCortex/Groundskeeper.git
git clone https://github.com/DivergentCortex/Witness.git
git -C ./Witness checkout 75c3459f7a70a5f49db27049859bd3783e01e3a2
New-Item -ItemType Directory -Path ./Groundskeeper/_modules/ps -Force
Copy-Item -Recurse ./Witness/DivergentCortex.Witness ./Groundskeeper/_modules/ps/
Import-Module ./Groundskeeper/Groundskeeper.psd1
```

The process scan runs on the shared runspace pool module `psrunspaces`, which must sit beside Witness in `_modules/ps`; it needs Witness's `Write-Log` and ships with the same module set. After import the live pool state, including every scan input, step, result and failure, is readable in the exported `$SyncHash` variable.

Fleet workspaces use their existing local `_modules` link instead of copying Witness. Both layouts import the same project-relative manifest. Set `KEEPER_LOG_PATH` to a writable file if the module directory is read-only.

## Assess

```powershell
Get-Groundskeeper
Get-Groundskeeper -Plugins |
    Where-Object Status -eq 'Update available' |
    Select-Object Provider, Marketplace, Plugin, LocalVersion, AvailableVersion |
    Export-Csv ./PluginUpdates.csv -NoTypeInformation
Get-Groundskeeper -Storage |
    Select-Object Rule, Path, Mount, Status, Value, MinimumFreeBytes, Reason
```

Every section prints as its own titled table from one view with the columns Provider, Item, Version, Available, Status, Size and Reason. Plugin rows show the installed version (`unrecorded` when a provider keeps none) and the version a fresh install delivers; cache rows list one cached version each with its size, a status of `Current`, `Protected` or `Removal candidate`, and a reason that names the protector, such as the seat agent id and process id that holds the version; storage shows free and minimum space in GiB; clutter shows stale entries and reclaimable space. A per-rule summary row totals the versions and what removing the candidates frees. Formatting never changes the records: `SizeBytes` and `Value` stay exact byte counts and `Unit` names them. The Status column sits before Size and Reason so it stays visible in an 80 column console; a wider console adds the rest.

```powershell
Get-Groundskeeper -Cache
Get-Groundskeeper -Clutter | Select-Object Rule, Metric, Value, Unit, Path
```

Assessment is read-only apart from diagnostic logging. It excludes bundled plugins and synced skills from custom plugin health. Shared installation stores are scanned once. Available versions come from the registered source for each provider, not from the installed cache or an unverified remote revision. Unlisted installations are identified separately and never proposed for update. For storage, `Value` is free bytes or null when free space cannot be read. Regular diagnostics go to the Witness log; request `-Verbose` or `-Debug` to see them interactively.

## Maintain

```powershell
Invoke-Groundskeeper
Invoke-Groundskeeper -Cache -Apply -WhatIf
Invoke-Groundskeeper -Cache -Apply
Invoke-Groundskeeper -Plugins -Provider Claude -Apply
```

Without `-Apply` the result is a preview. Inspect `Success`, `ExitCode`, `PluginProposedCount`, `PluginUpdatedCount`, `CacheCandidateCount`, `CacheRemovedCount`, and `CacheFreedBytes`. A named provider selects only plugin maintenance. Use a custom rules file, not a provider name, to scope cache operations.

### Providers

Claude, Raven, and Codex are managed: Groundskeeper compares each installed plugin with its registered marketplace and can update it. Gemini and Grok are inventory only. Gemini keeps plain directory copies under `~/.gemini/config/plugins` with no catalog and usually no manifest version, so they are listed with their manifest version when one is recorded. Grok is read through its own `grok plugin list --json`. A provider with no verified source is shown as `Inventory only` and never as `Update available`, and `-Apply` leaves it alone. Raven shares Claude's installation store when its plugin folder is a link to Claude's, so the combined scan counts that store once. Gemini's copies never update themselves; the marketplace `staged/<plugin>` tree is the source of truth.

### Clutter

Clutter rules in the rule file report stale session state, temporary files, old snapshots and superseded binaries: the stale count and the bytes they hold. An entry is stale when its newest file is older than the rule's `MinAgeDays`. A rule can name links in `KeepTargetOf`, and the entries those links resolve to are never counted stale, so the binary a launcher points at stays out of the report. If such a link cannot be resolved, that rule reports nothing as stale. Clutter is report only: `-Apply` and `-Remove` never delete or move a clutter entry, and permanent deletion stays an operator decision.

Copy `Config/CacheRetentionRules.psd1` and use `-ConfigPath` to select it. Configure provider homes, marketplace includes and excludes, cache roots, seat process names, and storage thresholds. Cache retention protects installed versions, active process references, symlinks, recent writes and the configured number of newest versions. Plugin application skips active providers and fails closed when required process inspection is unavailable. A rule may set `Provider` to name the provider its rows belong to; without it the provider is read from the rule name (Claude, Raven, Codex, Gemini or Grok), and any other rule reports as `Custom`.

## Demonstrate

```powershell
./scripts/Show-GroundskeeperWorkflow.ps1
./scripts/Show-GroundskeeperWorkflow.ps1 -AssessInstalled
./scripts/Show-GroundskeeperWorkflow.ps1 -PreviewInstalled
./Tests/Invoke-GroundskeeperTests.ps1 -PublicCommands
./Tests/Invoke-GroundskeeperTests.ps1
```

The default workflow applies retention only to its disposable fixture. `AssessInstalled` and `PreviewInstalled` use the actual environment without applying maintenance. The test runner uses Pester 5. The full suite includes Linux process fixtures; process-reference coverage is reduced on Windows and macOS.

## Schedule

The [scheduled retention example](deploy/systemd/README.md) previews cache retention unless `-Remove` is supplied. Plugin updates require the separate `-UpdatePlugins` switch. The runner exits with the operation code, including 112 when a storage threshold is breached. The repository does not install or enable the timer.

See the [documentation index](docs/INDEX.md) for the architecture and configuration links. Groundskeeper is distributed under the [MIT license](LICENSE).
