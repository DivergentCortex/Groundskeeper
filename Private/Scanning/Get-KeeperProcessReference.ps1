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

        A process is also reported as a seat when its program name, taken from the last part of
        argv[0] or of the executable link, is one of -SeatName. A seat may keep no path under the
        folder open, because a program can read its files into memory when it starts, so the
        paths above cannot show what it loaded. Its start time can: it loaded what the folder
        held when it started. SeatStartKnown is false when the start time could not be read.
    .PARAMETER ProcDirectory
        The /proc/<pid> folder.
    .PARAMETER RootPrefix
        Folder paths to look for, in every spelling a process might use.
    .PARAMETER SeatName
        Program names that count as a seat, such as tool.
    .PARAMETER BootTimeUtc
        When the machine booted; needed to turn a start tick count into a time.
    .EXAMPLE
        Get-KeeperProcessReference -ProcDirectory /proc/1234 -RootPrefix '/home/me/.cache/tool'

        Returns the paths process 1234 holds under that folder.
    .OUTPUTS
        PSCustomObject with Paths, Unreadable, ProgramName, AgentId, SeatName, SeatStartKnown,
        SeatStartUtc and SeatStartReason. It never logs, because it also runs inside pool
        runspaces where Write-Log does not exist.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ProcDirectory,

        [Parameter(Mandatory = $true)]
        [string[]]$RootPrefix,

        [string[]]$SeatName = @(),

        [datetime]$BootTimeUtc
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
    $agentId = $null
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

    # a seat started from a cache version keeps that path in its environment and hands it to its children
    try {
        foreach ($variable in [System.IO.File]::ReadAllText((Join-Path $ProcDirectory 'environ')).Split([char]0)) {
            $equals = $variable.IndexOf('=')
            if ($equals -ge 0) {
                & $keepIfUnderRoot $variable.Substring($equals + 1)
                if ($variable.Substring(0, $equals) -ceq 'LINCHMOOT_AGENT_ID') {
                    $agentId = $variable.Substring($equals + 1) 
                }
            }
        }
    }
    catch {
        if (Test-Path -LiteralPath $ProcDirectory) {
            $unreadable++ 
        }
    }

    $seat = $null
    $startKnown = $false
    $startUtc = $null
    $startReason = $null
    $programLabel = $null
    if ($held.Count -gt 0 -or $SeatName.Count -gt 0) {
        # a deleted executable reads as 'name (deleted)', and a launcher may add .exe or .js
        $programName = {
            param($path)
            if ([string]::IsNullOrEmpty($path)) {
                return '' 
            }
            $live = $path -replace ' \(deleted\)$', ''
            $leaf = [System.IO.Path]::GetFileName($live)
            return ($leaf -replace '\.(exe|js)$', '')
        }
        $names = @((& $programName ($argumentList | Select-Object -First 1)), (& $programName $exeTarget))
        $programLabel = @($names | Where-Object { $_ })[0]
        foreach ($candidate in $SeatName) {
            if ($names -contains $candidate) {
                $seat = $candidate; break 
            }
        }
        if ($null -ne $seat -and $PSBoundParameters.ContainsKey('BootTimeUtc')) {
            $start = Get-KeeperProcessStartTime -ProcDirectory $ProcDirectory -BootTimeUtc $BootTimeUtc
            $startKnown = $start.Success
            $startUtc = $start.StartUtc
            if (-not $start.Success) {
                $startReason = "$($start.Reason): $($start.Message)" 
            }
        }
    }

    return [pscustomobject]@{
        Paths           = @($held)
        Unreadable      = $unreadable
        ProgramName     = $programLabel
        AgentId         = $agentId
        SeatName        = $seat
        SeatStartKnown  = $startKnown
        SeatStartUtc    = $startUtc
        SeatStartReason = $startReason
    }
}
