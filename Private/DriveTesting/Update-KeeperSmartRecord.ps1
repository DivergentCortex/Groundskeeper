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
        if ($null -eq $data -or $data -is [array] -or $data -isnot [pscustomobject]) {
            $Record.Reason = 'SmartDataUnparseable'
            Write-Log "Invalid SMART response for '$device'" -Severity Warning
            return
        }
        if ($data.model_name) {
            $Record.Model = [string]$data.model_name
        }
        elseif (-not $Record.Model -and $data.device.name) {
            $Record.Model = [string]$data.device.name
        }
        if ($null -ne $data.user_capacity.bytes) {
            $Record.SizeBytes = [long]$data.user_capacity.bytes
        }
        $assessment = Get-KeeperSmartAssessment -Data $data -ExitCode $Response.ExitCode
        foreach ($field in $assessment.PSObject.Properties) {
            $Record.($field.Name) = $field.Value
        }
        if ($null -ne $data.temperature.current) {
            $Record.TemperatureC = [double]$data.temperature.current
        }
        elseif ($null -ne $data.nvme_smart_health_information_log.temperature) {
            $Record.TemperatureC = [double]$data.nvme_smart_health_information_log.temperature
        }
        if ($null -ne $data.power_on_time.hours) {
            $Record.PowerOnHours = [long]$data.power_on_time.hours
        }
        if ($null -ne $data.power_cycle_count) {
            $Record.PowerCycleCount = [long]$data.power_cycle_count
        }
        if ($null -ne $data.nvme_smart_health_information_log.percentage_used) {
            $Record.WearPercent = [double]$data.nvme_smart_health_information_log.percentage_used
        }
        if ($null -ne $data.smart_status.passed) {
            $Record.OperationalStatus = @([string]$data.smart_status.passed)
        }
        Write-Log "Parsed SMART response for '$device', health=$($Record.HealthStatus)" -Severity Verbose
    }
    catch {
        $Record.HealthStatus = 'Unknown'
        $Record.Reason = 'SmartDataUnparseable'
        Write-Log "SmartDataParse failed for '$device': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
}
