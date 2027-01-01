
function Remove-KeeperEntry {
    <#
    .SYNOPSIS
        Deletes one file, folder or link and reports the outcome.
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
        A folder goes with everything in it. A link is removed as a link and what it points to is
        left alone. The caller has already decided that the path may go.
    .PARAMETER Path
        The full path to delete.
    .EXAMPLE
        Remove-KeeperEntry -Path '/data/vm/disk.vmdk'

        Deletes the file.
    .OUTPUTS
        PSCustomObject with Success and ErrorRecord.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    try {
        Write-Log "Deleting '$Path'" -Severity Verbose
        $attribute = [System.IO.File]::GetAttributes($Path)
        $isLink = ($attribute -band [System.IO.FileAttributes]::ReparsePoint) -ne 0
        if (($attribute -band [System.IO.FileAttributes]::Directory) -ne 0) {
            [System.IO.Directory]::Delete($Path, -not $isLink)
        }
        else {
            [System.IO.File]::Delete($Path)
        }
        Write-Log "Deleted '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "Deleting '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return [pscustomobject]@{ Success = $false; ErrorRecord = $_ }
    }
    return [pscustomobject]@{ Success = $true; ErrorRecord = $null }
}
