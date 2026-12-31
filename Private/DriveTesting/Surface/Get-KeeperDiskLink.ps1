function Get-KeeperDiskLink {
    <#
    .SYNOPSIS
        Returns the hardware path behind a Linux disk name.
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
        The path names the USB port, SCSI host and SATA port, which are the names the kernel
        uses when it logs a reset. It has to be read before a scan because a disk that drops
        off can come back under another name.
    .PARAMETER Path
        Whole disk path.
    .OUTPUTS
        System.String, or nothing when the system has no such path.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param([Parameter(Mandatory)][string]$Path)

    if (-not $IsLinux -or $Path -cnotmatch '\A/dev/[a-z0-9]+\z') {
        return
    }
    $node = Join-Path '/sys/block' ([System.IO.Path]::GetFileName($Path))
    try {
        Write-Log "Reading the hardware path of '$Path'" -Severity Verbose
        $link = [System.IO.DirectoryInfo]::new($node).LinkTarget
        Write-Log "Hardware path of '$Path' is '$link'" -Severity Verbose
        return $link
    }
    catch {
        Write-Log "Reading the hardware path of '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
}
