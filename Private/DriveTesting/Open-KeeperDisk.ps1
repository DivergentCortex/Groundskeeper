function Open-KeeperDisk {
    <#
    .SYNOPSIS
        Opens a whole disk for reading with the current account.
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
        A refusal is reported as SurfaceAccessDenied so the caller can ask for administrator access.
    .PARAMETER Path
        Validated disk path.
    .OUTPUTS
        Stream, or null with a Reason. The caller disposes the stream.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param([Parameter(Mandatory)][string]$Path)

    $result = [pscustomobject]@{ Stream = $null; Reason = $null }
    try {
        Write-Log "Opening '$Path' for reading" -Severity Verbose
        $result.Stream = [System.IO.FileStream]::new($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 4096, [System.IO.FileOptions]::SequentialScan)
        Write-Log "Opened '$Path' for reading" -Severity Verbose
    }
    catch {
        $result.Reason = if (Test-KeeperAccessDenied -ErrorRecord $_) { 'SurfaceAccessDenied' } else { 'SurfaceOpenFailed' }
        Write-Log "Opening '$Path' failed ($($result.Reason)): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    return $result
}
