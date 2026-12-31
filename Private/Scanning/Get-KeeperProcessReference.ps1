function Get-KeeperProcessReference {
    <#
    .SYNOPSIS
        Lists the strings one Linux process holds that mention any of the given folders.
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
        Reads, from one /proc/<pid> folder, the working directory, the executable, every open
        file descriptor, the mapped files, the command line arguments and the environment, and
        keeps the ones that contain any -RootPrefix text. A process that exits mid-read is not a
        failure. A read the user is not allowed to make counts in Unreadable. Nothing is logged
        per process; the caller reports the totals.
    .PARAMETER ProcDirectory
        The /proc/<pid> folder.
    .PARAMETER RootPrefix
        Folder paths to look for, in every spelling a process might use.
    .EXAMPLE
        Get-KeeperProcessReference -ProcDirectory /proc/1234 -RootPrefix '/home/me/.cache/tool'

        Returns the paths process 1234 holds under that folder.
    .OUTPUTS
        PSCustomObject with Paths, Unreadable and ProgramName. It never logs, because it also
        runs inside pool runspaces where Write-Log does not exist.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ProcDirectory,

        [Parameter(Mandatory = $true)]
        [string[]]$RootPrefix
    )

    $held = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
    $unreadable = 0
    $keepIfUnderRoot = {
        param($text)
        if ([string]::IsNullOrEmpty($text)) {
            return 
        }
        foreach ($prefix in $RootPrefix) {
            if ($text.IndexOf($prefix, [System.StringComparison]::Ordinal) -ge 0) {
                [void]$held.Add($text)
                return
            }
        }
    }

    $exeTarget = $null
    $argumentList = @()
    foreach ($linkName in @('cwd', 'exe')) {
        try {
            $target = [System.IO.FileInfo]::new((Join-Path $ProcDirectory $linkName)).LinkTarget
            if ($linkName -eq 'exe') {
                $exeTarget = $target 
            }
            & $keepIfUnderRoot $target
        }
        catch {
            if (Test-Path -LiteralPath $ProcDirectory) {
                $unreadable++ 
            }
        }
    }

    $descriptors = @()
    try {
        $descriptors = [System.IO.Directory]::GetFileSystemEntries((Join-Path $ProcDirectory 'fd'))
    }
    catch {
        if (Test-Path -LiteralPath $ProcDirectory) {
            $unreadable++ 
        }
    }
    foreach ($descriptor in $descriptors) {
        try {
            & $keepIfUnderRoot ([System.IO.FileInfo]::new($descriptor).LinkTarget)
        }
        catch {
            # a descriptor closes between the listing and the read
            continue
        }
    }

    try {
        foreach ($line in [System.IO.File]::ReadLines((Join-Path $ProcDirectory 'maps'))) {
            $slash = $line.IndexOf('/')
            if ($slash -ge 0) {
                & $keepIfUnderRoot $line.Substring($slash)
            }
        }
    }
    catch {
        if (Test-Path -LiteralPath $ProcDirectory) {
            $unreadable++ 
        }
    }

    try {
        $argumentList = @([System.IO.File]::ReadAllText((Join-Path $ProcDirectory 'cmdline')).Split([char]0))
        foreach ($argument in $argumentList) {
            & $keepIfUnderRoot $argument
        }
    }
    catch {
        if (Test-Path -LiteralPath $ProcDirectory) {
            $unreadable++ 
        }
    }

    # a program can point at a folder through its environment without holding a file open there
    try {
        foreach ($variable in [System.IO.File]::ReadAllText((Join-Path $ProcDirectory 'environ')).Split([char]0)) {
            $equals = $variable.IndexOf('=')
            if ($equals -ge 0) {
                & $keepIfUnderRoot $variable.Substring($equals + 1)
            }
        }
    }
    catch {
        if (Test-Path -LiteralPath $ProcDirectory) {
            $unreadable++ 
        }
    }

    $program = @(@($argumentList)[0], $exeTarget) | Where-Object { $_ } | Select-Object -First 1
    return [pscustomobject]@{
        Paths       = @($held)
        Unreadable  = $unreadable
        # a deleted executable reads as 'name (deleted)'
        ProgramName = if ($program) { [System.IO.Path]::GetFileName(($program -replace ' \(deleted\)$', '')) } else { $null }
    }
}
