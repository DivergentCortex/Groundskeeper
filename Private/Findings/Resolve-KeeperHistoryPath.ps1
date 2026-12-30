

function Resolve-KeeperHistoryPath {
    <#
    .SYNOPSIS
        Names the file that keeps the saved scan history and says whether this run may touch it.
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
        The default file is scans.json in a Groundskeeper folder under XDG_STATE_HOME, or under
        .local/state in the home folder when that is not set; on Windows it is under LOCALAPPDATA.
        A path passed in replaces the default. In a Pester run the file must lie inside the test
        drive, so a test that forgets its history path never reads or rewrites the real history.
    .PARAMETER HistoryPath
        A history file to use instead of the default.
    .EXAMPLE
        Resolve-KeeperHistoryPath

        Returns the default history file for this user.
    .OUTPUTS
        PSCustomObject with Success, Reason, Message and Path.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$HistoryPath
    )

    $outcome = [pscustomobject]@{ Success = $false; Reason = ''; Message = ''; Path = '' }
    $file = if ($HistoryPath) {
        $HistoryPath
    }
    elseif ([System.IO.Path]::DirectorySeparatorChar -eq '\' -and $env:LOCALAPPDATA) {
        [System.IO.Path]::Combine($env:LOCALAPPDATA, 'Groundskeeper', 'scans.json')
    }
    elseif ($env:XDG_STATE_HOME) {
        [System.IO.Path]::Combine($env:XDG_STATE_HOME, 'Groundskeeper', 'scans.json')
    }
    else {
        [System.IO.Path]::Combine($HOME, '.local', 'state', 'Groundskeeper', 'scans.json')
    }

    try {
        Write-Log "Resolving history path '$file'" -Severity Verbose
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($file)
        Write-Log "HistoryPath resolved to '$full'" -Severity Verbose
    }
    catch {
        $outcome.Reason = 'HistoryPathFailed'
        $outcome.Message = $_.Exception.Message
        Write-Log "HistoryPath could not resolve '$file': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $outcome
    }

    if (-not (Test-KeeperTestBoundary -Path $full).Allowed) {
        $outcome.Reason = 'TestBoundary'
        $outcome.Message = "'$full' lies outside the test drive"
        Write-Log "HistoryPath refused '$full': a test run may only use history inside the test drive" -Severity Verbose
        return $outcome
    }
    $outcome.Success = $true
    $outcome.Path = $full
    return $outcome
}
