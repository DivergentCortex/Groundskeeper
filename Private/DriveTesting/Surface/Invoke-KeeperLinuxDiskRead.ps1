function Invoke-KeeperLinuxDiskRead {
    <#
    .SYNOPSIS
        Reads Linux whole disks through sudo after approval.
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
        Neither writes a file. One question covers every disk, and all of them are streamed at
        the same time.
    .PARAMETER Device
        Whole disk nodes.
    .PARAMETER Operation
        Read SMART data or stream the disks to the null device.
    .PARAMETER SizeBytes
        Reported disk sizes for a surface scan, in the order of Device.
    .PARAMETER Approved
        The caller already holds approval that names these devices.
    .OUTPUTS
        Success, Reason, Message, BytesRead, DurationMilliseconds and Response for each device, in
        the order of Device. Response is the smartctl result.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$Device,
        [Parameter(Mandatory)][ValidateSet('SMART','Surface')][string]$Operation,
        [long[]]$SizeBytes,
        [switch]$Approved
    )

    $results = @(foreach ($item in $Device) {
            [pscustomobject]@{ Success = $false; Reason = 'InvalidSurfaceTarget'; Message = $null; BytesRead = 0L; DurationMilliseconds = 0L; Response = $null }
        })
    $allowed = [System.Collections.Generic.List[int]]::new()
    for ($n = 0; $n -lt $Device.Count; $n++) {
        if (-not $IsLinux -or $Device[$n] -cnotmatch '\A/dev/(sd[a-z]+|vd[a-z]+|xvd[a-z]+|nvme[0-9]+n[0-9]+|mmcblk[0-9]+)\z') {
            $results[$n].Message = "$($Device[$n]) is not a whole disk that can be read with administrator access."
            Write-Log "Refused administrator read of '$($Device[$n])'" -Severity Warning
            continue
        }
        $disk = Get-KeeperSurfaceTarget -Path $Device[$n]
        if (-not $disk.Success -or ($Operation -eq 'Surface' -and $disk.SizeBytes -ne $SizeBytes[$n])) {
            $results[$n].Message = "$($Device[$n]) could not be confirmed as the same whole disk, so it was not read."
            Write-Log "Cannot verify whole disk '$($Device[$n])' before sudo" -Severity Warning
            continue
        }
        $allowed.Add($n)
    }
    if ($allowed.Count -eq 0) {
        return $results
    }
    $names = $Device[$allowed]

    $tool = $null
    if ($Operation -eq 'SMART') {
        $tool = @('/usr/sbin/smartctl','/usr/bin/smartctl') | Where-Object { [IO.File]::Exists($_) } | Select-Object -First 1
        if (-not $tool) {
            foreach ($n in $allowed) {
                $results[$n].Reason = 'SmartToolUnavailable'
                $results[$n].Message = "smartctl was not found in /usr/sbin or /usr/bin, so $($Device[$n]) was not read as administrator."
            }
            Write-Log "System smartctl unavailable for '$($names -join ', ')'" -Severity Warning
            return $results
        }
    }
    if (-not $Approved) {
        $approval = Request-KeeperDriveAccess -Device $names -Operation $Operation
        if (-not $approval.Success) {
            foreach ($n in $allowed) {
                $results[$n].Reason = $approval.Reason
                $results[$n].Message = $approval.Message
            }
            return $results
        }
    }

    if ($Operation -eq 'Surface') {
        $reads = @(Read-KeeperDiskStream -Path $names -SizeBytes $SizeBytes[$allowed] -Launcher '/usr/bin/sudo','--')
        for ($n = 0; $n -lt $allowed.Count; $n++) {
            foreach ($field in 'Success', 'Reason', 'Message', 'BytesRead', 'DurationMilliseconds') {
                $results[$allowed[$n]].$field = $reads[$n].$field
            }
        }
        return $results
    }

    foreach ($n in $allowed) {
        # the longer limit covers a sudo policy that asks for the password every time
        $native = Invoke-KeeperNativeCommand -FilePath '/usr/bin/sudo' -ArgumentList @('--', $tool, '--json', '--all', $Device[$n]) -TimeoutSeconds 120 -Label "Administrator SMART read for '$($Device[$n])'"
        if ([string]::IsNullOrWhiteSpace($native.StandardOutput)) {
            $results[$n].Reason = if ($native.TimedOut) { 'SmartQueryTimeout' } else { 'ElevationFailed' }
            $results[$n].Message = "The administrator health read of $($Device[$n]) returned nothing, so its health is unknown."
            Write-Log "Administrator SMART read returned no data for '$($Device[$n])' ($($results[$n].Reason)), exit=$($native.ExitCode)" -Severity Warning
            continue
        }
        $results[$n].Success = $true
        $results[$n].Reason = $null
        $results[$n].Response = $native
        Write-Log "Administrator SMART read returned data for '$($Device[$n])', exit=$($native.ExitCode)" -Severity Success
    }
    return $results
}
