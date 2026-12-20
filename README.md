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

Assessment is read-only apart from diagnostic logging. It excludes bundled plugins and synced skills from custom plugin health. Shared installation stores are scanned once. Available versions come from the registered source for each provider, not from the installed cache or an unverified remote revision. Unlisted installations are identified separately and never proposed for update. For storage, `Value` is free bytes or null when free space cannot be read. Regular diagnostics go to the Witness log; request `-Verbose` or `-Debug` to see them interactively.

## Maintain

```powershell
Invoke-Groundskeeper
Invoke-Groundskeeper -Cache -Apply -WhatIf
Invoke-Groundskeeper -Cache -Apply
Invoke-Groundskeeper -Plugins -Provider Claude -Apply
```

Without `-Apply` the result is a preview. Inspect `Success`, `ExitCode`, `PluginProposedCount`, `PluginUpdatedCount`, `CacheCandidateCount`, `CacheRemovedCount`, and `CacheFreedBytes`. A named provider selects only plugin maintenance. Use a custom rules file, not a provider name, to scope cache operations.

Copy `Config/CacheRetentionRules.psd1` and use `-ConfigPath` to select it. Configure provider homes, marketplace includes and excludes, cache roots, seat process names, and storage thresholds. Cache retention protects installed versions, active process references, symlinks, recent writes and the configured number of newest versions. Plugin application skips active providers and fails closed when required process inspection is unavailable.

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
