
function Get-KeeperClutterReport {
    <#
    .SYNOPSIS
        Measures the stale entries one Clutter rule matches, without changing anything.
    .DESCRIPTION
        Enumerates the entries directly under the rule's Path that match its Pattern and
        EntryKind, then counts how many are stale: older than MinAgeDays by their newest file.
        A folder entry is sized recursively and dated by its newest file, or by its own write
        time when it holds no files. Link entries are never counted. An entry that is the
        resolved target of a link named in KeepTargetOf is counted as protected and never as
        stale. When a protecting link exists but cannot be resolved, the report fails closed
        with no stale entries rather than guess which entries are in use. A folder that does
        not exist reports nothing and succeeds, because a provider that is not installed has
        nothing to clean.
    .PARAMETER Rule
        A validated Clutter rule from Get-KeeperRetentionRule.
    .EXAMPLE
        Get-KeeperClutterReport -Rule $rule

        Returns the entry, stale and byte totals for the rule.
    .OUTPUTS
        PSCustomObject with Success, Rule, Path, MinAgeDays, TotalEntries, StaleEntries,
        StaleBytes, OldestStaleDays (age in whole days of the oldest stale entry, 0 when none),
        ProtectedEntries, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [pscustomobject]$Rule
    )

    $outcome = {
        param($success, $total, $stale, $bytes, $protectedCount, $reason, $exception, $code, $oldestDays = 0)
        [pscustomobject]@{
            Success          = $success
            Rule             = $Rule.Name
            Path             = $Rule.Path
            MinAgeDays       = $Rule.MinAgeDays
            TotalEntries     = [int]$total
            StaleEntries     = [int]$stale
            StaleBytes       = [long]$bytes
            OldestStaleDays  = [int]$oldestDays
            ProtectedEntries = [int]$protectedCount
            Reason           = $reason
            ExceptionType    = if ($exception) { $exception.Exception.GetType().Name } else { $null }
            Message          = if ($exception) { $exception.Exception.Message } else { $reason }
            ExitCode         = $code
        }
    }

    if (-not (Test-Path -LiteralPath $Rule.Path -PathType Container)) {
        Write-Log "ClutterReport found no folder at '$($Rule.Path)' for rule '$($Rule.Name)', nothing to report" -Severity Verbose
        return (& $outcome $true 0 0 0 0 $null $null 0)
    }

    $maxLinkHops = 16
    $protectedTargets = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($linkPath in @($Rule.KeepTargetOf)) {
        try {
            Write-Log "Attempting ClutterProtectResolve on '$linkPath' for rule '$($Rule.Name)'" -Severity Verbose
            $item = Get-Item -LiteralPath $linkPath -Force -ErrorAction Stop
            $finalPath = $item.FullName
            $hops = 0
            while ($item.Target -and $hops -lt $maxLinkHops) {
                $next = [string]@($item.Target)[0]
                if (-not [System.IO.Path]::IsPathRooted($next)) { $next = Join-Path (Split-Path -Parent $item.FullName) $next }
                $finalPath = [System.IO.Path]::GetFullPath($next)
                $hops++
                $item = Get-Item -LiteralPath $finalPath -Force -ErrorAction Stop
                $finalPath = $item.FullName
            }
            if ($item.Target -and $hops -ge $maxLinkHops) {
                Write-Log "ClutterProtectResolve gave up on '$linkPath' for rule '$($Rule.Name)' after $maxLinkHops link hops. No entry is reported stale for this rule" -Severity Error
                return (& $outcome $false 0 0 0 0 'ProtectTargetUnresolved' $null (Get-WindowsErrorCode -HResult 0x8007000D))
            }
            $null = $protectedTargets.Add($finalPath)
            Write-Log "ClutterProtectResolve succeeded on '$linkPath' for rule '$($Rule.Name)': protects '$finalPath'" -Severity Verbose
        }
        catch [System.Management.Automation.ItemNotFoundException] {
            Write-Log "ClutterProtectResolve found no link at '$linkPath' for rule '$($Rule.Name)', nothing to protect" -Severity Verbose
        }
        catch {
            Write-Log "ClutterProtectResolve failed on '$linkPath' for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message). No entry is reported stale for this rule" -Severity Error
            return (& $outcome $false 0 0 0 0 'ProtectTargetUnresolved' $_ (Get-WindowsErrorCode -Exception $_))
        }
    }

    $entries = @()
    try {
        Write-Log "Attempting ClutterEnumerate on '$($Rule.Path)' for pattern '$($Rule.Pattern)'" -Severity Verbose
        $kind = if ($Rule.EntryKind -eq 'File') { [System.IO.FileInfo] } else { [System.IO.DirectoryInfo] }
        $entries = @([System.IO.DirectoryInfo]::new($Rule.Path).EnumerateFileSystemInfos($Rule.Pattern) |
            Where-Object { $_ -is $kind -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })
    }
    catch {
        Write-Log "ClutterEnumerate failed on '$($Rule.Path)' for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false 0 0 0 0 'ClutterEnumerateFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    $staleEntries = 0
    $staleBytes = [long]0
    $oldestStale = [datetime]::MaxValue
    $protectedCount = 0
    try {
        Write-Log "Attempting ClutterMeasure on $($entries.Count) entries under '$($Rule.Path)'" -Severity Verbose
        $cutoff = (Get-Date).AddDays(-$Rule.MinAgeDays)
        foreach ($entry in $entries) {
            if ($protectedTargets.Contains($entry.FullName)) {
                $protectedCount++
                continue
            }
            if ($Rule.EntryKind -eq 'File') {
                $size = [long]$entry.Length
                $newest = $entry.LastWriteTime
            }
            else {
                $size = [long]0
                $newest = [datetime]::MinValue
                $pending = [System.Collections.Generic.Stack[System.IO.DirectoryInfo]]::new()
                $pending.Push($entry)
                while ($pending.Count -gt 0) {
                    foreach ($child in $pending.Pop().EnumerateFileSystemInfos()) {
                        if ($child.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
                        if ($child -is [System.IO.DirectoryInfo]) { $pending.Push($child); continue }
                        $size += $child.Length
                        if ($child.LastWriteTime -gt $newest) { $newest = $child.LastWriteTime }
                    }
                }
                if ($newest -eq [datetime]::MinValue) { $newest = $entry.LastWriteTime }
            }
            if ($newest -lt $cutoff) {
                $staleEntries++
                $staleBytes += $size
                if ($newest -lt $oldestStale) { $oldestStale = $newest }
            }
        }
        Write-Log "ClutterMeasure succeeded on rule '$($Rule.Name)': $($entries.Count) entries, $staleEntries stale, $staleBytes bytes, $protectedCount protected" -Severity Verbose
    }
    catch {
        Write-Log "ClutterMeasure failed on '$($Rule.Path)' for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false $entries.Count 0 0 $protectedCount 'ClutterMeasureFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    $oldestDays = if ($staleEntries -gt 0) { [int][Math]::Floor(((Get-Date) - $oldestStale).TotalDays) } else { 0 }
    return (& $outcome $true $entries.Count $staleEntries $staleBytes $protectedCount $null $null 0 $oldestDays)
}
