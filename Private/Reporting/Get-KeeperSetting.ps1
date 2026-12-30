function Get-KeeperSetting {
    <#
    .SYNOPSIS
        Reads Config/Settings.psd1 and fills every missing setting with its default.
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
        The settings file is optional. A missing file gives the defaults; a file that cannot be read
        or holds a setting of the wrong kind is logged as a warning and the default is used for it, so
        the caller always gets a usable value. Unknown names in the file are ignored.
    .PARAMETER SettingsPath
        The settings file. The default is Config/Settings.psd1 in the module folder.
    .EXAMPLE
        (Get-KeeperSetting).Setting.ReportFolder

        Returns the folder name the HTML report uses when -OutFile is not given.
    .EXAMPLE
        (Get-KeeperSetting).Setting.ConsoleLog

        Returns Off, or On when the log lines also print on screen.
    .OUTPUTS
        PSCustomObject with Success, Setting (hashtable), Source, Reason, ExceptionType, Message, ExitCode.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath = (Join-Path (Join-Path $script:KeeperRoot 'Config') 'Settings.psd1')
    )

    $outcome = {
        param($success, $setting, $source, $reason, $exception, $code)
        [pscustomobject]@{
            Success       = $success
            Setting       = $setting
            Source        = $source
            Reason        = $reason
            ExceptionType = if ($exception) {
                $exception.Exception.GetType().Name 
            }
            else {
                $null 
            }
            Message       = if ($exception) {
                $exception.Exception.Message 
            }
            else {
                $reason 
            }
            ExitCode      = $code
        }
    }
    $setting = @{ ReportFolder = 'reports'; ConsoleLog = 'Off' }
    if (-not (Test-Path -LiteralPath $SettingsPath -PathType Leaf)) {
        Write-Log "Settings file '$SettingsPath' not found, using the defaults" -Severity Verbose
        return (& $outcome $true $setting 'Default' $null $null 0)
    }
    $data = $null
    try {
        Write-Log "Attempting SettingsRead on '$SettingsPath'" -Severity Verbose
        $data = Import-PowerShellDataFile -LiteralPath $SettingsPath -ErrorAction Stop
        Write-Log "SettingsRead succeeded on '$SettingsPath'" -Severity Verbose
    }
    catch {
        Write-Log "SettingsRead failed on '$SettingsPath', using the defaults: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return (& $outcome $false $setting 'Default' 'SettingsUnreadable' $_ (Get-WindowsErrorCode -Exception $_))
    }
    $reason = $null
    foreach ($name in @($setting.Keys)) {
        if (-not $data.ContainsKey($name)) {
            continue 
        }
        $value = $data[$name]
        if ($value -is [string] -and -not [string]::IsNullOrWhiteSpace($value)) {
            $setting[$name] = $value.Trim() 
        }
        else {
            $reason = 'SettingInvalid'
            Write-Log "SettingsRead ignored '$name' in '$SettingsPath': it must be a non-empty text value" -Severity Warning
        }
    }
    return (& $outcome ($null -eq $reason) $setting 'File' $reason $null $(if ($reason) {
                Get-WindowsErrorCode -HResult 0x8007000D 
            }
            else {
                0 
            }))
}
