function Get-Groundskeeper {
    <#
    .SYNOPSIS
        Reports Groundskeeper plugin, cache, and storage health.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [switch]$Plugins,
        [switch]$Cache,
        [switch]$Storage,
        [switch]$Clutter,
        [ValidateSet('Claude','Raven','Codex','Gemini','Grok','All')]
        [string[]]$Provider=@('All'),
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    Write-Log "Starting Get-Groundskeeper (providers=$($Provider -join ','), config='$ConfigPath')" -Severity Info
    $report=@(Get-KeeperHealthReport -Provider $Provider -ConfigPath $ConfigPath)
    $specific=$Plugins -or $Cache -or $Storage -or $Clutter
    $selected=@($report | Where-Object {
        -not $specific -or
        ($Plugins -and $_.Section -eq 'Plugin health') -or
        ($Cache -and $_.Section -eq 'Cache health') -or
        ($Storage -and $_.Section -eq 'Storage health') -or
        ($Clutter -and $_.Section -eq 'Clutter health')
    })
    $failed=@($selected | Where-Object { $_.Status -in 'Assessment failed','Assessment incomplete' }).Count
    $sections=@($selected | Group-Object Section | ForEach-Object { "$($_.Name)=$($_.Count)" }) -join ', '
    $selected
    if ($failed -eq 0) { Write-Log "Get-Groundskeeper completed: rows=$($selected.Count) ($sections)" -Severity Success }
    else { Write-Log "Get-Groundskeeper completed with failed assessments: rows=$($selected.Count), failed=$failed ($sections)" -Severity Warning }
}
