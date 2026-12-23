
# Groundskeeper

Groundskeeper shows where this machine's storage went, which of it is safe to clean, and cleans what you confirm. It also keeps registered custom plugins current and prunes stale agent plugin caches.

## Install

Clone the repository and import the manifest. Nothing else needs installing: the Witness logger (`DivergentCortex.Witness`) and the runspace pool (`psrunspaces`) ship in the `Modules` folder and the module imports them from there. It runs on Linux and Windows, in Windows PowerShell 5.1 and PowerShell 7, with no admin rights.

```powershell
git clone https://github.com/DivergentCortex/Groundskeeper.git
Import-Module ./Groundskeeper/Groundskeeper.psd1
```

The folder scans run on the bundled runspace pool. After import the live pool state, including every scan input, step, result and failure, is readable in the exported `$SyncHash` variable. Set `KEEPER_LOG_PATH` to a writable file if the module directory is read-only.

## See what can be cleaned

```powershell
Get-Groundskeeper
```

With nothing after it, `Get-Groundskeeper` measures the places the storage catalog (`Config/StorageCatalog.psd1`) knows about and lists them largest first in two groups with a total each, then the free space of every drive:

- **Safe to clean**: caches the owning program rebuilds or downloads again by itself.
- **Your call**: places only a person can judge, such as downloads, trash, container images and models. Groundskeeper never cleans these.

Each place shows what it is, what happens if it goes, its size, how old its newest file is and its status (`Ready`, `In use` or `Your call`). Nothing is changed.

## Map a folder

```powershell
Get-Groundskeeper -Tree -MaxDepth 2
Get-Groundskeeper -Html -OutFile ~/keeper.html
```

`-Tree` prints the folder largest first at every level with the cleanup places marked `[safe to clean]` or `[your call]`. `-Html` writes one self-contained page: header totals, the cleanup list with a checkbox on every place that can be cleaned, a box that builds the `Invoke-Groundskeeper` command from the ticked places with a Copy button, a treemap, the collapsible folder tree, the drives and a note for everything the scan skipped. The page loads nothing from outside and runs nothing by itself.

The scan reads each folder once on the shared pool. It does not follow links, stays on one filesystem by default and reports every link, other-filesystem folder and unreadable place it left out. `-Path` chooses the folder (the home folder by default), `-MaxDepth` the tree depth and `-Top` how many folders and large files each level lists before the rest fold into one line.

## Clean

```powershell
Invoke-Groundskeeper
Invoke-Groundskeeper -Apply
Invoke-Groundskeeper -Apply -Force
Invoke-Groundskeeper -Apply -ItemId 'NpmCache'
```

`Invoke-Groundskeeper` shows the same list and removes nothing. `-Apply` empties every Safe to clean place that is ready, asking about each one first; `-Apply -Force` does not ask. A place a running program has open is skipped and named, a place is checked again right before its delete (it still exists, is not a link, is not in use), only the contents of the known folders are removed and the folders stay, and every removal is logged. `-Force` without `-Apply` changes nothing.

## Clean from a live page

```powershell
Show-Groundskeeper
Show-Groundskeeper -Path ~ -MaxDepth 2 -NoBrowser
```

`Show-Groundskeeper` scans once and serves the HTML report from a small web server on your own machine, then opens it in your browser. Tick places, press Clean ticked places, check the list and total the server sends back, and confirm once. The server:

- listens on 127.0.0.1 only, on a random free port (`-Port` picks one), under a random key in the address that every request must carry;
- refuses a request with another Host or Origin, a wrong key, an unknown method or path, a body over 64 KB, or anything that is not JSON;
- receives place ids and never paths, accepts only Safe to clean places, and checks each again before it is emptied;
- never touches Your call places and logs every removal (the key is never logged);
- stops when you press Finish, close the tab, press Ctrl+C, or leave it idle for 30 minutes (`-IdleMinutes`).

Anyone who has the address while it runs can use the page, so do not share it.

## Plugins and caches

```powershell
Get-Groundskeeper -Plugins -Cache -Storage -Clutter
Get-Groundskeeper -Plugins |
    Where-Object Status -eq 'Update available' |
    Select-Object Provider, Marketplace, Plugin, LocalVersion, AvailableVersion
Invoke-Groundskeeper -Cache -Apply -WhatIf
Invoke-Groundskeeper -Plugins -Provider Claude -Apply
```

`-Plugins`, `-Cache`, `-Storage` and `-Clutter` return the health rows of the plugin, cache, free-space and clutter checks. Each switch runs only its own checks: `-Storage` reads free space and starts no plugin command, `-Cache` and `-Clutter` run only their rules, and `-Plugins` runs plugin status. Every section prints as its own titled table with the columns Provider, Item, Version, Available, Status, Size and Reason, and formatting never changes the records: `SizeBytes` and `Value` stay exact byte counts and `Unit` names them. A plugin row carries the result of its own provider, so one provider that fails does not mark the others failed. A provider command that exceeds its 60 second limit keeps the partial output it wrote, and the timeout warning in the log ends with a redacted tail of its standard error.

Assessment is read-only apart from diagnostic logging. It excludes bundled plugins and synced skills from custom plugin health. Shared installation stores are scanned once. Available versions come from the registered source for each provider, not from the installed cache or an unverified remote revision. Unlisted installations are identified separately and never proposed for update.

`Invoke-Groundskeeper -Plugins` and `-Cache` preview unless `-Apply` is present; inspect `Success`, `ExitCode`, `PluginProposedCount`, `PluginUpdatedCount`, `CacheCandidateCount`, `CacheRemovedCount` and `CacheFreedBytes`. A named provider selects only plugin maintenance; use a custom rules file, not a provider name, to scope cache operations.

### Providers

Claude, Raven, and Codex are managed: Groundskeeper compares each installed plugin with its registered marketplace and can update it. Gemini and Grok are inventory only. Gemini keeps plain directory copies under `~/.gemini/config/plugins` with no catalog and usually no manifest version, so they are listed with their manifest version when one is recorded. Grok is read through its own `grok plugin list --json`. A provider with no verified source is shown as `Inventory only` and never as `Update available`, and `-Apply` leaves it alone. Raven shares Claude's installation store when its plugin folder is a link to Claude's, so the combined scan counts that store once. Gemini's copies never update themselves; the marketplace `staged/<plugin>` tree is the source of truth.

### Clutter

Clutter rules in the rule file report stale session state, temporary files, old snapshots and superseded binaries: the stale count and the bytes they hold. An entry is stale when its newest file is older than the rule's `MinAgeDays`. A rule can name links in `KeepTargetOf`, and the entries those links resolve to are never counted stale, so the binary a launcher points at stays out of the report. If such a link cannot be resolved, that rule reports nothing as stale. Clutter is report only: `-Apply` and `-Remove` never delete or move a clutter entry, and permanent deletion stays an operator decision.

Copy `Config/CacheRetentionRules.psd1` and use `-ConfigPath` to select it. Configure provider homes, marketplace includes and excludes, cache roots, seat process names, and storage thresholds. Cache retention protects installed versions, active process references, symlinks, recent writes and the configured number of newest versions. Plugin application skips active providers and fails closed when required process inspection is unavailable. A rule may set `Provider` to name the provider its rows belong to; without it the provider is read from the rule name (Claude, Raven, Codex, Gemini or Grok), and any other rule reports as `Custom`.

## Tests

Every cleanup test runs against folders under the Pester `TestDrive`. While a test runs, a delete or an HTML write outside `TestDrive` is refused, so a test run cannot touch the machine it runs on.

```powershell
./scripts/Show-GroundskeeperWorkflow.ps1
./scripts/Show-GroundskeeperWorkflow.ps1 -AssessInstalled
./scripts/Show-GroundskeeperWorkflow.ps1 -PreviewInstalled
./Tests/Invoke-GroundskeeperTests.ps1 -PublicCommands
./Tests/Invoke-GroundskeeperTests.ps1
```

The default workflow applies retention only to its disposable fixture. `AssessInstalled` and `PreviewInstalled` use the actual environment without applying maintenance. The test runner uses Pester 5. The full suite includes Linux process fixtures; process-reference coverage is reduced on Windows and macOS.

## Schedule

The [scheduled retention example](deploy/systemd/README.md) previews cache retention unless `-Remove` is added to the service. Plugin updates require the separate `-UpdatePlugins` switch. The runner exits with the operation code, including 112 when a storage threshold is breached. The repository does not install or enable the timer.

See the [documentation index](docs/INDEX.md) for the architecture and configuration links. Groundskeeper is distributed under the [MIT license](LICENSE).
