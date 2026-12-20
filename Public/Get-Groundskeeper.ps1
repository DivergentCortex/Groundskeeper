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
        [ValidateSet('Claude','Raven','Codex','All')]
        [string[]]$Provider=@('All'),
        [string]$ConfigPath=(Join-Path (Join-Path $script:KeeperRoot 'Config') 'CacheRetentionRules.psd1')
    )

    $specific=$Plugins -or $Cache -or $Storage
    if (-not $specific) {
        Get-KeeperHealthReport -Provider $Provider -ConfigPath $ConfigPath
        return
    }
    $report=@(Get-KeeperHealthReport -Provider $Provider -ConfigPath $ConfigPath)
    if ($Plugins) { $report | Where-Object Section -eq 'Plugin health' }
    if ($Cache) { $report | Where-Object Section -eq 'Cache health' }
    if ($Storage) { $report | Where-Object Section -eq 'Storage health' }
}
