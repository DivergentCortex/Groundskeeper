
function Test-KeeperTestBoundary {
    <#
    .SYNOPSIS
        Says whether a Pester run is active and whether a path lies inside that run's test folder.
    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Author:        Curtis Leggett                                  -
        =  Copyright:     2026 Divergent Cortex                           =
        -  Organization:  Divergent Cortex                                -
        =  Version:       See docs/CHANGELOG.md                           =
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -  it is not water they seek, but the truth beneath the trees     -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
    .DESCRIPTION
        A run is a Pester run when a Pester.psm1 frame is on the call stack. While it is, the only
        place a delete may touch is inside the TestDrive of that run: every function that removes
        files asks this one first, so a test that forgets its fixture cannot empty the real caches
        of the machine it runs on. Outside a Pester run every path is allowed. Inside one with no
        TestDrive, no path is allowed.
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
            $comparison = if ($IsLinux -or $IsMacOS) { [System.StringComparison]::Ordinal } else { [System.StringComparison]::OrdinalIgnoreCase }
            $allowed = $full.StartsWith($root, $comparison) -or ($full.TrimEnd('/', '\') + [System.IO.Path]::DirectorySeparatorChar).Equals($root, $comparison)
        }
    }
    [pscustomobject]@{ UnderTest = $underTest; Root = $root; Allowed = $allowed }
}
