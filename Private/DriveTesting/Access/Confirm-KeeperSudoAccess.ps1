function Confirm-KeeperSudoAccess {
    <#
    .SYNOPSIS
        Lets sudo check the password before a disk is opened.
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
        Runs sudo -v on the terminal. sudo shows its own prompt and errors, and the
        password never reaches PowerShell.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param()

    $process = $null
    $approved = $false
    try {
        Write-Log 'Asking sudo to confirm access' -Severity Info
        # nothing is redirected so prompts and retry messages stay visible
        $start = [Diagnostics.ProcessStartInfo]::new('/usr/bin/sudo', '-v')
        $start.UseShellExecute = $false
        $process = [Diagnostics.Process]::Start($start)
        $process.WaitForExit()
        $approved = $process.ExitCode -eq 0
        if ($approved) {
            Write-Log 'sudo confirmed access' -Severity Success
        }
        else {
            Write-Log "sudo refused access, exit=$($process.ExitCode)" -Severity Warning
        }
    }
    catch {
        Write-Log "sudo sign-in could not run: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
    }
    finally {
        if ($process) {
            $process.Dispose()
        }
    }
    return $approved
}
