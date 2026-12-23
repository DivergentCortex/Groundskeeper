function ConvertTo-WitnessRedactedText {
    <#
    .SYNOPSIS
        Removes credential-shaped substrings from text, keeping everything else.

    .DESCRIPTION
        Credential redaction applied to every Write-Log message. Each match becomes
        [REDACTED]; a URL keeps its scheme (and user, for the user:secret form). Idempotent.

        Same patterns and replacement text as py/pylogger/redaction.py, so a line redacted in
        any language logger reads identically. Shapes: GitHub tokens (classic and
        fine-grained), AWS access key ids, Slack tokens, PEM private keys (header and body),
        inline bearer headers, and credentials embedded in a URL (user:secret@host and the
        single-field token@host form). The patterns are built on the first call and kept
        for the life of the module.

        KNOWN FALSE POSITIVE, accepted deliberately: the AWS rule matches the vendor's own
        published example key.

        A failed redaction reports through Write-WitnessFailureLine and returns
        [REDACTION FAILED], never the unredacted text. This function never throws.

    .PARAMETER Text
        The text to redact. An empty string is returned unchanged.

    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    try {
        # built once then reused
        if (-not (Get-Variable -Name WitnessSecretValueRegex -Scope Script -ErrorAction SilentlyContinue)) {
            $script:WitnessRedacted = '[REDACTED]'

            $script:WitnessSecretValueRegex = [regex]::new(
                '(?:gh[pousr]_[A-Za-z0-9]{16,}' +
                '|github_pat_[A-Za-z0-9_]{20,}' +
                '|AKIA[0-9A-Z]{16}' +
                '|xox[baprs]-[A-Za-z0-9-]{10,}' +
                '|-----BEGIN[ A-Z]*PRIVATE KEY(?:-----[^-]{0,4096})?' +
                '|Bearer\s+[A-Za-z0-9._~+/-]{20,})',
                [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)

            # a bounded scheme keeps matching linear
            $script:WitnessUrlScheme = '[a-zA-Z][a-zA-Z0-9+.\-]{0,31}://'
            $script:WitnessUrlCredentialRegex = [regex]::new(
                '(' + $script:WitnessUrlScheme + ')([^/\s:@]+):([^/\s@]+)@',
                [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
            $script:WitnessUrlTokenRegex = [regex]::new(
                '(' + $script:WitnessUrlScheme + ')([^/\s:@]{20,})@',
                [System.Text.RegularExpressions.RegexOptions]::CultureInvariant)
        }

        $withoutUrlCredentials = $script:WitnessUrlCredentialRegex.Replace($Text, '${1}${2}:[REDACTED]@')
        $withoutUrlTokens = $script:WitnessUrlTokenRegex.Replace($withoutUrlCredentials, '${1}[REDACTED]@')
        return $script:WitnessSecretValueRegex.Replace($withoutUrlTokens, $script:WitnessRedacted)
    }
    catch {
        $failure = "Write-Log: redaction failed, message withheld: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)"
    }

    # the guard stops a redacted failure line looping
    $reporting = Get-Variable -Name WitnessRedactionReporting -Scope Script -ValueOnly -ErrorAction SilentlyContinue
    if (-not $reporting) {
        $script:WitnessRedactionReporting = $true
        Write-WitnessFailureLine -LogPath $script:WitnessLogFilePath -Message $failure
        $script:WitnessRedactionReporting = $false
    }
    # the raw text never reaches a sink
    return '[REDACTION FAILED]'
}
