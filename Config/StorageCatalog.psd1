#
# What Groundskeeper knows about the places it finds on a drive. The scan finds places by where they
# are, what they are called and what marks them; this file says what a found place is and what
# happens when it goes. A place nothing here describes is still listed, with its size, as Investigate.
#
# Group      Safe         the owning program makes it again by itself, so Invoke-Groundskeeper -Apply may empty it
#            Investigate  only a person can judge it; it is listed and never removed
# Mode       Contents     removing means deleting what is inside the folder and keeping the folder
#            None         listed only (always the mode of an Investigate entry)
# Platform   Linux, Windows or Any
# Kind       a short plain label for the sort column
# What       one line on what the place is
# IfGone     one line on what happens when it is removed
# Source     where the knowledge comes from
#
# A leading ~ is the home folder and %NAME% an environment variable. A Safe entry is never a link, the
# home folder or a drive root, and is skipped while a running program holds a file in it. When unsure,
# an entry belongs in Investigate. Finding more places never loosens this: only a place named here as
# Safe, or one that carries a valid CACHEDIR.TAG, can ever be removed.
#
@{
    # fixed places: one entry per known folder
    Items = @(
        @{ Id = 'Thumbnails'; Name = 'Picture thumbnails'; Group = 'Safe'; Platform = 'Linux'; Mode = 'Contents'; Kind = 'Thumbnail cache'
            Path = @('~/.cache/thumbnails')
            What = 'Small preview pictures the file manager made.'
            IfGone = 'The file manager makes them again when you open a folder of pictures.'
            Source = 'https://specifications.freedesktop.org/thumbnail-spec/latest/' }
        @{ Id = 'WindowsUserTemp'; Name = 'Temporary files'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Temporary files'
            Path = @('%TEMP%')
            What = 'Scratch files programs leave in your temporary folder.'
            IfGone = 'Nothing, programs make new ones; files a program still holds open are skipped.'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/fileio/maximum-file-path-limitation' }
        @{ Id = 'WindowsCrashDumps'; Name = 'Crash dumps'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Crash dumps'
            Path = @('%LOCALAPPDATA%\CrashDumps')
            What = 'Memory snapshots Windows saved when a program crashed.'
            IfGone = 'Nothing, unless you wanted to send one to a developer.'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/wer/collecting-user-mode-dumps' }
        @{ Id = 'WindowsInternetCache'; Name = 'Internet cache'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Browser cache'
            Path = @('%LOCALAPPDATA%\Microsoft\Windows\INetCache')
            What = 'Web pages and pictures Windows components kept for speed.'
            IfGone = 'They are downloaded again when needed.'
            Source = 'Windows Disk Cleanup handler Internet Cache Files' }
        @{ Id = 'WindowsShaderCache'; Name = 'DirectX shader cache'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Shader cache'
            Path = @('%LOCALAPPDATA%\D3DSCache')
            What = 'Compiled graphics shaders for games and programs.'
            IfGone = 'Windows compiles them again, so a game may load slower once.'
            Source = 'Windows Disk Cleanup handler DirectX Shader Cache' }
        @{ Id = 'WindowsUserErrorReports'; Name = 'Error reports (your account)'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Error reports'
            Path = @('%LOCALAPPDATA%\Microsoft\Windows\WER')
            What = 'Reports Windows kept about programs that failed.'
            IfGone = 'You can no longer look at or send those reports.'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/wer/windows-error-reporting' }
        @{ Id = 'WindowsSystemTemp'; Name = 'Windows temporary files'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Temporary files'
            Path = @('%SystemRoot%\Temp')
            What = 'Scratch files Windows and installers keep; most of it needs administrator rights to remove.'
            IfGone = 'Mostly nothing, but an installer or update that is running may need what it holds.'
            Source = 'Windows Disk Cleanup handler Temporary Files' }
        @{ Id = 'WindowsUpdateDownloads'; Name = 'Windows Update downloads'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Windows Update'
            Path = @('%SystemRoot%\SoftwareDistribution\Download')
            What = 'Update files Windows downloaded; removing them needs administrator rights and the update service stopped.'
            IfGone = 'Windows downloads what it still needs again.'
            Source = 'https://learn.microsoft.com/en-us/windows/deployment/update/windows-update-resources' }
        @{ Id = 'WindowsDeliveryOptimization'; Name = 'Delivery Optimization cache'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Windows Update'
            Path = @('%SystemRoot%\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache')
            What = 'Update and app pieces Windows keeps to share with other PCs; needs administrator rights.'
            IfGone = 'Windows downloads them again when needed.'
            Source = 'https://learn.microsoft.com/en-us/windows/deployment/do/waas-delivery-optimization' }
        @{ Id = 'WindowsErrorReports'; Name = 'Error reports (system)'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Error reports'
            Path = @('%ProgramData%\Microsoft\Windows\WER')
            What = 'Reports Windows kept about programs that failed; needs administrator rights.'
            IfGone = 'You can no longer look at or send those reports.'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/wer/windows-error-reporting' }
        @{ Id = 'WindowsMemoryDumps'; Name = 'Memory dumps'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Crash dumps'
            Path = @('%SystemRoot%\Minidump', '%SystemRoot%\LiveKernelReports')
            What = 'Snapshots Windows saved when the system failed; needs administrator rights.'
            IfGone = 'Nothing, unless someone is still diagnosing the crash.'
            Source = 'https://learn.microsoft.com/en-us/windows-hardware/drivers/debugger/varieties-of-kernel-mode-dump-files' }
        @{ Id = 'WindowsOld'; Name = 'Previous Windows installation'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Old Windows'
            Path = @('%SystemDrive%\Windows.old')
            What = 'The copy of Windows kept after an upgrade so you can go back; needs administrator rights to remove.'
            IfGone = 'You cannot roll back to the earlier Windows.'
            Source = 'https://support.microsoft.com/en-us/windows/delete-your-previous-version-of-windows-f8b26680-e083-c710-b757-7567d69dbb74' }
        @{ Id = 'ConfigMgrClientCache'; Name = 'Configuration Manager client cache'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Software deployment'
            Path = @('%SystemRoot%\ccmcache')
            What = 'Packages the Configuration Manager client downloaded to install; needs administrator rights.'
            IfGone = 'The client downloads a package again when a deployment needs it, and a running deployment can fail.'
            Source = 'https://learn.microsoft.com/en-us/mem/configmgr/core/clients/manage/manage-clients' }
        @{ Id = 'WindowsLogs'; Name = 'Windows component logs'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Log'
            Path = @('%SystemRoot%\Logs')
            What = 'Logs of Windows servicing and setup; needs administrator rights.'
            IfGone = 'Troubleshooting an update or setup problem has less to go on.'
            Source = 'https://learn.microsoft.com/en-us/troubleshoot/windows-client/deployment/windows-update-logs' }
        @{ Id = 'WindowsRecycleBin'; Name = 'Recycle Bin'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Trash'
            Path = @('%SystemDrive%\$Recycle.Bin')
            What = 'Files deleted from this drive and kept for restore.'
            IfGone = 'They are gone for good.'
            Source = 'Windows Disk Cleanup handler Recycle Bin' }

        @{ Id = 'SystemPackageCache'; Name = 'System package cache'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'System cache'
            Path = @('/var/cache')
            What = 'Downloaded packages and data the system and package manager keep; needs root to remove.'
            IfGone = 'The package manager downloads again; clean it with the package manager, not by hand.'
            Source = 'https://refspecs.linuxfoundation.org/FHS_3.0/fhs/ch05s05.html' }
        @{ Id = 'SystemJournal'; Name = 'System journal'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Log'
            Path = @('/var/log/journal')
            What = 'The systemd journal, the record of what the system and its services logged.'
            IfGone = 'Older log history is lost; shrink it with journalctl --vacuum-size rather than deleting files.'
            Source = 'https://www.freedesktop.org/software/systemd/man/latest/journald.conf.html' }
        @{ Id = 'SystemLogs'; Name = 'System logs'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Log'
            Path = @('/var/log')
            What = 'Logs of the system and the services on it.'
            IfGone = 'Older history is lost; rotation normally keeps these small.'
            Source = 'https://refspecs.linuxfoundation.org/FHS_3.0/fhs/ch05s08.html' }
        @{ Id = 'SnapRevisions'; Name = 'Snap package images'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'System cache'
            Path = @('/var/lib/snapd/snaps')
            What = 'Every installed snap revision, including disabled old ones that snap keeps for rollback.'
            IfGone = 'Remove old revisions with snap remove --revision, never by deleting files here.'
            Source = 'https://snapcraft.io/docs/managing-updates' }
        @{ Id = 'SystemTemp'; Name = 'Temporary files that survive a reboot'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Temporary files'
            Path = @('/var/tmp')
            What = 'Scratch files that programs expect to keep across a restart.'
            IfGone = 'A program that still needs one of them fails or starts over.'
            Source = 'https://refspecs.linuxfoundation.org/FHS_3.0/fhs/ch05s15.html' }
        @{ Id = 'TrashLinux'; Name = 'Trash'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Trash'
            Path = @('~/.local/share/Trash')
            What = 'Files you moved to the trash.'
            IfGone = 'They are gone for good.'
            Source = 'https://specifications.freedesktop.org/trash-spec/latest/' }

        @{ Id = 'HuggingFaceModels'; Name = 'Hugging Face models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'AI models'
            Path = @('~/.cache/huggingface')
            What = 'AI models and datasets downloaded by Hugging Face tools.'
            IfGone = 'They download again when used, which can take hours on a slow line.'
            Source = 'https://huggingface.co/docs/huggingface_hub/guides/manage-cache' }
        @{ Id = 'OllamaModels'; Name = 'Ollama models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'AI models'
            Path = @('~/.ollama/models')
            What = 'Language models pulled for Ollama.'
            IfGone = 'Each has to be pulled again before it can be used.'
            Source = 'https://github.com/ollama/ollama/blob/main/docs/faq.md' }
        @{ Id = 'DockerData'; Name = 'Docker images and containers'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Containers'
            Path = @('~/.docker/desktop', '~/.local/share/docker', '/var/lib/docker')
            What = 'The disk Docker keeps its images, containers and volumes in.'
            IfGone = 'Images are pulled again, and anything stored only in a container or volume is lost.'
            Source = 'https://docs.docker.com/engine/storage/' }
        @{ Id = 'ClaudeFileHistory'; Name = 'Claude saved file history'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'App history'
            Path = @('~/.claude/file-history')
            What = 'Earlier copies of files Claude Code edited.'
            IfGone = 'You can no longer rewind to those copies.'
            Source = 'https://docs.claude.com/en/docs/claude-code/checkpointing' }
        @{ Id = 'Downloads'; Name = 'Downloads folder'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Your files'
            Path = @('~/Downloads')
            What = 'Whatever you downloaded and kept.'
            IfGone = 'Only you know which of it you still need.'
            Source = 'https://specifications.freedesktop.org/basedir-spec/latest/' }
    )

    # package tool caches, found where the tool is set to keep them: the tool is asked, then its
    # environment variable, then its default folder. Suffix is the part of that folder that is the cache.
    ToolRules = @(
        @{ Id = 'NpmCache'; Name = 'Node package cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'npm'; Arguments = @('config', 'get', 'cache'); Environment = @('npm_config_cache'); Suffix = '_cacache'
            Default = '~/.npm'; DefaultWindows = '%LOCALAPPDATA%\npm-cache'
            What = 'Packages npm downloaded earlier.'
            IfGone = 'npm downloads them again the next time it needs them.'
            Source = 'https://docs.npmjs.com/cli/commands/npm-cache' }
        @{ Id = 'PipCache'; Name = 'Python download cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'pip'; Arguments = @('cache', 'dir'); Environment = @('PIP_CACHE_DIR'); Suffix = ''
            Default = '~/.cache/pip'; DefaultWindows = '%LOCALAPPDATA%\pip\Cache'
            What = 'Packages pip downloaded earlier.'
            IfGone = 'pip downloads them again the next time it needs them.'
            Source = 'https://pip.pypa.io/en/stable/cli/pip_cache/' }
        @{ Id = 'YarnCache'; Name = 'Yarn package cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'yarn'; Arguments = @('cache', 'dir'); Environment = @('YARN_CACHE_FOLDER'); Suffix = ''
            Default = '~/.cache/yarn'; DefaultWindows = '%LOCALAPPDATA%\Yarn\Cache'
            What = 'Packages yarn downloaded earlier.'
            IfGone = 'yarn downloads them again the next time it needs them.'
            Source = 'https://classic.yarnpkg.com/en/docs/cli/cache' }
        @{ Id = 'GoBuildCache'; Name = 'Go build cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Build cache'
            Command = 'go'; Arguments = @('env', 'GOCACHE'); Environment = @('GOCACHE'); Suffix = ''
            Default = '~/.cache/go-build'; DefaultWindows = '%LOCALAPPDATA%\go-build'
            What = 'Compiled pieces of Go programs.'
            IfGone = 'Go compiles them again on the next build, which is slower once.'
            Source = 'https://pkg.go.dev/cmd/go#hdr-Build_and_test_caching' }
        @{ Id = 'GoModuleCache'; Name = 'Go module downloads'; Group = 'Investigate'; Mode = 'None'; Kind = 'Package cache'
            Command = 'go'; Arguments = @('env', 'GOMODCACHE'); Environment = @('GOMODCACHE'); Suffix = ''
            Default = '~/go/pkg/mod'; DefaultWindows = '%USERPROFILE%\go\pkg\mod'
            What = 'Source of every Go module a project used, kept read-only.'
            IfGone = 'Go downloads them again, which needs the network; clean it with go clean -modcache.'
            Source = 'https://go.dev/ref/mod#module-cache' }
        @{ Id = 'CargoDownloadCache'; Name = 'Rust package downloads'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = ''; Arguments = @(); Environment = @('CARGO_HOME'); Suffix = 'registry/cache'
            Default = '~/.cargo'; DefaultWindows = '%USERPROFILE%\.cargo'
            What = 'Rust package archives cargo downloaded earlier.'
            IfGone = 'cargo downloads them again the next time a build needs them.'
            Source = 'https://doc.rust-lang.org/cargo/guide/cargo-home.html' }
        @{ Id = 'GradleCache'; Name = 'Gradle download cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Build cache'
            Command = ''; Arguments = @(); Environment = @('GRADLE_USER_HOME'); Suffix = 'caches'
            Default = '~/.gradle'; DefaultWindows = '%USERPROFILE%\.gradle'
            What = 'Libraries and build output Gradle kept from earlier builds.'
            IfGone = 'Gradle downloads and rebuilds them on the next build, which is slower once.'
            Source = 'https://docs.gradle.org/current/userguide/directory_layout.html' }
        @{ Id = 'NuGetHttpCache'; Name = 'NuGet download cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'dotnet'; Arguments = @('nuget', 'locals', 'all', '--list'); Parse = 'http-cache'; Environment = @(); Suffix = ''
            Default = '~/.local/share/NuGet/http-cache'; DefaultWindows = '%LOCALAPPDATA%\NuGet\v3-cache'
            What = 'Package listings and downloads NuGet kept.'
            IfGone = 'NuGet downloads them again the next time it restores.'
            Source = 'https://learn.microsoft.com/en-us/nuget/consume-packages/managing-the-global-packages-and-cache-folders' }
        @{ Id = 'NuGetPackages'; Name = 'NuGet package store'; Group = 'Investigate'; Mode = 'None'; Kind = 'Package cache'
            Command = 'dotnet'; Arguments = @('nuget', 'locals', 'all', '--list'); Parse = 'global-packages'; Environment = @('NUGET_PACKAGES'); Suffix = ''
            Default = '~/.nuget/packages'; DefaultWindows = '%USERPROFILE%\.nuget\packages'
            What = 'Every package version any project on this machine restored.'
            IfGone = 'Projects restore them again, which needs the network and the package source.'
            Source = 'https://learn.microsoft.com/en-us/nuget/consume-packages/managing-the-global-packages-and-cache-folders' }
    )

    # folders recognised by name; Roots limits where the name counts (empty means anywhere)
    NameRules = @(
        @{ Id = 'AppCacheFolder'; Name = 'Browser or app cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'App cache'
            Names = @('Cache', 'Code Cache', 'GPUCache', 'ShaderCache', 'GrShaderCache', 'GraphiteDawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache', 'DawnCache', 'CachedData', 'CachedExtensionVSIXs', 'CachedProfilesData', 'Cached Theme Pak')
            Roots = @('~/.config', '~/.local/share', '~/.var/app', '~/snap', '%APPDATA%', '%LOCALAPPDATA%')
            What = 'The cache a browser or an Electron app keeps inside its own data folder.'
            IfGone = 'The app builds it again, so its next start or page loads are slower once.'
            Source = 'https://chromium.googlesource.com/chromium/src/+/main/docs/user_data_dir.md' }
        @{ Id = 'PythonBytecode'; Name = 'Python compiled files'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Build cache'
            Names = @('__pycache__'); Roots = @()
            What = 'Compiled copies of Python files.'
            IfGone = 'Python compiles them again the next time the code runs.'
            Source = 'https://docs.python.org/3/tutorial/modules.html#compiled-python-files' }
        @{ Id = 'ProjectDependencies'; Name = 'Project dependencies'; Group = 'Investigate'; Mode = 'None'; Kind = 'Project dependencies'
            Names = @('node_modules'); Roots = @()
            What = 'The packages one JavaScript project installed.'
            IfGone = 'npm install rebuilds it, which needs the network and the lock file.'
            Source = 'https://docs.npmjs.com/cli/configuring-npm/folders' }
        @{ Id = 'SharedAppCache'; Name = 'App cache for all users'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'
            Names = @('Cache', 'Code Cache', 'GPUCache', 'ShaderCache'); Roots = @('%ProgramData%')
            What = 'A cache a program keeps for every user of the machine; needs administrator rights.'
            IfGone = 'The program builds it again.'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid' }
        @{ Id = 'FlatpakAndSnapCache'; Name = 'Sandboxed app cache'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'
            Names = @('.cache'); Roots = @('~/snap', '~/.var/app')
            What = 'The cache folder of a snap or flatpak app.'
            IfGone = 'The app builds it again, unless it stored something there that only it knows.'
            Source = 'https://docs.flatpak.org/en/latest/sandbox-permissions.html' }
        @{ Id = 'CacheNamedFolder'; Name = 'Folder named like a cache'; Group = 'Investigate'; Mode = 'None'; Kind = 'Unknown cache'
            Names = @('.cache', 'caches', 'cache', '.tmp'); Roots = @()
            What = 'A folder whose name says cache, in a place nothing here knows.'
            IfGone = 'Only the program or project that made it knows whether it is rebuilt.'
            Source = 'https://specifications.freedesktop.org/basedir-spec/latest/' }
    )

    # a marker file shows what its folder is
    MarkerRules = @(
        @{ Id = 'TaggedCache'; Name = 'Cache the program marked'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Tagged cache'
            Marker = 'CACHEDIR.TAG'
            What = 'A folder whose program wrote a valid CACHEDIR.TAG, the standard way to say this folder only holds a cache.'
            IfGone = 'The program fills it again.'
            Source = 'https://bford.info/cachedir/' }
        @{ Id = 'VirtualEnvironment'; Name = 'Python virtual environment'; Group = 'Investigate'; Mode = 'None'; Kind = 'Virtual environment'
            Marker = 'pyvenv.cfg'
            What = 'The Python and the packages one project installed for itself.'
            IfGone = 'The project needs the environment made and its packages installed again.'
            Source = 'https://docs.python.org/3/library/venv.html' }
    )

    # every folder directly inside these is a place of its own
    ChildRules = @(
        @{ Id = 'UserCacheFolder'; Name = 'Folder in the user cache'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'
            Roots = @('~/.cache', '%XDG_CACHE_HOME%')
            What = 'A folder one program keeps in your cache directory.'
            IfGone = 'The program is meant to rebuild it, but only the program knows whether it still can.'
            Source = 'https://specifications.freedesktop.org/basedir-spec/latest/' }
    )

    # what makes a big folder or file Investigate, and how big is too big; every number is a setting
    Review = @{
        ShareOfDriveUsedPercent = 5
        ShareMinimumBytes       = 2147483648
        HugeFileBytes           = 5368709120
        StaleDays               = 180
        StaleMinimumBytes       = 5368709120
        BackupMinimumBytes      = 536870912
        BackupMinimumAgeDays    = 30
        LogFolderBytes          = 1073741824
        LogFileBytes            = 536870912
        CopyMinimumBytes        = 1073741824
        ContainerShare          = 0.5
        FoundPlaceMinimumBytes  = 52428800
        LargestFileCount        = 15
    }
}
