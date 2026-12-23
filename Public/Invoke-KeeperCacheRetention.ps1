#Requires -Version 5.1
function Invoke-KeeperCacheRetention {
    <#
    .SYNOPSIS
        Prunes stale plugin cache versions by rule and reports low free disk space.

    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

        Alias: Invoke-CacheRetention (opt-in via Enable-KeeperAliases)
        Related: Get-Groundskeeper (the report that reads this function's rows), Measure-KeeperFileSet
        (the single-pass file statistics used to size each cache version)

    .DESCRIPTION
        Reads the rule file (Config/CacheRetentionRules.psd1 by default) and applies each rule.

        A VersionedCache rule covers <Root>/<marketplace>/<plugin>/<version> folders. A version
        is kept when it is the installPath named in the rule's installed_plugins.json (for a Codex
        rule, the version folder of a plugin that codex plugin list reports installed), when a
        running process has it as its working directory, executable, open file, mapped file,
        command line argument or environment value (InUse), when a running seat started on it
        (InUseByStart), when it is one of the newest KeepNewest versions by dotted number, when
        it is a symlink or sits under a symlinked marketplace or plugin folder (a link is never
        followed or removed), when its version is not a dotted number, or when a file in it was
        written inside the rule's QuietMinutes. When the installed manifest or the process scan
        cannot be read, nothing is removed for that run, because nothing can be shown to be
        unused. A folder whose size cannot be measured is also kept.

        A seat is a running process named in the rule's SeatProcessNames, such as claude. It
        reads its plugin files into memory when it starts and keeps none open, so only its start
        time shows what it loaded: the newest version the cache held at that moment and the next
        older one are kept. A seat whose start time cannot be read keeps every version of that
        plugin.

        A DiskThreshold rule reports when free space on the filesystem holding its Path is below
        MinFree. It never removes anything itself; it reads the space after any removal in the
        same run.

        Preview is the default: no folder is touched and the result lists each folder, its
        decision, its size and the total that removal would free. -Remove deletes the folders
        marked Remove, each behind ShouldProcess, so -WhatIf and -Confirm work. Immediately
        before deleting, the process scan is repeated and a folder a process now holds is kept.

        A Clutter rule counts the entries under its Path that match its Pattern and are older
        than MinAgeDays, and the bytes they hold, in ClutterChecks. It only reports: -Remove
        never touches a clutter entry, and an entry that is the target of a link named in the
        rule's KeepTargetOf is never counted stale.

        Every version folder that is not a symlink is sized on the shared runspace pool, with the
        same file statistics Measure-KeeperFileSet gathers. Every decision and removal is logged
        through Write-Log, and the result carries an ExitCode built from the mapped Windows error codes:
        0 when nothing failed and no threshold was breached, otherwise the highest code among
        the failures (112, disk full, for a breached threshold).

        Reduced on Windows and macOS: the process check reads only the executable path of each
        process, and on Windows its command line.

    .PARAMETER ConfigPath
        Rule file to apply. Defaults to Config/CacheRetentionRules.psd1 in the module folder.

    .PARAMETER RuleName
        Apply only the rules with these names.

    .PARAMETER RuleType
        Apply only the rules of these types: VersionedCache, DiskThreshold or Clutter. A run for
        free space alone names DiskThreshold and so touches no cache folder and no clutter folder.

    .PARAMETER CodexListCache
        Run cache shared with plugin status, so Codex is asked for its plugin list once per run.

    .PARAMETER Remove
        Delete the folders marked Remove. Without it the run only reports.

    .PARAMETER Now
        Reference time for the quiet-window check. Defaults to the current time.

    .EXAMPLE
        Invoke-KeeperCacheRetention

        Previews every rule: lists each cache version folder, whether it is kept and why, and
        how much removal would free. Nothing is deleted.

    .EXAMPLE
        Invoke-KeeperCacheRetention -Remove -WhatIf

        Shows each deletion that -Remove would perform without performing it.

    .EXAMPLE
        $run = Invoke-KeeperCacheRetention -RuleName ClaudePluginCache -Remove -Confirm:$false
        $run.Folders | Where-Object Removed | Format-Table Plugin, Version, Size

        Removes the stale Claude plugin cache versions without prompting and lists what went.

    .OUTPUTS
        PSCustomObject with Mode, ConfigPath, Success, ExitCode, RulesEvaluated, FolderCount,
        CandidateCount, CandidateBytes, CandidateSize, RemovedCount, FreedBytes, FreedSize,
        SkippedCount, FailedCount, Folders, CacheRuleNames, RuleProvider (rule name to provider),
        DiskChecks, DiskBreachCount,
        ClutterChecks, Errors, Seconds.
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$ConfigPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1'),

        [string[]]$RuleName,

        [ValidateSet('VersionedCache', 'DiskThreshold', 'Clutter')]
        [string[]]$RuleType,

        [hashtable]$CodexListCache,

        [switch]$Remove,

        [datetime]$Now = (Get-Date),

        [switch]$ReturnSummary,

        [switch]$DiskOnly
    )

    if ($PSBoundParameters.Count -eq 0) {
        Get-KeeperHealthReport
        return
    }

    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $mode = if ($Remove) { 'Remove' } else { 'Preview' }
    $state = @{ ExitCode = 0 }
    $errors = [System.Collections.Generic.List[object]]::new()
    $folders = [System.Collections.Generic.List[object]]::new()
    $diskChecks = [System.Collections.Generic.List[object]]::new()
    $clutterChecks = [System.Collections.Generic.List[object]]::new()
    $counts = @{ Rules = 0; Removed = 0; Skipped = 0; Failed = 0; FreedBytes = [long]0 }

    $note = {
        param($operation, $target, $exceptionType, $message, $code)
        $errors.Add([pscustomobject]@{ Operation = $operation; Target = $target; ExceptionType = $exceptionType; Message = $message; ExitCode = $code })
        if ($code -gt $state.ExitCode) { $state.ExitCode = $code }
    }
    $finish = {
        $candidates = @($folders | Where-Object { $_.Decision -eq 'Remove' -or $_.Removed })
        $candidateBytes = [long]0
        foreach ($row in $candidates) { $candidateBytes += [long]$row.SizeBytes }
        $breaches = @($diskChecks | Where-Object { $_.Breached }).Count
        if ($breaches -gt 0) {
            $breachCode = Get-WindowsErrorCode -HResult 0x80070070
            if ($breachCode -gt $state.ExitCode) { $state.ExitCode = $breachCode }
        }
        $ruleProvider = @{}
        foreach ($rule in $rules) { $ruleProvider[$rule.Name] = $rule.Provider }
        $clock.Stop()
        $summary = "mode=$mode, rules=$($counts.Rules), folders=$($folders.Count), candidates=$($candidates.Count) ($(Format-KeeperSize -DataValue $candidateBytes)), removed=$($counts.Removed) ($(Format-KeeperSize -DataValue $counts.FreedBytes) freed), skipped=$($counts.Skipped), failures=$($errors.Count), disk_breaches=$breaches, exit=$($state.ExitCode), seconds=$([int]$clock.Elapsed.TotalSeconds)"
        if ($errors.Count -eq 0 -and $breaches -eq 0) {
            Write-Log "Invoke-KeeperCacheRetention completed: $summary" -Severity Success -Component 'Invoke-KeeperCacheRetention'
        }
        else {
            $problems = @()
            if ($errors.Count -gt 0) { $problems += "$($errors.Count) failure(s)" }
            if ($breaches -gt 0) { $problems += "$breaches disk threshold breach(es)" }
            Write-Log "Invoke-KeeperCacheRetention finished with $($problems -join ' and '): $summary" -Severity Warning -Component 'Invoke-KeeperCacheRetention'
        }
        if (-not $ReturnSummary) {
            if ($DiskOnly) {
                foreach ($check in $diskChecks) {
                    $flatCheck=[pscustomobject]@{
                        RecordType='DiskThreshold'
                        Rule=$check.Rule
                        Path=$check.Path
                        FreeBytes=$check.FreeBytes
                        TotalBytes=$check.TotalBytes
                        MinFreeBytes=$check.MinFreeBytes
                        Breached=[bool]$check.Breached
                        ExitCode=$state.ExitCode
                    }
                    $flatCheck.PSObject.TypeNames.Insert(0,'Groundskeeper.DiskThresholdRecord')
                    $flatCheck
                }
                return
            }
            foreach ($row in $folders) {
                $flat = [pscustomobject]@{
                    RecordType='CacheVersion'
                    Provider=$rulesByName[$row.Rule].Provider
                    Marketplace=$row.Marketplace
                    Plugin=$row.Plugin
                    PluginKey=$row.Plugin.ToLowerInvariant()
                    Version=$row.Version
                    Decision=$row.Decision
                    Reasons=($row.Reasons -join ',')
                    Holders=($row.Holders -join '; ')
                    SizeBytes=$row.SizeBytes
                    Size=$row.Size
                    FileCount=$row.FileCount
                    Path=$row.Path
                    Removed=[bool]$row.Removed
                    ExitCode=$state.ExitCode
                }
                $flat.PSObject.TypeNames.Insert(0,'Groundskeeper.CacheVersionRecord')
                $flat
            }
            return
        }
        $result=[pscustomobject]@{
            Mode            = $mode
            ConfigPath      = $ConfigPath
            Success         = ($errors.Count -eq 0)
            ExitCode        = $state.ExitCode
            RulesEvaluated  = $counts.Rules
            FolderCount     = $folders.Count
            CandidateCount  = $candidates.Count
            CandidateBytes  = $candidateBytes
            CandidateSize   = Format-KeeperSize -DataValue $candidateBytes
            RemovedCount    = $counts.Removed
            FreedBytes      = $counts.FreedBytes
            FreedSize       = Format-KeeperSize -DataValue $counts.FreedBytes
            SkippedCount    = $counts.Skipped
            FailedCount     = $errors.Count
            Folders         = $folders.ToArray()
            CacheRuleNames  = @($versioned | Where-Object { $_ } | ForEach-Object { $_.Name })
            RuleProvider    = $ruleProvider
            DiskChecks      = $diskChecks.ToArray()
            DiskBreachCount = $breaches
            ClutterChecks   = $clutterChecks.ToArray()
            Errors          = $errors.ToArray()
            Seconds         = [Math]::Round($clock.Elapsed.TotalSeconds, 1)
        }
        $result.PSObject.TypeNames.Insert(0,'Groundskeeper.CacheRetentionResult')
        $result
    }
    $progress = {
        param($activity, $done, $total, $watch)
        $eta = -1
        if ($done -gt 0) { $eta = [int](($watch.Elapsed.TotalSeconds / $done) * ($total - $done)) }
        Write-Progress -Activity $activity -Status "$done of $total processed" -PercentComplete ([int](($done / [Math]::Max(1, $total)) * 100)) -SecondsRemaining $eta
    }

    Write-Log "Starting Invoke-KeeperCacheRetention (mode=$mode, config='$ConfigPath')" -Severity Info

    $loaded = Get-KeeperRetentionRule -ConfigPath $ConfigPath
    if (-not $loaded.Success) {
        & $note 'RuleLoad' $ConfigPath $loaded.ExceptionType "$($loaded.Reason): $($loaded.Message)" $loaded.ExitCode
    }
    $rules = @($loaded.Rules | Where-Object { (-not $RuleName -or $RuleName -contains $_.Name) -and (-not $RuleType -or $RuleType -contains $_.Type) })
    foreach ($wanted in @($RuleName | Where-Object { $_ -and ($loaded.Rules.Name -notcontains $_) })) {
        Write-Log "Invoke-KeeperCacheRetention has no rule named '$wanted' in '$ConfigPath'" -Severity Warning
        & $note 'RuleName' $wanted $null 'no rule has this name' (Get-WindowsErrorCode -HResult 0x8007000D)
    }
    $counts.Rules = $rules.Count
    if ($rules.Count -eq 0) {
        return (& $finish)
    }

    $rulesByName = @{}
    foreach ($rule in $rules) { $rulesByName[$rule.Name] = $rule }
    $versioned = @($rules | Where-Object { $_.Type -eq 'VersionedCache' })
    $roots = @($versioned | ForEach-Object { $_.Root } | Select-Object -Unique)
    $prefixes = @($versioned | ForEach-Object { $_.Root; $_.RootAliases } | Where-Object { $_ } | Select-Object -Unique)
    $seatNames = @($versioned | ForEach-Object { $_.SeatProcessNames } | Where-Object { $_ } | Select-Object -Unique)
    $installedByRule = @{}

    $planRule = {
        param($rule, $scan)
        if (-not $installedByRule.ContainsKey($rule.Name)) {
            $manifest = [pscustomobject]@{ Success = $true; Paths = @() }
            if ($rule.InstalledManifest) {
                $manifest = Get-KeeperInstalledPluginPath -ManifestPath $rule.InstalledManifest
                if (-not $manifest.Success) {
                    & $note 'InstalledManifest' $rule.InstalledManifest $manifest.ExceptionType "$($manifest.Reason): $($manifest.Message)" $manifest.ExitCode
                }
            }
            elseif ($rule.Provider -eq 'Codex') {
                $manifest = Get-KeeperCodexInstalledCachePath -Rule $rule -CodexListCache $CodexListCache
                if (-not $manifest.Success) {
                    & $note 'InstalledInventory' $rule.Root $manifest.ExceptionType "$($manifest.Reason): $($manifest.Message)" $manifest.ExitCode
                }
            }
            $installedByRule[$rule.Name] = $manifest
        }
        $manifest = $installedByRule[$rule.Name]
        Get-KeeperCacheVersionPlan -Rule $rule -InstalledPath $manifest.Paths -InstalledKnown $manifest.Success -ProcessPath $scan.Paths -ProcessKnown $scan.Success -Seat $scan.Seats -Holder $scan.Holders
    }

    if ($versioned.Count -gt 0) {
        $scan = Get-KeeperActiveProcessPath -RootPrefix $prefixes -SeatName $seatNames
        if (-not $scan.Success) {
            & $note 'ProcessScan' ($roots -join ';') $scan.ExceptionType "$($scan.Reason): $($scan.Message)" $scan.ExitCode
        }
        $birthNoted = $false
        foreach ($rule in $versioned) {
            $plan = & $planRule $rule $scan
            if (-not $plan.Success) {
                & $note 'CacheVersionList' $rule.Root $plan.ExceptionType "$($plan.Reason): $($plan.Message)" $plan.ExitCode
            }
            if ($null -ne $plan.BirthFailure -and -not $birthNoted) {
                $birthNoted = $true
                & $note 'FolderBirthRead' $rule.Root $plan.BirthFailure.ExceptionType "$($plan.BirthFailure.Reason): $($plan.BirthFailure.Message)" $plan.BirthFailure.ExitCode
            }
            foreach ($row in $plan.Rows) { $folders.Add($row) }
        }

        $toMeasure = @($folders | Where-Object { -not $_.IsSymlink })
        $measureClock = [System.Diagnostics.Stopwatch]::StartNew()
        $sizes = @{}
        if ($toMeasure.Count -gt 0) {
            Write-Log "Attempting CacheVersionMeasure on $($toMeasure.Count) version folder(s)" -Severity Info
            $sized = @(Invoke-RunspacePool -InputObject @($toMeasure | ForEach-Object { $_.Path }) -WorkerName 'Measure-KeeperCacheWorker' `
                    -ProgressActivity 'Measuring cache versions' -SyncHash $script:SyncHash)
            foreach ($result in $sized) { $sizes[$result.Path] = $result }
            $workerFailures = @($script:SyncHash['InvokeRunspacePool_Errors']).Count
            $notComplete = @($script:SyncHash['InvokeRunspacePool_WorkerStatus'].Values | Where-Object { $_ -ne 'Complete' }).Count
            if ($workerFailures -gt 0 -or $notComplete -gt 0 -or $sized.Count -ne $toMeasure.Count) {
                Write-Log "CacheVersionMeasure incomplete, so unmeasured versions are kept: $workerFailures worker failure(s), $notComplete chunk(s) not complete, $($sized.Count) of $($toMeasure.Count) sizes returned" -Severity Warning
            }
        }
        foreach ($row in $toMeasure) {
            $size = $sizes[$row.Path]
            if ($null -eq $size) {
                $size = [pscustomobject]@{ Success = $false; Reason = 'MeasureIncomplete'; Message = 'the pool returned no size for this folder'; ExceptionType = $null; ExitCode = (Get-WindowsErrorCode -HResult 0x8007001F) }
            }
            if (-not $size.Success) {
                if ($row.Decision -eq 'Remove') {
                    $row.Decision = 'Keep'
                    $row.Reasons.Add('Unmeasured')
                    & $note 'CacheCandidateMeasure' $row.Path $size.ExceptionType "$($size.Reason): $($size.Message)" $size.ExitCode
                }
                else {
                    Write-Log "CacheVersionMeasure could not size '$($row.Path)': $($size.Reason): $($size.Message)" -Severity Warning
                }
                continue
            }
            Write-Log "CacheVersionMeasure sized '$($row.Path)': $($size.SizeBytes) bytes in $($size.FileCount) file(s)" -Severity Verbose
            $row.SizeBytes = $size.SizeBytes
            $row.Size = Format-KeeperSize -DataValue $size.SizeBytes
            $row.FileCount = $size.FileCount
            $row.NewestFileDate = $size.NewestFileDate
            $quietMinutes = $rulesByName[$row.Rule].QuietMinutes
            if ($row.Decision -eq 'Remove' -and $null -ne $size.NewestFileDate -and $size.NewestFileDate -gt $Now.AddMinutes(-$quietMinutes)) {
                $row.Decision = 'Keep'
                $row.Reasons.Add('RecentlyWritten')
            }
        }
        if ($toMeasure.Count -gt 0) {
            $sizedBytes = [long]0
            foreach ($row in @($toMeasure | Where-Object { $null -ne $_.SizeBytes })) { $sizedBytes += [long]$row.SizeBytes }
            Write-Log "CacheVersionMeasure sized $(@($toMeasure | Where-Object { $null -ne $_.SizeBytes }).Count) of $($toMeasure.Count) version folder(s), $(Format-KeeperSize -DataValue $sizedBytes) in total, in $([int]$measureClock.Elapsed.TotalSeconds) second(s)" -Severity Info
        }

        foreach ($group in @($folders | Group-Object -Property Rule, Marketplace, Plugin)) {
            $kept = @($group.Group | Where-Object { $_.Decision -eq 'Keep' } | Sort-Object Version -Descending | ForEach-Object { "$($_.Version) [$($_.Reasons -join ',')]" })
            $dropped = @($group.Group | Where-Object { $_.Decision -eq 'Remove' } | Sort-Object Version -Descending | ForEach-Object { "$($_.Version) ($($_.Size))" })
            Write-Log "CacheRetention rule '$($group.Group[0].Rule)' plugin '$($group.Group[0].Marketplace)/$($group.Group[0].Plugin)': $($group.Count) version(s), keep $($kept.Count) ($($kept -join '; ')), remove $($dropped.Count) ($($dropped -join ', '))" -Severity Verbose
        }

        if ($Remove -and @($folders | Where-Object { $_.Decision -eq 'Remove' }).Count -gt 0) {
            $fresh = Get-KeeperActiveProcessPath -RootPrefix $prefixes -SeatName $seatNames
            if (-not $fresh.Success) {
                & $note 'ProcessScan' ($roots -join ';') $fresh.ExceptionType "$($fresh.Reason): $($fresh.Message)" $fresh.ExitCode
            }
            $latest = @{}
            foreach ($rule in $versioned) {
                foreach ($row in (& $planRule $rule $fresh).Rows) { $latest[$row.Path] = $row }
            }
            foreach ($row in @($folders | Where-Object { $_.Decision -eq 'Remove' })) {
                if (-not $latest.ContainsKey($row.Path) -or $latest[$row.Path].Decision -ne 'Remove') {
                    $row.Decision = 'Keep'
                    $reasons = if ($latest.ContainsKey($row.Path)) { $latest[$row.Path].Reasons } else { @('Vanished') }
                    foreach ($reason in $reasons) { $row.Reasons.Add($reason) }
                }
            }

            $removeList = @($folders | Where-Object { $_.Decision -eq 'Remove' })
            $removeClock = [System.Diagnostics.Stopwatch]::StartNew()
            $handled = 0
            foreach ($row in $removeList) {
                $handled++
                & $progress 'Invoke-KeeperCacheRetention removing versions' $handled $removeList.Count $removeClock
                if (-not $PSCmdlet.ShouldProcess($row.Path, "Remove cache version folder ($($row.Size), $($row.FileCount) files)")) {
                    $counts.Skipped++
                    Write-Log "CacheVersionRemove skipped '$($row.Path)' by confirmation or -WhatIf" -Severity Info
                    continue
                }
                $removal = Remove-KeeperCacheVersion -Path $row.Path -Root $rulesByName[$row.Rule].Root
                if ($removal.Success -and $removal.Removed) {
                    $row.Removed = $true
                    $counts.Removed++
                    $counts.FreedBytes += [long]$row.SizeBytes
                }
                elseif (-not $removal.Success) {
                    $row.Failure = $removal.Reason
                    & $note 'CacheVersionRemove' $row.Path $removal.ExceptionType "$($removal.Reason): $($removal.Message)" $removal.ExitCode
                }
            }
            Write-Progress -Activity 'Invoke-KeeperCacheRetention removing versions' -Completed
        }
    }

    $diskRules = @($rules | Where-Object { $_.Type -eq 'DiskThreshold' })
    $diskActivity = 'Invoke-KeeperCacheRetention checking free space'
    $diskWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $diskDone = 0
    foreach ($rule in $diskRules) {
        & $progress $diskActivity $diskDone $diskRules.Count $diskWatch
        $check = Test-KeeperDiskThreshold -Rule $rule
        $diskChecks.Add($check)
        $diskDone++
        & $progress $diskActivity $diskDone $diskRules.Count $diskWatch
        if (-not $check.Success) {
            & $note 'DiskThreshold' $rule.Path $null "$($check.Reason)" $check.ExitCode
        }
    }
    if ($diskRules.Count -gt 0) { Write-Progress -Activity $diskActivity -Completed }

    $clutterRules = @($rules | Where-Object { $_.Type -eq 'Clutter' })
    $clutterActivity = 'Invoke-KeeperCacheRetention measuring clutter folders'
    $clutterWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $clutterDone = 0
    foreach ($rule in $clutterRules) {
        & $progress $clutterActivity $clutterDone $clutterRules.Count $clutterWatch
        $report = Get-KeeperClutterReport -Rule $rule
        $clutterChecks.Add($report)
        $clutterDone++
        & $progress $clutterActivity $clutterDone $clutterRules.Count $clutterWatch
        if (-not $report.Success) {
            & $note 'ClutterReport' $rule.Path $report.ExceptionType "$($report.Reason): $($report.Message)" $report.ExitCode
        }
    }
    if ($clutterRules.Count -gt 0) { Write-Progress -Activity $clutterActivity -Completed }

    return (& $finish)
}
