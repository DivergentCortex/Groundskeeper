function Get-KeeperPrivilege {
    <#
    .SYNOPSIS
        Reports whether this process is an administrator and how it could ask to be one.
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
        Checks the current account without requesting anything.
    .OUTPUTS
        Elevated and Method. Method is sudo, Windows UAC or null.
    #>
    [CmdletBinding()]
    param()

    $state = [pscustomobject]@{ Elevated = $false; Method = $null }
    if ($IsLinux) {
        $state.Elevated = [Environment]::UserName -eq 'root'
        if ([IO.File]::Exists('/usr/bin/sudo')) {
            $state.Method = 'sudo'
        }
    }
    elseif ($IsWindows) {
        try {
            Write-Log 'Checking Windows administrator membership' -Severity Verbose
            $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
            $state.Elevated = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
            $state.Method = 'Windows UAC'
        }
        catch {
            Write-Log "Windows administrator check failed: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }
    Write-Log "Administrator state: elevated=$($state.Elevated), method=$($state.Method)" -Severity Verbose
    return $state
}
