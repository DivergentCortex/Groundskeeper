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
        Drives that deny access are retried with administrator access after one question.
        Missing health providers produce Unknown status rather than a healthy result.
    .PARAMETER InventoryOnly
        Skip reliability counters and SMART commands while building the picker.
    .PARAMETER DeviceId
        Limit health queries to these inventory identifiers.
    .OUTPUTS
        PSCustomObject with Success, Drive, and Reason. Drive contains one record per device.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$InventoryOnly,
        [string[]]$DeviceId
    )

    $drive = [System.Collections.Generic.List[object]]::new()
    $checkedAt = Get-Date
    $smartTimeoutSeconds = 30

    if ($IsWindows -or $PSVersionTable.PSEdition -eq 'Desktop') {
        $physicalDisks = @()
        $deniedIds = [System.Collections.Generic.List[string]]::new()
        try {
            Write-Log 'Attempting PhysicalDiskInventory' -Severity Verbose
            if (Get-Command Get-PhysicalDisk -ErrorAction SilentlyContinue) {
                $physicalDisks = @(Get-PhysicalDisk -ErrorAction Stop)
                Write-Log "Windows Storage returned $($physicalDisks.Count) physical disks" -Severity Verbose
            }
            else {
                Write-Log 'Windows Storage inventory unavailable, checking Win32 disk inventory' -Severity Verbose
            }
        }
        catch {
            Write-Log "PhysicalDiskInventory failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }

        foreach ($disk in $physicalDisks) {
            if ($DeviceId -and [string]$disk.DeviceId -notin $DeviceId) {
                continue
            }
            $record = New-KeeperDriveHealthRecord -Device ([string]$disk.DeviceId) -Source WindowsStorage -CheckedAt $checkedAt
            $record.UniqueId = [string]$disk.UniqueId
            $record.Name = [string]$disk.FriendlyName
            $record.Model = [string]$disk.Model
            $record.BusType = [string]$disk.BusType
            $record.SizeBytes = [long]$disk.Size
            $record.OperationalStatus = @($disk.OperationalStatus)
            if (-not [string]::IsNullOrWhiteSpace([string]$disk.HealthStatus)) {
                $record.HealthStatus = [string]$disk.HealthStatus
            }
            $drive.Add($record)
            if ($InventoryOnly -or -not (Get-Command Get-StorageReliabilityCounter -ErrorAction SilentlyContinue)) {
                continue
            }
            try {
                Write-Log "Reading reliability counters for '$($disk.FriendlyName)'" -Severity Verbose
                $counter = Get-StorageReliabilityCounter -PhysicalDisk $disk -ErrorAction Stop
                $record.TemperatureC = $counter.Temperature
                $record.PowerOnHours = $counter.PowerOnHours
                $record.PowerCycleCount = $counter.PowerCycleCount
                $record.WearPercent = $counter.Wear
                Write-Log "Read reliability counters for '$($disk.FriendlyName)', returned=$($null -ne $counter), hours=$($record.PowerOnHours), wear=$($record.WearPercent)" -Severity Verbose
            }
            catch {
                Write-Log "DriveReliabilityRead failed for '$($disk.FriendlyName)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                if (Test-KeeperAccessDenied -ErrorRecord $_) {
                    $deniedIds.Add([string]$disk.DeviceId)
                }
            }
        }

        # Windows already gave a health status, these counters only add detail
        if ($deniedIds.Count) {
            $retry = Invoke-KeeperWindowsDiskRead -Operation Reliability -DeviceId $deniedIds.ToArray()
            foreach ($record in @($drive | Where-Object Device -In $deniedIds)) {
                $counter = $retry.Data | Where-Object DeviceId -EQ $record.Device | Select-Object -First 1
                if ($counter) {
                    $record.TemperatureC = $counter.Temperature
                    $record.PowerOnHours = $counter.PowerOnHours
                    $record.PowerCycleCount = $counter.PowerCycleCount
                    $record.WearPercent = $counter.Wear
                }
                else {
                    $record.Reason = if ($retry.Reason) { $retry.Reason } else { 'ReliabilityDataUnavailable' }
                }
            }
            if (-not $retry.Success) {
                Write-Log "Temperature, hours and wear are missing. $($retry.Message)" -Severity Warning -WriteBackToHost $true
            }
        }

        if ($physicalDisks.Count -eq 0) {
            try {
                Write-Log 'Attempting Win32DiskInventory' -Severity Verbose
                foreach ($disk in @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)) {
                    if ($DeviceId -and [string]$disk.DeviceID -notin $DeviceId) {
                        continue
                    }
                    $record = New-KeeperDriveHealthRecord -Device ([string]$disk.DeviceID) -Source Win32DiskDrive -CheckedAt $checkedAt
                    $record.Name = [string]$disk.Caption
                    $record.Model = [string]$disk.Model
                    $record.BusType = [string]$disk.InterfaceType
                    $record.SizeBytes = [long]$disk.Size
                    $record.Reason = 'InventoryOnly'
                    $record.OperationalStatus = @([string]$disk.Status)
                    $drive.Add($record)
                }
                Write-Log "Win32 disk inventory returned $($drive.Count) devices" -Severity Verbose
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
            Write-Log "Found $($devices.Count) devices under '$devicePath'" -Severity Verbose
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
            if ($DeviceId -and $device -cnotin $DeviceId) {
                continue
            }
            $source = if ($smartctl) { 'smartctl' } else { 'sysfs' }
            $record = New-KeeperDriveHealthRecord -Device $device -Source $source -CheckedAt $checkedAt
            $record.Name = $name
            $record.Reason = if ($smartctl) { 'SmartDataUnavailable' } else { 'smartctl is not installed' }
            try {
                Write-Log "Attempting BlockTransportRead on '$device'" -Severity Verbose
                $link = [System.IO.DirectoryInfo]::new($path).LinkTarget
                if ($link -match '/usb[0-9]+/') {
                    $record.BusType = 'USB'
                }
                elseif ($name -match '^nvme') {
                    $record.BusType = 'NVMe'
                }
                Write-Log "BlockTransportRead completed on '$device'" -Severity Verbose
            }
            catch {
                Write-Log "BlockTransportRead failed on '$device': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                $record.BusType = $null
            }
            try {
                Write-Log "Attempting BlockSizeRead on '$device'" -Severity Verbose
                $record.SizeBytes = [long]([System.IO.File]::ReadAllText((Join-Path $path 'size')).Trim()) * 512
                Write-Log "BlockSizeRead completed on '$device', bytes=$($record.SizeBytes)" -Severity Verbose
            }
            catch {
                Write-Log "BlockSizeRead failed on '$device': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                $record.SizeBytes = $null
            }
            $modelPath = Join-Path $path 'device/model'
            if ([System.IO.File]::Exists($modelPath)) {
                try {
                    Write-Log "Attempting BlockModelRead on '$device'" -Severity Verbose
                    $record.Model = [System.IO.File]::ReadAllText($modelPath).Trim()
                    Write-Log "BlockModelRead completed on '$device'" -Severity Verbose
                }
                catch {
                    Write-Log "BlockModelRead failed on '$device': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                    $record.Model = $null
                }
            }
            if ($InventoryOnly) {
                $record.Source = 'sysfs'
                $record.Reason = 'InventoryOnly'
                $drive.Add($record)
                continue
            }
            if ($smartctl -and [System.IO.File]::Exists($device)) {
                $result = Invoke-KeeperNativeCommand -FilePath $smartctl.Source -ArgumentList @('--json', '--all', $device) -TimeoutSeconds $smartTimeoutSeconds -Label "smartctl health read for '$device'"
                Update-KeeperSmartRecord -Record $record -Response $result
            }
            $drive.Add($record)
        }

        # one question covers every denied drive in this report
        $denied = @($drive | Where-Object Reason -EQ 'SmartAccessDenied')
        if ($denied.Count) {
            $access = Request-KeeperDriveAccess -Operation SMART -Device $denied.Device
            if (-not $access.Success) {
                Write-Log $access.Message -Severity Warning -WriteBackToHost $true
            }
            foreach ($record in $denied) {
                if (-not $access.Success) {
                    $record.Reason = $access.Reason
                    continue
                }
                $retry = Invoke-KeeperLinuxDiskRead -Device $record.Device -Operation SMART -Approved
                if ($retry.Success) {
                    Update-KeeperSmartRecord -Record $record -Response $retry.Response
                    continue
                }
                $record.Reason = $retry.Reason
                Write-Log $retry.Message -Severity Warning -WriteBackToHost $true
            }
        }
        foreach ($record in $drive) {
            if (-not $InventoryOnly -and $record.HealthStatus -ne 'Healthy') {
                Write-Log "Drive '$($record.Device)' reported $($record.HealthStatus) ($($record.Reason)), SMART status=$($record.SmartExitCode)" -Severity Warning
            }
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
