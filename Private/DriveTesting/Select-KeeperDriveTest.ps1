function Select-KeeperDriveTest {
    <#
    .SYNOPSIS
        Offers read-only testing for one or all detected drives.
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
        Returns the selected inventory records and mode. Empty input cancels.
    .PARAMETER Drive
        Physical disk inventory in display order.
    .PARAMETER All
        Select every drive without prompting.
    .PARAMETER SurfaceScan
        Choose sequential reads instead of asking for a test.
    .OUTPUTS
        Success, Reason, Mode and Drive.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Drive,
        [switch]$All,
        [switch]$SurfaceScan
    )

    $selection = [pscustomobject]@{ Success = $false; Reason = 'Cancelled'; Mode = 'Health'; Drive = @() }
    if ($All) {
        $selection.Drive = $Drive
    }
    else {
        Write-Host 'Which drive do you want to check? Match the model and size below.'
        Write-Host 'These checks only read from the selected drives.'
        for ($i = 0; $i -lt $Drive.Count; $i++) {
            $disk = $Drive[$i]
            $size = if ($disk.SizeBytes -gt 0) { '{0:N1} GiB' -f ($disk.SizeBytes / 1GB) } else { 'size unknown' }
            $model = if ($disk.Model) { $disk.Model } else { $disk.Name }
            Write-Host ('  [{0}] {1}  {2}  {3}  {4}' -f ($i + 1), $disk.Device, $model, $disk.BusType, $size)
        }
        while (-not $selection.Drive.Count) {
            try {
                Write-Log "Requesting selection from $($Drive.Count) drives" -Severity Verbose
                $answer = Read-Host 'Choose a number, [A]ll or [Q]uit' -ErrorAction Stop
                Write-Log 'Received drive selection' -Severity Verbose
            }
            catch {
                Write-Log "Drive selection failed for $($Drive.Count) disks: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                $selection.Reason = 'InputUnavailable'
                return $selection
            }
            $answer = ([string]$answer).Trim()
            $index = 0
            if (-not $answer -or $answer -in 'q','quit') {
                return $selection
            }
            if ($answer -in 'a','all') {
                $selection.Drive = $Drive
            }
            elseif ([int]::TryParse($answer, [ref]$index) -and $index -ge 1 -and $index -le $Drive.Count) {
                $selection.Drive = @($Drive[$index - 1])
            }
            else {
                Write-Log "Choose a drive number from 1 to $($Drive.Count), A or Q" -Severity Warning -WriteBackToHost $true
            }
        }
    }

    if ($SurfaceScan) {
        $selection.Mode = 'SurfaceScan'
    }
    elseif (-not $All) {
        Write-Host ""
        Write-Host "Selected drives  $($selection.Drive.Device -join ', ')"
        Write-Host 'If access is denied, you can approve a read-only retry with sudo or Windows UAC.'
        Write-Host 'What do you want to find out?'
        Write-Host ''
        Write-Host '  [H] Is the drive reporting problems?  Health report'
        Write-Host '      Start here if you are unsure. This quick check looks for warnings'
        Write-Host '      about errors, wear or temperature. It does not read every part of the drive.'
        Write-Host '      Unknown means the drive did not provide enough information.'
        Write-Host ''
        Write-Host '  [S] Can the computer read the entire drive?  Surface scan'
        Write-Host '      Use this to investigate read errors or files that fail to copy.'
        Write-Host '      It reads each selected drive until the end or the first error.'
        Write-Host '      This can take hours and stress a failing drive. Back up important files first.'
        Write-Host ''
        while ($true) {
            try {
                Write-Log "Requesting read-only test for $($selection.Drive.Count) drives" -Severity Verbose
                $mode = Read-Host 'Enter H for health report, S for surface scan, or Q to quit' -ErrorAction Stop
                Write-Log 'Received drive test selection' -Severity Verbose
            }
            catch {
                Write-Log "Test selection failed for $($selection.Drive.Count) drives: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                $selection.Reason = 'InputUnavailable'
                return $selection
            }
            $mode = ([string]$mode).Trim()
            if (-not $mode -or $mode -in 'q','quit') {
                return $selection
            }
            if ($mode -in 's','surface','surface scan','2') {
                $selection.Mode = 'SurfaceScan'
                break
            }
            if ($mode -in 'h','health','health report','1') {
                break
            }
            Write-Log 'Choose H for a quick check, S for a full read, or Q to quit.' -Severity Warning -WriteBackToHost $true
        }
    }
    $selection.Success = $true
    $selection.Reason = $null
    Write-Log "Selected $($selection.Mode) for $($selection.Drive.Device -join ', ')" -Severity Verbose
    return $selection
}
