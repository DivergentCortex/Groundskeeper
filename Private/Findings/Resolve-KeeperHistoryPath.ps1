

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
    try {
        if ($PSBoundParameters.ContainsKey('HistoryPath')) {
            $file = $HistoryPath 
        }
        elseif ([System.IO.Path]::DirectorySeparatorChar -eq '\' -and $env:LOCALAPPDATA) {
            $file = Join-Path (Join-Path $env:LOCALAPPDATA 'Groundskeeper') 'scans.json'
        }
        else {
            $state = if ($env:XDG_STATE_HOME) {
                $env:XDG_STATE_HOME 
            }
            else {
                Join-Path (Join-Path $HOME '.local') 'state' 
            }
            $file = Join-Path (Join-Path $state 'Groundskeeper') 'scans.json'
        }
        $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($file)
        $boundary = Test-KeeperTestBoundary -Path $full
        if ($boundary.Allowed) {
            $outcome.Success = $true
            $outcome.Path = $full
            Write-Log "HistoryPath resolved to '$full'" -Severity Verbose
        }
        else {
            $outcome.Reason = 'TestBoundary'
            $outcome.Message = "'$full' lies outside the test drive"
            Write-Log "HistoryPath refused '$full': a test run may only use history inside the test drive" -Severity Verbose
        }
    }
    catch {
        $outcome.Reason = 'HistoryPathFailed'
        $outcome.Message = $_.Exception.Message
        Write-Log "HistoryPath could not resolve the history file: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    return $outcome
}
