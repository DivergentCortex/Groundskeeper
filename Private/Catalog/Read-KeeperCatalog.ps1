

function Read-KeeperCatalog {
    <#
    .SYNOPSIS
        Reads the storage catalog and keeps only the entries that are well formed.
    .NOTES
        #  /====================================================================\
        #  |                                                                    |
        #  |   .---.     G R O U N D S K E E P E R                              |
        #  |   |___|                                                            |
        #  |     |       D I V E R G E N T   C O R T E X                        |
        #  |     |                                                              |
        #  |   .-^-.     Author     : Curtis Leggett                            |
        #  |   |   |     Copyright  : 2026 Divergent Cortex                     |
        #  |    \ /      License    : MIT                                       |
        #  |     V       Version    : See docs/CHANGELOG.md                     |
        #  |                                                                    |
        #  |====================================================================|
        #  |                                                                    |
        #  |         One man's preservation...                                  |
        #  |                       is another man's infestation.                |
        #  |                                                                    |
        #  \====================================================================/
    .DESCRIPTION
        The catalog is knowledge only: Items name places, ToolRules ask a package tool where its
        cache is, NameRules recognise folders by name, MarkerRules recognise them by a file inside,
        ChildRules make every folder directly inside a root a place of its own, and Review holds
        every number that decides when something unknown is worth a look. An entry is rejected, with
        a Warning that names it and the problem, when its Id is not letters and digits or is used
        twice, its Name is missing, its Group is not Safe or Investigate, its Mode is not Contents
        or None, an Investigate entry has a Mode other than None, or an optional text property
        (Kind, What, IfGone, Volatility, Cleaner, Source) is not a string. Each kind of entry also
        needs what it works from: a path, a command, an environment variable or a default, names,
        a marker or roots. Rejected entries are returned by Id and never used.
    .PARAMETER CatalogPath
        The catalog file.
    .EXAMPLE
        Read-KeeperCatalog -CatalogPath ./Config/StorageCatalog.psd1

        Returns Success and the entries of every kind plus the Review numbers.
    .OUTPUTS
        PSCustomObject with Success, Reason, Message, ExceptionType, ExitCode, Item, ToolRule,
        NameRule, MarkerRule, ChildRule, Review (hashtable) and Rejected (ids).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1')
    )

    $defaultReview = @{
        ShareOfDriveUsedPercent = 5
        ShareMinimumBytes       = 2147483648
        HugeFileBytes           = 5368709120
        StaleDays               = 180
        StaleMinimumBytes       = 5368709120
        BackupMinimumBytes      = 536870912
        BackupMinimumAgeDays    = 30
        LogFolderBytes          = 1073741824
        LogFileBytes            = 536870912
        CopyMinimumBytes        = 1073741824
        ContainerShare          = 0.5
        FoundPlaceMinimumBytes  = 52428800
        SmallPlaceBytes         = 10485760
        LargeFileListBytes      = 268435456
        LargestFileCount        = 15
        ManySmallFilesCount     = 100000
        SmallFileAverageBytes   = 65536
    }
    $outcome = {
        param($success, $reason, $exception, $code, $data)
        [pscustomobject]@{
            Success       = $success
            Reason        = $reason
            Message       = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExceptionType = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            ExitCode      = $code
            Item          = @($data.Item)
            ToolRule      = @($data.ToolRule)
            NameRule      = @($data.NameRule)
            MarkerRule    = @($data.MarkerRule)
            ChildRule     = @($data.ChildRule)
            Review        = $data.Review
            Rejected      = @($data.Rejected)
        }
    }
    $empty = @{ Item = @(); ToolRule = @(); NameRule = @(); MarkerRule = @(); ChildRule = @(); Review = $defaultReview.Clone(); Rejected = @() }

    if (-not (Test-Path -LiteralPath $CatalogPath -PathType Leaf)) {
        Write-Log "CatalogRead found no catalog at '$CatalogPath'" -Severity Error
        return (& $outcome $false 'CatalogMissing' $null (Get-WindowsErrorCode -HResult 0x80070002) $empty)
    }
    $data = $null
    try {
        Write-Log "Attempting CatalogRead on '$CatalogPath'" -Severity Verbose
        $data = Import-PowerShellDataFile -LiteralPath $CatalogPath -ErrorAction Stop
        Write-Log "CatalogRead succeeded on '$CatalogPath'" -Severity Verbose
    }
    catch {
        Write-Log "CatalogRead failed on '$CatalogPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        return (& $outcome $false 'CatalogUnreadable' $_ (Get-WindowsErrorCode -Exception $_) $empty)
    }
    if ($null -eq $data -or -not $data.ContainsKey('Items')) {
        Write-Log "CatalogRead found no Items entry in '$CatalogPath'" -Severity Error
        return (& $outcome $false 'NoItems' $null (Get-WindowsErrorCode -HResult 0x8007000D) $empty)
    }

    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $rejected = [System.Collections.Generic.List[string]]::new()
    $textProperty = @('Kind', 'What', 'IfGone', 'Volatility', 'Cleaner', 'Source')
    $hasText = { param($entry, $name) ($entry.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace([string]$entry[$name])) }
    $listHasText = { param($entry, $name) (@($entry[$name] | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }).Count -gt 0) }
    $judge = {
        param($entry, $section)
        $id = [string]$entry['Id']
        $problem = $null
        if ($id -notmatch '^[A-Za-z0-9]+$') {
            $problem = 'Id must be letters and digits' 
        }
        elseif (-not $seen.Add($id)) {
            $problem = 'Id is used twice' 
        }
        elseif (-not (& $hasText $entry 'Name')) {
            $problem = 'Name is missing' 
        }
        elseif ($entry['Group'] -notin @('Safe', 'Investigate')) {
            $problem = 'Group must be Safe or Investigate' 
        }
        elseif ($entry['Mode'] -notin @('Contents', 'None')) {
            $problem = 'Mode must be Contents or None' 
        }
        elseif ($entry['Group'] -eq 'Investigate' -and $entry['Mode'] -ne 'None') {
            $problem = 'an Investigate entry must have Mode None' 
        }
        else {
            foreach ($name in $textProperty) {
                if ($entry.ContainsKey($name) -and $entry[$name] -isnot [string]) {
                    $problem = "$name must be a string"; break 
                }
            }
        }
        if (-not $problem) {
            switch ($section) {
                'Items' {
                    if ($entry['Platform'] -notin @('Linux', 'Windows', 'Any')) {
                        $problem = 'Platform must be Linux, Windows or Any' 
                    }
                    elseif (-not (& $listHasText $entry 'Path')) {
                        $problem = 'Path is missing' 
                    }
                }
                'ToolRules' {
                    if (-not ((& $hasText $entry 'Command') -or (& $listHasText $entry 'Environment') -or (& $hasText $entry 'Default'))) {
                        $problem = 'a tool rule needs a Command, an Environment variable or a Default' 
                    }
                }
                'NameRules' {
                    if (-not (& $listHasText $entry 'Names')) {
                        $problem = 'Names is missing' 
                    } 
                }
                'MarkerRules' {
                    if (-not (& $hasText $entry 'Marker')) {
                        $problem = 'Marker is missing' 
                    } 
                }
                'ChildRules' {
                    if (-not (& $listHasText $entry 'Roots')) {
                        $problem = 'Roots is missing' 
                    } 
                }
            }
        }
        if ($problem) {
            $rejected.Add($id)
            Write-Log "CatalogRead rejected $section entry '$id' in '$CatalogPath': $problem" -Severity Warning
        }
        return (-not $problem)
    }

    $kept = @{ Items = @(); ToolRules = @(); NameRules = @(); MarkerRules = @(); ChildRules = @() }
    foreach ($section in @($kept.Keys)) {
        if (-not $data.ContainsKey($section)) {
            continue 
        }
        $accepted = [System.Collections.Generic.List[object]]::new()
        foreach ($entry in @($data[$section])) {
            if ($entry -isnot [hashtable]) {
                $rejected.Add("$section#$($accepted.Count)")
                Write-Log "CatalogRead rejected an entry of $section in '$CatalogPath': it is not a hashtable" -Severity Warning
                continue
            }
            if (& $judge $entry $section) {
                $accepted.Add($entry) 
            }
        }
        $kept[$section] = $accepted.ToArray()
    }

    $review = $defaultReview.Clone()
    if ($data.ContainsKey('Review') -and $data['Review'] -is [hashtable]) {
        foreach ($name in @($defaultReview.Keys)) {
            if (-not $data['Review'].ContainsKey($name)) {
                continue 
            }
            $value = $data['Review'][$name]
            if ($value -is [int] -or $value -is [long] -or $value -is [double] -or $value -is [decimal]) {
                $review[$name] = $value 
            }
            else {
                Write-Log "CatalogRead ignored Review setting '$name' in '$CatalogPath': it is not a number" -Severity Warning 
            }
        }
    }

    Write-Log "CatalogRead completed on '$CatalogPath': $($kept.Items.Count) item(s), $($kept.ToolRules.Count) tool rule(s), $($kept.NameRules.Count) name rule(s), $($kept.MarkerRules.Count) marker rule(s), $($kept.ChildRules.Count) child rule(s), $($rejected.Count) rejected" -Severity Verbose
    $parts = @{ Item = $kept.Items; ToolRule = $kept.ToolRules; NameRule = $kept.NameRules; MarkerRule = $kept.MarkerRules; ChildRule = $kept.ChildRules; Review = $review; Rejected = $rejected.ToArray() }
    if ($rejected.Count -gt 0) {
        return (& $outcome $false 'EntryRejected' $null (Get-WindowsErrorCode -HResult 0x8007000D) $parts) 
    }
    return (& $outcome $true $null $null 0 $parts)
}
