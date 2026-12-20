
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
        StaleBytes, ProtectedEntries, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [pscustomobject]$Rule
    )

    $outcome = {
        param($success, $total, $stale, $bytes, $protectedCount, $reason, $exception, $code)
        [pscustomobject]@{
            Success          = $success
            Rule             = $Rule.Name
            Path             = $Rule.Path
            MinAgeDays       = $Rule.MinAgeDays
            TotalEntries     = [int]$total
            StaleEntries     = [int]$stale
            StaleBytes       = [long]$bytes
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

    $protectedTargets = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    foreach ($linkPath in @($Rule.KeepTargetOf)) {
        try {
            Write-Log "Attempting ClutterProtectResolve on '$linkPath' for rule '$($Rule.Name)'" -Severity Verbose
            $item = Get-Item -LiteralPath $linkPath -Force -ErrorAction SilentlyContinue
            if ($item) {
                $final = if ($item.LinkTarget) { $item.ResolveLinkTarget($true) } else { $null }
                $null = $protectedTargets.Add($(if ($final) { $final.FullName } else { $item.FullName }))
            }
        }
        catch {
            Write-Log "ClutterProtectResolve failed on '$linkPath' for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message). No entry is reported stale for this rule" -Severity Error
            return (& $outcome $false 0 0 0 0 'ProtectTargetUnresolved' $_ (Get-WindowsErrorCode -Exception $_))
        }
    }

    $entries = @()
    try {
        Write-Log "Attempting ClutterEnumerate on '$($Rule.Path)' for pattern '$($Rule.Pattern)'" -Severity Verbose
        $entryOptions = [System.IO.EnumerationOptions]::new()
        $entryOptions.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
        $kind = if ($Rule.EntryKind -eq 'File') { [System.IO.FileInfo] } else { [System.IO.DirectoryInfo] }
        $entries = @([System.IO.DirectoryInfo]::new($Rule.Path).EnumerateFileSystemInfos($Rule.Pattern, $entryOptions) | Where-Object { $_ -is $kind })
    }
    catch {
        Write-Log "ClutterEnumerate failed on '$($Rule.Path)' for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false 0 0 0 0 'ClutterEnumerateFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    $staleEntries = 0
    $staleBytes = [long]0
    $protectedCount = 0
    try {
        Write-Log "Attempting ClutterMeasure on $($entries.Count) entries under '$($Rule.Path)'" -Severity Verbose
        $cutoff = (Get-Date).AddDays(-$Rule.MinAgeDays)
        $fileOptions = [System.IO.EnumerationOptions]::new()
        $fileOptions.RecurseSubdirectories = $true
        $fileOptions.AttributesToSkip = [System.IO.FileAttributes]::ReparsePoint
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
                foreach ($file in $entry.EnumerateFiles('*', $fileOptions)) {
                    $size += $file.Length
                    if ($file.LastWriteTime -gt $newest) { $newest = $file.LastWriteTime }
                }
                if ($newest -eq [datetime]::MinValue) { $newest = $entry.LastWriteTime }
            }
            if ($newest -lt $cutoff) {
                $staleEntries++
                $staleBytes += $size
            }
        }
        Write-Log "ClutterMeasure succeeded on rule '$($Rule.Name)': $($entries.Count) entries, $staleEntries stale, $staleBytes bytes, $protectedCount protected" -Severity Verbose
    }
    catch {
        Write-Log "ClutterMeasure failed on '$($Rule.Path)' for rule '$($Rule.Name)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false $entries.Count 0 0 $protectedCount 'ClutterMeasureFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }

    return (& $outcome $true $entries.Count $staleEntries $staleBytes $protectedCount $null $null 0)
}
