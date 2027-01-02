

function Get-KeeperCatalogPlace {
    <#
    .SYNOPSIS
        Turns the catalog entries that name folders into places that exist on this machine.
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
        Items give their paths for this operating system. A tool rule asks its package tool where
        the cache is. A child rule makes every folder directly inside each of its roots a place of
        its own. Paths are expanded, kept only when the folder exists and is not a link, and a
        removable (Safe) place is refused when it is a drive root, the home folder or a folder that
        holds the home folder. A folder claimed by an earlier entry is not claimed again. Nothing is
        measured here; the scan does that.
    .PARAMETER Catalog
        The result of Read-KeeperCatalog.
    .PARAMETER ItemId
        Limits the result to the Items and tool rules with these ids and skips the child rules.
    .PARAMETER Platform
        Linux, Windows or Other; entries for another platform are left out.
    .EXAMPLE
        Get-KeeperCatalogPlace -Catalog (Read-KeeperCatalog)

        Returns the places the catalog names that exist on this machine.
    .OUTPUTS
        PSCustomObject with Id, Name, Group (Safe or Investigate), Mode, Kind, What, IfGone,
        Volatility, Cleaner, Source and Folder (full paths).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Catalog,

        [string[]]$ItemId = @(),

        [ValidateSet('Linux', 'Windows', 'Other')]
        [string]$Platform = $(if ($IsLinux) {
                'Linux' 
            }
            elseif ($IsWindows) {
                'Windows' 
            }
            else {
                'Other' 
            })
    )

    $separator = [System.IO.Path]::DirectorySeparatorChar
    try {
        Write-Log 'Resolving the home folder for catalog checks' -Severity Verbose
        $homeFull = [System.IO.Path]::GetFullPath($HOME)
        Write-Log "Resolved home folder '$homeFull'" -Severity Verbose
    }
    catch {
        Write-Log "Catalog abandoned because home folder resolution failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return
    }
    # resolve each parent before interpreting relative targets beneath it
    $realPath = {
        param([string]$full, [switch]$IncludeLeaf, [switch]$AllowMissing)
        $separators = [char[]]@($separator, [System.IO.Path]::AltDirectorySeparatorChar)
        $redirects = 0
        do {
            $restart = $false
            try {
                Write-Log "Reading catalog root for '$full'" -Severity Verbose
                $resolved = [System.IO.Path]::GetPathRoot($full)
                if (-not $resolved) {
                    Write-Log "Catalog path '$full' has no root" -Severity Warning
                    return
                }
                Write-Log "Read catalog root '$resolved' for '$full'" -Severity Verbose
            }
            catch {
                Write-Log "Cannot read root of '$full': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return
            }
            $parts = $full.Substring($resolved.Length).Split($separators, [StringSplitOptions]::RemoveEmptyEntries)
            $parents = [System.Collections.Generic.Stack[string]]::new()
            for ($i = 0; $i -lt $parts.Count; $i++) {
                $part = $parts[$i]
                if ($part -eq '.') { continue }
                if ($part -eq '..') {
                    if ($parents.Count) { $resolved = $parents.Pop() }
                    continue
                }
                $above = $resolved.TrimEnd($separators) + $separator + $part
                if (-not $IncludeLeaf -and $i -eq $parts.Count - 1) { return $above }
                try {
                    Write-Log "Inspecting catalog ancestor '$above'" -Severity Verbose
                    $link = Get-Item -LiteralPath $above -Force -ErrorAction Stop
                    if (-not $link) {
                        Write-Log "No metadata returned for catalog ancestor '$above'" -Severity Warning
                        return
                    }
                    Write-Log "Inspected catalog ancestor '$above'" -Severity Verbose
                }
                catch [System.Management.Automation.ItemNotFoundException] {
                    Write-Log "Catalog ancestor '$above' absent: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
                    if ($AllowMissing) { return $full }
                    return
                }
                catch {
                    Write-Log "Cannot inspect '$above': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    return
                }
                if (($link.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -and $link.LinkType) {
                    if (-not $link.Target) {
                        Write-Log "Catalog link '$above' has no readable target" -Severity Warning
                        return
                    }
                    $redirects++
                    if ($redirects -gt 40) {
                        Write-Log "Catalog link cycle or excessive depth at '$above'" -Severity Warning
                        return
                    }
                    try {
                        Write-Log "Combining catalog link '$above' with parent '$resolved'" -Severity Verbose
                        $target = [System.IO.Path]::Combine($resolved, [string]@($link.Target)[0])
                        if (-not $target) {
                            Write-Log "Empty combined target for '$above'" -Severity Warning
                            return
                        }
                        Write-Log "Combined catalog link '$above' into '$target'" -Severity Verbose
                    }
                    catch {
                        Write-Log "Cannot combine '$above' with '$resolved': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                        return
                    }
                    $full = $target
                    if ($i + 1 -lt $parts.Count) {
                        $full = $target.TrimEnd($separators) + $separator + ($parts[($i + 1)..($parts.Count - 1)] -join $separator)
                    }
                    $restart = $true
                    break
                }
                $parents.Push($resolved)
                $resolved = $above
            }
        } while ($restart)
        return $resolved
    }
    $resolvedHome = & $realPath $homeFull -IncludeLeaf -AllowMissing
    if (-not $resolvedHome) {
        Write-Log "Catalog abandoned because home '$homeFull' could not be verified" -Severity Warning
        return
    }
    $homeSpelling = @($homeFull, $resolvedHome) | ForEach-Object { $_.TrimEnd([char[]]@('/', '\')) }
    $claimed = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $place = [System.Collections.Generic.List[object]]::new()
    $text = { param($entry, $name, $fallback) if ($entry.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace([string]$entry[$name])) {
            [string]$entry[$name] 
        }
        else {
            $fallback 
        } }

    $mountPoints = @(Get-KeeperMountPoint)
    $usable = {
        param($full, $group, $id)
        $chosen = $group -eq 'Chosen'
        # a group selected by id can be emptied regardless of classification
        if ($group -ne 'Investigate' -or @($ItemId).Count -gt 0) {
            try {
                Write-Log "Resolving the drive root of '$full'" -Severity Verbose
                $root = [System.IO.Path]::GetPathRoot($full)
                Write-Log "Resolved drive root '$root' for '$full'" -Severity Verbose
            }
            catch {
                Write-Log "Root lookup for '$full' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $false
            }
            $isRoot = -not $root -or $root.TrimEnd([char[]]@('/', '\')) -eq $full.TrimEnd([char[]]@('/', '\'))
            $holdsHome = @($homeSpelling | Where-Object { ($_ + $separator).StartsWith($full.TrimEnd([char[]]@('/', '\')) + $separator, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0
            if ($isRoot -or $holdsHome -or $mountPoints -contains $full) {
                Write-Log "CatalogPlace refused '$full' of '$id': a removable entry may not be a whole drive, a mount point, the home folder or a folder that holds it" -Severity Warning -WriteBackToHost $chosen
                return $false
            }
        }
        try {
            Write-Log "Reading catalog attributes for '$full'" -Severity Verbose
            $attributes = [System.IO.File]::GetAttributes($full)
            Write-Log "Read attributes for '$full': $attributes" -Severity Verbose
        }
        catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
            Write-Log "Catalog place '$full' absent: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
            return $false
        }
        catch {
            Write-Log "CatalogPlace failed on '$full' of '$id': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $false
        }
        if ($attributes -band [System.IO.FileAttributes]::ReparsePoint) {
            Write-Log "CatalogPlace left out '$full' of '$id': it is a link, name the real file or folder" -Severity $(if ($chosen) { 'Warning' } else { 'Verbose' }) -WriteBackToHost $chosen
            return $false
        }
        return $chosen -or [bool]($attributes -band [System.IO.FileAttributes]::Directory)
    }
    $add = {
        param($id, $entry, $folder, $name)
        $place.Add([pscustomobject]@{
                Id         = $id
                Name       = $name
                Group      = [string]$entry['Group']
                Mode       = [string]$entry['Mode']
                Kind       = (& $text $entry 'Kind' 'Folder')
                What       = (& $text $entry 'What' '')
                IfGone     = (& $text $entry 'IfGone' '')
                Volatility = (& $text $entry 'Volatility' '')
                Cleaner    = (& $text $entry 'Cleaner' '')
                Source     = (& $text $entry 'Source' '')
                Folder     = @($folder)
            })
    }

    foreach ($item in @($Catalog.Item)) {
        $id = [string]$item['Id']
        if ($item['Platform'] -ne 'Any' -and $item['Platform'] -ne $Platform) {
            continue 
        }
        if (@($ItemId).Count -gt 0 -and $ItemId -notcontains $id) {
            continue 
        }
        $folder = [System.Collections.Generic.List[string]]::new()
        foreach ($written in @($item['Path'])) {
            # a chosen path may contain literal variable or tilde characters
            $candidate = [string]$written
            if ($item['Group'] -ne 'Chosen') {
                $expanded = Expand-KeeperCatalogPath -Text $candidate
                if (-not $expanded.Success) { continue }
                $candidate = $expanded.Path
            }
            $resolved = & $realPath $candidate
            if ($resolved -and (& $usable $resolved ([string]$item['Group']) $id) -and $claimed.Add($resolved)) {
                $folder.Add($resolved)
            }
        }
        if ($folder.Count -gt 0) {
            & $add $id $item $folder.ToArray() ([string]$item['Name']) 
        }
    }

    foreach ($rule in @($Catalog.ToolRule)) {
        $id = [string]$rule['Id']
        if (@($ItemId).Count -gt 0 -and $ItemId -notcontains $id) {
            continue 
        }
        $found = Resolve-KeeperToolFolder -Rule $rule
        if (-not $found.Success) {
            continue 
        }
        $resolved = & $realPath $found.Folder
        if ($resolved -and (& $usable $resolved ([string]$rule['Group']) $id) -and $claimed.Add($resolved)) {
            & $add $id $rule $resolved ([string]$rule['Name'])
        }
    }

    if (@($ItemId).Count -eq 0) {
        foreach ($rule in @($Catalog.ChildRule)) {
            foreach ($written in @($rule['Roots'])) {
                $expanded = Expand-KeeperCatalogPath -Text ([string]$written)
                if (-not $expanded.Success) {
                    continue
                }
                $childRoot = & $realPath $expanded.Path -IncludeLeaf
                if (-not $childRoot) { continue }
                try {
                    Write-Log "Listing child folders in '$childRoot'" -Severity Verbose
                    $child = @([System.IO.Directory]::EnumerateDirectories($childRoot))
                    Write-Log "Found $($child.Count) child folders in '$childRoot'" -Severity Verbose
                }
                catch [System.IO.DirectoryNotFoundException] {
                    Write-Log "Optional child root '$childRoot' absent: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
                    continue
                }
                catch {
                    Write-Log "ChildFolderList failed on '$childRoot': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    continue
                }
                foreach ($folder in $child) {
                    $name = [System.IO.Path]::GetFileName($folder)
                    if ((& $usable $folder ([string]$rule['Group']) ([string]$rule['Id'])) -and $claimed.Add($folder)) {
                        & $add "$($rule['Id']):$name" $rule $folder "$($rule['Name']) ($name)"
                    }
                }
            }
        }
    }
    Write-Log "CatalogPlace found $($place.Count) place(s) on $Platform from the items, tool rules and child rules" -Severity Verbose
    return $place.ToArray()
}
