function Get-KeeperDriveHealth {
    <#
    .SYNOPSIS
        Reads available physical-drive health data without changing the drive.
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
        Windows uses Storage cmdlets when available and falls back to Win32 disk inventory.
        Linux reads physical block-device names from sysfs and queries smartctl when installed.
        Missing health providers produce Unknown status rather than a healthy result.
    .OUTPUTS
        PSCustomObject with Success, Drive, and Reason. Drive contains one record per device.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $drive = [System.Collections.Generic.List[object]]::new()
    $checkedAt = Get-Date
    $smartTimeoutSeconds = 30

    if ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') {
        $physicalDisks = @()
        try {
            Write-Log 'Attempting PhysicalDiskInventory' -Severity Verbose
            if (Get-Command Get-PhysicalDisk -ErrorAction SilentlyContinue) {
                $physicalDisks = @(Get-PhysicalDisk -ErrorAction Stop)
            }
        }
        catch {
            Write-Log "PhysicalDiskInventory failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }

        foreach ($disk in $physicalDisks) {
            $temperature = $null
            $powerOnHours = $null
            $powerCycleCount = $null
            $wearPercent = $null
            try {
                if (Get-Command Get-StorageReliabilityCounter -ErrorAction SilentlyContinue) {
                    $counter = Get-StorageReliabilityCounter -PhysicalDisk $disk -ErrorAction Stop
                    $temperature = $counter.Temperature
                    $powerOnHours = $counter.PowerOnHours
                    $powerCycleCount = $counter.PowerCycleCount
                    $wearPercent = $counter.Wear
                }
            }
            catch {
                Write-Log "DriveReliabilityRead failed for '$($disk.FriendlyName)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            }
            $drive.Add([pscustomobject]@{
                    Device            = [string]$disk.DeviceId
                    Name              = [string]$disk.FriendlyName
                    Model             = [string]$disk.Model
                    BusType           = [string]$disk.BusType
                    SizeBytes         = [long]$disk.Size
                    HealthStatus      = if ([string]::IsNullOrWhiteSpace([string]$disk.HealthStatus)) {
                        'Unknown' 
                    }
                    else {
                        [string]$disk.HealthStatus 
                    }
                    OperationalStatus = @($disk.OperationalStatus)
                    TemperatureC      = $temperature
                    PowerOnHours      = $powerOnHours
                    PowerCycleCount   = $powerCycleCount
                    WearPercent       = $wearPercent
                    Source            = 'WindowsStorage'
                    CheckedAt         = $checkedAt
                })
        }

        if ($drive.Count -eq 0) {
            try {
                Write-Log 'Attempting Win32DiskInventory' -Severity Verbose
                foreach ($disk in @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)) {
                    $drive.Add([pscustomobject]@{
                            Device            = [string]$disk.DeviceID
                            Name              = [string]$disk.Caption
                            Model             = [string]$disk.Model
                            BusType           = [string]$disk.InterfaceType
                            SizeBytes         = [long]$disk.Size
                            HealthStatus      = 'Unknown'
                            Reason            = 'InventoryOnly'
                            OperationalStatus = @([string]$disk.Status)
                            TemperatureC      = $null
                            PowerOnHours      = $null
                            PowerCycleCount   = $null
                            WearPercent       = $null
                            Source            = 'Win32DiskDrive'
                            CheckedAt         = $checkedAt
                        })
                }
            }
            catch {
                Write-Log "Win32DiskInventory failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return [pscustomobject]@{ Success = $false; Drive = @(); Reason = 'DiskInventoryUnavailable' }
            }
        }
    }
    elseif ($IsLinux) {
        $devicePath = '/sys/block'
        $devices = @()
        try {
            Write-Log "Attempting LinuxBlockDeviceInventory on '$devicePath'" -Severity Verbose
            $devices = @([System.IO.Directory]::GetDirectories($devicePath) | Where-Object {
                    [System.IO.Directory]::Exists((Join-Path $_ 'device'))
                })
        }
        catch {
            Write-Log "LinuxBlockDeviceInventory failed on '$devicePath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return [pscustomobject]@{ Success = $false; Drive = @(); Reason = 'DiskInventoryUnavailable' }
        }

        $smartctl = Get-Command smartctl -CommandType Application -ErrorAction SilentlyContinue |
            Select-Object -First 1
        foreach ($path in $devices) {
            $name = [System.IO.Path]::GetFileName($path)
            $device = Join-Path '/dev' $name
            $record = [pscustomobject]@{
                Device               = $device
                Name                 = $name
                Model                = $null
                BusType              = $null
                SizeBytes            = $null
                HealthStatus         = 'Unknown'
                OperationalStatus    = @()
                TemperatureC         = $null
                PowerOnHours         = $null
                PowerCycleCount      = $null
                WearPercent          = $null
                CriticalWarning      = $null
                MediaErrors          = $null
                ReallocatedSectors   = $null
                PendingSectors       = $null
                OfflineUncorrectable = $null
                SmartExitCode        = $null
                Source               = if ($smartctl) {
                    'smartctl' 
                }
                else {
                    'sysfs' 
                }
                CheckedAt            = $checkedAt
                Reason               = if ($smartctl) {
                    'SmartDataUnavailable' 
                }
                else {
                    'smartctl is not installed' 
                }
            }
            try {
                $link = [System.IO.DirectoryInfo]::new($path).LinkTarget
                if ($link -match '/usb[0-9]+/') {
                    $record.BusType = 'USB' 
                }
                elseif ($name -match '^nvme') {
                    $record.BusType = 'NVMe' 
                }
                $record.SizeBytes = [long]([System.IO.File]::ReadAllText((Join-Path $path 'size')).Trim()) * 512
                $modelPath = Join-Path $path 'device/model'
                if ([System.IO.File]::Exists($modelPath)) {
                    $record.Model = [System.IO.File]::ReadAllText($modelPath).Trim()
                }
            }
            catch {
                Write-Log "Block device inventory incomplete for '$device': $($_.Exception.Message)" -Severity Warning
            }
            if ($smartctl -and [System.IO.File]::Exists($device)) {
                $result = Invoke-KeeperNativeCommand -FilePath $smartctl.Source -ArgumentList @('--json', '--all', $device) -TimeoutSeconds $smartTimeoutSeconds -Label "smartctl health read for '$device'"
                $record.SmartExitCode = $result.ExitCode
                if ($result.TimedOut) {
                    $record.Reason = 'SmartQueryTimeout'
                }
                elseif (-not [string]::IsNullOrWhiteSpace($result.StandardOutput)) {
                    try {
                        $data = ConvertFrom-Json -InputObject $result.StandardOutput -ErrorAction Stop
                        if ($data.model_name) {
                            $record.Model = [string]$data.model_name 
                        }
                        elseif (-not $record.Model -and $data.device.name) {
                            $record.Model = [string]$data.device.name 
                        }
                        if ($null -ne $data.user_capacity.bytes) {
                            $record.SizeBytes = [long]$data.user_capacity.bytes 
                        }
                        $assessment = Get-KeeperSmartAssessment -Data $data -ExitCode $result.ExitCode
                        foreach ($field in $assessment.PSObject.Properties) {
                            $record.($field.Name) = $field.Value
                        }
                        if ($null -ne $data.temperature.current) {
                            $record.TemperatureC = [double]$data.temperature.current 
                        }
                        elseif ($null -ne $data.nvme_smart_health_information_log.temperature) {
                            $record.TemperatureC = [double]$data.nvme_smart_health_information_log.temperature
                        }
                        if ($null -ne $data.power_on_time.hours) {
                            $record.PowerOnHours = [long]$data.power_on_time.hours 
                        }
                        if ($null -ne $data.power_cycle_count) {
                            $record.PowerCycleCount = [long]$data.power_cycle_count 
                        }
                        if ($null -ne $data.nvme_smart_health_information_log.percentage_used) {
                            $record.WearPercent = [double]$data.nvme_smart_health_information_log.percentage_used
                        }
                        if ($null -ne $data.smart_status.passed) {
                            $record.OperationalStatus = @([string]$data.smart_status.passed)
                        }
                    }
                    catch {
                        $record.HealthStatus = 'Unknown'
                        $record.Reason = 'SmartDataUnparseable'
                        Write-Log "SmartDataParse failed for '$device': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    }
                }
                elseif ($result.Reason) {
                    $record.Reason = [string]$result.Reason
                }
            }
            $drive.Add($record)
        }
    }
    else {
        Write-Log 'DriveHealth does not support this platform' -Severity Warning
        return [pscustomobject]@{ Success = $false; Drive = @(); Reason = 'PlatformNotSupported' }
    }

    [pscustomobject]@{
        Success = ($drive.Count -gt 0)
        Drive   = $drive.ToArray()
        Reason  = if ($drive.Count -gt 0) {
            $null 
        }
        else {
            'NoPhysicalDrivesFound' 
        }
    }
}
