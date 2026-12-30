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

    $bufferSize = 1048576
    $progressId = 4
    $progressIntervalSeconds = 1
    $record = [pscustomobject]@{
        RecordType           = 'DriveTest'
        TestMode             = 'Read'
        Path                 = $Path
        Status               = 'Failed'
        Success              = $false
        PassCount            = $Passes
        SizeBytes            = [long]0
        BytesWritten         = [long]0
        BytesRead            = [long]0
        ExpectedHash         = $null
        ObservedHash         = $null
        Stable               = $false
        TemporaryFilePath    = $null
        TemporaryFileRemoved = $null
        DurationMilliseconds = [long]0
        Reason               = 'ReadFailed'
    }

    $fullPath = $null
    try {
        $fullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        if (-not [System.IO.File]::Exists($fullPath)) {
            $record.Reason = 'FileNotFound'
            Write-Log "DriveRead refused '$fullPath': the target is not an existing file" -Severity Warning
            return $record
        }
        $item = Get-Item -LiteralPath $fullPath -Force -ErrorAction Stop
        if (($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or
            ($IsLinux -and $item.UnixStat.ItemType -ne 'File')) {
            $record.Reason = 'NotRegularFile'
            return $record
        }
        $record.SizeBytes = [long]$item.Length
        if ($record.SizeBytes -eq 0) {
            $record.Reason = 'EmptyFile'
            return $record
        }
    }
    catch {
        $record.Reason = 'PathUnreadable'
        Write-Log "DriveRead could not resolve '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $record
    }

    $stream = $null
    $hash = $null
    $hashes = [System.Collections.Generic.List[string]]::new()
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    $lastProgress = [double]0
    $progressShown = $false
    $expectedTotal = [long]$record.SizeBytes * $Passes
    $readTotal = [long]0
    $buffer = [byte[]]::new($bufferSize)
    try {
        Write-Log "Attempting DriveRead on '$fullPath' for $Passes pass(es), $($record.SizeBytes) byte(s) per pass" -Severity Info
        $stream = [System.IO.File]::Open($fullPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
        $hash = [System.Security.Cryptography.SHA256]::Create()
        for ($pass = 1; $pass -le $Passes; $pass++) {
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
                if ($timer.Elapsed.TotalSeconds -ge ($lastProgress + $progressIntervalSeconds)) {
                    $lastProgress = $timer.Elapsed.TotalSeconds
                    $percent = if ($expectedTotal -gt 0) {
                        [int][math]::Min(99, 100 * $readTotal / $expectedTotal) 
                    }
                    else {
                        99 
                    }
                    $remaining = if ($readTotal -gt 0) {
                        [int][math]::Max(0, $timer.Elapsed.TotalSeconds * ($expectedTotal - $readTotal) / $readTotal) 
                    }
                    else {
                        -1 
                    }
                    try {
                        Write-Progress -Id $progressId -Activity 'Reading drive test file' -Status "Pass $pass of $Passes, $readTotal byte(s) read" -PercentComplete $percent -SecondsRemaining $remaining -ErrorAction Stop
                        $progressShown = $true
                    }
                    catch {
                        Write-Log "DriveRead progress failed for '$fullPath': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                        $progressIntervalSeconds = [double]::MaxValue
                    }
                }
            }
            $null = $hash.TransformFinalBlock([byte[]]::new(0), 0, 0)
            $hashes.Add([System.BitConverter]::ToString($hash.Hash).Replace('-', ''))
            if ($passBytes -ne $record.SizeBytes -or $stream.Length -ne $record.SizeBytes) {
                $record.Reason = 'FileSizeChangedDuringRead'
                break
            }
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
            Write-Log "DriveRead succeeded on '$fullPath': $Passes matching pass(es), $readTotal byte(s) read, SHA256=$($record.ObservedHash)" -Severity Success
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
        if ($null -ne $hash) {
            $hash.Dispose() 
        }
        if ($null -ne $stream) {
            $stream.Dispose() 
        }
        $timer.Stop()
        $record.DurationMilliseconds = [long]$timer.ElapsedMilliseconds
        if ($progressShown) {
            try {
                Write-Progress -Id $progressId -Activity 'Reading drive test file' -Completed -ErrorAction Stop 
            }
            catch {
                Write-Log "DriveRead could not close progress for '$fullPath': $($_.Exception.Message)" -Severity Warning 
            }
        }
    }
    return $record
}
