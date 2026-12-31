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
    .DESCRIPTION
        Checks every ancestor for links before querying the containing filesystem.
    .PARAMETER Path
        Absolute directory on the selected drive.
    .OUTPUTS
        Success, Reason, FreeBytes and VolumeBytes. Unknown sizes remain null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)

    $result = [pscustomobject]@{ Success = $false; Reason = 'UnsafeDirectory'; FreeBytes = $null; VolumeBytes = $null }
    try {
        Write-Log "Attempting DriveDirectoryCheck on '$Path'" -Severity Verbose
        $directory = [System.IO.DirectoryInfo]::new($Path)
        while ($null -ne $directory) {
            if (-not $directory.Exists -or ($directory.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                Write-Log "Unsafe or unavailable test directory '$($directory.FullName)'" -Severity Warning
                return $result
            }
            $directory = $directory.Parent
        }
        Write-Log "DriveDirectoryCheck completed on '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "DriveDirectoryCheck failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    $result.Reason = 'DriveSpaceUnknown'
    try {
        Write-Log "Attempting DriveLookup on '$Path'" -Severity Verbose
        $volume = [System.IO.DriveInfo]::new($Path)
        Write-Log "DriveLookup completed on '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "DriveLookup failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    try {
        Write-Log "Attempting DriveFreeSpace on '$Path'" -Severity Verbose
        $result.FreeBytes = $volume.AvailableFreeSpace
        Write-Log "DriveFreeSpace completed on '$Path', bytes=$($result.FreeBytes)" -Severity Verbose
    }
    catch {
        Write-Log "DriveFreeSpace failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    try {
        Write-Log "Attempting DriveSize on '$Path'" -Severity Verbose
        $result.VolumeBytes = $volume.TotalSize
        Write-Log "DriveSize completed on '$Path', bytes=$($result.VolumeBytes)" -Severity Verbose
    }
    catch {
        Write-Log "DriveSize failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    $result.Success = $true
    $result.Reason = $null
    return $result
}
