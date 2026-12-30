function Test-KeeperAccessDenied {
    <#
    .SYNOPSIS
        Tells a permission refusal apart from other errors.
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
        Checks the error category and every nested exception. On Linux .NET puts a plain
        IOException inside UnauthorizedAccessException, so the innermost one is not enough.
    .PARAMETER ErrorRecord
        Error caught by the caller.
    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param([Parameter(Mandatory)][System.Management.Automation.ErrorRecord]$ErrorRecord)

    $accessDeniedCode = -2147024891
    $denied = $ErrorRecord.CategoryInfo.Category -eq 'PermissionDenied'
    $exception = $ErrorRecord.Exception
    while (-not $denied -and $null -ne $exception) {
        $denied = $exception -is [UnauthorizedAccessException] -or $exception.HResult -eq $accessDeniedCode
        $exception = $exception.InnerException
    }
    Write-Log "Permission refusal: $denied ($($ErrorRecord.Exception.GetType().Name))" -Severity Verbose
    return $denied
}
