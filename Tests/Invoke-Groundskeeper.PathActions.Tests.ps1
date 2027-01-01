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
        $result = Invoke-Groundskeeper -Path $source -Archive -RemoveSource -Apply -Confirm:$false
        $result.Reason | Should -BeNullOrEmpty
        $result.Status | Should -Be Archived
        $result.Destination | Should -Match '\.archive/\.archive_.*\.zip$'
        [IO.File]::ReadAllText($old) | Should -Be prior
        Test-Path $source | Should -BeFalse
        $zip = [IO.Compression.ZipFile]::OpenRead($result.Destination)
        try {
            $zip.Entries.FullName -join ',' | Should -Match '/data/nested/empty/'
            ($zip.Entries | Where-Object FullName -Like '*/test.txt').Length | Should -Be 3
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
            (Invoke-Groundskeeper -Path $source -GoogleDrive 'fixture:folder').Status | Should -Be Preview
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
    It 'refuses a link that escapes the original tree' -Skip:(-not $IsLinux) {
        $null = [IO.File]::CreateSymbolicLink("$source/outside", '../other')
        (Invoke-Groundskeeper -Path $source -BackupTo $destination -Apply -Force).Status | Should -Be Failed
        Test-Path $file | Should -BeTrue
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
            $rows.Count | Should -Be 1
            $rows[0].Hashes.MD5 | Should -Be '900150983cd24fb0d6963f7d28e17f72'
            $state.Source = "$Local/nested/test.txt"
            $state.Destination = "$Saved/single"
            Send-KeeperDriveContent $state
            (Get-KeeperDriveContent $state $false).Size | Should -Be 3
        }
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
            foreach ($path in 'nested/test.txt','another') {
                [pscustomobject]@{Path=$path;Size=3;Hashes=@{MD5='900150983cd24fb0d6963f7d28e17f72'}}
            }
        }
        $rows = @(Invoke-Groundskeeper -Path $source -GoogleDrive 'work:docs' -Apply -Force)
        $rows.Count | Should -Be 3
        $rows[-1].Status | Should -Be Uploaded
    }
    It 'reports Drive matches per file and keeps originals' {
        Mock Get-KeeperDriveRemote -ModuleName $moduleName { 'fake' }
        Mock Send-KeeperDriveContent -ModuleName $moduleName {}
        Mock Get-KeeperDriveContent -ModuleName $moduleName {
            [pscustomobject]@{Path='nested/test.txt';Size=3;Hashes=@{MD5='900150983cd24fb0d6963f7d28e17f72'}}
        }
        $rows = @(Invoke-Groundskeeper -Path $source -GoogleDrive 'work:docs' -Apply -Confirm:$false)
        $rows[-1].Reason | Should -BeNullOrEmpty
        $rows[-1].Status | Should -Be Uploaded
        $rows[0].Matched | Should -BeTrue
        $rows[0].Destination | Should -Be 'work:docs/data/nested/test.txt'
        Test-Path $file | Should -BeTrue
    }
}
