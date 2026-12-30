#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for the pooled /proc scan result in Get-KeeperActiveProcessPath.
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
    Invoke-RunspacePool is mocked inside the Groundskeeper module so each test decides what the
    pool returned and what it left in the SyncHash the scan passed in. The scan must fail closed
    with ProcessScanIncomplete unless every chunk is Complete, no worker error was recorded, and
    one reference came back per process folder.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Get-KeeperActiveProcessPath.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    Remove-Module Groundskeeper -Force -ErrorAction SilentlyContinue
    Import-Module (Join-Path $script:ModuleRoot 'Groundskeeper.psd1') -Force -ErrorAction Stop

    $script:Scan = {
        InModuleScope 'Groundskeeper' {
            Get-KeeperActiveProcessPath -RootPrefix '/nonexistent/keeper-root' -SeatName @('claude')
        }
    }
}

Describe 'pooled process scan completeness' -Skip:(-not ($IsWindows -eq $false -and $IsMacOS -ne $true)) {
    It 'succeeds when every chunk is Complete and one reference returns per process folder' {
        Mock Invoke-RunspacePool -ModuleName Groundskeeper {
            param($InputObject, $SyncHash)
            $SyncHash['InvokeRunspacePool_Errors'] = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
            $status = [System.Collections.Concurrent.ConcurrentDictionary[int, string]]::new()
            $null = $status.TryAdd(1, 'Complete')
            $SyncHash['InvokeRunspacePool_WorkerStatus'] = $status
            foreach ($item in $InputObject) {
                [pscustomobject]@{ ProcessId = [System.IO.Path]::GetFileName($item); ProgramName = 'x'; AgentId = $null; Paths = @(); Unreadable = 0; SeatName = $null; SeatStartKnown = $false; SeatStartUtc = $null; SeatStartReason = $null }
            }
        }
        $result = & $script:Scan
        $result.Success | Should -BeTrue
        $result.ProcessCount | Should -BeGreaterThan 0
    }

    It 'fails closed when fewer references return than process folders' {
        Mock Invoke-RunspacePool -ModuleName Groundskeeper {
            param($InputObject, $SyncHash)
            $SyncHash['InvokeRunspacePool_Errors'] = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
            $status = [System.Collections.Concurrent.ConcurrentDictionary[int, string]]::new()
            $null = $status.TryAdd(1, 'Complete')
            $SyncHash['InvokeRunspacePool_WorkerStatus'] = $status
            [pscustomobject]@{ ProcessId = '1'; ProgramName = 'x'; AgentId = $null; Paths = @(); Unreadable = 0; SeatName = $null; SeatStartKnown = $false; SeatStartUtc = $null; SeatStartReason = $null }
        }
        $result = & $script:Scan
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'ProcessScanIncomplete'
        @($result.Paths).Count | Should -Be 0
    }

    It 'fails closed when a worker error was recorded' {
        Mock Invoke-RunspacePool -ModuleName Groundskeeper {
            param($InputObject, $SyncHash)
            $errors = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
            $errors.Enqueue([pscustomobject]@{ Operation = 'Read'; Message = 'boom' })
            $SyncHash['InvokeRunspacePool_Errors'] = $errors
            $status = [System.Collections.Concurrent.ConcurrentDictionary[int, string]]::new()
            $null = $status.TryAdd(1, 'Complete')
            $SyncHash['InvokeRunspacePool_WorkerStatus'] = $status
            foreach ($item in $InputObject) {
                [pscustomobject]@{ ProcessId = [System.IO.Path]::GetFileName($item); ProgramName = 'x'; AgentId = $null; Paths = @(); Unreadable = 0; SeatName = $null; SeatStartKnown = $false; SeatStartUtc = $null; SeatStartReason = $null }
            }
        }
        $result = & $script:Scan
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'ProcessScanIncomplete'
    }

    It 'fails closed when a chunk status is not Complete although every reference returned' {
        Mock Invoke-RunspacePool -ModuleName Groundskeeper {
            param($InputObject, $SyncHash)
            $SyncHash['InvokeRunspacePool_Errors'] = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
            $status = [System.Collections.Concurrent.ConcurrentDictionary[int, string]]::new()
            $null = $status.TryAdd(1, 'Complete')
            $null = $status.TryAdd(2, 'Failed')
            $SyncHash['InvokeRunspacePool_WorkerStatus'] = $status
            foreach ($item in $InputObject) {
                [pscustomobject]@{ ProcessId = [System.IO.Path]::GetFileName($item); ProgramName = 'x'; AgentId = $null; Paths = @(); Unreadable = 0; SeatName = $null; SeatStartKnown = $false; SeatStartUtc = $null; SeatStartReason = $null }
            }
        }
        $result = & $script:Scan
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'ProcessScanIncomplete'
    }

    It 'fails closed when the pool recorded no chunk status at all' {
        Mock Invoke-RunspacePool -ModuleName Groundskeeper {
            param($InputObject, $SyncHash)
            $SyncHash['InvokeRunspacePool_Errors'] = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
            $SyncHash['InvokeRunspacePool_WorkerStatus'] = [System.Collections.Concurrent.ConcurrentDictionary[int, string]]::new()
            foreach ($item in $InputObject) {
                [pscustomobject]@{ ProcessId = [System.IO.Path]::GetFileName($item); ProgramName = 'x'; AgentId = $null; Paths = @(); Unreadable = 0; SeatName = $null; SeatStartKnown = $false; SeatStartUtc = $null; SeatStartReason = $null }
            }
        }
        $result = & $script:Scan
        $result.Success | Should -BeFalse
        $result.Reason | Should -Be 'ProcessScanIncomplete'
    }
}
