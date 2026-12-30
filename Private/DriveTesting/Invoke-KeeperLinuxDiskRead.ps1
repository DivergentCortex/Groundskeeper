function Invoke-KeeperLinuxDiskRead {
    <#
    .SYNOPSIS
        Reads a Linux whole disk through sudo after approval.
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
        Only smartctl or dd runs as root, with fixed arguments and a validated device name.
        Neither writes a file.
    .PARAMETER Device
        Whole disk node.
    .PARAMETER Operation
        Read SMART data or stream the disk to the null device.
    .PARAMETER SizeBytes
        Reported disk size for a surface scan.
    .PARAMETER Approved
        The caller already holds approval that names this device.
    .OUTPUTS
        Success, Reason, Message, BytesRead and Response. Response is the smartctl result.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Device,
        [Parameter(Mandatory)][ValidateSet('SMART','Surface')][string]$Operation,
        [long]$SizeBytes,
        [switch]$Approved
    )

    $result = [pscustomobject]@{ Success = $false; Reason = 'InvalidSurfaceTarget'; Message = $null; BytesRead = 0L; Response = $null }
    if (-not $IsLinux -or $Device -cnotmatch '\A/dev/(sd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)\z') {
        $result.Message = "$Device is not a whole disk that can be read with administrator access."
        Write-Log "Refused administrator read of '$Device'" -Severity Warning
        return $result
    }
    $disk = Get-KeeperSurfaceTarget -Path $Device
    if (-not $disk.Success -or ($Operation -eq 'Surface' -and $disk.SizeBytes -ne $SizeBytes)) {
        $result.Message = "$Device could not be confirmed as the same whole disk, so it was not read."
        Write-Log "Cannot verify whole disk '$Device' before sudo" -Severity Warning
        return $result
    }
    $tool = $null
    if ($Operation -eq 'SMART') {
        $tool = @('/usr/sbin/smartctl','/usr/bin/smartctl') | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
        if (-not $tool) {
            $result.Reason = 'SmartToolUnavailable'
            $result.Message = "smartctl was not found in /usr/sbin or /usr/bin, so $Device was not read as administrator."
            Write-Log "System smartctl unavailable for '$Device'" -Severity Warning
            return $result
        }
    }
    if (-not $Approved) {
        $approval = Request-KeeperDriveAccess -Device $Device -Operation $Operation
        if (-not $approval.Success) {
            $result.Reason = $approval.Reason
            $result.Message = $approval.Message
            return $result
        }
    }
    if ($Operation -eq 'Surface') {
        $read = Read-KeeperDiskStream -Path $Device -SizeBytes $SizeBytes -Launcher '/usr/bin/sudo','--'
        $result.Success = $read.Success
        $result.Reason = $read.Reason
        $result.Message = $read.Message
        $result.BytesRead = $read.BytesRead
        return $result
    }

    # the longer limit covers a sudo policy that asks for the password every time
    $native = Invoke-KeeperNativeCommand -FilePath '/usr/bin/sudo' -ArgumentList @('--', $tool, '--json', '--all', $Device) -TimeoutSeconds 120 -Label "Administrator SMART read for '$Device'"
    if ([string]::IsNullOrWhiteSpace($native.StandardOutput)) {
        $result.Reason = if ($native.TimedOut) { 'SmartQueryTimeout' } else { 'ElevationFailed' }
        $result.Message = "The administrator health read of $Device returned nothing, so its health is unknown."
        Write-Log "Administrator SMART read returned no data for '$Device' ($($result.Reason)), exit=$($native.ExitCode)" -Severity Warning
        return $result
    }
    $result.Success = $true
    $result.Reason = $null
    $result.Response = $native
    Write-Log "Administrator SMART read returned data for '$Device', exit=$($native.ExitCode)" -Severity Success
    return $result
}
