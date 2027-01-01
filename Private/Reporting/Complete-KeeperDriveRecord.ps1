function Complete-KeeperDriveRecord {
    <#
    .SYNOPSIS
        Adds the plain message and the display type to a drive record.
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
        Runs once per record as it leaves a public command. The type name selects the short
        table in DivergentCortex.Groundskeeper.Format.ps1xml. Every property stays on the record. A message
        written by the check itself is kept.
    .PARAMETER Record
        Drive test or drive health record.
    .PARAMETER TypeName
        Type name from DivergentCortex.Groundskeeper.Format.ps1xml.
    .OUTPUTS
        The same record.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]$Record,
        [Parameter(Mandatory)][ValidateSet('Groundskeeper.DriveTest', 'Groundskeeper.DriveHealth')][string]$TypeName
    )

    process {
        if (-not $Record.Message) {
            $target = if ($Record.Path) { $Record.Path } else { $Record.Device }
            $message = if ($Record.Reason) {
                Get-KeeperReasonText -Reason $Record.Reason -Target $target
            }
            elseif ($TypeName -eq 'Groundskeeper.DriveTest') {
                if ($Record.Success) { "$target passed." } else { "$target did not pass." }
            }
            elseif ($Record.HealthStatus -eq 'Healthy') {
                'The drive reports no problems.'
            }
            elseif ($Record.HealthStatus -eq 'Unknown') {
                'The system did not provide a health status for this drive.'
            }
            else {
                "The system reports this drive as $($Record.HealthStatus). Back up your files."
            }
            if (-not $Record.PSObject.Properties['Message']) {
                $Record | Add-Member -NotePropertyName Message -NotePropertyValue $null
            }
            $Record.Message = $message
        }
        $Record.PSObject.TypeNames.Insert(0, $TypeName)
        $Record
    }
}
