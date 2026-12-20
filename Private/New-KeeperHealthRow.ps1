
function New-KeeperHealthRow {
    <#
    .SYNOPSIS
        Builds one health report record with the full shared property set.
    .DESCRIPTION
        Every health row carries the same fifteen properties whatever its section, so a
        consumer can sort or filter across sections. A property the caller does not supply is
        null. The record is typed for its section first, then for the shared report row, so a
        view can target one section without changing the record.
    .PARAMETER Section
        Plugin health, Cache health, Storage health or Clutter health.
    .EXAMPLE
        New-KeeperHealthRow -Section 'Storage health' -Status Healthy -Metric 'Free space' -Value 1GB -Unit bytes

        Returns a storage row with every other property null.
    .OUTPUTS
        PSCustomObject typed Groundskeeper.<Section>HealthRow and Groundskeeper.HealthReportRow.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Plugin health', 'Cache health', 'Storage health', 'Clutter health')]
        [string]$Section,
        $Provider,
        $Marketplace,
        $Plugin,
        $LocalVersion,
        $AvailableVersion,
        $Status,
        $Metric,
        $Value,
        $Unit,
        $Rule,
        $Path,
        $Mount,
        $MinimumFreeBytes,
        $Reason
    )

    $row = [ordered]@{ Section = $Section }
    foreach ($name in 'Provider', 'Marketplace', 'Plugin', 'LocalVersion', 'AvailableVersion', 'Status', 'Metric', 'Value', 'Unit', 'Rule', 'Path', 'Mount', 'MinimumFreeBytes', 'Reason') {
        $row[$name] = if ($PSBoundParameters.ContainsKey($name)) { $PSBoundParameters[$name] } else { $null }
    }
    $record = [pscustomobject]$row
    $record.PSObject.TypeNames.Insert(0, 'Groundskeeper.HealthReportRow')
    $record.PSObject.TypeNames.Insert(0, ('Groundskeeper.' + (($Section -split ' ')[0]) + 'HealthRow'))
    return $record
}
