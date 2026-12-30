
function Format-KeeperAge {
    <#
    .SYNOPSIS
        Formats how long ago a timestamp was as a short human-readable string.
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
        Adapted from Dowser: Private/Format-DowserAge.ps1.
    .DESCRIPTION
        Renders the elapsed time between -Timestamp and -Now as minutes under an hour
        ("42m ago"), hours under a day ("5h ago"), or whole days otherwise ("12d ago").
        A $null timestamp returns an empty string so a folder with no files renders a
        blank cell instead of an error. A timestamp in the future (clock skew, copied
        files) renders "in future" rather than a negative age.
    .PARAMETER Timestamp
        The point in time to describe. $null returns an empty string.
    .PARAMETER Now
        The reference time. Defaults to the current time; exposed so callers and tests
        can compute every row against one fixed instant.
    .EXAMPLE
        Format-KeeperAge -Timestamp (Get-Date).AddHours(-5)

        Returns "5h ago".
    .INPUTS
        None.
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    param (
        [AllowNull()]
        [Nullable[datetime]]$Timestamp,

        [datetime]$Now = (Get-Date)
    )

    if ($null -eq $Timestamp) {
        return ''
    }
    # powershell unwraps a bound [Nullable[datetime]] into a plain DateTime, so .Value would be $null here
    $elapsed = $Now - [datetime]$Timestamp
    if ($elapsed.TotalSeconds -lt 0) {
        return 'in future'
    }
    if ($elapsed.TotalHours -lt 1) {
        return ('{0}m ago' -f [int][Math]::Floor($elapsed.TotalMinutes))
    }
    if ($elapsed.TotalDays -lt 1) {
        return ('{0}h ago' -f [int][Math]::Floor($elapsed.TotalHours))
    }
    return ('{0}d ago' -f [int][Math]::Floor($elapsed.TotalDays))
}
