

function Resolve-KeeperToolFolder {
    <#
    .SYNOPSIS
        Finds the folder a package tool keeps its cache in on this machine.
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
        Takes one tool rule of the catalog and asks, in this order: the tool itself, when its
        program is installed (Command and Arguments, with Parse naming the line to read when the
        program prints several folders); the environment variables the tool honours (Environment);
        and the folder the tool uses when nothing is set (Default, or DefaultWindows on Windows).
        The first folder that is a full path wins and Suffix is added to it, because the tool
        reports its root and the cache is a folder inside it. The program runs with a short time
        limit and its output is only read, never kept. Nothing is created or changed.
    .PARAMETER Rule
        One entry of the catalog ToolRules list.
    .PARAMETER TimeoutSeconds
        Longest wait for the tool to answer.
    .EXAMPLE
        Resolve-KeeperToolFolder -Rule $data.ToolRules[0]

        Returns the folder npm keeps its download cache in, and where that answer came from.
    .OUTPUTS
        PSCustomObject with Success, Folder, Source (Command, Environment or Default) and Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Rule,

        [ValidateRange(1, 600)]
        [int]$TimeoutSeconds = 20
    )

    $result = [pscustomobject]@{ Success = $false; Folder = $null; Source = $null; Reason = 'NoFolderKnown' }
    $suffix = if ($Rule.ContainsKey('Suffix')) {
        [string]$Rule['Suffix'] 
    }
    else {
        '' 
    }
    $id = [string]$Rule['Id']
    $root = $null
    $source = $null

    $command = if ($Rule.ContainsKey('Command')) {
        [string]$Rule['Command'] 
    }
    else {
        '' 
    }
    if (-not [string]::IsNullOrWhiteSpace($command)) {
        $program = $null
        try {
            Write-Log "Attempting ToolLookup for '$command' of '$id'" -Severity Verbose
            $program = Get-Command -Name $command -CommandType Application -ErrorAction Stop | Select-Object -First 1
            if ($program -and $program.Source) {
                Write-Log "ToolLookup found '$command' for '$id' at '$($program.Source)'" -Severity Verbose
            }
            else {
                Write-Log "ToolLookup returned no executable for '$command' of '$id'" -Severity Warning
                $program = $null
            }
        }
        catch [System.Management.Automation.CommandNotFoundException] {
            Write-Log "Optional program '$command' for '$id' is absent: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Verbose
        }
        catch {
            Write-Log "ToolLookup failed for '$command' of '$id': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
        if ($program) {
            $argumentList = @($Rule['Arguments'] | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
            $run = Invoke-KeeperNativeCommand -FilePath $program.Source -ArgumentList $argumentList -TimeoutSeconds $TimeoutSeconds -Label "$command $($argumentList -join ' ')"
            if ($run.Success) {
                $lines = @($run.StandardOutput -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                $answer = $null
                $parse = if ($Rule.ContainsKey('Parse')) {
                    [string]$Rule['Parse'] 
                }
                else {
                    '' 
                }
                if ($parse) {
                    $match = $lines | Where-Object { $_ -like "$parse*:*" } | Select-Object -First 1
                    if ($match) {
                        $answer = $match.Substring($match.IndexOf(':') + 1).Trim() 
                    }
                }
                elseif ($lines.Count -gt 0) {
                    $answer = $lines[$lines.Count - 1] 
                }
                if ($answer -and [System.IO.Path]::IsPathRooted($answer)) {
                    $root = $answer; $source = 'Command' 
                }
                else {
                    Write-Log "ToolLookup of '$id' got no folder from '$command': the answer was not a full path" -Severity Verbose 
                }
            }
        }
    }

    if (-not $root -and $Rule.ContainsKey('Environment')) {
        foreach ($name in @($Rule['Environment'])) {
            if ([string]::IsNullOrWhiteSpace([string]$name)) {
                continue 
            }
            $value = [System.Environment]::GetEnvironmentVariable([string]$name)
            if ($value -and [System.IO.Path]::IsPathRooted($value)) {
                $root = $value; $source = 'Environment'; break 
            }
        }
    }

    if (-not $root) {
        $default = if ($IsWindows -and $Rule.ContainsKey('DefaultWindows')) {
            [string]$Rule['DefaultWindows'] 
        }
        elseif ($Rule.ContainsKey('Default')) {
            [string]$Rule['Default'] 
        }
        else {
            '' 
        }
        $expanded = Expand-KeeperCatalogPath -Text $default
        if ($expanded.Success) {
            $root = $expanded.Path; $source = 'Default' 
        }
    }

    if ($root) {
        $candidate = $root
        if ($suffix) {
            try {
                Write-Log "Joining tool folder '$root' with '$suffix'" -Severity Verbose
                $candidate = Join-Path $root $suffix -ErrorAction Stop
                Write-Log "Joined tool location '$candidate'" -Severity Verbose
            }
            catch {
                $result.Reason = 'FolderInvalid'
                Write-Log "ToolLookup of '$id' failed joining '$root' and '$suffix': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
                return $result
            }
        }
        try {
            Write-Log "Resolving tool location '$candidate'" -Severity Verbose
            $result.Folder = [System.IO.Path]::GetFullPath($candidate).TrimEnd([char[]]@('/', '\'))
            $result.Source = $source
            $result.Success = $true
            $result.Reason = $null
            Write-Log "ToolLookup of '$id' found '$($result.Folder)' from $source" -Severity Verbose
        }
        catch {
            $result.Reason = 'FolderInvalid'
            Write-Log "ToolLookup of '$id' could not use '$root' with suffix '$suffix': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }
    return $result
}
