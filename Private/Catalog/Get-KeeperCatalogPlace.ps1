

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
    $homeFull = [System.IO.Path]::GetFullPath($HOME).TrimEnd([char[]]@('/', '\'))
    $claimed = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $place = [System.Collections.Generic.List[object]]::new()
    $text = { param($entry, $name, $fallback) if ($entry.ContainsKey($name) -and -not [string]::IsNullOrWhiteSpace([string]$entry[$name])) {
            [string]$entry[$name] 
        }
        else {
            $fallback 
        } }

    $usable = {
        param($full, $group, $id)
        try {
            if ($group -eq 'Safe') {
                $isRoot = [System.IO.Path]::GetPathRoot($full).TrimEnd([char[]]@('/', '\')) -eq $full.TrimEnd([char[]]@('/', '\'))
                $holdsHome = ($homeFull + $separator).StartsWith($full.TrimEnd([char[]]@('/', '\')) + $separator, [System.StringComparison]::OrdinalIgnoreCase)
                if ($isRoot -or $holdsHome) {
                    Write-Log "CatalogPlace refused '$full' of '$id': a removable entry may not be a drive root, the home folder or a folder that holds it" -Severity Warning
                    return $false
                }
            }
            if (-not [System.IO.Directory]::Exists($full)) {
                return $false 
            }
            if ([System.IO.DirectoryInfo]::new($full).Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                Write-Log "CatalogPlace left out '$full' of '$id': it is a link" -Severity Verbose
                return $false
            }
            return $true
        }
        catch {
            Write-Log "CatalogPlace failed on '$full' of '$id': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $false
        }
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
            $expanded = Expand-KeeperCatalogPath -Text ([string]$written)
            if (-not $expanded.Success) {
                continue 
            }
            if ((& $usable $expanded.Path ([string]$item['Group']) $id) -and $claimed.Add($expanded.Path)) {
                $folder.Add($expanded.Path) 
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
        if ((& $usable $found.Folder ([string]$rule['Group']) $id) -and $claimed.Add($found.Folder)) {
            & $add $id $rule $found.Folder ([string]$rule['Name']) 
        }
    }

    if (@($ItemId).Count -eq 0) {
        foreach ($rule in @($Catalog.ChildRule)) {
            foreach ($written in @($rule['Roots'])) {
                $expanded = Expand-KeeperCatalogPath -Text ([string]$written)
                if (-not $expanded.Success -or -not [System.IO.Directory]::Exists($expanded.Path)) {
                    continue 
                }
                $child = @()
                try {
                    Write-Log "Attempting ChildFolderList on '$($expanded.Path)'" -Severity Verbose
                    $child = @([System.IO.Directory]::EnumerateDirectories($expanded.Path))
                    Write-Log "ChildFolderList found $($child.Count) folder(s) in '$($expanded.Path)'" -Severity Verbose
                }
                catch {
                    Write-Log "ChildFolderList failed on '$($expanded.Path)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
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
