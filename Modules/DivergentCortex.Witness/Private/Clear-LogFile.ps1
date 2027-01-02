function Clear-LogFile {
    <#
    .SYNOPSIS
        Removes log files older than a specified age from a folder.

    .NOTES
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=
        -  Created on:    04/23/2023                                      -
        =  Author:        Curtis Leggett                                  =
        -  Copyright:     2026 Divergent Cortex                           -
        =  Organization:  Divergent Cortex                                =
        -  Version:       1.0.1                                           -
        =-=-                       =-=-=-=-=-=-=-=                     -=-=
        -       The witness is a ghost,                                   -
        =                      yet, somewhere,                            =
        -                             a file is remembering you.          -
        =-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=

    .DESCRIPTION
        Scans the target folder for *.log files whose LastWriteTime predates the
        MaxAgeDays cutoff and deletes them. Called automatically by Write-Log (once
        per session, gated by the cleanup sentinel) and by Finalize-Log. The shared
        sentinel ensures this never runs twice in one session.

    .PARAMETER LogFolder
        Path to the folder containing log files to evaluate.

    .PARAMETER MaxAgeDays
        Retention window in days. Files older than this threshold are deleted.
        Default: 7.

    .OUTPUTS
        None.

    .EXAMPLE
        Clear-LogFile -LogFolder 'C:\Logs' -MaxAgeDays 14

        Delete all *.log files in C:\Logs older than 14 days.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$LogFolder,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 365)]
        [int]$MaxAgeDays = 7
    )

    try {
        Write-Log "Listing logs in '$LogFolder' for $MaxAgeDays day retention" -Severity Verbose
        $logFiles = @(Get-ChildItem -LiteralPath $LogFolder -Filter '*.log' -File -ErrorAction Stop)
        Write-Log "Found $($logFiles.Count) logs in '$LogFolder'" -Severity Verbose
    }
    catch {
        Write-Log "Cannot list logs in '$LogFolder': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return
    }
    if (-not $logFiles) {
        Write-Log "No log files found in $LogFolder" -Severity Verbose
        return
    }

    $cutoff = (Get-Date).AddDays(-$MaxAgeDays)
    $expired = $logFiles | Where-Object { $_.LastWriteTime -lt $cutoff }

    if (-not $expired -or @($expired).Count -eq 0) {
        Write-Log "No logs older than $MaxAgeDays days - nothing to delete" -Severity Verbose
        return
    }

    Write-Log "Removing $(@($expired).Count) expired logs from '$LogFolder'" -Severity Info
    $deleted = 0
    foreach ($file in $expired) {
        try {
            Write-Log "Removing expired log '$($file.FullName)'" -Severity Verbose
            Remove-Item -LiteralPath $file.FullName -Force -ErrorAction Stop
            $deleted++
            Write-Log "Deleted '$($file.FullName)'" -Severity Verbose
        }
        catch {
            Write-Log "Failed to delete '$($file.FullName)': $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        }
    }

    if ($deleted -eq @($expired).Count) {
        Write-Log "Removed $deleted expired logs from '$LogFolder'" -Severity Success
    }
    else {
        Write-Log "Removed $deleted of $(@($expired).Count) expired logs from '$LogFolder'" -Severity Warning
    }
}
