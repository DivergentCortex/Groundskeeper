function Test-KeeperPluginContentCurrent {
    <#
    .SYNOPSIS
        Tells whether an installed plugin copy holds the same content as its marketplace source.
    .DESCRIPTION
        Antigravity writes a plugin.json with only the plugin name when it imports or installs a
        plugin, so the installed copy has no version to compare. This compares content instead:
        every file the source ships under skills, agents, commands and hooks, plus its .mcp.json
        and hooks.json, must exist in the installed copy with the same SHA-256. Files the
        installer adds are allowed. Version control, cache and note folders are not part of the
        plugin and are skipped. A source with nothing to compare is not verified.
    .PARAMETER InstalledRoot
        The installed plugin folder, such as ~/.gemini/config/plugins/caledon.
    .PARAMETER SourceRoot
        The plugin folder in the registered marketplace.
    .EXAMPLE
        Test-KeeperPluginContentCurrent -InstalledRoot ~/.gemini/config/plugins/caledon -SourceRoot ~/projects/market/plugins/caledon

        Returns Current $true when every source file is present and identical in the installed copy.
    .OUTPUTS
        PSCustomObject with Success, Current, Checked, Missing, Different, FirstDifference, Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$InstalledRoot,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SourceRoot
    )

    $result = [pscustomobject]@{ Success = $false; Current = $false; Checked = 0; Missing = 0; Different = 0; FirstDifference = $null; Reason = 'PluginContentUnreadable' }
    $folders = 'skills', 'agents', 'commands', 'hooks'
    $loose = '.mcp.json', 'hooks.json'
    $skipped = '.git', '.remember', '__pycache__', '.pytest_cache', 'node_modules'
    $relative = [System.Collections.Generic.List[string]]::new()

    try {
        Write-Log "Attempting PluginContentList on '$SourceRoot'" -Severity Verbose
        foreach ($folder in $folders) {
            $directory = Join-Path $SourceRoot $folder
            if (-not (Test-Path -LiteralPath $directory -PathType Container)) { continue }
            foreach ($file in Get-ChildItem -LiteralPath $directory -Recurse -File -Force -ErrorAction Stop) {
                $path = [System.IO.Path]::GetRelativePath($SourceRoot, $file.FullName)
                if (@($path -split '[\\/]' | Where-Object { $skipped -contains $_ }).Count -eq 0) { $relative.Add($path) }
            }
        }
        foreach ($name in $loose) {
            if (Test-Path -LiteralPath (Join-Path $SourceRoot $name) -PathType Leaf) { $relative.Add($name) }
        }
        Write-Log "PluginContentList succeeded on '$SourceRoot': $($relative.Count) file(s) to compare" -Severity Verbose
    }
    catch {
        Write-Log "PluginContentList failed on '$SourceRoot': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }

    try {
        Write-Log "Attempting PluginContentCompare of '$InstalledRoot' against '$SourceRoot'" -Severity Verbose
        foreach ($path in $relative) {
            $result.Checked++
            $installedFile = Join-Path $InstalledRoot $path
            if (-not (Test-Path -LiteralPath $installedFile -PathType Leaf)) {
                $result.Missing++
                if (-not $result.FirstDifference) { $result.FirstDifference = $path }
                continue
            }
            $sourceHash = (Get-FileHash -LiteralPath (Join-Path $SourceRoot $path) -Algorithm SHA256 -ErrorAction Stop).Hash
            $installedHash = (Get-FileHash -LiteralPath $installedFile -Algorithm SHA256 -ErrorAction Stop).Hash
            if ($sourceHash -ne $installedHash) {
                $result.Different++
                if (-not $result.FirstDifference) { $result.FirstDifference = $path }
            }
        }
        $result.Success = $true
        $result.Current = $result.Checked -gt 0 -and $result.Missing -eq 0 -and $result.Different -eq 0
        $result.Reason = if ($result.Checked -eq 0) { 'NoComparableContent' } elseif ($result.Current) { 'ContentMatchesSource' } else { 'ContentDiffersFromSource' }
        Write-Log "PluginContentCompare of '$InstalledRoot' against '$SourceRoot': $($result.Checked) checked, $($result.Missing) missing, $($result.Different) different, first=$($result.FirstDifference)" -Severity Verbose
    }
    catch {
        $result.Reason = 'PluginContentUnreadable'
        Write-Log "PluginContentCompare failed on '$InstalledRoot': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    return $result
}
