

function Expand-KeeperCatalogPath {
    <#
    .SYNOPSIS
        Turns a path written in the storage catalog into a full path on this machine.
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
        Expands %NAME% environment variables and a leading ~ (the home folder), makes the path
        full and removes the trailing separator, except on a drive or filesystem root. A path that
        names an environment variable that is not set is not usable and is reported, never guessed.
    .PARAMETER Text
        The path as written in the catalog.
    .EXAMPLE
        Expand-KeeperCatalogPath -Text '~/.cache/pip'

        Returns Success true and Path as the full path inside the home folder.
    .OUTPUTS
        PSCustomObject with Success, Path and Reason (Empty, UnsetVariable or Invalid).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )

    $result = [pscustomobject]@{ Success = $false; Path = $null; Reason = 'Empty' }
    if ([string]::IsNullOrWhiteSpace($Text)) {
        return $result 
    }
    $expanded = [System.Environment]::ExpandEnvironmentVariables($Text)
    if ($expanded.Contains('%')) {
        $result.Reason = 'UnsetVariable'
        Write-Log "CatalogPath '$Text' names an environment variable that is not set" -Severity Verbose
        return $result
    }
    if ($expanded -eq '~' -or $expanded -like '~/*' -or $expanded -like '~\*') {
        $expanded = "$HOME/$($expanded.Substring(1).TrimStart('/', '\'))"
    }

    try {
        Write-Log "Resolving catalog path '$expanded'" -Severity Verbose
        $full = [System.IO.Path]::GetFullPath($expanded)
        Write-Log "CatalogPath '$Text' is '$full'" -Severity Verbose
    }
    catch {
        $result.Reason = 'Invalid'
        Write-Log "CatalogPath '$Text' could not be made a full path: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    $trimmed = $full.TrimEnd([char[]]@('/', '\'))
    $result.Path = if ($trimmed.Length -eq 0 -or $trimmed.EndsWith(':')) { $full } else { $trimmed }
    $result.Success = $true
    $result.Reason = $null
    return $result
}
