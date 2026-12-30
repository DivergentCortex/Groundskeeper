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
    #>
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Target)

    $removed = $false
    $clock = [System.Diagnostics.Stopwatch]::StartNew()
    $message = "Safely eject $($Target.Path) now. Wait for Groundskeeper to ask for reconnection. Do not close PowerShell."
    Write-Information $message -InformationAction Continue
    try {
        while ($clock.Elapsed.TotalMinutes -lt 10) {
            Write-Progress -Id 7 -Activity 'USB capacity verification' -Status $message -SecondsRemaining ([int](600 - $clock.Elapsed.TotalSeconds))
            Start-Sleep -Seconds 2
            $current = Get-KeeperCapacityTarget -Path $Target.Path
            if ($null -eq $current) {
                if (-not $removed) {
                    $removed = $true
                    $message = "Reconnect the same USB drive at $($Target.Path) for verification."
                    Write-Information $message -InformationAction Continue
                }
            }
            elseif ($current.Identity -cne $Target.Identity) {
                throw 'A different volume appeared' 
            }
            elseif ($removed) {
                return 
            }
        }
        throw 'USB reconnect timed out'
    }
    finally {
        Write-Progress -Id 7 -Activity 'USB capacity verification' -Completed 
    }
}
            elseif ($removed) { return }
        }
        throw 'USB reconnect timed out'
    }
    finally { Write-Progress -Id 7 -Activity 'USB capacity verification' -Completed }
}
