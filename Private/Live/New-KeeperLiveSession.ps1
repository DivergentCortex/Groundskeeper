
function New-KeeperLiveSession {
    <#
    .SYNOPSIS
        Opens the local listener and builds the first live page for Show-Groundskeeper.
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
        Listens on 127.0.0.1 only, on the port asked for or a random free one. Makes a random key of
        24 bytes that every request must carry in its path, scans the folder once and builds the
        live page from that scan. The returned session is one mutable table that
        Invoke-KeeperLiveRequest and Resolve-KeeperLiveRequest read and update. The key is never
        logged.
    .PARAMETER Path
        The folder to map. The default is the home folder.
    .PARAMETER MaxDepth
        The deepest level of the tree; places on the cleanup list are always shown.
    .PARAMETER Top
        The most folders, and the most large files, listed in one folder before the roll-up line.
    .PARAMETER CatalogPath
        The storage catalog that names the cleanup list places.
    .PARAMETER Port
        The port to listen on. 0 picks a random free port.
    .PARAMETER IdleMinutes
        Minutes without a plan, clean or close request before the session ends.
    .EXAMPLE
        New-KeeperLiveSession -Path $HOME -MaxDepth 3

        Returns Success and the session table.
    .OUTPUTS
        PSCustomObject with Success, Session, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Path = $HOME,

        [ValidateRange(0, 64)]
        [int]$MaxDepth = 3,

        [ValidateRange(1, 100000)]
        [int]$Top = 12,

        [ValidateNotNullOrEmpty()]
        [string]$CatalogPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'StorageCatalog.psd1'),

        [ValidateRange(0, 65535)]
        [int]$Port = 0,

        [ValidateRange(1, 1440)]
        [int]$IdleMinutes = 30
    )

    $outcome = {
        param($success, $session, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Session       = $session
            Reason        = $reason
            ExceptionType = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            Message       = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExitCode      = $code
        }
    }
    $firstPort = 20000
    $lastPort = 60000
    $attempts = if ($Port -gt 0) {
        1 
    }
    else {
        25 
    }
    $random = [System.Random]::new()
    $listener = $null
    $chosen = 0
    $listenError = $null
    Write-Log "Attempting LiveSession listener on 127.0.0.1 ($attempts attempt(s))" -Severity Verbose
    for ($attempt = 0; $attempt -lt $attempts -and $null -eq $listener; $attempt++) {
        $candidate = if ($Port -gt 0) {
            $Port 
        }
        else {
            $random.Next($firstPort, $lastPort) 
        }
        $probe = [System.Net.HttpListener]::new()
        try {
            $probe.Prefixes.Add("http://127.0.0.1:$candidate/")
            $probe.Start()
            $listener = $probe
            $chosen = $candidate
            Write-Log "LiveSession listener started on 127.0.0.1:$candidate" -Severity Verbose
        }
        catch {
            $listenError = $_
            Write-Log "LiveSession could not listen on 127.0.0.1:$candidate, $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
            $probe.Close()
        }
    }
    if ($null -eq $listener) {
        Write-Log "LiveSession found no free port on 127.0.0.1 after $attempts attempt(s)" -Severity Error
        return (& $outcome $false $null 'ListenerFailed' $listenError (Get-WindowsErrorCode -Exception $listenError))
    }

    $keyBytes = New-Object 'byte[]' 24
    $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $generator.GetBytes($keyBytes)
    }
    catch {
        Write-Log "LiveSession could not make a random key: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $listener.Close()
        return (& $outcome $false $null 'KeyFailed' $_ (Get-WindowsErrorCode -Exception $_))
    }
    finally {
        $generator.Dispose()
    }
    $key = -join ($keyBytes | ForEach-Object { $_.ToString('x2') })

    $build = @{ Path = $Path; MaxDepth = $MaxDepth; Top = $Top; CatalogPath = $CatalogPath }
    $page = Get-KeeperHtmlPage @build -Live
    if (-not $page.Success) {
        Write-Log "LiveSession could not build the page for '$Path': $($page.Reason)" -Severity Warning
        $listener.Close()
        return (& $outcome $false $null $page.Reason $null $page.ExitCode)
    }

    $now = Get-Date
    $session = @{
        Key           = $key
        Port          = $chosen
        HostName      = "127.0.0.1:$chosen"
        Origin        = "http://127.0.0.1:$chosen"
        Listener      = $listener
        Pending       = $null
        Html          = $page.Html
        Finding       = @($page.Model.Finding)
        CatalogPath   = $CatalogPath
        BuildArgument = $build
        Stale         = $false
        IdleMinutes   = $IdleMinutes
        Started       = $now
        LastAction    = $now
        LastPing      = $now
        PageLoaded    = $false
        RequestCount  = 0
        RefusedCount  = 0
        CleanedCount  = 0
        FreedBytes    = [long]0
        Ended         = $false
    }
    Write-Log "LiveSession listening on $($session.HostName) for '$Path': $(@($session.Finding).Count) cleanup place(s), idle limit $IdleMinutes minute(s)" -Severity Info
    return (& $outcome $true $session '' $null 0)
}
