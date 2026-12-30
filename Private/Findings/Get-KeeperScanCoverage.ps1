

function Get-KeeperScanCoverage {
    <#
    .SYNOPSIS
        States how much of the used drive space a scan accounted for and what likely holds the rest.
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
        Compares the bytes a scan found with the space the drives report as used and returns one
        record with the percent accounted for, the bytes that are not, and a sentence that names
        what can hold them: folders the scan could not open (the first few named), file system
        overhead such as reserved blocks, journals and snapshots, and files deleted while a program
        still holds them open. A scan that accounts for the used space says so and names no holders.
    .PARAMETER Scan
        The result of Get-KeeperDirectoryScan.
    .PARAMETER UsedBytes
        The used space the drives report for the scanned drives.
    .EXAMPLE
        Get-KeeperScanCoverage -Scan $scan -UsedBytes $used

        Returns the coverage record for the scan.
    .OUTPUTS
        PSCustomObject typed Groundskeeper.ScanCoverage and Groundskeeper.StorageRow with RecordType,
        Group, Name, SizeBytes (the bytes scanned), DriveUsedBytes, AccountedPercent, UnaccountedBytes,
        UnreadableCount, Holder, Status and Why.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Scan,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 9223372036854775807)]
        [long]$UsedBytes
    )

    $scanned = [long]$Scan.TotalBytes
    $percent = [math]::Round(100.0 * $scanned / $UsedBytes, 1)
    $left = [math]::Max([long]0, $UsedBytes - $scanned)
    $holder = [System.Collections.Generic.List[string]]::new()
    $unreadable = [int]$Scan.UnreadableCount
    if ($percent -lt 99) {
        $folder = @($Scan.Unreadable | Where-Object { $_.Operation -eq 'DirectoryList' } | ForEach-Object { [string]$_.Path } | Sort-Object { $_.Length } | Select-Object -First 4)
        if ($unreadable -gt 0) {
            $named = if ($folder.Count -gt 0) { " (for example $($folder -join ', '))" } else { '' }
            $holder.Add("$unreadable place(s) the scan could not open$named; run it with more rights to read them")
        }
        $holder.Add('file system overhead such as reserved blocks, journals and snapshots')
        $holder.Add('files deleted while a program still holds them open')
    }
    $sentence = "The scan accounts for $(Format-KeeperSize -DataValue $scanned) of the $(Format-KeeperSize -DataValue $UsedBytes) the drives report as used ($percent%)."
    if ($holder.Count -gt 0) { $sentence = "$sentence The other $(Format-KeeperSize -DataValue $left) can be held by: $($holder -join '; ')." }
    $record = [pscustomobject]@{
        RecordType       = 'ScanCoverage'
        Group            = 'Coverage'
        Name             = 'Accounted for'
        SizeBytes        = $scanned
        DriveUsedBytes   = $UsedBytes
        AccountedPercent = $percent
        UnaccountedBytes = $left
        UnreadableCount  = $unreadable
        Holder           = $holder.ToArray()
        AgeDays          = $null
        Status           = "$percent% of used"
        What             = $sentence
        IfGone           = ''
        Why              = $sentence
    }
    $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.ScanCoverage')
    $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.StorageRow')
    Write-Log "ScanCoverage accounted for $scanned of $UsedBytes used byte(s), $percent%, $unreadable unreadable place(s)" -Severity Verbose
    return $record
}
