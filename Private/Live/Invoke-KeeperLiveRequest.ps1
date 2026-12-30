
function Invoke-KeeperLiveRequest {
    <#
    .SYNOPSIS
        Waits for one request on the live listener, answers it and says whether the session goes on.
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
        One accept task is kept on the session between calls, so a call that times out loses nothing.
        A request is read with a 64 KB body limit, handed to Resolve-KeeperLiveRequest and answered
        with no-store, nosniff, no-referrer and frame-deny headers and no cross-origin permission. When
        no request arrives the session limits are checked: no page load within two minutes, no ping
        for 45 seconds after the page loaded, and no action within the idle minutes each end it.
    .PARAMETER Session
        The session table from New-KeeperLiveSession.
    .PARAMETER TimeoutMs
        How long to wait for a request before the limits are checked.
    .EXAMPLE
        Invoke-KeeperLiveRequest -Session $session -TimeoutMs 500

        Returns whether a request was handled and whether the session ends.
    .OUTPUTS
        PSCustomObject with Handled, End, Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$Session,

        [ValidateRange(10, 60000)]
        [int]$TimeoutMs = 500
    )

    $bodyLimit = 65536
    $firstLoadSeconds = 120
    $pingSeconds = 45
    $policy = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
    $result = {
        param($handled, $end, $reason)
        [pscustomobject]@{ Handled = $handled; End = $end; Reason = $reason }
    }

    $context = $null
    try {
        if ($null -eq $Session.Pending) {
            $Session.Pending = $Session.Listener.GetContextAsync() 
        }
        if ($Session.Pending.Wait($TimeoutMs)) {
            $context = $Session.Pending.Result
            $Session.Pending = $null
        }
    }
    catch {
        Write-Log "LiveSession listener failed on $($Session.HostName): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $Session.Pending = $null
        return (& $result $false $true 'ListenerFailed')
    }

    if ($null -eq $context) {
        $now = Get-Date
        if (-not $Session.PageLoaded -and ($now - $Session.Started).TotalSeconds -gt $firstLoadSeconds) {
            return (& $result $false $true 'NoPageLoaded') 
        }
        if ($Session.PageLoaded -and ($now - $Session.LastPing).TotalSeconds -gt $pingSeconds) {
            return (& $result $false $true 'PageClosed') 
        }
        if (($now - $Session.LastAction).TotalMinutes -gt $Session.IdleMinutes) {
            return (& $result $false $true 'IdleTimeout') 
        }
        return (& $result $false $false '')
    }

    $request = $context.Request
    $body = ''
    $tooLarge = $false
    $reply = $null
    try {
        if ($request.ContentLength64 -gt $bodyLimit) {
            $tooLarge = $true
        }
        elseif ($request.HasEntityBody) {
            $buffer = New-Object 'byte[]' ($bodyLimit + 1)
            $filled = 0
            while ($filled -le $bodyLimit) {
                $count = $request.InputStream.Read($buffer, $filled, $buffer.Length - $filled)
                if ($count -le 0) {
                    break 
                }
                $filled += $count
            }
            if ($filled -gt $bodyLimit) {
                $tooLarge = $true 
            }
            else {
                $body = [System.Text.Encoding]::UTF8.GetString($buffer, 0, $filled) 
            }
        }
        $header = @{
            'Host'           = [string]$request.Headers['Host']
            'Origin'         = [string]$request.Headers['Origin']
            'Sec-Fetch-Site' = [string]$request.Headers['Sec-Fetch-Site']
            'Content-Type'   = [string]$request.ContentType
        }
        $reply = Resolve-KeeperLiveRequest -Session $Session -Method ([string]$request.HttpMethod) -RequestPath ([string]$request.Url.AbsolutePath) -Header $header -Body $body -BodyTooLarge:$tooLarge
    }
    catch {
        Write-Log "LiveSession could not read a request on $($Session.HostName): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Error
        $reply = [pscustomobject]@{ Status = 500; ContentType = 'application/json; charset=utf-8'; Body = '{"ok":false,"reason":"ServerError"}'; Kind = 'Error'; End = $false }
    }

    $answerFailed = $false
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes([string]$reply.Body)
        $response = $context.Response
        $response.StatusCode = [int]$reply.Status
        $response.ContentType = [string]$reply.ContentType
        $response.Headers.Add('Cache-Control', 'no-store')
        $response.Headers.Add('X-Content-Type-Options', 'nosniff')
        $response.Headers.Add('Referrer-Policy', 'no-referrer')
        $response.Headers.Add('X-Frame-Options', 'DENY')
        $response.Headers.Add('Content-Security-Policy', $policy)
        $response.ContentLength64 = $bytes.Length
        $response.OutputStream.Write($bytes, 0, $bytes.Length)
        $response.OutputStream.Close()
    }
    catch {
        Write-Log "LiveSession could not answer a $($reply.Kind) request on $($Session.HostName): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        $answerFailed = $true
    }
    if ($answerFailed) {
        try {
            $context.Response.Abort()
        }
        catch {
            Write-Log "LiveSession could not abort the answer to a $($reply.Kind) request on $($Session.HostName): $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
        }
    }
    $end = [bool]$reply.End
    return (& $result $true $end $(if ($end) {
                'PageFinished' 
            }
            else {
                '' 
            }))
}
