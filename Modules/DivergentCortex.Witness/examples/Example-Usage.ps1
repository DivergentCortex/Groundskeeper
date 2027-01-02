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
      - A missing product file that records the function name and failing line
      - Finalize-Log closing the session

    By default the example writes under examples/logs.
.PARAMETER LogDir
    Dedicated folder for the example log.
.NOTES
    The warehouse is fictional. The example does not contact a remote service.
#>

[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$LogDir = (Join-Path $PSScriptRoot 'logs')
)

Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'DivergentCortex.Witness.psd1') -Force -ErrorAction Stop

$LogFile    = Join-Path $LogDir "Example-Usage_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"

Initialize-Log -LogFilePath $LogFile -ScriptName 'Example-Usage' -Version '1.0.0'

function Get-WidgetInventory {
    <#
    .SYNOPSIS
        Simulates reading a widget inventory from a fictional data source.
    .DESCRIPTION
        Returns three example products and reports their stock levels.
    .PARAMETER WarehouseId
        Display name of the fictional warehouse.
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
        Demonstrates a failed reorder lookup.
    .DESCRIPTION
        Reads a nonexistent product file to demonstrate a terminating provider error.
    .PARAMETER SKU
        Product identifier included in the diagnostic.
    .PARAMETER Quantity
        Requested number of units.
    #>
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()][string]$SKU,
        [ValidateRange(1, 10000)][int]$Quantity
    )

    $product = Join-Path $LogDir "$([guid]::NewGuid()).json"
    try {
        Write-Log -Message "Reading product '$product' for $Quantity units of $SKU" -Severity Info
        $null = Get-Content -LiteralPath $product -Raw -ErrorAction Stop
        Write-Log -Message "Read product record for $SKU" -Severity Success
    }
    catch {
        Write-Log -Message "Reorder failed for SKU=$SKU at line $($_.InvocationInfo.ScriptLineNumber) ($($_.Exception.GetType().Name)): $($_.Exception.Message)" -Severity Error
    }
}

function Test-WarehouseConnectivity {
    <#
    .SYNOPSIS
        Simulates a connectivity probe against a fictional warehouse endpoint.
    .DESCRIPTION
        Logs a sample latency without making a network connection.
    .PARAMETER Endpoint
        Display name of the fictional service.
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
