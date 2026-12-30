function Remove-KeeperDriveTestFile {
    <#
    .SYNOPSIS
        Removes one verified drive test file.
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
        Refuses links, unexpected lengths and changed random prefixes. The caller
        checks the volume identity before cleanup after a USB reconnect.
    .PARAMETER Path
        Exact path created by this invocation.
    .PARAMETER Length
        Expected file length in bytes.
    .PARAMETER Prefix
        First 32 random bytes retained in memory as base64.
    .OUTPUTS
        Success and Reason for this file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][long]$Length,
        [AllowNull()][string]$Prefix
    )

    $result = [pscustomobject]@{ Success = $false; Reason = 'OwnershipUnverified' }
    if (-not $Prefix -or -not (Test-KeeperTestBoundary -Path $Path).Allowed) {
        Write-Log "Refused cleanup of '$Path' without ownership evidence or an allowed path" -Severity Warning
        return $result
    }
    try {
        Write-Log "Attempting CheckTestFile on '$Path'" -Severity Verbose
        $info = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
        if ($info.Length -ne $Length -or ($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -or
            ($IsLinux -and $info.UnixStat.ItemType -ne 'File')) {
            Write-Log "Preserved changed file '$Path', expected $Length bytes" -Severity Warning
            return $result
        }
        Write-Log "CheckTestFile completed on '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "CheckTestFile failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    try {
        Write-Log "Attempting OpenOwnershipCheck on '$Path'" -Severity Verbose
        $check = [System.IO.File]::OpenRead($Path)
        Write-Log "OpenOwnershipCheck completed on '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "OpenOwnershipCheck failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    try {
        Write-Log "Attempting VerifyTestPrefix on '$Path'" -Severity Verbose
        $header = [byte[]]::new(32)
        if ($check.Read($header, 0, 32) -ne 32 -or [Convert]::ToBase64String($header) -cne $Prefix) {
            Write-Log "Preserved '$Path' because the original test prefix did not match" -Severity Warning
            return $result
        }
        Write-Log "VerifyTestPrefix completed on '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "VerifyTestPrefix failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    finally {
        try {
            Write-Log "Attempting CloseOwnershipCheck on '$Path'" -Severity Verbose
            $check.Dispose()
            Write-Log "CloseOwnershipCheck completed on '$Path'" -Severity Verbose
        }
        catch {
            Write-Log "CloseOwnershipCheck failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            $result.Reason = 'CloseFailed'
        }
    }
    if ($result.Reason -eq 'CloseFailed') {
        return $result
    }
    $result.Reason = 'DeleteFailed'
    try {
        Write-Log "Attempting RemoveTestFile on '$Path'" -Severity Verbose
        [System.IO.File]::Delete($Path)
        if ([System.IO.File]::Exists($Path)) {
            Write-Log "Test file '$Path' remains after deletion" -Severity Warning
            return $result
        }
        Write-Log "RemoveTestFile completed on '$Path'" -Severity Verbose
    }
    catch {
        Write-Log "RemoveTestFile failed on '$Path': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return $result
    }
    $result.Success = $true
    $result.Reason = $null
    return $result
}
