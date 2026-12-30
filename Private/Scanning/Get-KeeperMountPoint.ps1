
function Get-KeeperMountPoint {
    <#
    .SYNOPSIS
        Lists the mount points of the machine so the storage scan can stay on one filesystem.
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
        On Linux this reads /proc/self/mountinfo and returns the mount point of every entry,
        decoding the octal escapes the kernel writes for spaces. Windows has one folder tree per
        drive and keeps volume mount folders behind reparse points, which the scan never
        follows, so it returns an empty list there. A table that cannot be read returns an empty
        list and a Warning, which means the scan then crosses filesystems and says so.
    .EXAMPLE
        Get-KeeperMountPoint

        Returns the mount point paths as strings.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param()

    if (-not $IsLinux) {
        return @()
    }
    $table = '/proc/self/mountinfo'
    $lines = $null
    try {
        Write-Log "Attempting MountTableRead on '$table'" -Severity Verbose
        $lines = [System.IO.File]::ReadAllLines($table)
        Write-Log "MountTableRead succeeded on '$table': $($lines.Count) mount(s)" -Severity Verbose
    }
    catch {
        Write-Log "MountTableRead failed on '$table', so the scan cannot tell where one filesystem ends: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return @()
    }
    $mountPoint = [System.Collections.Generic.List[string]]::new()
    foreach ($line in $lines) {
        $field = $line.Split(' ')
        if ($field.Count -lt 5) {
            continue 
        }
        $decoded = [regex]::Replace($field[4], '\\([0-7]{3})', { param($match) [string][char][Convert]::ToInt32($match.Groups[1].Value, 8) })
        if ($decoded -ne '/') {
            $mountPoint.Add($decoded) 
        }
    }
    return $mountPoint.ToArray()
}
