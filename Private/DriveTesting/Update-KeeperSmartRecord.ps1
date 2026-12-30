function Update-KeeperSmartRecord {
    <#
    .SYNOPSIS
        Fills a drive health record from a smartctl response.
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
        Changes the record in place. A response that cannot be read leaves health Unknown.
    .PARAMETER Record
        Drive health record to fill.
    .PARAMETER Response
        Native command result from smartctl.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][pscustomobject]$Record,
        [Parameter(Mandatory)]$Response
    )

    $device = $Record.Device
    $Record.SmartExitCode = $Response.ExitCode
    if ($Response.TimedOut) {
        $Record.Reason = 'SmartQueryTimeout'
        return
    }
    if ([string]::IsNullOrWhiteSpace($Response.StandardOutput)) {
        if ($Response.Reason) {
            $Record.Reason = [string]$Response.Reason
        }
        return
    }

    try {
        Write-Log "Parsing SMART response for '$device', status=$($Response.ExitCode)" -Severity Verbose
        $data = ConvertFrom-Json -InputObject $Response.StandardOutput -ErrorAction Stop
        Write-Log "Parsed SMART response for '$device'" -Severity Verbose
    }
    catch {
        $Record.HealthStatus = 'Unknown'
        $Record.Reason = 'SmartDataUnparseable'
        Write-Log "SmartDataParse failed for '$device': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return
    }
    if ($data -isnot [pscustomobject]) {
        $Record.Reason = 'SmartDataUnparseable'
        Write-Log "Invalid SMART response for '$device'" -Severity Warning
        return
    }

    $assessment = Get-KeeperSmartAssessment -Data $data -ExitCode $Response.ExitCode
    foreach ($field in $assessment.PSObject.Properties) {
        $Record.($field.Name) = $field.Value
    }
    if ($data.model_name) {
        $Record.Model = [string]$data.model_name
    }
    elseif (-not $Record.Model -and $data.device.name) {
        $Record.Model = [string]$data.device.name
    }

    $nvme = $data.nvme_smart_health_information_log
    $temperature = if ($null -ne $data.temperature.current) { $data.temperature.current } else { $nvme.temperature }
    $reported = @(
        @{ Name = 'SizeBytes'; Value = $data.user_capacity.bytes; Type = [long] }
        @{ Name = 'TemperatureC'; Value = $temperature; Type = [double] }
        @{ Name = 'PowerOnHours'; Value = $data.power_on_time.hours; Type = [long] }
        @{ Name = 'PowerCycleCount'; Value = $data.power_cycle_count; Type = [long] }
        @{ Name = 'WearPercent'; Value = $nvme.percentage_used; Type = [double] }
    )
    foreach ($item in $reported) {
        # -as turns null into zero, and a value the drive did not report is not zero
        if ($null -eq $item.Value) {
            continue
        }
        $value = $item.Value -as $item.Type
        if ($null -ne $value) {
            $Record.($item.Name) = $value
        }
    }
    if ($null -ne $data.smart_status.passed) {
        $Record.OperationalStatus = @([string]$data.smart_status.passed)
    }
    Write-Log "Read SMART data for '$device', health=$($Record.HealthStatus)" -Severity Verbose
}
