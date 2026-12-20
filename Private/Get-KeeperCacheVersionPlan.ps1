
function Get-KeeperCacheVersionPlan {
    <#
    .SYNOPSIS
        Lists every version folder a VersionedCache rule covers and decides which are kept.
    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    .DESCRIPTION
        Walks <Root>/<marketplace>/<plugin>/<version> for the rule and gives each version folder
        a row. A row is kept, with the reasons listed, when it is a symlink (never followed or
        removed), the installPath of an installed plugin, held by a running process (InUse),
        possibly loaded by a running seat (InUseByStart, from Get-KeeperSeatVersionHold, which
        only infers from start times and never observes a load), one of the newest KeepNewest
        versions by dotted number, or a version with no numeric order such as a commit hash.
        When the installed manifest or the process scan could not be read, every row is kept for
        that reason, because nothing can be proved unused. A marketplace or plugin folder that is
        itself a link keeps all its versions (ParentSymlink), because a delete there would reach
        outside the cache. A row with no keep reason has Decision Remove. Only folder names, link
        attributes and creation times are read here; sizes are measured later.

        A folder that holds only Claude's .orphaned_at marker (OrphanOnly) is not an install: it
        takes no Newest slot, is never inferred as loaded by a seat, and has no order protection.
        A plugin the rule lists in RetiredPlugins (Retired) is no longer published: its versions
        get no Newest or order protection, and no start-time inference (InUseByStart), so they
        become removal candidates once nothing holds them. Symlink, installed, observed in-use
        and unreadable-state protections still apply to a retired plugin; an orphan-only folder
        keeps the symlink and unreadable-state protections.

        A held string names a version when it contains <marketplace>/<plugin>/<version>/, so a
        process that reached the cache through a link to its root is still matched.
    .PARAMETER Rule
        A VersionedCache rule from Get-KeeperRetentionRule.
    .PARAMETER InstalledPath
        installPath folders from the rule's installed manifest.
    .PARAMETER InstalledKnown
        False when the rule has a manifest that could not be read.
    .PARAMETER ProcessPath
        Paths held by running processes.
    .PARAMETER ProcessKnown
        False when the process scan failed.
    .PARAMETER Seat
        Running seats from Get-KeeperActiveProcessPath, each with Name, StartKnown, StartUtc and AgentId.
        Only the seats named in the rule's SeatProcessNames are used.
    .PARAMETER Holder
        Process holders from Get-KeeperActiveProcessPath (ProcessId, ProgramName, AgentId, Path), used
        to name who holds a version. Each row lists them in Holders, for example "seat <agent id> pid 123".
        A holder with no seat id in its environment is named by program and pid.
    .EXAMPLE
        Get-KeeperCacheVersionPlan -Rule $rule -InstalledPath $paths -InstalledKnown $true -ProcessPath $held -ProcessKnown $true -Seat $seats

        Returns one row per version folder with its keep or remove decision.
    .OUTPUTS
        PSCustomObject with Success, Rows, BirthFailure (the failed Get-KeeperFolderBirthTime
        result, or null), Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Rule,

        [string[]]$InstalledPath = @(),

        [bool]$InstalledKnown = $true,

        [string[]]$ProcessPath = @(),

        [bool]$ProcessKnown = $true,

        [object[]]$Seat = @(),

        [object[]]$Holder = @()
    )

    $separator = [System.IO.Path]::DirectorySeparatorChar
    $ruleSeats = @($Seat | Where-Object { $Rule.SeatProcessNames -contains $_.Name })
    $describeHolder = {
        param($agentId, $programName, $processId)
        if ($agentId) { return "seat $agentId pid $processId" }
        return "$programName pid $processId (no seat id in its environment)"
    }
    $testLink = {
        param([System.IO.FileSystemInfo]$info)
        return [bool]($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or ($null -ne $info.LinkTarget)
    }

    $comparer = [System.StringComparer]::Ordinal
    if ($IsWindows -ne $false) {
        $comparer = [System.StringComparer]::OrdinalIgnoreCase
    }
    $installed = [System.Collections.Generic.HashSet[string]]::new($comparer)
    foreach ($path in $InstalledPath) {
        [void]$installed.Add($path.TrimEnd('/', '\'))
    }

    $rows = [System.Collections.Generic.List[object]]::new()
    $firstFailure = $null
    $birthFailure = $null

    $marketplaces = @($Rule.Marketplaces)
    $plugins = @($Rule.Plugins)
    if ($Rule.DynamicDiscovery) {
        $marketplaces = [System.Collections.Generic.List[string]]::new()
        if (Test-Path -LiteralPath $Rule.Root -PathType Container) {
            foreach ($dir in @(Get-ChildItem -LiteralPath $Rule.Root -Directory -ErrorAction SilentlyContinue)) {
                $include = (@($Rule.IncludeMarketplaces).Count -eq 0 -or $Rule.IncludeMarketplaces -contains $dir.Name)
                $exclude = $Rule.ExcludeMarketplaces -contains $dir.Name -or $dir.Name -match '(?i)(official|openai|anthropic)'
                if ($include -and -not $exclude) { $marketplaces.Add($dir.Name) }
            }
        }
    }

    foreach ($marketplace in $marketplaces) {
        $marketplacePlugins = $plugins
        if ($Rule.DynamicDiscovery) {
            $marketplacePlugins = @()
            $marketplacePath = Join-Path $Rule.Root $marketplace
            if (Test-Path -LiteralPath $marketplacePath -PathType Container) {
                $marketplacePlugins = @(
                    Get-ChildItem -LiteralPath $marketplacePath -Directory -ErrorAction SilentlyContinue |
                        Where-Object {
                            $_.Name -notmatch '(?i)^plugin-install-' -and
                            $_.Name -notmatch '(?i)^temp-' -and
                            $_.Name -ne '.trash'
                        } |
                        ForEach-Object { $_.Name }
                )
            }
        }
        foreach ($plugin in $marketplacePlugins) {
            $pluginPath = Join-Path (Join-Path $Rule.Root $marketplace) $plugin
            if (-not (Test-Path -LiteralPath $pluginPath -PathType Container)) {
                Write-Log "CacheVersionPlan found no folder '$pluginPath' for rule '$($Rule.Name)'" -Severity Verbose
                continue
            }

            $versionFolders = @()
            $parentIsLink = $false
            try {
                Write-Log "Attempting CacheVersionList on '$pluginPath'" -Severity Verbose
                $parentIsLink = (& $testLink ([System.IO.DirectoryInfo]::new($pluginPath))) -or (& $testLink ([System.IO.DirectoryInfo]::new((Join-Path $Rule.Root $marketplace))))
                $versionFolders = @([System.IO.DirectoryInfo]::new($pluginPath).GetDirectories())
            }
            catch {
                Write-Log "CacheVersionList failed on '$pluginPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                if ($null -eq $firstFailure) { $firstFailure = $_ }
                continue
            }

            # creation times only matter when a seat is running
            $births = @{}
            if ($ruleSeats.Count -gt 0) {
                $birthRead = Get-KeeperFolderBirthTime -Path @($versionFolders | ForEach-Object { $_.FullName })
                $births = $birthRead.Births
                if (-not $birthRead.Success -and $null -eq $birthFailure) { $birthFailure = $birthRead }
            }

            # ordinal on purpose: the cache keeps names that differ only in case as separate plugins
            $isRetired = @($Rule.RetiredPlugins) -ccontains $plugin
            $pluginRows = foreach ($folder in $versionFolders) {
                $isLink = [bool]($folder.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or ($null -ne $folder.LinkTarget)
                [pscustomobject]@{
                    Rule           = $Rule.Name
                    Marketplace    = $marketplace
                    Plugin         = $plugin
                    Version        = $folder.Name
                    Path           = $folder.FullName
                    IsSymlink      = $isLink
                    OrphanOnly     = (-not $isLink) -and (Test-KeeperOrphanOnlyFolder -Path $folder.FullName)
                    Retired        = $isRetired
                    LastWriteTime  = $folder.LastWriteTime
                    BirthUtc       = $births[$folder.FullName]
                    VersionKey     = Get-KeeperVersionKey -Version $folder.Name
                    Decision       = 'Keep'
                    Reasons        = [System.Collections.Generic.List[string]]::new()
                    Holders        = [System.Collections.Generic.List[string]]::new()
                    SizeBytes      = $null
                    Size           = $null
                    FileCount      = $null
                    NewestFileDate = $null
                    Removed        = $false
                    Failure        = $null
                }
            }

            $installs = @($pluginRows | Where-Object { -not $_.IsSymlink -and -not $_.OrphanOnly })
            $rankable = @($installs | Where-Object { $null -ne $_.VersionKey } | Sort-Object VersionKey -Descending)
            $newest = @($rankable | Select-Object -First $Rule.KeepNewest)
            $seatHold = Get-KeeperSeatVersionHold -Version $installs -Seat $ruleSeats

            foreach ($row in $pluginRows) {
                if ($row.IsSymlink) { $row.Reasons.Add('Symlink') }
                elseif (-not $row.OrphanOnly -and -not $row.Retired) {
                    if ($null -eq $row.VersionKey) { $row.Reasons.Add('UnrankableVersion') }
                    elseif ($newest -contains $row) { $row.Reasons.Add('Newest') }
                }
                if ($parentIsLink) { $row.Reasons.Add('ParentSymlink') }
                if ($installed.Contains($row.Path.TrimEnd('/', '\'))) { $row.Reasons.Add('Installed') }
                if ($ProcessKnown) {
                    $versionMark = $separator + $marketplace + $separator + $plugin + $separator + $row.Version + $separator
                    foreach ($held in $ProcessPath) {
                        if (($held + $separator).IndexOf($versionMark, [System.StringComparison]::Ordinal) -ge 0) {
                            $row.Reasons.Add('InUse')
                            break
                        }
                    }
                    if ($row.Reasons.Contains('InUse')) {
                        foreach ($processHolder in @($Holder | Where-Object { ($_.Path + $separator).IndexOf($versionMark, [System.StringComparison]::Ordinal) -ge 0 })) {
                            $label = & $describeHolder $processHolder.AgentId $processHolder.ProgramName $processHolder.ProcessId
                            if (-not $row.Holders.Contains($label)) { $row.Holders.Add($label) }
                        }
                    }
                    if ($seatHold.AllHeld) { $row.Reasons.Add($seatHold.Reason) }
                    elseif ($seatHold.HeldVersions -contains $row.Version -and -not $row.OrphanOnly -and -not $row.Retired) {
                        $row.Reasons.Add('InUseByStart')
                        foreach ($seatHolder in @($seatHold.HeldBy | Where-Object { $_.Version -eq $row.Version })) {
                            $label = & $describeHolder $seatHolder.AgentId $seatHolder.Name $seatHolder.ProcessId
                            if (-not $row.Holders.Contains($label)) { $row.Holders.Add($label) }
                        }
                    }
                }
                else {
                    $row.Reasons.Add('ProcessScanFailed')
                }
                if (-not $InstalledKnown) { $row.Reasons.Add('InstalledManifestUnreadable') }
                if ($row.Reasons.Count -eq 0) {
                    $row.Reasons.Add('StaleVersion')
                    $row.Decision = 'Remove'
                }
                $rows.Add($row)
            }
        }
    }

    $failed = $null -ne $firstFailure
    return [pscustomobject]@{
        Success       = -not $failed
        Rows          = $rows.ToArray()
        BirthFailure  = $birthFailure
        Reason        = if ($failed) { 'VersionListFailed' } else { $null }
        ExceptionType = if ($failed) { $firstFailure.Exception.GetType().Name } else { $null }
        Message       = if ($failed) { $firstFailure.Exception.Message } else { $null }
        ExitCode      = if ($failed) { Get-WindowsErrorCode -Exception $firstFailure } else { 0 }
    }
}
