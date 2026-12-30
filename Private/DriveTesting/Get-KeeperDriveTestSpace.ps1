function Get-KeeperDriveTestSpace {
    <#
    .SYNOPSIS
        Measures available space at the test directory without inventory filters.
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
    .PARAMETER Path
        Absolute filesystem directory. Linked directories are refused.
    .OUTPUTS
        Available bytes as Int64, or no value if the target cannot be verified.
    #>
    [CmdletBinding()]
    [OutputType([long])]
    param([Parameter(Mandatory = $true)][string]$Path)

    try {
        Write-Log "Checking test volume at '$Path'" -Severity Verbose
        $directory = [System.IO.DirectoryInfo]::new($Path)
        while ($null -ne $directory) {
            if (-not $directory.Exists -or ($directory.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                Write-Log "Cannot confirm the test volume through '$($directory.FullName)'" -Severity Warning
                return
            }
            $directory = $directory.Parent
        }
        # Unix queries the filesystem containing this directory. Windows uses the
        # drive root, so never cross a junction or folder-mounted volume above.
        $target = [System.IO.DriveInfo]::new($Path)
        $available = $target.AvailableFreeSpace
        Write-Log "Test volume at '$Path' has $available available bytes" -Severity Verbose
        return $available
    }
    catch {
        Write-Log "Drive space check failed at '$Path': $($_.Exception.Message)" -Severity Warning
    }
}
    catch {
        Write-Log "Drive space check failed at '$Path': $($_.Exception.Message)" -Severity Warning
    }
}
