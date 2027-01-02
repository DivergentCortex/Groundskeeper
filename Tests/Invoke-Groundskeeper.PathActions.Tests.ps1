#Requires -Modules @{ModuleName='Pester';ModuleVersion='5.0'}
BeforeAll {
    Import-Module (Join-Path (Split-Path $PSScriptRoot) 'DivergentCortex.Groundskeeper.psd1') -Force -ErrorAction Stop
    $script:moduleName = 'DivergentCortex.Groundskeeper'
}

Describe 'Foreground path operations on disposable storage' {
    BeforeEach {
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $source = Join-Path $base 'data'
        $null = New-Item -ItemType Directory -Path (Join-Path $source 'nested/empty') -Force
        $file = Join-Path $source 'nested/test.txt'
        [IO.File]::WriteAllText($file, 'abc')
        $destination = Join-Path $base 'saved'
        Mock Get-KeeperActiveProcessPath -ModuleName $moduleName { [pscustomobject]@{Success=$true; Paths=@()} }
    }

    It 'refuses an unreadable destination without touching the source' -Skip:(!$IsLinux -or [Environment]::IsPrivilegedProcess) {
        $blocked = [IO.Directory]::CreateDirectory((Join-Path $base 'blocked')).FullName
        $target = Join-Path $blocked 'new'
        $mode = [IO.File]::GetUnixFileMode($blocked)
        try {
            [IO.File]::SetUnixFileMode($blocked, [IO.UnixFileMode]::None)
            $row = Invoke-Groundskeeper -Path $source -BackupTo $target -Apply -Force
            $row.Status | Should -Be Failed
            $row.Reason | Should -Match 'Cannot inspect'
        } finally {
            [IO.File]::SetUnixFileMode($blocked, $mode)
        }
        Test-Path -LiteralPath $target | Should -BeFalse
        [IO.File]::ReadAllText($file) | Should -Be abc
    }
    It 'rejects an ancestor link before probing its missing child' -Skip:(!$IsLinux) {
        $aliasPath = Join-Path $base 'alias'
        $null = [IO.Directory]::CreateSymbolicLink($aliasPath, $base)
        $row = Invoke-Groundskeeper -Path $source -BackupTo (Join-Path $aliasPath 'new') -Apply -Force
        $row.Status | Should -Be Failed
        $row.Reason | Should -Match 'Refusing linked path'
        Test-Path (Join-Path $base 'new') | Should -BeFalse
        [IO.File]::ReadAllText($file) | Should -Be abc
    }
    It 'previews without writing and respects WhatIf' {
        (Invoke-Groundskeeper -Path $source -BackupTo $destination).Status | Should -Be Preview
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -WhatIf).Status | Should -Be Preview
        Test-Path $destination | Should -BeFalse
        Test-Path $file | Should -BeTrue
    }
    It 'copies and verifies the tree, then links to an existing verified copy' {
        $copy = Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -KeepSource -Confirm:$false
        $copy.Reason | Should -BeNullOrEmpty
        $copy.Status | Should -Be Verified
        Test-Path (Join-Path $destination 'nested/empty') | Should -BeTrue
        (Get-Item $source).LinkType | Should -BeNullOrEmpty
        $result = Invoke-Groundskeeper -Path $source -VerifyBackup $destination -Apply -Confirm:$false
        $result.Reason | Should -BeNullOrEmpty
        $result.Status | Should -Be Linked
        (Get-Item $source).LinkTarget | Should -Be $destination
        [IO.File]::ReadAllText($file) | Should -Be abc
    }
    It 'checks every hash when file names match dictionary properties' {
        foreach ($name in 'Values','Count','psbase','four','five','six','seven','eight') {
            [IO.File]::WriteAllText((Join-Path $source $name), 'abc')
        }
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -KeepSource -Apply -Force).Status | Should -Be Verified
        [IO.File]::WriteAllText((Join-Path $destination 'nested/test.txt'), 'xyz')
        (Invoke-Groundskeeper -Path $source -VerifyBackup $destination -Apply -Force).Status | Should -Be Failed
        (Get-Item $source).LinkType | Should -BeNullOrEmpty
    }
    It 'backs up a single file before linking it' {
        $result = Invoke-Groundskeeper -Path $file -BackupTo $destination -Apply -Force
        $result.Reason | Should -BeNullOrEmpty
        $result.Status | Should -Be Linked
        [IO.File]::ReadAllText($destination) | Should -Be abc
    }
    It 'refuses changed bytes, an existing destination and overlapping paths' {
        [IO.File]::WriteAllText($destination, 'xyz')
        (Invoke-Groundskeeper -Path $file -VerifyBackup $destination -Apply -Force).Reason | Should -Match 'mismatch'
        (Invoke-Groundskeeper -Path $file -BackupTo $destination -Apply -Force).Status | Should -Be Failed
        (Invoke-Groundskeeper -Path $source -BackupTo "$source/child" -Apply -Force).Status | Should -Be Failed
        [IO.File]::ReadAllText($file) | Should -Be abc
        [IO.File]::ReadAllText($destination) | Should -Be xyz
    }
    It 'identifies only this runs partial on verification failure' {
        $previous = "$destination.partial-previous"
        [IO.File]::WriteAllText($previous,'prior')
        Mock Test-KeeperFileHashes -ModuleName $moduleName { [pscustomobject]@{Success=$false;Reason='Bad copy'} }
        $result = Invoke-Groundskeeper -Path $file -BackupTo $destination -Apply -Force
        $result.Status | Should -Be Failed
        $result.PartialPath | Should -Match '\.partial-[a-f0-9]{32}$'
        [IO.File]::ReadAllText($result.PartialPath) | Should -Be abc
        [IO.File]::ReadAllText($previous) | Should -Be prior
        [IO.File]::ReadAllText($file) | Should -Be abc
    }
    It 'refuses to remove a changed original even after verification' {
        Mock Test-KeeperFileHashes -ModuleName $moduleName {
            if ($State.Phase -like 'Rechecking*') { [pscustomobject]@{Success=$false; Reason='Checksum mismatch'} }
        }
        (Invoke-Groundskeeper -Path $file -BackupTo $destination -Apply -Force).Status | Should -Be Failed
        [IO.File]::ReadAllText($file) | Should -Be abc
        (Get-Item $file).LinkType | Should -BeNullOrEmpty
    }
    It 'uses the enclosing .archive without touching previous ZIPs' {
        $archive = New-Item -ItemType Directory -Path (Join-Path $base '.archive')
        $old = Join-Path $archive.FullName 'prior.zip'
        [IO.File]::WriteAllText($old,'prior')
        $stamp = [datetime]::new(2025,6,5,10,20,22,[DateTimeKind]::Local)
        [IO.File]::SetLastWriteTime($file,$stamp)
        $result = Invoke-Groundskeeper -Path $source -Archive -RemoveSource -Apply -Confirm:$false
        $result.Reason | Should -BeNullOrEmpty
        $result.Status | Should -Be Archived
        $result.Destination | Should -Match '\.archive/\.archive_.*\.zip$'
        [IO.File]::ReadAllText($old) | Should -Be prior
        Test-Path $source | Should -BeFalse
        $zip = [IO.Compression.ZipFile]::OpenRead($result.Destination)
        try {
            $zip.Entries.FullName -join ',' | Should -Match '/data/nested/empty/'
            $entry = $zip.Entries | Where-Object FullName -Like '*/test.txt'
            $entry.Length | Should -Be 3
            $entry.LastWriteTime.LocalDateTime | Should -Be $stamp
        } finally { $zip.Dispose() }
    }
    It 'refuses missing projects and existing archives as sources' {
        (Invoke-Groundskeeper -Path $file -Archive -Apply -Force).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
    }
    It 'refuses nested project metadata and archives without removing them' {
        $null = New-Item -ItemType Directory -Path "$base/.archive"
        foreach ($name in '.archive','.git') {
            $null = New-Item -ItemType Directory -Path "$source/$name"
            [IO.File]::WriteAllText("$source/$name/keep", 'history')
            (Invoke-Groundskeeper -Path $source -Archive -RemoveSource -Apply -Force).Status | Should -Be Failed
            [IO.File]::ReadAllText("$source/$name/keep") | Should -Be history
        }
        (Invoke-Groundskeeper -Path "$source/.archive/keep" -Archive -Apply -Force).Status | Should -Be Failed
    }
    It 'checks the real rclone discovery command with an isolated configuration' -Skip:(!(Get-Command rclone -ErrorAction Ignore)) {
        $prior = $env:RCLONE_CONFIG
        try {
            $env:RCLONE_CONFIG = Join-Path $base 'rclone.conf'
            [IO.File]::WriteAllText($env:RCLONE_CONFIG, "[fixture]`ntype = drive`n[other]`ntype = local`n")
            (Invoke-Groundskeeper -Path $source -GoogleDrive 'fixture:folder' -KeepSource).Status | Should -Be Preview
            (Invoke-Groundskeeper -Path $source -GoogleDrive 'other:folder').Status | Should -Be Failed
        } finally { $env:RCLONE_CONFIG = $prior }
    }
    It 'moves a disposable file into the native Linux Trash' -Skip:(!$IsLinux -or !(Get-Command gio -ErrorAction Ignore)) {
        $previous = $env:XDG_DATA_HOME
        $previousHome = $env:HOME
        try {
            $env:HOME = $base
            $env:XDG_DATA_HOME = Join-Path $base 'xdg'
            $null = New-Item -ItemType Directory -Path $env:XDG_DATA_HOME
            $result = Invoke-Groundskeeper -Path $file -Trash -Apply -Confirm:$false
            $result.Reason | Should -BeNullOrEmpty
            $result.Status | Should -Be Trashed
            Test-Path -LiteralPath $file | Should -BeFalse
            [IO.File]::ReadAllText("$env:XDG_DATA_HOME/Trash/files/test.txt") | Should -Be abc
        } finally {
            $env:XDG_DATA_HOME = $previous
            $env:HOME = $previousHome
        }
    }
    It 'refuses to archive through an external archive link' -Skip:(!$IsLinux) {
        $null = New-Item -ItemType Directory -Path $destination
        $null = [IO.Directory]::CreateSymbolicLink("$base/.archive", $destination)
        (Invoke-Groundskeeper -Path $file -Archive -Apply -Force).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
    }
    It 'keeps the source on gio failure and records the diagnostic' -Skip:(!$IsLinux) {
        $prior = $env:PATH
        try {
            $fake = Join-Path $base gio
            [IO.File]::WriteAllText($fake, "#!/bin/sh`necho unavailable >&2`nexit 3`n")
            [IO.File]::SetUnixFileMode($fake, [IO.UnixFileMode]448)
            $env:PATH = "$base`:$prior"
            $result = Invoke-Groundskeeper -Path $source -Trash -Apply -Force
            $result.Status | Should -Be Failed
            $result.Reason | Should -Match 'unavailable'
        } finally { $env:PATH = $prior }
        Test-Path $file | Should -BeTrue
    }
    It 'previews Trash with WhatIf and refuses a mounted child' {
        (Invoke-Groundskeeper -Path $source -Trash -Apply -WhatIf).Status | Should -Be Preview
        Mock Get-KeeperMountPoint -ModuleName $moduleName { @("$Source/nested") }
        (Invoke-Groundskeeper -Path $source -Trash -Apply -Force).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
    }
    It 'names the process holding an original' {
        Mock Get-KeeperActiveProcessPath -ModuleName $moduleName { [pscustomobject]@{Success=$true;Paths=@('held');Holder='editor PID 71'} }
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -Force).Reason | Should -Match 'editor PID 71'
        Test-Path $file | Should -BeTrue
    }
    It 'retains input, error and failed status when a worker cannot inspect a file' {
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{ Root=$base } {
            $missing = Join-Path $Root 'missing'
            $result = Invoke-KeeperTransferBatch @($missing) Inspect $Root
            $result.Success | Should -BeFalse
            $script:SyncHash.'Read-KeeperTransferWorker_Input' | Should -Contain $missing
            $script:SyncHash.'Read-KeeperTransferWorker_WorkerStatus'[$missing] | Should -Be Failed
            $script:SyncHash.'Read-KeeperTransferWorker_Errors'.Count | Should -Be 1
            $script:SyncHash.'Read-KeeperTransferWorker_Results'.Count | Should -Be 0
        }
    }
    It 'refuses incomplete process evidence' {
        Mock Get-KeeperActiveProcessPath -ModuleName $moduleName { [pscustomobject]@{Success=$true;Paths=@();Unreadable=1} }
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -Force).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
    }
    It 'does not allow a busy backup source even with Force' {
        Mock Get-KeeperActiveProcessPath -ModuleName $moduleName { [pscustomobject]@{Success=$false;Paths=@()} }
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -Force -Apply).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
    }
    It 'verifies a relative link without following it' -Skip:(-not $IsLinux) {
        $null = [IO.File]::CreateSymbolicLink("$source/shortcut", 'nested/test.txt')
        $result = Invoke-Groundskeeper -Path $source -BackupTo $destination -KeepSource -Apply -Force
        $result.Reason | Should -BeNullOrEmpty
        (Get-Item "$destination/shortcut").LinkTarget | Should -Be 'nested/test.txt'
    }
    It 'preserves outside links without reading their targets' -Skip:(!$IsLinux) {
        $null = [IO.File]::CreateSymbolicLink("$source/outside", '../other')
        $null = [IO.File]::CreateSymbolicLink("$source/absolute", "$base/missing")
        $result = Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -Force -KeepSource
        $result.Status | Should -Be Verified
        $result.Links.Count | Should -Be 2
        (Get-Item -LiteralPath "$destination/outside" -Force).LinkTarget | Should -Be '../other'
        (Get-Item -LiteralPath "$destination/absolute" -Force).LinkTarget | Should -Be "$base/missing"
    }
    It 'checks combined bytes before creating any backups' {
        $null = New-Item -ItemType Directory -Path $destination
        $other = Join-Path $base 'other'
        [IO.File]::WriteAllText($other,'abc')
        Mock Get-KeeperDriveTestSpace -ModuleName $moduleName { [pscustomobject]@{Success=$true;FreeBytes=5L} }
        $rows = @(Invoke-Groundskeeper -Path $source,$other -BackupTo $destination -Apply -Force)
        $rows.Count | Should -Be 2
        $rows[0].Reason | Should -Match 'Required 6 bytes, available 5 bytes'
        $rows[1].Status | Should -Be Failed
        @(Get-ChildItem $destination -Force).Count | Should -Be 0
        Test-Path $file | Should -BeTrue
    }
    It 'backs up a file and directory under one destination and reports each result' {
        $null = New-Item -ItemType Directory -Path $destination
        $other = Join-Path $base 'other'
        [IO.File]::WriteAllText($other,'abc')
        $rows = @(Invoke-Groundskeeper -Path $source,$other -BackupTo $destination -KeepSource -Apply -Force)
        $rows.Status | Should -Be @('Verified','Verified')
        [IO.File]::WriteAllText("$destination/other",'xyz')
        $rows = @(Invoke-Groundskeeper -Path $source,$other -VerifyBackup $destination -Apply -Force)
        $rows.Status | Should -Be @('Linked','Failed')
        [IO.File]::ReadAllText($other) | Should -Be abc
    }
    It 'archives a single file under the Git root and rejects the ZIP itself' {
        $null = New-Item -ItemType Directory -Path "$base/.git"
        $result = Invoke-Groundskeeper -Path $file -Archive -Apply -Force
        $result.Reason | Should -BeNullOrEmpty
        $result.Status | Should -Be Verified
        Test-Path $file | Should -BeTrue
        (Invoke-Groundskeeper -Path $result.Destination -Archive -Apply -Force).Status | Should -Be Failed
        Test-Path $result.Destination | Should -BeTrue
    }
    It 'refuses a mounted child before copying' {
        Mock Get-KeeperMountPoint -ModuleName $moduleName { @("$Source/nested") }
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -Force).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
    }
    It 'exercises the actual rclone transport using only TestDrive paths' -Skip:(!(Get-Command rclone -ErrorAction Ignore)) {
        $exe = (Get-Command rclone -CommandType Application | Select-Object -First 1).Source
        InModuleScope DivergentCortex.Groundskeeper -Parameters @{Exe=$exe; Local=$source; Saved=$destination} {
            $state = @{Rclone=$Exe;Source=$Local;Destination=$Saved}
            Send-KeeperDriveContent $state
            $rows = @(Get-KeeperDriveContent $state $true)
            $rows.Count | Should -Be 3
            ($rows | Where-Object { !$_.IsDir }).Hashes.MD5 | Should -Be '900150983cd24fb0d6963f7d28e17f72'
            $state.Source = "$Local/nested/test.txt"
            $state.Destination = "$Saved/single"
            Send-KeeperDriveContent $state
            (Get-KeeperDriveContent $state $false).Size | Should -Be 3
        }
    }
    It 'verifies and removes a disposable file through real rclone on a local alias' -Skip:(!(Get-Command rclone -ErrorAction Ignore)) {
        $previous = $env:RCLONE_CONFIG
        try {
            $env:RCLONE_CONFIG = Join-Path $base 'offline.conf'
            [IO.File]::WriteAllText($env:RCLONE_CONFIG, "[keeperoffline]`ntype = alias`nremote = $destination`n")
            Mock Get-KeeperDriveRemote -ModuleName $moduleName { (Get-Command rclone -CommandType Application | Select-Object -First 1).Source }
            $rows = @(Invoke-Groundskeeper -Path $file -GoogleDrive 'keeperoffline:docs' -Apply -Confirm:$false)
            $rows[-1].Reason | Should -BeNullOrEmpty
            $rows[-1].SourceRemoved | Should -BeTrue
            $rows[0].Matched | Should -BeTrue
            [IO.File]::ReadAllText((Join-Path $destination 'docs/test.txt')) | Should -Be abc
            Test-Path $file | Should -BeFalse
        } finally { $env:RCLONE_CONFIG = $previous }
    }
    It 'does not report success for a Drive checksum mismatch' {
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { 'fake' }
        Mock Send-KeeperDriveContent -ModuleName $moduleName {}
        Mock Get-KeeperDriveContent -ModuleName $moduleName {
            [pscustomobject]@{Path='test.txt';Size=3;Hashes=@{MD5='wrong'}}
        }
        $rows = @(Invoke-Groundskeeper -Path $file -GoogleDrive 'work:' -Apply -Force)
        $rows[-1].Status | Should -Be Failed
        $rows[0].Matched | Should -BeFalse
        Test-Path $file | Should -BeTrue
    }
    It 'reports an unavailable remote before any transfer' {
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { [pscustomobject]@{Success=$false; Reason='Use rclone config'} }
        (Invoke-Groundskeeper -Path $file -GoogleDrive 'missing:backup' -Apply -Force).Reason | Should -Match 'rclone config'
        Test-Path $file | Should -BeTrue
    }
    It 'checks multiple Drive hashes through the shared worker pool' {
        [IO.File]::WriteAllText("$source/another", 'abc')
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { 'fake' }
        Mock Send-KeeperDriveContent -ModuleName $moduleName {}
        Mock Get-KeeperDriveContent -ModuleName $moduleName {
            foreach ($path in 'nested','nested/empty') { [pscustomobject]@{Path=$path;IsDir=$true} }
            foreach ($path in 'nested/test.txt','another') {
                [pscustomobject]@{Path=$path;Size=3;Hashes=@{MD5='900150983cd24fb0d6963f7d28e17f72'}}
            }
        }
        $rows = @(Invoke-Groundskeeper -Path $source -GoogleDrive 'work:docs' -Apply -Force)
        $rows.Count | Should -Be 3
        $rows[-1].Reason | Should -BeNullOrEmpty
        $rows[-1].SourceRemoved | Should -BeTrue
        Test-Path $source | Should -BeFalse
        $rows[-1].Status | Should -Be Uploaded
    }
    It 'retains the first source if the second Drive upload fails' {
        $other = Join-Path $base 'other.txt'
        [IO.File]::WriteAllText($other,'abc')
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { 'fake' }
        Mock Send-KeeperDriveContent -ModuleName $moduleName {
            if ($State.Source.EndsWith('other.txt')) { [pscustomobject]@{Success=$false;Reason='Cancelled transfer'} }
        }
        Mock Get-KeeperDriveContent -ModuleName $moduleName {
            [pscustomobject]@{Path='test.txt';Size=3;Hashes=@{MD5='900150983cd24fb0d6963f7d28e17f72'}}
        }
        $rows = @(Invoke-Groundskeeper -Path $file,$other -GoogleDrive 'work:docs' -Apply -Force)
        $rows[-1].Reason | Should -Match 'Cancelled'
        $rows[1].SourceRemoved | Should -BeFalse
        Test-Path $file | Should -BeTrue
        Test-Path $other | Should -BeTrue
    }
    It 'retains a file changed between Drive verification and removal' {
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { 'fake' }
        Mock Send-KeeperDriveContent -ModuleName $moduleName {}
        Mock Get-KeeperDriveContent -ModuleName $moduleName {
            if ($State.Results.Count) { [IO.File]::WriteAllText($State.Source,'xyz') }
            [pscustomobject]@{Path='test.txt';Size=3;Hashes=@{MD5='900150983cd24fb0d6963f7d28e17f72'}}
        }
        $rows = @(Invoke-Groundskeeper -Path $file -GoogleDrive 'work:docs' -Apply -Force)
        $rows[-1].Status | Should -Be Failed
        [IO.File]::ReadAllText($file) | Should -Be xyz
    }
    It 'reports Drive matches per file and keeps originals' {
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { 'fake' }
        Mock Send-KeeperDriveContent -ModuleName $moduleName {}
        Mock Get-KeeperDriveContent -ModuleName $moduleName {
            foreach ($path in 'nested','nested/empty') { [pscustomobject]@{Path=$path;IsDir=$true} }
            [pscustomobject]@{Path='nested/test.txt';Size=3;Hashes=@{MD5='900150983cd24fb0d6963f7d28e17f72'}}
        }
        $rows = @(Invoke-Groundskeeper -Path $source -GoogleDrive 'work:docs' -KeepSource -Apply -Confirm:$false)
        $rows[-1].Reason | Should -BeNullOrEmpty
        $rows[-1].Status | Should -Be Uploaded
        $rows[0].Matched | Should -BeTrue
        $rows[0].Destination | Should -Be 'work:docs/data/nested/test.txt'
        Test-Path $file | Should -BeTrue
    }
}

Describe 'Verified removal with real process inspection' {
    It 'moves a disposable file and links back after checking real Linux processes' -Skip:(!$IsLinux) {
        $source = Join-Path $TestDrive 'real-process-check'
        $destination = Join-Path $TestDrive 'verified-file'
        [IO.File]::WriteAllText($source,'fixture')
        $result = Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -Confirm:$false
        $result.Reason | Should -BeNullOrEmpty
        $result.Status | Should -Be Linked
        (Get-Item -LiteralPath $source).LinkTarget | Should -Be $destination
        [IO.File]::ReadAllText($source) | Should -Be fixture
    }
}
