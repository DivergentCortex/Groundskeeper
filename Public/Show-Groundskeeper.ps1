
function Show-Groundskeeper {
    <#
    .SYNOPSIS
        Opens the storage report as a live page on this machine and cleans the places you confirm.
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
        Scans the folder once, then serves the HTML report from a small web server that listens on
        127.0.0.1 only. The address carries a random key made for this run and every request is
        checked against it; requests with another Host or Origin are refused. The page can clean
        only the Safe to clean places that are ready: it sends place ids, never paths, shows the
        list and total the server sends back, and asks once. Each place is checked again just
        before it is emptied (it still exists, is not a link and is not in use) and every removal
        is logged. Investigate places are never touched. The server stops when you press Finish on
        the page, close the tab, press Ctrl+C, or leave it idle. No admin rights are needed and
        nothing is installed.
    .PARAMETER Path
        The folder to map. The default is the home folder.
    .PARAMETER MaxDepth
        The deepest level of the tree; places on the cleanup list are always shown.
    .PARAMETER Top
        The most folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER CatalogPath
        The storage catalog that names the cleanup list places.
    .PARAMETER Port
        The port to listen on. 0, the default, picks a random free port.
    .PARAMETER IdleMinutes
        Minutes without a plan, clean or close request before the server stops.
    .PARAMETER NoBrowser
        Prints the address and does not open a browser.
    .EXAMPLE
        Show-Groundskeeper

        Scans the home folder, opens the live page in the default browser and waits until it is closed.
    .EXAMPLE
        Show-Groundskeeper -Path ~/Projects -MaxDepth 2 -IdleMinutes 10 -NoBrowser

        Serves a live report for the selected folder, prints its address, and waits for requests
        without opening a browser. The server stops after ten idle minutes.
    .OUTPUTS
        PSCustomObject (Groundskeeper.LiveSession) with Port, Reason, Seconds, RequestCount, RefusedCount, CleanedCount, FreedBytes.
    .NOTES
        The live address contains a per-run key. Anyone who has it can use the page while the
        session is active, so do not share it. The listener binds to loopback only.
    .INPUTS
        None. This command does not accept pipeline input.
    .LINK
        Get-Groundskeeper
    .LINK
        Invoke-Groundskeeper
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path = $HOME,

        [Alias('Max')]
        [ValidateRange(0, 64)]
        [int]$MaxDepth = 3,

        [ValidateRange(1, 100000)]
        [int]$Top = 12,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [ValidateRange(0, 65535)]
        [int]$Port = 0,

        [ValidateRange(1, 1440)]
        [int]$IdleMinutes = 30,

        [switch]$NoBrowser
    )

    $pollMs = 500
    Write-Log "Starting Show-Groundskeeper for '$Path' (depth $MaxDepth, port $Port, idle limit $IdleMinutes minute(s))" -Severity Info
    $created = New-KeeperLiveSession -Path $Path -MaxDepth $MaxDepth -Top $Top -CatalogPath $CatalogPath -Port $Port -IdleMinutes $IdleMinutes
    if (-not $created.Success) {
        Write-Log "Show-Groundskeeper could not start: $($created.Reason)" -Severity Warning
        return
    }
    $session = $created.Session
    $address = "http://$($session.HostName)/$($session.Key)/"
    Write-Host "Groundskeeper live page: $address"
    Write-Host 'Press Ctrl+C to stop. Anyone who has this address can use the page, so keep it to yourself.'

    if (-not $NoBrowser) {
        try {
            Write-Log "Attempting browser open for the live page on port $($session.Port)" -Severity Verbose
            if ($IsWindows) {
                Start-Process -FilePath $address -ErrorAction Stop 
            }
            elseif ($IsMacOS) {
                Start-Process -FilePath 'open' -ArgumentList $address -ErrorAction Stop 
            }
            else {
                Start-Process -FilePath 'xdg-open' -ArgumentList $address -ErrorAction Stop 
            }
        }
        catch {
            Write-Log "Show-Groundskeeper could not open a browser: $($_.Exception.GetType().Name): $($_.Exception.Message). Open the address by hand." -Severity Warning
        }
    }

    $reason = 'Interrupted'
    try {
        while ($true) {
            $step = Invoke-KeeperLiveRequest -Session $session -TimeoutMs $pollMs
            if ($step.End) {
                $reason = $step.Reason; break 
            }
        }
    }
    finally {
        $session.Ended = $true
        try {
            $session.Listener.Stop()
            $session.Listener.Close()
        }
        catch {
            Write-Log "Show-Groundskeeper could not close the listener on port $($session.Port): $($_.Exception.GetType().Name): $($_.Exception.Message)" -Severity Warning
        }
        $seconds = [Math]::Round(((Get-Date) - $session.Started).TotalSeconds, 1)
        Write-Log "Show-Groundskeeper stopped on port $($session.Port): $reason after $seconds s, $($session.RequestCount) request(s), $($session.RefusedCount) refused, $($session.CleanedCount) place(s) cleaned, $($session.FreedBytes) byte(s) freed" -Severity Success
    }
    [pscustomobject]@{
        PSTypeName   = 'Groundskeeper.LiveSession'
        Port         = $session.Port
        Reason       = $reason
        Seconds      = $seconds
        RequestCount = $session.RequestCount
        RefusedCount = $session.RefusedCount
        CleanedCount = $session.CleanedCount
        FreedBytes   = $session.FreedBytes
    }
}
