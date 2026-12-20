function Get-KeeperManifestVersion {
    <#
    .SYNOPSIS
        Reads the version field of a plugin folder's manifest.
    .DESCRIPTION
        Tries each manifest path under the folder in order and returns the first non-empty version.
        A manifest that cannot be read or parsed stops the search and is reported in Reason.
    .PARAMETER Directory
        The plugin folder to read.
    .PARAMETER ManifestPath
        Manifest paths relative to the folder, in the order they are tried.
    .EXAMPLE
        Get-KeeperManifestVersion -Directory ~/.gemini/config/plugins/caledon -ManifestPath 'plugin.json', '.claude-plugin/plugin.json'

        Returns Version, ManifestPath and Reason for the first manifest that carries a version.
    .OUTPUTS
        PSCustomObject with Version, ManifestPath and Reason (null, SourceManifestUnreadable or SourceManifestInvalid).
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Directory,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$ManifestPath
    )

    $result = [pscustomobject]@{ Version = $null; ManifestPath = $null; Reason = $null }
    foreach ($relativePath in $ManifestPath) {
        $path = Join-Path $Directory $relativePath
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        try {
            Write-Log "Attempting PluginManifestRead on '$path'" -Severity Verbose
            $text = Get-Content -LiteralPath $path -Raw -ErrorAction Stop
            Write-Log "PluginManifestRead succeeded on '$path'" -Severity Verbose
        }
        catch {
            Write-Log "PluginManifestRead failed on '$path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $result.Reason = 'SourceManifestUnreadable'
            return $result
        }
        try {
            Write-Log "Attempting PluginManifestParse on '$path'" -Severity Verbose
            $manifest = ConvertFrom-Json -InputObject $text -ErrorAction Stop
            Write-Log "PluginManifestParse succeeded on '$path'" -Severity Verbose
        }
        catch {
            Write-Log "PluginManifestParse failed on '$path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $result.Reason = 'SourceManifestInvalid'
            return $result
        }
        if ($manifest.PSObject.Properties['version'] -and -not [string]::IsNullOrWhiteSpace([string]$manifest.version)) {
            $result.Version = [string]$manifest.version
            $result.ManifestPath = $path
            return $result
        }
    }
    return $result
}
