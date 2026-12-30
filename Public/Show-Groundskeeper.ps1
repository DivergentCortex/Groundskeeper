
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
        Folder to map. Defaults to the home folder. Review the cleanup list separately.
        Selecting a folder for the map does not limit cleanup to that folder.
    .PARAMETER MaxDepth
        Tree depth from 0 to 64. Defaults to 3. Cleanup locations remain visible.
    .PARAMETER Top
        Limit folders and large files shown per folder. Defaults to 12. Accepts 1 to 100000.
    .PARAMETER CatalogPath
        Trusted catalog defining cleanup locations. Defaults to Config/StorageCatalog.psd1.
    .PARAMETER Port
        The port to listen on. 0, the default, picks a random free port.
    .PARAMETER IdleMinutes
        Minutes without a plan, clean or close request before shutdown. Defaults to 30.
        Accepts 1 to 1440. Simply reading the page does not extend the session.
    .PARAMETER NoBrowser
        Print the private address without opening a browser. Open it on this computer
        and leave PowerShell running. For a saved report, use Get-Groundskeeper -Html.
    .EXAMPLE
        Show-Groundskeeper

        Scans the home folder, opens the live page in the default browser and waits until it is closed.
    .EXAMPLE
        Show-Groundskeeper -Path ~/Projects -MaxDepth 2 -IdleMinutes 10 -NoBrowser

        Serves a live report for the selected folder, prints its address, and waits for requests
        without opening a browser. The server stops after ten idle minutes.
    .OUTPUTS
        PSCustomObject. On normal shutdown, Reason explains why the session ended.
        Check CleanedCount and FreedBytes for the cleanup result. The session also
        includes Port, Seconds, RequestCount and RefusedCount.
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
        $opener = if ($IsWindows) { @{ FilePath = $address } }
        elseif ($IsMacOS) { @{ FilePath = 'open'; ArgumentList = $address } }
        else { @{ FilePath = 'xdg-open'; ArgumentList = $address } }
        try {
            Write-Log "Opening the live page on port $($session.Port) in the browser" -Severity Verbose
            Start-Process @opener -ErrorAction Stop
            Write-Log "Opened the live page on port $($session.Port) in the browser" -Severity Verbose
        }
        catch {
            Write-Log "Opening a browser for port $($session.Port) failed, open the address by hand: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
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
        $session.Listener.Close()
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
