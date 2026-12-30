
function Resolve-KeeperLiveRequest {
    <#
    .SYNOPSIS
        Decides the answer to one request to the live page: checks it, runs the action and returns the response.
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
        The request is refused unless the Host header is the loopback address and port of the session,
        an Origin header, when present, is the session origin (and is required on POST), a Sec-Fetch-Site
        header, when present, says same-origin or none, and the first path segment equals the session key,
        compared without stopping at the first difference. Only GET of the page and POST of ping, plan,
        clean and close exist. A POST must be application/json and at most 64 KB. The page sends item ids,
        never paths: each id is looked up in the cleanup list the server holds, only Safe to clean places
        are accepted, and each place is checked again before it is emptied. The key is never logged.
    .PARAMETER Session
        The session table from New-KeeperLiveSession.
    .PARAMETER Method
        The HTTP method of the request.
    .PARAMETER RequestPath
        The absolute path of the request, without the query.
    .PARAMETER Header
        The request headers that matter, by name: Host, Origin, Sec-Fetch-Site, Content-Type.
    .PARAMETER Body
        The request body text.
    .PARAMETER BodyTooLarge
        Set when the body was longer than the limit and was not read.
    .EXAMPLE
        Resolve-KeeperLiveRequest -Session $session -Method GET -RequestPath "/$($session.Key)/" -Header @{ Host = $session.HostName }

        Returns the page.
    .OUTPUTS
        PSCustomObject with Status, ContentType, Body, Kind, End.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$Session,

        [Parameter(Mandatory = $true)]
        [string]$Method,

        [Parameter(Mandatory = $true)]
        [string]$RequestPath,

        [hashtable]$Header = @{},

        [string]$Body = '',

        [switch]$BodyTooLarge
    )

    $maxIds = 100
    $jsonType = 'application/json; charset=utf-8'
    $answer = {
        param($status, $payload, $kind, $end)
        [pscustomobject]@{
            Status      = $status
            ContentType = $jsonType
            Body        = (ConvertTo-Json -InputObject $payload -Depth 6 -Compress)
            Kind        = $kind
            End         = $end
        }
    }
    $refuse = {
        param($status, $reason)
        $Session.RefusedCount++
        $hostText = ([string]$Header['Host'] -replace '[^\x20-\x7E]', '?')
        $originText = ([string]$Header['Origin'] -replace '[^\x20-\x7E]', '?')
        if ($hostText.Length -gt 80) {
            $hostText = $hostText.Substring(0, 80) 
        }
        if ($originText.Length -gt 80) {
            $originText = $originText.Substring(0, 80) 
        }
        Write-Log "LiveRequest refused $Method with $status ($reason): host '$hostText', origin '$originText'" -Severity Warning
        & $answer $status ([ordered]@{ ok = $false; reason = $reason }) 'Refused' $false
    }
    $sameText = {
        param($given, $expected)
        $expectedBytes = [System.Text.Encoding]::UTF8.GetBytes([string]$expected)
        $givenBytes = [System.Text.Encoding]::UTF8.GetBytes([string]$given)
        $difference = $expectedBytes.Length -bxor $givenBytes.Length
        for ($i = 0; $i -lt $expectedBytes.Length; $i++) {
            $other = if ($i -lt $givenBytes.Length) {
                $givenBytes[$i] 
            }
            else {
                0 
            }
            $difference = $difference -bor ($expectedBytes[$i] -bxor $other)
        }
        $difference -eq 0
    }

    $Session.RequestCount++
    if ([string]$Header['Host'] -cne $Session.HostName) {
        return (& $refuse 403 'ForeignHost') 
    }
    $isPost = $Method -ceq 'POST'
    $origin = [string]$Header['Origin']
    if ($origin -and $origin -cne $Session.Origin) {
        return (& $refuse 403 'ForeignOrigin') 
    }
    if ($isPost -and -not $origin) {
        return (& $refuse 403 'OriginMissing') 
    }
    $site = [string]$Header['Sec-Fetch-Site']
    if ($site -and $site -notin 'same-origin', 'none') {
        return (& $refuse 403 'ForeignSite') 
    }

    $segment = @($RequestPath -split '/' | Where-Object { $_ })
    if ($segment.Count -eq 0 -or $segment.Count -gt 2 -or -not (& $sameText $segment[0] $Session.Key)) {
        return (& $refuse 404 'NotFound') 
    }
    $action = if ($segment.Count -eq 2) {
        $segment[1] 
    }
    else {
        '' 
    }
    if ($action -and $action -cnotin 'ping', 'plan', 'clean', 'close') {
        return (& $refuse 404 'NotFound') 
    }

    if (-not $action) {
        if ($Method -cne 'GET') {
            return (& $refuse 405 'MethodNotAllowed') 
        }
        if ($Session.Stale) {
            $build = $Session.BuildArgument
            $page = Get-KeeperHtmlPage @build -Live
            if (-not $page.Success) {
                Write-Log "LiveRequest could not rebuild the page: $($page.Reason)" -Severity Error
                return (& $answer 500 ([ordered]@{ ok = $false; reason = 'PageBuildFailed' }) 'Page' $false)
            }
            $Session.Html = $page.Html
            $Session.Finding = @($page.Model.Finding)
            $Session.Stale = $false
        }
        $now = Get-Date
        $Session.PageLoaded = $true
        $Session.LastPing = $now
        $Session.LastAction = $now
        Write-Log "LiveRequest served the page ($($Session.Html.Length) character(s))" -Severity Verbose
        return [pscustomobject]@{ Status = 200; ContentType = 'text/html; charset=utf-8'; Body = $Session.Html; Kind = 'Page'; End = $false }
    }

    if (-not $isPost) {
        return (& $refuse 405 'MethodNotAllowed') 
    }
    if (([string]$Header['Content-Type']) -notmatch '^application/json\s*(;|$)') {
        return (& $refuse 415 'NotJson') 
    }
    if ($BodyTooLarge) {
        return (& $refuse 413 'BodyTooLarge') 
    }

    if ($action -ceq 'ping') {
        $Session.LastPing = Get-Date
        Write-Log 'LiveRequest ping' -Severity Verbose
        return (& $answer 200 ([ordered]@{ ok = $true }) 'Ping' $false)
    }
    if ($action -ceq 'close') {
        $Session.LastAction = Get-Date
        Write-Log 'LiveRequest close asked by the page' -Severity Info
        return (& $answer 200 ([ordered]@{ ok = $true }) 'Close' $true)
    }

    $parsed = $null
    try {
        $parsed = ConvertFrom-Json -InputObject $Body -ErrorAction Stop
    }
    catch {
        Write-Log "LiveRequest refused a body of $($Body.Length) character(s) that is not JSON: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber)" -Severity Warning
        return (& $refuse 400 'BadJson')
    }
    $idList = @($parsed.ids)
    $badId = @($idList | Where-Object { $_ -isnot [string] -or $_ -cnotmatch '^[A-Za-z0-9._-]{1,80}$' })
    if ($idList.Count -eq 0 -or $idList.Count -gt $maxIds -or $badId.Count -gt 0) {
        return (& $refuse 400 'BadIds') 
    }
    $idList = @($idList | Select-Object -Unique)

    $items = [System.Collections.Generic.List[object]]::new()
    $refused = [System.Collections.Generic.List[object]]::new()
    foreach ($id in $idList) {
        $row = @($Session.Finding | Where-Object { $_.Id -ceq $id }) | Select-Object -First 1
        if ($null -eq $row) {
            $refused.Add([ordered]@{ id = $id; reason = 'UnknownId' }); continue 
        }
        if ($row.Group -ne 'Safe to clean') {
            $refused.Add([ordered]@{ id = $id; reason = 'NotSafeToClean' }); continue 
        }
        $size = [long]$row.SizeBytes
        if ($action -ceq 'plan') {
            $found = Get-KeeperStorageFinding -CatalogPath $Session.CatalogPath -ItemId $id
            $current = @($found.Finding | Where-Object { $_.Id -ceq $id }) | Select-Object -First 1
            if ($null -eq $current) {
                $refused.Add([ordered]@{ id = $id; reason = 'AlreadyEmpty' }); continue 
            }
            if ($current.InUse) {
                $refused.Add([ordered]@{ id = $id; reason = 'InUse' }); continue 
            }
            if (-not $current.CanClean) {
                $refused.Add([ordered]@{ id = $id; reason = 'NotReady' }); continue 
            }
            $size = [long]$current.SizeBytes
        }
        $items.Add([ordered]@{ id = $id; name = [string]$row.Name; sizeBytes = $size; sizeText = (Format-KeeperSize -DataValue $size) })
    }
    $Session.LastAction = Get-Date
    $totalBytes = [long]0
    foreach ($item in $items) {
        $totalBytes += [long]$item.sizeBytes 
    }

    if ($action -ceq 'plan') {
        Write-Log "LiveRequest plan: $($items.Count) place(s) cleanable, $($refused.Count) refused, $totalBytes byte(s)" -Severity Info
        return (& $answer 200 ([ordered]@{ ok = $true; items = $items.ToArray(); refused = $refused.ToArray(); totalBytes = $totalBytes; totalText = (Format-KeeperSize -DataValue $totalBytes) }) 'Plan' $false)
    }

    $results = [System.Collections.Generic.List[object]]::new()
    $freed = [long]0
    foreach ($item in $items) {
        $removed = Remove-KeeperStorageItem -Finding ([pscustomobject]@{ Id = $item.id; Name = $item.name }) -CatalogPath $Session.CatalogPath
        $freed += [long]$removed.FreedBytes
        if ($removed.Success -and -not $removed.Skipped) {
            $Session.CleanedCount++ 
        }
        $results.Add([ordered]@{
                id           = $item.id
                name         = $item.name
                success      = [bool]$removed.Success
                skipped      = [bool]$removed.Skipped
                reason       = [string]$removed.Reason
                removedCount = [int]$removed.RemovedCount
                failedCount  = [int]$removed.FailedCount
                freedBytes   = [long]$removed.FreedBytes
                freedText    = (Format-KeeperSize -DataValue ([long]$removed.FreedBytes))
            })
    }
    foreach ($skipped in $refused) {
        $results.Add([ordered]@{ id = $skipped.id; name = $skipped.id; success = $false; skipped = $true; reason = $skipped.reason; removedCount = 0; failedCount = 0; freedBytes = 0; freedText = (Format-KeeperSize -DataValue 0) })
    }
    $Session.FreedBytes += $freed
    if ($freed -gt 0) {
        $Session.Stale = $true 
    }
    Write-Log "LiveRequest clean: $($items.Count) place(s) asked, $($refused.Count) refused, freed $freed byte(s)" -Severity Success
    return (& $answer 200 ([ordered]@{ ok = $true; results = $results.ToArray(); freedBytes = $freed; freedText = (Format-KeeperSize -DataValue $freed) }) 'Clean' $false)
}
