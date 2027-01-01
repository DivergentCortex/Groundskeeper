

function Get-KeeperHitPlace {
    <#
    .SYNOPSIS
        Turns the folder names and marker files a scan found into places, using the catalog rules.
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
        A name rule claims a folder whose name is on its list and, when the rule names roots, that
        lies under one of them; a rule with roots wins over one that applies anywhere. A marker rule
        claims the folder that holds its marker file; a CACHEDIR.TAG counts only with a valid
        signature. A hit inside a place that is already claimed is left to that place, and a hit
        inside another hit of the same group is counted once, in the outer one. A removable (Safe)
        hit is refused when it is a drive root, the home folder or a folder that holds the home
        folder or any Investigate place. Hits under one root of a rule are gathered per owning
        folder (the first folder below the root), hits of a rule that applies anywhere stand alone,
        and the groups too small to matter are folded into one line per rule so a thousand tiny
        folders do not bury the large ones.
    .PARAMETER Catalog
        The result of Read-KeeperCatalog.
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan run with the rule names and markers.
    .PARAMETER ClaimedFolder
        Folders of places that already exist; hits inside them are not repeated.
    .PARAMETER ClaimedGroup
        The group (Safe or Investigate) of each claimed folder, in the same order.
    .EXAMPLE
        Get-KeeperHitPlace -Catalog $catalog -Scan $scan -ClaimedFolder $claimed -ClaimedGroup $groups

        Returns the places the name and marker rules found in the scan.
    .OUTPUTS
        PSCustomObject with Id, Name, Group, Mode, Kind, What, IfGone, Volatility, Cleaner, Source
        and Folder, the same shape Get-KeeperCatalogPlace returns.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Catalog,

        [Parameter(Mandatory = $true)]
        [pscustomobject]$Scan,

        [string[]]$ClaimedFolder = @(),

        [string[]]$ClaimedGroup = @()
    )

    $separator = [System.IO.Path]::DirectorySeparatorChar
    $comparer = if ($IsLinux -or $IsMacOS) {
        [System.StringComparer]::Ordinal 
    }
    else {
        [System.StringComparer]::OrdinalIgnoreCase 
    }
    $homeFull = [System.IO.Path]::GetFullPath($HOME).TrimEnd([char[]]@('/', '\'))
    $minimumOwn = [long]$Catalog.Review['FoundPlaceMinimumBytes']
    $minimumSafe = [long]$Catalog.Review['SmallPlaceBytes']
    $claimed = [System.Collections.Generic.HashSet[string]]::new($comparer)
    # every folder above an existing place, so each hit needs one lookup instead of a pass over all places
    $aboveClaimed = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $investigateAbove = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    for ($i = 0; $i -lt $ClaimedFolder.Count; $i++) {
        $null = $claimed.Add($ClaimedFolder[$i])
        $isInvestigate = $i -lt $ClaimedGroup.Count -and $ClaimedGroup[$i] -eq 'Investigate'
        $walk = [System.IO.Path]::GetDirectoryName($ClaimedFolder[$i].TrimEnd([char[]]@('/', '\')))
        while ($walk) {
            $above = $walk.TrimEnd([char[]]@('/', '\'))
            $null = $aboveClaimed.Add($above)
            if ($isInvestigate) {
                $null = $investigateAbove.Add($above)
            }
            $walk = [System.IO.Path]::GetDirectoryName($walk)
        }
    }
    $text = { param($entry, $name, $fallback) if ($entry.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace([string]$entry[$name])) {
            [string]$entry[$name] 
        }
        else {
            $fallback 
        } }

    $byName = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[object]]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $byMarker = [System.Collections.Generic.Dictionary[string, object]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($wantRoots in @($true, $false)) {
        foreach ($rule in @($Catalog.NameRule)) {
            $written = @($rule['Roots'] | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })
            if (($written.Count -gt 0) -ne $wantRoots) {
                continue 
            }
            $root = [System.Collections.Generic.List[string]]::new()
            foreach ($item in $written) {
                $expanded = Expand-KeeperCatalogPath -Text ([string]$item)
                if ($expanded.Success) {
                    $root.Add($expanded.Path) 
                }
            }
            if ($written.Count -gt 0 -and $root.Count -eq 0) {
                continue 
            }
            $info = [pscustomobject]@{ Rule = $rule; Root = $root.ToArray() }
            foreach ($name in @($rule['Names'])) {
                if (-not $byName.ContainsKey([string]$name)) {
                    $byName[[string]$name] = [System.Collections.Generic.List[object]]::new() 
                }
                $byName[[string]$name].Add($info)
            }
        }
    }
    foreach ($rule in @($Catalog.MarkerRule)) {
        $byMarker[[string]$rule['Marker']] = $rule 
    }

    $candidate = [System.Collections.Generic.List[object]]::new()
    foreach ($pair in @($Scan.NameHit)) {
        $path = [string]$pair[0]
        if (-not $byName.ContainsKey([string]$pair[1])) {
            continue 
        }
        $match = $null
        $owner = ''
        foreach ($info in $byName[[string]$pair[1]]) {
            if ($info.Root.Count -eq 0) {
                $match = $info; $owner = ''; break 
            }
            foreach ($root in $info.Root) {
                if ($path.StartsWith($root + $separator, [System.StringComparison]::OrdinalIgnoreCase)) {
                    $match = $info
                    $owner = ($path.Substring($root.Length + 1) -split '[\\/]')[0]
                    break
                }
            }
            if ($match) {
                break 
            }
        }
        if ($match) {
            $candidate.Add([pscustomobject]@{ Path = $path; Rule = $match.Rule; Owner = $owner }) 
        }
    }
    foreach ($triple in @($Scan.MarkerHit)) {
        if (-not $triple[2] -or -not $byMarker.ContainsKey([string]$triple[1])) {
            continue 
        }
        $candidate.Add([pscustomobject]@{ Path = [string]$triple[0]; Rule = $byMarker[[string]$triple[1]]; Owner = '' })
    }

    $accepted = @{ Safe = [System.Collections.Generic.HashSet[string]]::new($comparer); Investigate = [System.Collections.Generic.HashSet[string]]::new($comparer) }
    $hit = [System.Collections.Generic.List[object]]::new()
    # investigate first so a removable rule never takes a folder a rule says to look at; ordinal order
    # puts every folder before the folders inside it, which the nesting check relies on
    $sortKey = [string[]]::new($candidate.Count)
    for ($i = 0; $i -lt $candidate.Count; $i++) {
        $rank = if ([string]$candidate[$i].Rule['Group'] -eq 'Investigate') { '0' } else { '1' }
        $sortKey[$i] = $rank + $candidate[$i].Path
    }
    $sorted = $candidate.ToArray()
    [System.Array]::Sort([System.Array]$sortKey, [System.Array]$sorted, [System.Collections.IComparer]$comparer)
    foreach ($item in $sorted) {
        $group = [string]$item.Rule['Group']
        $at = $null
        if (-not $Scan.Index.TryGetValue($item.Path, [ref]$at)) {
            continue 
        }
        $alreadyListed = $false
        $insideInvestigate = $false
        $walk = $item.Path
        while ($walk) {
            if ($claimed.Contains($walk) -or $accepted[$group].Contains($walk)) {
                $alreadyListed = $true
                break
            }
            if ($accepted['Investigate'].Contains($walk)) {
                $insideInvestigate = $true
            }
            $walk = [System.IO.Path]::GetDirectoryName($walk)
        }
        if ($alreadyListed) {
            continue
        }
        $full = $item.Path.TrimEnd([char[]]@('/', '\'))
        # a folder that holds an existing place is a container, its places are listed on their own
        if ($aboveClaimed.Contains($full)) {
            continue 
        }
        if ($group -eq 'Safe') {
            $isRoot = [System.IO.Path]::GetPathRoot($item.Path).TrimEnd([char[]]@('/', '\')) -eq $full
            $holdsHome = ($homeFull + $separator).StartsWith($full + $separator, [System.StringComparison]::OrdinalIgnoreCase)
            $holdsInvestigate = $investigateAbove.Contains($full)
            if ($isRoot -or $holdsHome -or $holdsInvestigate -or $insideInvestigate) {
                Write-Log "HitPlace refused '$($item.Path)' of '$($item.Rule['Id'])': a removable place may not be a drive root, the home folder or a folder that holds the home folder or a place to investigate, or sit inside one" -Severity Verbose
                continue
            }
        }
        else {
            $walk = [System.IO.Path]::GetDirectoryName($full)
            while ($walk) {
                $null = $investigateAbove.Add($walk); $walk = [System.IO.Path]::GetDirectoryName($walk) 
            }
        }
        $null = $accepted[$group].Add($item.Path)
        $hit.Add([pscustomobject]@{ Path = $item.Path; Rule = $item.Rule; Owner = $item.Owner; Bytes = [long]$Scan.FolderTotalBytes[$at] })
    }

    $place = [System.Collections.Generic.List[object]]::new()
    $make = {
        param($rule, $id, $name, $folder)
        [pscustomobject]@{
            Id         = $id
            Name       = $name
            Group      = [string]$rule['Group']
            Mode       = [string]$rule['Mode']
            Kind       = (& $text $rule 'Kind' 'Folder')
            What       = (& $text $rule 'What' '')
            IfGone     = (& $text $rule 'IfGone' '')
            Volatility = (& $text $rule 'Volatility' '')
            Cleaner    = (& $text $rule 'Cleaner' '')
            Source     = (& $text $rule 'Source' '')
            Folder     = @($folder)
        }
    }
    foreach ($ruleGroup in @($hit | Group-Object -Property { [string]$_.Rule['Id'] })) {
        $rule = $ruleGroup.Group[0].Rule
        $threshold = if ([string]$rule['Group'] -eq 'Safe') {
            $minimumSafe 
        }
        else {
            $minimumOwn 
        }
        $small = [System.Collections.Generic.List[string]]::new()
        $smallBytes = [long]0
        foreach ($owner in @($ruleGroup.Group | Group-Object -Property Owner)) {
            $members = @($owner.Group)
            if ($owner.Name -eq '') {
                foreach ($one in $members) {
                    if ($one.Bytes -ge $threshold) {
                        # named by where it is, the rule name alone would repeat for every project
                        $where = @($one.Path.Trim([char[]]@('/', '\')) -split '[\\/]' | Select-Object -Last 3) -join '/'
                        $place.Add((& $make $rule "$($rule['Id']):$($one.Path)" $where $one.Path)) 
                    }
                    else {
                        $small.Add($one.Path); $smallBytes += $one.Bytes 
                    }
                }
                continue
            }
            $sum = [long]0
            foreach ($one in $members) {
                $sum += $one.Bytes 
            }
            if ($sum -ge $threshold) {
                $place.Add((& $make $rule "$($rule['Id']):$($owner.Name)" "$($rule['Name']) ($($owner.Name))" @($members | ForEach-Object { $_.Path }))) 
            }
            else {
                foreach ($one in $members) {
                    $small.Add($one.Path) 
                }; $smallBytes += $sum 
            }
        }
        if ($small.Count -gt 0 -and ([string]$rule['Group'] -eq 'Safe' -or $smallBytes -ge $minimumOwn)) {
            $place.Add((& $make $rule "$($rule['Id']):smaller" "$($rule['Name']) (smaller ones)" $small.ToArray()))
        }
    }
    Write-Log "HitPlace made $($place.Count) place(s) from $($hit.Count) hit(s) of $($candidate.Count) name and marker match(es)" -Severity Verbose
    return $place.ToArray()
}
