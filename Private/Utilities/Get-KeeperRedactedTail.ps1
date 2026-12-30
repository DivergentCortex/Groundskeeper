

function Get-KeeperRedactedTail {
    <#
    .SYNOPSIS
        Returns the last part of program output as one safe line for a log message.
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
        Program output can carry credentials, so the text is cleaned before it reaches a log.
        Line breaks and runs of white space become single spaces. A Bearer or Basic credential,
        the value after a name that contains token, secret, password, passwd, api key,
        authorization or credential, and any unbroken run of 32 or more letters, digits, plus
        signs, underscores or equals signs are replaced with a redaction marker, so paths and
        ordinary words stay readable. Text longer than MaxLength keeps its last MaxLength
        characters behind an ellipsis marker.
    .PARAMETER Text
        Program output. Empty or null returns an empty string.
    .PARAMETER MaxLength
        Most characters of the cleaned text kept from the end. The default is 400.
    .EXAMPLE
        Get-KeeperRedactedTail -Text "starting`napi_key=abc123 failed"

        Returns: starting api_key=<redacted> failed
    .OUTPUTS
        System.String
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text,

        [ValidateRange(1, 4000)]
        [int]$MaxLength = 400
    )

    if ([string]::IsNullOrWhiteSpace($Text)) { return '' }
    $clean = ($Text -replace '\s+', ' ').Trim()
    $clean = $clean -replace '(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]+', '$1 <redacted>'
    $clean = $clean -replace '(?i)\b([A-Za-z0-9_.-]*(?:token|secret|password|passwd|api[_-]?key|authorization|credential)[A-Za-z0-9_.-]*)\s*[:=]\s*\S+', '$1=<redacted>'
    $clean = $clean -replace '[A-Za-z0-9+_=]{32,}', '<redacted>'
    if ($clean.Length -gt $MaxLength) { $clean = '...' + $clean.Substring($clean.Length - $MaxLength) }
    return $clean
}
