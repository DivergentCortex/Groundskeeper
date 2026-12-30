function Wait-KeeperCapacityReconnect {
    <#
    .SYNOPSIS
        Requires the selected USB mount to disappear and return before capacity readback.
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
        Waits up to ten minutes for removal and return. Discovery errors cannot count as ejection.
    .PARAMETER Target
        Original mount path and volume identity.
    .OUTPUTS
        Success and Reason describing the reconnect outcome.
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Target)

    $result = [pscustomobject]@{ Success = $false; Reason = 'ReconnectTimeout' }
    $removed = $false
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $message = "Safely eject $($Target.Path) now. Wait for Groundskeeper to ask for reconnection. Do not close PowerShell."
    Write-Log $message -Severity Info -WriteBackToHost $true
    try {
        while ($clock.Elapsed.TotalMinutes -lt 10) {
            Write-Progress -Id 7 -Activity 'USB capacity verification' -Status $message -SecondsRemaining ([int](600 - $clock.Elapsed.TotalSeconds))
            Start-Sleep -Seconds 2
            $current = Get-KeeperCapacityTarget -Path $Target.Path
            if (-not $current.Success -and $current.Reason -ne 'MountAbsent') {
                $result.Reason = 'MountQueryFailed'
                Write-Log "Cannot verify mount '$($Target.Path)' during reconnect ($($current.Reason))" -Severity Warning
                return $result
            }
            if ($current.Reason -eq 'MountAbsent') {
                if (-not $removed) {
                    $removed = $true
                    $message = "Reconnect the same USB drive at $($Target.Path) for verification."
                    Write-Log $message -Severity Info -WriteBackToHost $true
                }
            }
            elseif ($current.Identity -cne $Target.Identity) {
                $result.Reason = 'VolumeChanged'
                Write-Log "Different volume appeared at '$($Target.Path)'" -Severity Warning
                return $result
            }
            elseif ($removed) {
                $result.Success = $true
                $result.Reason = $null
                Write-Log "Verified original volume at '$($Target.Path)' after reconnect" -Severity Success
                return $result
            }
        }
        Write-Log "Timed out waiting for USB reconnect at '$($Target.Path)'" -Severity Warning
        return $result
    }
    finally {
        Write-Progress -Id 7 -Activity 'USB capacity verification' -Completed
    }
}
