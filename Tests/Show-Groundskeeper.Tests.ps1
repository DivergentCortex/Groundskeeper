#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the live page served by Show-Groundskeeper.

.DESCRIPTION
    Every folder and catalog lives under TestDrive. The server runs in the test's own thread: a
    client request is started, one Invoke-KeeperLiveRequest call answers it, and the client reads the
    answer. Proves the listener is loopback only with a random key, that the page and its headers
    are right, that every refusal (key, Host, Origin, Sec-Fetch-Site, method, content type, size,
    body shape, id shape) is refused and counted, that the page sends ids and never learns paths,
    that only Safe to clean places are cleaned and nothing else is touched, that the page is rebuilt
    after a clean, and that close, first-load, ping and idle limits end the session.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Show-Groundskeeper.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module DivergentCortex.Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
    Add-Type -AssemblyName System.Net.Http

    $script:Base = Join-Path $TestDrive 'live-fixture'
    $script:P1 = Join-Path $script:Base 'p1'
    $script:P2 = Join-Path $script:Base 'p2'
    $script:Catalog = Join-Path $TestDrive 'live-catalog.psd1'
    $text = @"
@{ Items = @(
    @{ Id = 'Cache'; Name = 'Test cache'; Group = 'Safe'; Platform = 'Any'; Mode = 'Contents'; Path = @('$($script:P2)'); What = 'what cache'; IfGone = 'gone cache' }
    @{ Id = 'Models'; Name = 'Test models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Path = @('$($script:P1)'); What = 'what models'; IfGone = 'gone models' }
) }
"@
    Set-Content -LiteralPath $script:Catalog -Value $text
    Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{ Success = $true; Paths = @(); ProcessCount = 1; Unreadable = 0; Reduced = $false } }

    $script:InModule = { param($block, $arguments) & (Get-Module DivergentCortex.Groundskeeper) $block @arguments }

    $script:Send = {
        param($session, $method, $path, $json, $origin, $contentType)
        $client = [System.Net.Http.HttpClient]::new()
        try {
            $message = [System.Net.Http.HttpRequestMessage]::new([System.Net.Http.HttpMethod]::new($method), "http://127.0.0.1:$($session.Port)$path")
            if ($origin) { $null = $message.Headers.TryAddWithoutValidation('Origin', $origin) }
            if ($null -ne $json) { $message.Content = [System.Net.Http.StringContent]::new($json, [System.Text.Encoding]::UTF8, $contentType) }
            $task = $client.SendAsync($message)
            $step = & $script:InModule { param($s) Invoke-KeeperLiveRequest -Session $s -TimeoutMs 8000 } @(, $session)
            $response = $task.Result
            [pscustomobject]@{
                Status = [int]$response.StatusCode
                Body   = $response.Content.ReadAsStringAsync().Result
                Header = $response.Headers.ToString() + $response.Content.Headers.ToString()
                Step   = $step
            }
        }
        finally { $client.Dispose() }
    }

    $script:Resolve = {
        param($session, $method, $path, $header, $body)
        & $script:InModule { param($s, $m, $p, $h, $b) Resolve-KeeperLiveRequest -Session $s -Method $m -RequestPath $p -Header $h -Body $b } @($session, $method, $path, $header, $body)
    }
}

Describe 'Show-Groundskeeper live page' {
    BeforeEach {
        foreach ($pair in @(@($script:P1, 4), @($script:P2, 3))) {
            $null = New-Item -ItemType Directory -Path $pair[0] -Force
            [System.IO.File]::WriteAllBytes((Join-Path $pair[0] 'data.bin'), [byte[]]::new($pair[1] * 1048576))
        }
        $script:ExpectedCache = $null
        if ($IsLinux) {
            $duText = @(& du -x -B1 -s $script:P2 2>$null)
            $script:ExpectedCache = [long](([string]($duText | Select-Object -Last 1)) -split '\s+')[0]
        }
        $made = & $script:InModule { param($b, $c) New-KeeperLiveSession -Path $b -MaxDepth 1 -CatalogPath $c } @($script:Base, $script:Catalog)
        $script:Made = $made
        $script:Session = $made.Session
        $script:Key = $made.Session.Key
        $script:Json = 'application/json'
        $script:Own = "http://127.0.0.1:$($made.Session.Port)"
    }

    AfterEach {
        if ($script:Session -and $script:Session.Listener) {
            $script:Session.Listener.Stop()
            $script:Session.Listener.Close()
        }
    }

    It 'is exported with its parameters' {
        $command = Get-Command Show-Groundskeeper
        foreach ($name in 'Path', 'MaxDepth', 'Top', 'CatalogPath', 'Port', 'IdleMinutes', 'NoBrowser') { $command.Parameters.ContainsKey($name) | Should -BeTrue }
    }

    It 'listens on loopback only with a random 48 character key' {
        $script:Made.Success | Should -BeTrue
        $script:Session.HostName | Should -Be "127.0.0.1:$($script:Session.Port)"
        $script:Session.Port | Should -BeGreaterThan 1023
        $script:Key | Should -Match '^[0-9a-f]{48}$'
        $script:Session.Listener.IsListening | Should -BeTrue
        @($script:Session.Listener.Prefixes) | Should -Be @("http://127.0.0.1:$($script:Session.Port)/")
    }

    It 'serves the live page with the safe headers and no cross-origin permission' {
        $reply = & $script:Send $script:Session 'GET' "/$($script:Key)/" $null $null $null
        $reply.Status | Should -Be 200
        $reply.Body | Should -Match '<meta name="keeper-live"'
        $reply.Body | Should -Match "connect-src 'self'"
        $reply.Body | Should -Match 'id="clean"'
        $reply.Header | Should -Match '(?i)no-store'
        $reply.Header | Should -Match '(?i)nosniff'
        $reply.Header | Should -Match '(?i)no-referrer'
        $reply.Header | Should -Match '(?i)DENY'
        $reply.Header | Should -Not -Match '(?i)Access-Control'
        $script:Session.PageLoaded | Should -BeTrue
    }

    It 'leaves the static report without the live marker' {
        $page = & $script:InModule { param($b, $c) Get-KeeperHtmlPage -Path $b -MaxDepth 1 -CatalogPath $c } @($script:Base, $script:Catalog)
        $page.Success | Should -BeTrue
        $page.Html | Should -Not -Match '<meta name="keeper-live"'
        $page.Html | Should -Not -Match 'connect-src'
        $page.Html | Should -Not -Match 'id="clean"'
    }

    It 'answers a wrong key with 404 and counts the refusal' {
        $reply = & $script:Send $script:Session 'GET' ('/' + ('0' * 48) + '/') $null $null $null
        $reply.Status | Should -Be 404
        $script:Session.RefusedCount | Should -Be 1
    }

    It 'refuses a body that is not JSON with 415 and one over 64 KB with 413' {
        $plain = & $script:Send $script:Session 'POST' "/$($script:Key)/plan" '{"ids":["Cache"]}' $script:Own 'text/plain'
        $plain.Status | Should -Be 415
        $big = & $script:Send $script:Session 'POST' "/$($script:Key)/plan" ('{"ids":["' + ('a' * 70000) + '"]}') $script:Own $script:Json
        $big.Status | Should -Be 413
    }

    It 'refuses <Name> and runs nothing' -ForEach @(
        @{ Name = 'a foreign Host'; Method = 'GET'; Suffix = '/'; Header = @{ Host = 'evil.example:80' }; Status = 403 }
        @{ Name = 'a foreign Origin on POST'; Method = 'POST'; Suffix = '/plan'; Header = @{ Origin = 'http://evil.example'; 'Content-Type' = 'application/json' }; Status = 403 }
        @{ Name = 'a POST with no Origin'; Method = 'POST'; Suffix = '/clean'; Header = @{ 'Content-Type' = 'application/json' }; Status = 403 }
        @{ Name = 'a cross-site fetch'; Method = 'GET'; Suffix = '/'; Header = @{ 'Sec-Fetch-Site' = 'cross-site' }; Status = 403 }
        @{ Name = 'GET on an action'; Method = 'GET'; Suffix = '/clean'; Header = @{}; Status = 405 }
        @{ Name = 'POST on the page'; Method = 'POST'; Suffix = '/'; Header = @{ Origin = 'own'; 'Content-Type' = 'application/json' }; Status = 405 }
        @{ Name = 'an unknown action'; Method = 'POST'; Suffix = '/format'; Header = @{ Origin = 'own'; 'Content-Type' = 'application/json' }; Status = 404 }
        @{ Name = 'a body that is not JSON'; Method = 'POST'; Suffix = '/plan'; Header = @{ Origin = 'own'; 'Content-Type' = 'application/json' }; Status = 400; Body = 'not json' }
        @{ Name = 'an id that looks like a path'; Method = 'POST'; Suffix = '/clean'; Header = @{ Origin = 'own'; 'Content-Type' = 'application/json' }; Status = 400; Body = '{"ids":["../etc"]}' }
        @{ Name = 'a body with no ids'; Method = 'POST'; Suffix = '/clean'; Header = @{ Origin = 'own'; 'Content-Type' = 'application/json' }; Status = 400; Body = '{}' }
    ) {
        $sent = @{ Host = $script:Session.HostName }
        foreach ($name in @($Header.Keys)) { $sent[$name] = if ($Header[$name] -eq 'own') { $script:Own } else { $Header[$name] } }
        $payload = if ($Body) { $Body } else { '{"ids":["Cache"]}' }
        $reply = & $script:Resolve $script:Session $Method "/$($script:Key)$Suffix" $sent $payload
        $reply.Status | Should -Be $Status
        $reply.Kind | Should -Be 'Refused'
        $script:Session.RefusedCount | Should -Be 1
        $script:Session.CleanedCount | Should -Be 0
        (Get-ChildItem -LiteralPath $script:P2 -File).Count | Should -Be 1
    }

    It 'plans by id, accepts only Safe to clean and never sends a path' {
        $reply = & $script:Send $script:Session 'POST' "/$($script:Key)/plan" '{"ids":["Cache","Models","Nope"]}' $script:Own $script:Json
        $reply.Status | Should -Be 200
        $plan = $reply.Body | ConvertFrom-Json
        @($plan.items).Count | Should -Be 1
        $plan.items[0].id | Should -Be 'Cache'
        $plan.items[0].name | Should -Be 'Test cache'
        if ($null -ne $script:ExpectedCache) { $plan.totalBytes | Should -Be $script:ExpectedCache } else { $plan.totalBytes | Should -BeGreaterOrEqual 3145728 }
        (@($plan.refused) | Where-Object id -eq 'Models').reason | Should -Be 'NotSafeToClean'
        (@($plan.refused) | Where-Object id -eq 'Nope').reason | Should -Be 'UnknownId'
        $reply.Body | Should -Not -Match ([regex]::Escape($script:Base))
        (Get-ChildItem -LiteralPath $script:P2 -File).Count | Should -Be 1
    }

    It 'cleans only the Safe to clean place asked for, keeps the folder and rebuilds the page after' {
        $reply = & $script:Send $script:Session 'POST' "/$($script:Key)/clean" '{"ids":["Cache","Models"]}' $script:Own $script:Json
        $reply.Status | Should -Be 200
        $done = $reply.Body | ConvertFrom-Json
        if ($null -ne $script:ExpectedCache) { $done.freedBytes | Should -Be $script:ExpectedCache } else { $done.freedBytes | Should -BeGreaterOrEqual 3145728 }
        (@($done.results) | Where-Object id -eq 'Cache').success | Should -BeTrue
        (@($done.results) | Where-Object id -eq 'Models').reason | Should -Be 'NotSafeToClean'
        Test-Path -LiteralPath $script:P2 -PathType Container | Should -BeTrue
        (Get-ChildItem -LiteralPath $script:P2 -Force).Count | Should -Be 0
        (Get-ChildItem -LiteralPath $script:P1 -File).Count | Should -Be 1
        $script:Session.CleanedCount | Should -Be 1
        $script:Session.Stale | Should -BeTrue
        $page = & $script:Send $script:Session 'GET' "/$($script:Key)/" $null $null $null
        $page.Status | Should -Be 200
        $script:Session.Stale | Should -BeFalse
        $page.Body | Should -Not -Match 'what cache'
    }

    It 'ends on close, and a ping only refreshes the clock' {
        $ping = & $script:Send $script:Session 'POST' "/$($script:Key)/ping" '{}' $script:Own $script:Json
        $ping.Status | Should -Be 200
        $ping.Step.End | Should -BeFalse
        $close = & $script:Send $script:Session 'POST' "/$($script:Key)/close" '{}' $script:Own $script:Json
        $close.Status | Should -Be 200
        $close.Step.End | Should -BeTrue
        $close.Step.Reason | Should -Be 'PageFinished'
    }

    It 'ends when no page loads, when pings stop and when the session sits idle' {
        $script:Session.Started = (Get-Date).AddSeconds(-130)
        $first = & $script:InModule { param($s) Invoke-KeeperLiveRequest -Session $s -TimeoutMs 10 } @(, $script:Session)
        $first.End | Should -BeTrue
        $first.Reason | Should -Be 'NoPageLoaded'

        $script:Session.Started = Get-Date
        $script:Session.PageLoaded = $true
        $script:Session.LastPing = (Get-Date).AddSeconds(-50)
        $second = & $script:InModule { param($s) Invoke-KeeperLiveRequest -Session $s -TimeoutMs 10 } @(, $script:Session)
        $second.Reason | Should -Be 'PageClosed'

        $script:Session.LastPing = Get-Date
        $script:Session.LastAction = (Get-Date).AddMinutes(-31)
        $third = & $script:InModule { param($s) Invoke-KeeperLiveRequest -Session $s -TimeoutMs 10 } @(, $script:Session)
        $third.Reason | Should -Be 'IdleTimeout'
    }
}
