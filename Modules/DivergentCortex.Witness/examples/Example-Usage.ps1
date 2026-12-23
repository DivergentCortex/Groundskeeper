#Requires -Version 7.0
<#
.SYNOPSIS
    Demonstrates DivergentCortex.Witness logging across all severities with deliberate
    error capture that surfaces the auto-detected function name, script, and line number.

.DESCRIPTION
    Copy-paste template for correct Write-Log usage. Run it to see:
      - The session-start banner written by Initialize-Log
      - Color-coded console output for every severity (Info, Warning, Error, Success,
        Verbose, Debug)
      - A deliberate throw inside a try/catch, with the resulting ERROR entry showing
        the component (function name) and file:line where the failure occurred
      - Finalize-Log closing the session

    The log file lands in examples/logs/ relative to this script.

.NOTES
    This is a public demo script. All names, paths, and operations are fictional.
    No real system interaction occurs.

    Module: DivergentCortex.Witness
    Version: 1.0.0
#>

[CmdletBinding()]
param()

# module loads before any log call
$ModuleManifest = Join-Path $PSScriptRoot '..' 'DivergentCortex.Witness.psd1'
Import-Module $ModuleManifest -Force -ErrorAction Stop

$LogDir     = Join-Path $PSScriptRoot 'logs'
$LogFile    = Join-Path $LogDir "Example-Usage_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

Initialize-Log -LogFilePath $LogFile -ScriptName 'Example-Usage' -Version '1.0.0'

function Get-WidgetInventory {
    <#
    .SYNOPSIS
        Simulates reading a widget inventory from a fictional data source.
    #>
    [CmdletBinding()]
    param(
        [string]$WarehouseId = 'WH-01'
    )

    Write-Log -Message "Reading widget inventory for warehouse '$WarehouseId'." -Severity Info

    $inventory = @(
        [PSCustomObject]@{ SKU = 'WGT-100'; Qty = 42; Status = 'OK' }
        [PSCustomObject]@{ SKU = 'WGT-200'; Qty = 0;  Status = 'OutOfStock' }
        [PSCustomObject]@{ SKU = 'WGT-300'; Qty = 7;  Status = 'LowStock' }
    )

    foreach ($item in $inventory) {
        if ($item.Status -eq 'OutOfStock') {
            Write-Log -Message "SKU $($item.SKU) is out of stock in '$WarehouseId'." -Severity Warning
        }
        elseif ($item.Status -eq 'LowStock') {
            Write-Log -Message "SKU $($item.SKU) is low (Qty: $($item.Qty))." -Severity Verbose
        }
        else {
            Write-Log -Message "SKU $($item.SKU) OK (Qty: $($item.Qty))." -Severity Debug
        }
    }

    Write-Log -Message "Inventory read complete. $($inventory.Count) SKUs returned." -Severity Success
    return $inventory
}

function Invoke-WidgetReorder {
    <#
    .SYNOPSIS
        Simulates placing a reorder for out-of-stock widgets via a fictional API.
        Deliberately throws to demonstrate error capture with function name and line number.
    #>
    [CmdletBinding()]
    param(
        [string]$SKU,
        [int]$Quantity
    )

    Write-Log -Message "Placing reorder: SKU=$SKU  Qty=$Quantity." -Severity Info

    try {
        # the error line shows this function and line
        if ($SKU -eq 'WGT-200') {
            throw "Reorder API rejected SKU '$SKU': item discontinued."
        }

        Write-Log -Message "Reorder accepted for SKU=$SKU." -Severity Success
    }
    catch {
        Write-Log -Message "Reorder failed for SKU=$SKU. Detail: $($_.Exception.Message)" -Severity Error
    }
}

function Test-WarehouseConnectivity {
    <#
    .SYNOPSIS
        Simulates a connectivity probe against a fictional warehouse endpoint.
    #>
    [CmdletBinding()]
    param(
        [string]$Endpoint = 'warehouse-api.example.internal'
    )

    Write-Log -Message "Probing warehouse endpoint '$Endpoint'." -Severity Info

    # simulated latency with no network call
    $simulatedLatencyMs = 38
    if ($simulatedLatencyMs -gt 100) {
        Write-Log -Message "Endpoint '$Endpoint' latency high: ${simulatedLatencyMs}ms." -Severity Warning
    }
    else {
        Write-Log -Message "Endpoint '$Endpoint' reachable. Latency: ${simulatedLatencyMs}ms." -Severity Info
    }
}

Write-Log -Message 'Example-Usage starting.' -Severity Info

Test-WarehouseConnectivity -Endpoint 'warehouse-api.example.internal'

# verbose and debug stay hidden unless turned on
$Global:VerboseLogfile  = $true
$Global:VerboseConsole  = $true
$Global:DebugLogfile    = $true
$Global:DebugConsole    = $true

$inventory = Get-WidgetInventory -WarehouseId 'WH-01'

# the out of stock item hits the error path
$outOfStock = $inventory | Where-Object { $_.Status -eq 'OutOfStock' }
foreach ($item in $outOfStock) {
    Invoke-WidgetReorder -SKU $item.SKU -Quantity 50
}

Write-Log -Message 'Example-Usage finished.' -Severity Info

# closes the session and runs cleanup
Finalize-Log -Message 'Session complete. Log cleanup scheduled.' -Severity Success
