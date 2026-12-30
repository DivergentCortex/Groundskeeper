function Get-KeeperVolumeContent {
    <#
    .SYNOPSIS
        Lists what is in the top folder of a drive, apart from an empty lost+found.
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
        A new ext4 drive always has a lost+found folder. It is left out of the list only when
        it is a real folder that was read and found empty. A link, a file or a folder with
        something in it is listed like anything else. A folder that cannot be read is reported,
        because recovered files could be inside.
    .PARAMETER Path
        Top folder of the drive.
    .OUTPUTS
        Success, Reason, Message and Entry.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)

    $result = [pscustomobject]@{ Success = $false; Reason = 'VolumeContentUnknown'; Message = $null; Entry = @() }
    try {
        Write-Log "Listing everything in '$Path'" -Severity Verbose
        $entries = [System.IO.Directory]::GetFileSystemEntries($Path)
        Write-Log "Listed $($entries.Length) item(s) in '$Path'" -Severity Verbose
    }
    catch {
        $result.Message = "The contents of $Path could not be read, so it cannot be confirmed as empty."
        Write-Log "Listing '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    $recovery = Join-Path $Path 'lost+found'
    if ($IsLinux -and $entries -ccontains $recovery) {
        try {
            Write-Log "Checking whether '$recovery' is a real, empty folder" -Severity Verbose
            $attributes = [System.IO.File]::GetAttributes($recovery)
            $isFolder = ($attributes -band [System.IO.FileAttributes]::Directory) -and -not ($attributes -band [System.IO.FileAttributes]::ReparsePoint)
            $isEmpty = $isFolder -and [System.IO.Directory]::GetFileSystemEntries($recovery).Length -eq 0
            Write-Log "Checked '$recovery', real folder=$([bool]$isFolder), empty=$([bool]$isEmpty)" -Severity Verbose
        }
        catch {
            $result.Reason = 'LostFoundUnreadable'
            $result.Message = "$recovery could not be read, so it cannot be confirmed as empty. Check it with: sudo ls -A '$recovery'. If that prints nothing, remove the folder with: sudo rmdir '$recovery'. Then run the test again."
            Write-Log "Checking '$recovery' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return $result
        }
        if ($isEmpty) {
            $entries = @($entries | Where-Object { $_ -cne $recovery })
        }
    }
    $result.Success = $true
    $result.Reason = $null
    $result.Entry = @($entries)
    return $result
}
