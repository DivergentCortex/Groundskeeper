function Get-KeeperSmartAssessment {
    <#
    .SYNOPSIS
        Separates current SMART failures, incomplete queries and historical warnings.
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
        Evaluates the smartctl status bits and reported ATA and NVMe counters.
        Missing or incomplete evidence leaves health unknown.
    .PARAMETER Data
        Parsed smartctl JSON.
    .PARAMETER ExitCode
        Native smartctl status bitmask.
    .OUTPUTS
        Health status, reason and reported media counters. Missing counters remain null.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]$Data,
        [Parameter(Mandatory = $true)][int]$ExitCode
    )

    Write-Log "Assessing SMART data for '$($Data.device.name)' with status $ExitCode" -Severity Verbose
    $nvme = $Data.nvme_smart_health_information_log
    $result = [pscustomobject]@{
        HealthStatus         = 'Unknown'
        Reason               = 'SmartDataUnavailable'
        CriticalWarning      = $nvme.critical_warning
        MediaErrors          = $nvme.media_errors
        ReallocatedSectors   = $null
        PendingSectors       = $null
        OfflineUncorrectable = $null
    }
    foreach ($attribute in $Data.ata_smart_attributes.table) {
        switch ($attribute.name) {
            'Reallocated_Sector_Ct' {
                $result.ReallocatedSectors = $attribute.raw.value
            }
            'Current_Pending_Sector' {
                $result.PendingSectors = $attribute.raw.value
            }
            'Offline_Uncorrectable' {
                $result.OfflineUncorrectable = $attribute.raw.value
            }
        }
    }

    # bits 3 and 4 report current failures before historical warnings
    $passed = $Data.smart_status.passed
    if ($ExitCode -lt 0 -or $ExitCode -gt 255) {
        $result.Reason = 'SmartQueryIncomplete'
    }
    elseif (($ExitCode -band 24) -or ($passed -is [bool] -and -not $passed) -or $result.CriticalWarning -gt 0) {
        $result.HealthStatus = 'Unhealthy'
        $result.Reason = 'SmartFailure'
    }
    elseif ($ExitCode -band 2) {
        $messages = @($Data.smartctl.messages | ForEach-Object { $_.string }) -join ' '
        if ($messages -match 'permission denied|operation not permitted|access (is )?denied') {
            $result.Reason = 'SmartAccessDenied'
        }
        else {
            $result.Reason = 'SmartOpenFailed'
        }
    }
    elseif ($ExitCode -band 7) {
        $result.Reason = 'SmartQueryIncomplete'
    }
    elseif ($result.MediaErrors -gt 0 -or $result.PendingSectors -gt 0 -or
        $result.ReallocatedSectors -gt 0 -or $result.OfflineUncorrectable -gt 0) {
        $result.HealthStatus = 'Warning'
        $result.Reason = 'MediaErrorsReported'
    }
    elseif ($ExitCode -band 224) {
        $result.HealthStatus = 'Warning'
        $result.Reason = 'SmartHistoryWarning'
    }
    elseif ($passed -is [bool] -and $passed) {
        $result.HealthStatus = 'Healthy'
        $result.Reason = $null
    }
    Write-Log "SMART assessment for '$($Data.device.name)' returned $($result.HealthStatus) ($($result.Reason))" -Severity Verbose
    return $result
}
