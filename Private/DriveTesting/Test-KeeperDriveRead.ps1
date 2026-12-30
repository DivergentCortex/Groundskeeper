function Test-KeeperDriveRead {
    <#
    .SYNOPSIS
        Reads a selected file repeatedly and compares its SHA-256 digest.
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
        Reads only the file named by the caller. It does not scan raw sectors or modify the file.
    .PARAMETER Path
        Existing file to read.
    .PARAMETER Passes
        Number of full reads to compare.
    .OUTPUTS
        One Groundskeeper.DriveTest record.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [ValidateRange(2, 10)]
        [int]$Passes = 2
    )

    $record = New-KeeperDriveTestRecord -TestMode Read -Path $Path -Reason ReadFailed
    $record.Status = 'Failed'
    $record.PassCount = $Passes

    $fullPath = $null
    try {
        Write-Log "Resolving read path '$Path'" -Severity Verbose
        $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not [System.IO.File]::Exists($fullPath)) {
            $record.Reason = 'FileNotFound'
            Write-Log "DriveRead refused '$fullPath': the target is not an existing file" -Severity Warning
            return $record
        }
        Write-Log "Resolved file '$fullPath'" -Severity Verbose
    }
    catch {
        $record.Reason = 'PathUnreadable'
        Write-Log "Resolve read path '$Path' failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $record
    }
    try {
        Write-Log "Inspecting read target '$fullPath'" -Severity Verbose
        $item = Get-Item -LiteralPath $fullPath -Force -ErrorAction Stop
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or
            ($IsLinux -and $item.UnixStat.ItemType -ne 'File')) {
            Write-Log "DriveRead refused '$fullPath' because it is linked or not a regular file" -Severity Warning
            $record.Reason = 'NotRegularFile'
            return $record
        }
        $record.SizeBytes = [long]$item.Length
        if ($record.SizeBytes -eq 0) {
            Write-Log "DriveRead refused empty file '$fullPath'" -Severity Warning
            $record.Reason = 'EmptyFile'
            return $record
        }
        Write-Log "Inspected '$fullPath', bytes=$($record.SizeBytes)" -Severity Verbose
    }
    catch {
        $record.Reason = 'PathUnreadable'
        Write-Log "DriveRead could not inspect '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $record
    }

    try {
        Write-Log "Attempting OpenReadStream on '$fullPath'" -Severity Verbose
        $stream = [System.IO.File]::Open($fullPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        Write-Log "OpenReadStream completed on '$fullPath'" -Severity Verbose
    }
    catch {
        Write-Log "OpenReadStream failed on '$fullPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $record
    }

    $hash = [System.Security.Cryptography.SHA256]::Create()
    $hashes = [System.Collections.Generic.List[string]]::new()
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $nextUpdate = 1
    $expectedTotal = [long]$record.SizeBytes * $Passes
    $readTotal = [long]0
    $buffer = [byte[]]::new(1MB)
    try {
        Write-Log "Attempting DriveRead on '$fullPath' for $Passes pass(es), $($record.SizeBytes) byte(s) per pass" -Severity Info
        for ($pass = 1; $pass -le $Passes; $pass++) {
            Write-Log "Reading pass $pass of $Passes on '$fullPath'" -Severity Verbose
            $hash.Initialize()
            $stream.Position = 0
            $passBytes = [long]0
            while ($passBytes -lt $record.SizeBytes) {
                $count = [int][math]::Min([long]$buffer.Length, ($record.SizeBytes - $passBytes))
                $read = $stream.Read($buffer, 0, $count)
                if ($read -eq 0) {
                    break
                }
                $null = $hash.TransformBlock($buffer, 0, $read, $buffer, 0)
                $passBytes += $read
                $readTotal += $read
                if ($timer.Elapsed.TotalSeconds -ge $nextUpdate) {
                    $nextUpdate = $timer.Elapsed.TotalSeconds + 1
                    $eta = [math]::Min([int]::MaxValue, $timer.Elapsed.TotalSeconds * ($expectedTotal - $readTotal) / $readTotal)
                    Write-Progress -Id 4 -Activity 'Reading drive test file' -Status "Pass $pass of $Passes, $([math]::Floor($readTotal / 1MB)) of $([math]::Ceiling($expectedTotal / 1MB)) MiB read" -PercentComplete (100 * $readTotal / $expectedTotal) -SecondsRemaining ([int]$eta)
                }
            }
            $null = $hash.TransformFinalBlock([byte[]]::new(0), 0, 0)
            $hashes.Add([System.BitConverter]::ToString($hash.Hash).Replace('-', ''))
            if ($passBytes -ne $record.SizeBytes -or $stream.Length -ne $record.SizeBytes) {
                $record.Reason = 'FileSizeChangedDuringRead'
                break
            }
            Write-Log "Completed pass $pass on '$fullPath', bytes=$passBytes" -Severity Verbose
        }
        if ($hashes.Count -gt 0) {
            $record.ExpectedHash = $hashes[0]
            $record.ObservedHash = $hashes[$hashes.Count - 1]
        }
        $record.Stable = ($record.Reason -ne 'FileSizeChangedDuringRead') -and ($readTotal -eq $expectedTotal) -and ($hashes.Count -eq $Passes) -and (@($hashes | Select-Object -Unique).Count -eq 1)
        if ($record.Stable) {
            $record.Status = 'Passed'
            $record.Success = $true
            $record.Reason = $null
            $record.Message = "All $Passes reads returned the same data. Repeat reads can be answered from memory, so this does not prove the drive was read every time."
            Write-Log "Matched $Passes passes on '$fullPath', bytes=$readTotal" -Severity Verbose
        }
        elseif ($record.Reason -ne 'FileSizeChangedDuringRead') {
            $record.Reason = 'ContentChangedBetweenReads'
            Write-Log "DriveRead detected different content on '$fullPath': $($hashes.Count) pass(es), $readTotal byte(s) read" -Severity Warning
        }
        else {
            Write-Log "DriveRead detected a size change on '$fullPath': expected $($record.SizeBytes) byte(s) per pass, read $readTotal byte(s) across $($hashes.Count) pass(es)" -Severity Warning
        }
    }
    catch {
        $record.Reason = 'ReadFailed'
        Write-Log "DriveRead failed on '$fullPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        $record.BytesRead = $readTotal
        $hash.Dispose()
        $stream.Dispose()
        $record.DurationMilliseconds = $timer.ElapsedMilliseconds
        Write-Progress -Id 4 -Activity 'Reading drive test file' -Completed
    }
    return $record
}
