
function Test-KeeperTestBoundary {
    <#
    .SYNOPSIS
        Says whether a Pester run is active and whether a path lies inside that run's test folder.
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
        A run is a Pester run when a Pester.psm1 frame is on the call stack. While it is, file
        changes are allowed only inside that run's TestDrive. Paths through symbolic links and
        junctions are refused so a test cannot reach outside its fixture. Outside a Pester run
        every path is allowed. Inside one with no TestDrive, no path is allowed.
    .PARAMETER Path
        The file or folder about to be changed.
    .EXAMPLE
        Test-KeeperTestBoundary -Path $folder

        Returns UnderTest, Root and Allowed for the folder.
    .OUTPUTS
        PSCustomObject with UnderTest, Root, Allowed.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )

    $underTest = @(Get-PSCallStack | Where-Object { $_.ScriptName -and $_.ScriptName -match '[\\/]Pester\.psm1$' }).Count -gt 0
    $root = ''
    $allowed = $true
    if ($underTest) {
        $drive = Get-PSDrive -Name TestDrive -ErrorAction SilentlyContinue
        $allowed = $false
        if ($null -ne $drive -and $drive.Root) {
            $root = [System.IO.Path]::GetFullPath([string]$drive.Root).TrimEnd('/', '\') + [System.IO.Path]::DirectorySeparatorChar
            $full = [System.IO.Path]::GetFullPath($Path)
            $comparison = if ($IsLinux -or $IsMacOS) {
                [System.StringComparison]::Ordinal 
            }
            else {
                [System.StringComparison]::OrdinalIgnoreCase 
            }
            $allowed = $full.StartsWith($root, $comparison) -or ($full.TrimEnd('/', '\') + [System.IO.Path]::DirectorySeparatorChar).Equals($root, $comparison)
            if ($allowed) {
                $rootWithoutSeparator = $root.TrimEnd('/', '\')
                $current = if ([System.IO.Directory]::Exists($full)) {
                    $full 
                }
                else {
                    [System.IO.Path]::GetDirectoryName($full) 
                }
                while ($current -and ($current.StartsWith($root, $comparison) -or $current.Equals($rootWithoutSeparator, $comparison))) {
                    $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
                    if ($null -eq $item) {
                        if ([System.IO.Directory]::Exists($current) -or [System.IO.File]::Exists($current)) {
                            $allowed = $false
                            break
                        }
                        $current = [System.IO.Path]::GetDirectoryName($current)
                        continue
                    }
                    if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
                        $allowed = $false
                        break
                    }
                    if ($current.Equals($rootWithoutSeparator, $comparison)) {
                        break 
                    }
                    $current = [System.IO.Path]::GetDirectoryName($current)
                }
            }
        }
    }
    [pscustomobject]@{ UnderTest = $underTest; Root = $root; Allowed = $allowed }
}
