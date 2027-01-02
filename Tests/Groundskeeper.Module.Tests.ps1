#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
<#
.SYNOPSIS
    Pester coverage for how the Groundskeeper module loads and what it exports.

.DESCRIPTION
    Proves that Write-Log comes from the available Witness manifest and is not exported, that the module
    exports exactly five commands and the SyncHash variable, that the plugin switches are gone from
    Get-Groundskeeper and Invoke-Groundskeeper, and that the pool functions are registered.

.EXAMPLE
    Invoke-Pester -Path ./Tests/Groundskeeper.Module.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $script:ModuleRoot = Split-Path -Parent $PSScriptRoot
    $script:importLog = Join-Path $TestDrive 'first-import.log'
    $previousLog = $env:KEEPER_LOG_PATH
    try {
        # earlier suites may have cached the nested pool in this host
        Get-Module DivergentCortex.Groundskeeper | Remove-Module -Force -ErrorAction Stop
        Get-Module DivergentCortex.Invoke-Runspaces -All | Remove-Module -Force -ErrorAction Stop
        $env:KEEPER_LOG_PATH = $script:importLog
        $script:Module = Import-Module (Join-Path $script:ModuleRoot 'DivergentCortex.Groundskeeper.psd1') -Force -PassThru -ErrorAction Stop
    }
    finally {
        $env:KEEPER_LOG_PATH = $previousLog
    }
}

Describe 'Groundskeeper module initialization' {
    It 'records each pool source in the first import log without a separate initialization' {
        $lines = Get-Content -LiteralPath $script:importLog -Raw -ErrorAction Stop
        $lines | Should -Match 'SCRIPT START: Groundskeeper'
        $lines | Should -Match 'VERSION:      '
        $loading = [regex]::Matches($lines, 'Loading pool source [^\r\n]+?\.ps1')
        $loaded = [regex]::Matches($lines, 'Loaded pool source [^\r\n]+?\.ps1')
        $loading.Count | Should -Be 12
        $loaded.Count | Should -Be 12
        for ($index = 0; $index -lt $loading.Count; $index++) {
            $loading[$index].Index | Should -BeLessThan $loaded[$index].Index
            $loading[$index].Value.Substring('Loading '.Length) | Should -BeExactly $loaded[$index].Value.Substring('Loaded '.Length)
        }
    }

    It 'uses the configured banner fields and separator' {
        InModuleScope DivergentCortex.Witness {
            Mock Get-BannerConfig {
                @{ Enabled = $true; Separator = 'fixture boundary'; HeaderLines = @(); FooterLines = @()
                   Fields = @(@{ Name = 'ScriptName'; Label = 'FIXTURE' }) }
            }
            $log = Join-Path $TestDrive 'custom.log'
            Initialize-Log -LogFilePath $log -ScriptName 'sample' 6>$null
            $lines = Get-Content -LiteralPath $log -Raw -ErrorAction Stop
            $lines | Should -Match '(?s)fixture boundary.*FIXTURE: +sample.*fixture boundary'
        }
    }
    It 'loads Write-Log from the available Witness manifest without exporting it' {
        $witnessRoot = Join-Path $script:ModuleRoot '_modules/ps/DivergentCortex.Witness'
        if (!(Test-Path -LiteralPath (Join-Path $witnessRoot 'DivergentCortex.Witness.psd1') -PathType Leaf)) { $witnessRoot = Join-Path $script:ModuleRoot 'Modules/DivergentCortex.Witness' }
        $expected = Import-PowerShellDataFile -LiteralPath (Join-Path $witnessRoot 'DivergentCortex.Witness.psd1')
        $logger = InModuleScope DivergentCortex.Groundskeeper { Get-Command Write-Log }
        $logger.ModuleName | Should -Be 'DivergentCortex.Witness'
        $logger.Module.Version | Should -Be ([version]$expected.ModuleVersion)
        (Get-FileHash -LiteralPath $logger.ScriptBlock.File).Hash |
            Should -Be (Get-FileHash -LiteralPath (Join-Path $witnessRoot 'Public/Write-Log.ps1')).Hash
        @($script:Module.ExportedFunctions.Keys | Sort-Object) | Should -Be @('Get-Groundskeeper', 'Get-GroundskeeperDriveHealth', 'Invoke-Groundskeeper', 'Show-Groundskeeper', 'Test-GroundskeeperDrive')
    }

    It 'renders usable full help for every exported command and its declared parameters' {
        foreach ($command in $script:Module.ExportedFunctions.Values) {
            $help = Get-Help -Name $command.Name -Full -ErrorAction Stop
            $help.Synopsis | Should -Not -BeNullOrEmpty -Because $command.Name
            $help.Description.Text | Should -Not -BeNullOrEmpty -Because $command.Name
            @($help.Examples.Example).Count | Should -BeGreaterThan 1 -Because $command.Name
            foreach ($example in $help.Examples.Example) {
                $example.Code | Should -Match $command.Name
                $example.Remarks.Text | Should -Not -BeNullOrEmpty -Because $command.Name
            }
            $help.InputTypes.InputType.Type.Name | Should -Not -BeNullOrEmpty -Because $command.Name
            $help.ReturnValues.ReturnValue.Type.Name | Should -Not -BeNullOrEmpty -Because $command.Name
            $declared = $command.ScriptBlock.Ast.Body.ParamBlock.Parameters
            if ($command.Name -ne 'Get-GroundskeeperDriveHealth') {
                $declared.Count | Should -BeGreaterThan 0 -Because $command.Name
            }
            foreach ($parameter in $declared) {
                $name = $parameter.Name.VariablePath.UserPath
                $entry = $help.Parameters.Parameter | Where-Object Name -EQ $name
                $entry.Description.Text | Should -Not -BeNullOrEmpty -Because "$($command.Name) -$name"
            }
        }
    }

    It 'loads private functions from their feature folders' {
        $filesAtRoot = @(Get-ChildItem -LiteralPath (Join-Path $script:ModuleRoot 'Private') -Filter '*.ps1' -File)
        @($filesAtRoot.Count) | Should -Be 0
        Test-Path -LiteralPath (Join-Path $script:ModuleRoot 'Private/Errors/Get-WindowsErrorCode.ps1') |
            Should -BeTrue
        (InModuleScope DivergentCortex.Groundskeeper { Get-Command Get-KeeperStorageFinding -CommandType Function }) |
            Should -Not -BeNullOrEmpty
        (InModuleScope DivergentCortex.Groundskeeper { Get-Command Get-KeeperDirectoryScan -CommandType Function }) |
            Should -Not -BeNullOrEmpty
        (InModuleScope DivergentCortex.Groundskeeper { Get-Command Get-KeeperDriveHealth -CommandType Function }) |
            Should -Not -BeNullOrEmpty
        (InModuleScope DivergentCortex.Groundskeeper { Get-Command Test-KeeperDriveRead -CommandType Function }) |
            Should -Not -BeNullOrEmpty
    }

    It 'exports the SyncHash variable' {
        @($script:Module.ExportedVariables.Keys) | Should -Contain 'SyncHash'
    }
}

Describe 'Storage-only command surface' {
    It 'offers no plugin, cache, provider or config switches' {
        foreach ($name in 'Plugins', 'Cache', 'Storage', 'Clutter', 'Provider', 'ConfigPath') {
            (Get-Command Get-Groundskeeper).Parameters.ContainsKey($name) | Should -BeFalse -Because "Get-Groundskeeper has no -$name"
            (Get-Command Invoke-Groundskeeper).Parameters.ContainsKey($name) | Should -BeFalse -Because "Invoke-Groundskeeper has no -$name"
        }
    }

    It 'keeps the storage switches' {
        foreach ($name in 'Tree', 'Html', 'OutFile', 'Path', 'MaxDepth', 'Top', 'Show', 'Ascii', 'NoColor', 'CatalogPath') {
            (Get-Command Get-Groundskeeper).Parameters.ContainsKey($name) | Should -BeTrue
        }
        foreach ($name in 'Apply', 'Force', 'CatalogPath', 'ItemId') {
            (Get-Command Invoke-Groundskeeper).Parameters.ContainsKey($name) | Should -BeTrue
        }
    }
}

Describe 'Console log echo' {
    It 'keeps log lines off the screen in the module and in the pool module by default' {
        $module = InModuleScope DivergentCortex.Groundskeeper { $PSDefaultParameterValues['Write-Log:WriteBackToHost'] }
        $pool = InModuleScope DivergentCortex.Groundskeeper { & (Get-Module -Name 'DivergentCortex.Invoke-Runspaces') { $PSDefaultParameterValues['Write-Log:WriteBackToHost'] } }
        $module | Should -BeFalse
        $pool | Should -BeFalse
    }

    It 'reads the console setting from the settings file and defaults it to Off' {
        $file = Join-Path $TestDrive 'Settings.psd1'
        [System.IO.File]::WriteAllText($file, "@{ ConsoleLog = 'On' }")
        $on = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = $file } { (Get-KeeperSetting -SettingsPath $File).Setting.ConsoleLog }
        $off = InModuleScope DivergentCortex.Groundskeeper -Parameters @{ File = (Join-Path $TestDrive 'none.psd1') } { (Get-KeeperSetting -SettingsPath $File).Setting.ConsoleLog }
        $on | Should -Be 'On'
        $off | Should -Be 'Off'
    }
}

Describe 'Pool function registration' {
    It 'registers the process readers and the directory worker on the shared pool' {
        $record = InModuleScope DivergentCortex.Groundskeeper {
            foreach ($name in 'Get-WindowsErrorCode', 'Get-KeeperProcessReference', 'Read-KeeperDirectoryWorker', 'Read-KeeperTransferWorker') {
                [pscustomobject]@{ Name = $name; Registered = [bool](Register-RunspaceFunction -Name $name -ScriptBlock (Get-Command $name -CommandType Function).ScriptBlock) }
            }
        }
        @($record | Where-Object { -not $_.Registered }).Count | Should -Be 0
    }
}

Describe 'Storage package command outcomes' {
    BeforeEach {
        Mock Write-Log -ModuleName DivergentCortex.Groundskeeper {}
    }

    It 'reports preview records to a native pipeline and records the outcome' {
        $target = Join-Path $TestDrive 'preview.bin'
        [IO.File]::WriteAllText($target, 'preview')
        Mock Get-KeeperActiveProcessPath -ModuleName DivergentCortex.Groundskeeper {
            [pscustomobject]@{Success=$true;Paths=@();Unreadable=0;Reduced=$false}
        }
        $item = Invoke-Groundskeeper -Path $target |
            Where-Object RecordType -eq StorageFinding | Select-Object Id, Status, SizeBytes
        $item.Id | Should -Be "Named:$target"
        $item.Status | Should -Be Ready
        $item.SizeBytes | Should -BeGreaterThan 0
        Test-Path -LiteralPath $target | Should -BeTrue
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Starting Invoke-Groundskeeper*' -and $Severity -eq 'Info' }
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Invoke-Groundskeeper preview completed*' -and $Severity -eq 'Success' }
    }

    It 'reports early exits without success for a missing catalog and a disabled operation' {
        Mock Get-KeeperStorageFinding -ModuleName DivergentCortex.Groundskeeper { [pscustomobject]@{Reason='CatalogMissing'} }
        $null = Get-Groundskeeper -CatalogPath (Join-Path $TestDrive absent)
        $null = Invoke-Groundskeeper -Path $TestDrive -Trash:$false
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Starting Get-Groundskeeper*' -and $Severity -eq 'Info' }
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Get-Groundskeeper could not measure*' -and $Severity -eq 'Warning' }
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -ParameterFilter { $Message -like 'Invoke-Groundskeeper disabled*' -and $Severity -eq 'Warning' }
        Should -Invoke Write-Log -ModuleName DivergentCortex.Groundskeeper -Times 0 -Exactly -ParameterFilter { $Severity -eq 'Success' }
    }
}

Describe 'Standalone dependency boundaries' {
    BeforeAll {
        $loader = Join-Path $script:ModuleRoot 'Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psm1'
        Copy-Item -LiteralPath $loader -Destination (Join-Path $TestDrive 'IncompletePool.psm1') -ErrorAction Stop
    }

    It 'rejects an incomplete pool package and names the failing source' {
        $fixture = Join-Path $TestDrive 'IncompletePool.psm1'
        $log = Join-Path $TestDrive 'loader.log'
        Initialize-Log -LogFilePath $log -ScriptName 'loader' 6>$null
        { Import-Module $fixture -ErrorAction Stop } | Should -Throw '*Add-RunspacePoolError*'
        (Get-Content -LiteralPath $log -Raw) | Should -Match 'Loading .*Add-RunspacePoolError.ps1.*failed'
        Get-Module IncompletePool | Should -BeNullOrEmpty
    }

    It 'imports the pool without Witness and preserves the original missing source error' {
        $manifest = Join-Path $script:ModuleRoot 'Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psd1'
        $fixture = Join-Path $TestDrive 'IncompletePool.psm1'
        $witnessPath = (Get-Module DivergentCortex.Witness).Path
        Get-Module DivergentCortex.Groundskeeper | Remove-Module -Force -ErrorAction Stop
        Get-Module DivergentCortex.Invoke-Runspaces -All | Remove-Module -Force -ErrorAction Stop
        Get-Module DivergentCortex.Witness -All | Remove-Module -Force -ErrorAction Stop
        try {
            $ExecutionContext.InvokeCommand.GetCommand('Write-Log', [System.Management.Automation.CommandTypes]::Function) | Should -BeNullOrEmpty
            { Import-Module $fixture -ErrorAction Stop } | Should -Throw '*Add-RunspacePoolError*'
            Get-Module IncompletePool | Should -BeNullOrEmpty
            $pool = Import-Module $manifest -PassThru -Force -ErrorAction Stop
            $pool.ExportedFunctions.Keys | Should -Contain 'Invoke-RunspacePool'
            $pool.ExportedVariables['SyncHash'].Value.RunspaceLoader_Steps.Count | Should -Be 24
        }
        finally {
            Import-Module $witnessPath -Global -DisableNameChecking -ErrorAction Stop
        }
    }

    It 'records the example product failure in an isolated log' {
        $example = Join-Path $script:ModuleRoot 'Modules/DivergentCortex.Witness/examples/Example-Usage.ps1'
        $folder = Join-Path $TestDrive 'demo'
        & $example -LogDir $folder 6>$null
        $file = Get-ChildItem -LiteralPath $folder -Filter '*.log' -File -ErrorAction Stop
        $contents = Get-Content -LiteralPath $file.FullName -Raw
        $contents | Should -Match 'Reorder failed for SKU=WGT-200 at line'
        $contents | Should -Match 'Session complete'
    }
}
