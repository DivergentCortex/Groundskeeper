#
# What Groundskeeper knows about the places it finds on a drive. The scan finds places by where they
# are, what they are called and what marks them; this file says what a found place is and what
# happens when it goes. A place nothing here describes is still listed, with its size, as Investigate.
#
# Group       Safe         the owning program makes it again by itself, so Invoke-Groundskeeper -Apply may empty it
#             Investigate  only a person can judge it; it is listed and never removed
# Mode        Contents     removing means deleting what is inside the folder and keeping the folder
#             None         listed only (always the mode of an Investigate entry)
# Platform    Linux, Windows or Any
# Kind        a short plain label for the sort column
# What        one line on what the place is
# IfGone      one line on what happens when it is removed
# Source      where the knowledge comes from, a URL checked against the page it cites
# Volatility  how the place grows, plain text: grows daily, grows with use, grows with browsing,
#             grows on updates, grows on installs, grows on crashes, grows on downloads,
#             grows with deletes, grows with edits, grows with deployments, grows on logs,
#             fixed after change, stable
# Cleaner     optional, the owning program's own cleanup command as plain text; it is shown next to
#             the place and never run by Groundskeeper; on an Investigate entry it is information only
#
# Never removed by Groundskeeper, in writing: AI models, git working trees, browser profiles, and
# stores the system manages, such as WinSxS. Each is Investigate here with Mode None, so no command
# can delete it; the page shows the owning system's own command instead.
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
            Volatility = 'grows with browsing'
            Source = 'https://specifications.freedesktop.org/thumbnail/latest-single/' }
        @{ Id = 'WindowsUserTemp'; Name = 'Temporary files'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Temporary files'
            Path = @('%TEMP%')
            What = 'Scratch files programs leave in your temporary folder.'
            IfGone = 'Nothing, programs make new ones; files a program still holds open are skipped.'
            Volatility = 'grows daily'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-gettemppath2w' }
        @{ Id = 'WindowsCrashDumps'; Name = 'Crash dumps'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Crash dumps'
            Path = @('%LOCALAPPDATA%\CrashDumps')
            What = 'Memory snapshots Windows saved when a program crashed.'
            IfGone = 'Nothing, unless you wanted to send one to a developer.'
            Volatility = 'grows on crashes'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/wer/collecting-user-mode-dumps' }
        @{ Id = 'WindowsInternetCache'; Name = 'Internet cache'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Browser cache'
            Path = @('%LOCALAPPDATA%\Microsoft\Windows\INetCache')
            What = 'Web pages and pictures Windows components kept for speed.'
            IfGone = 'They are downloaded again when needed.'
            Volatility = 'grows with browsing'
            Cleaner = 'cleanmgr'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid' }
        @{ Id = 'WindowsShaderCache'; Name = 'DirectX shader cache'; Group = 'Safe'; Platform = 'Windows'; Mode = 'Contents'; Kind = 'Shader cache'
            Path = @('%LOCALAPPDATA%\D3DSCache')
            What = 'Compiled graphics shaders for games and programs.'
            IfGone = 'Windows compiles them again, so a game may load slower once.'
            Volatility = 'grows on updates'
            Cleaner = 'cleanmgr'
            Source = 'https://microsoft.github.io/DirectX-Specs/d3d/ShaderCache.html' }
        @{ Id = 'WindowsUserErrorReports'; Name = 'Error reports (your account)'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Error reports'
            Path = @('%LOCALAPPDATA%\Microsoft\Windows\WER')
            What = 'Reports Windows kept about programs that failed.'
            IfGone = 'You can no longer look at or send those reports.'
            Volatility = 'grows on crashes'
            Source = 'https://learn.microsoft.com/en-us/archive/blogs/yongrhee/drwtsn32-on-windows-vistawindows-server-2008windows-7windows-server-2008-r2' }
        @{ Id = 'WindowsSystemTemp'; Name = 'Windows temporary files'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Temporary files'
            Path = @('%SystemRoot%\Temp')
            What = 'Scratch files Windows and installers keep; most of it needs administrator rights to remove.'
            IfGone = 'Mostly nothing, but an installer or update that is running may need what it holds.'
            Volatility = 'grows on installs'
            Cleaner = 'cleanmgr'
            Source = 'https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/cleanmgr' }
        @{ Id = 'WindowsUpdateDownloads'; Name = 'Windows Update downloads'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Windows Update'
            Path = @('%SystemRoot%\SoftwareDistribution\Download')
            What = 'Update files Windows downloaded; removing them needs administrator rights and the update service stopped.'
            IfGone = 'Windows downloads what it still needs again.'
            Volatility = 'grows on updates'
            Cleaner = 'cleanmgr'
            Source = 'https://learn.microsoft.com/en-us/troubleshoot/windows-client/installing-updates-features-roles/additional-resources-for-windows-update' }
        @{ Id = 'WindowsDeliveryOptimization'; Name = 'Delivery Optimization cache'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Windows Update'
            Path = @('%SystemRoot%\ServiceProfiles\NetworkService\AppData\Local\Microsoft\Windows\DeliveryOptimization\Cache')
            What = 'Update and app pieces Windows keeps to share with other PCs; needs administrator rights.'
            IfGone = 'Windows downloads them again when needed.'
            Volatility = 'grows on updates'
            Cleaner = 'Delete-DeliveryOptimizationCache'
            Source = 'https://learn.microsoft.com/en-us/windows/deployment/do/delivery-optimization-workflow' }
        @{ Id = 'WindowsErrorReports'; Name = 'Error reports (system)'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Error reports'
            Path = @('%ProgramData%\Microsoft\Windows\WER')
            What = 'Reports Windows kept about programs that failed; needs administrator rights.'
            IfGone = 'You can no longer look at or send those reports.'
            Volatility = 'grows on crashes'
            Source = 'https://learn.microsoft.com/en-us/archive/blogs/yongrhee/drwtsn32-on-windows-vistawindows-server-2008windows-7windows-server-2008-r2' }
        @{ Id = 'WindowsMinidumps'; Name = 'Small memory dumps'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Crash dumps'
            Path = @('%SystemRoot%\Minidump')
            What = 'Small crash dumps Windows writes on a blue screen; needs administrator rights to remove.'
            IfGone = 'Nothing, unless someone is still diagnosing the crash.'
            Volatility = 'grows on crashes'
            Source = 'https://learn.microsoft.com/en-us/windows-hardware/drivers/debugger/small-memory-dump' }
        @{ Id = 'WindowsLiveKernelReports'; Name = 'Kernel live dumps'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Crash dumps'
            Path = @('%SystemRoot%\LiveKernelReports')
            What = 'Live dumps Windows writes when a component hangs or resets; needs administrator rights to remove.'
            IfGone = 'Nothing, unless someone is still diagnosing the hang.'
            Volatility = 'grows on crashes'
            Source = 'https://learn.microsoft.com/en-us/windows-hardware/drivers/debugger/kernel-live-dump-code-reference' }
        @{ Id = 'WindowsOld'; Name = 'Previous Windows installation'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Old Windows'
            Path = @('%SystemDrive%\Windows.old')
            What = 'The copy of Windows kept after an upgrade so you can go back; needs administrator rights to remove.'
            IfGone = 'You cannot roll back to the earlier Windows.'
            Volatility = 'fixed after change'
            Cleaner = 'cleanmgr /autoclean'
            Source = 'https://support.microsoft.com/en-us/windows/delete-your-previous-version-of-windows-f8b26680-e083-c710-b757-7567d69dbb74' }
        @{ Id = 'WindowsUpgradeLeftovers'; Name = 'Upgrade leftovers'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Old Windows'
            Path = @('%SystemDrive%\$Windows.~BT', '%SystemDrive%\$Windows.~WS')
            What = 'Installation files left by a Windows feature update; needs administrator rights to remove.'
            IfGone = 'You can no longer roll back to the previous Windows version from them.'
            Volatility = 'fixed after change'
            Cleaner = 'cleanmgr /autoclean'
            Source = 'https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/cleanmgr' }
        @{ Id = 'WindowsWinSxS'; Name = 'Windows component store'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Windows components'
            Path = @('%SystemRoot%\WinSxS')
            What = 'Every installed Windows component and the previous versions kept for rollback; hard links make the folder look larger than the space it uses. Windows manages this store and Groundskeeper never removes it.'
            IfGone = 'Never delete this folder. Reduce it with DISM StartComponentCleanup; deleting it can stop Windows from booting or updating.'
            Volatility = 'grows on updates'
            Cleaner = 'Dism.exe /online /Cleanup-Image /StartComponentCleanup'
            Source = 'https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/clean-up-the-winsxs-folder' }
        @{ Id = 'WindowsInstallerCache'; Name = 'Windows Installer cache'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Installers'
            Path = @('%SystemRoot%\Installer')
            What = 'Cached .msi and .msp installers Windows keeps for repair, update and uninstall of installed programs.'
            IfGone = 'Do not delete. Removing files here can break repair, update and uninstall, and the files cannot be copied from another machine.'
            Volatility = 'grows with installs'
            Source = 'https://learn.microsoft.com/en-us/troubleshoot/windows-client/application-management/missing-windows-installer-cache' }
        @{ Id = 'VisualStudioPackageCache'; Name = 'Visual Studio package cache'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Installers'
            Path = @('%ProgramData%\Microsoft\VisualStudio\Packages')
            What = 'Downloaded Visual Studio packages kept so Visual Studio can be repaired without the network; needs administrator rights.'
            IfGone = 'Repair and modify then need the network to download the packages again; the Visual Studio Installer can disable or move this cache.'
            Volatility = 'grows on installs'
            Cleaner = 'vs_installer.exe --nocache'
            Source = 'https://learn.microsoft.com/en-us/visualstudio/install/configure-policies-for-enterprise-deployments' }
        @{ Id = 'ConfigMgrClientCache'; Name = 'Configuration Manager client cache'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Software deployment'
            Path = @('%SystemRoot%\ccmcache')
            What = 'Packages the Configuration Manager client downloaded to install; needs administrator rights.'
            IfGone = 'The client downloads a package again when a deployment needs it, and a running deployment can fail.'
            Volatility = 'grows with deployments'
            Cleaner = 'Configuration Manager Properties -> Delete Files'
            Source = 'https://learn.microsoft.com/en-us/mem/configmgr/core/clients/manage/manage-clients' }
        @{ Id = 'WindowsLogs'; Name = 'Windows component logs'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Log'
            Path = @('%SystemRoot%\Logs')
            What = 'Logs of Windows servicing and setup; needs administrator rights.'
            IfGone = 'Troubleshooting an update or setup problem has less to go on.'
            Volatility = 'grows on updates'
            Source = 'https://learn.microsoft.com/en-us/troubleshoot/windows-client/deployment/windows-update-logs' }
        @{ Id = 'WindowsRecycleBin'; Name = 'Recycle Bin'; Group = 'Investigate'; Platform = 'Windows'; Mode = 'None'; Kind = 'Trash'
            Path = @('%SystemDrive%\$Recycle.Bin')
            What = 'Files deleted from this drive and kept for restore.'
            IfGone = 'They are gone for good.'
            Volatility = 'grows with deletes'
            Cleaner = 'Clear-RecycleBin'
            Source = 'https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/cleanmgr' }

        @{ Id = 'SystemPackageCache'; Name = 'System package cache'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'System cache'
            Path = @('/var/cache')
            What = 'Downloaded packages and data the system and package manager keep; needs root to remove.'
            IfGone = 'The package manager downloads again; clean it with the package manager, not by hand.'
            Volatility = 'grows on installs'
            Source = 'https://specifications.freedesktop.org/fhs/latest-single/' }
        @{ Id = 'SystemJournal'; Name = 'System journal'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Log'
            Path = @('/var/log/journal')
            What = 'The systemd journal, the record of what the system and its services logged.'
            IfGone = 'Older log history is lost; shrink it with journalctl --vacuum-size rather than deleting files.'
            Volatility = 'grows daily'
            Cleaner = 'journalctl --vacuum-size=500M'
            Source = 'https://www.freedesktop.org/software/systemd/man/latest/journald.conf.html' }
        @{ Id = 'SystemLogs'; Name = 'System logs'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Log'
            Path = @('/var/log')
            What = 'Logs of the system and the services on it.'
            IfGone = 'Older history is lost; rotation normally keeps these small.'
            Volatility = 'grows on logs'
            Source = 'https://specifications.freedesktop.org/fhs/latest-single/' }
        @{ Id = 'SnapRevisions'; Name = 'Snap package images'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'System cache'
            Path = @('/var/lib/snapd/snaps')
            What = 'Every installed snap revision, including disabled old ones that snap keeps for rollback.'
            IfGone = 'Remove old revisions with snap remove --revision, never by deleting files here; set refresh.retain to keep fewer.'
            Volatility = 'grows on updates'
            Cleaner = 'snap remove <snap> --revision=<rev>'
            Source = 'https://snapcraft.io/docs/how-to-guides/manage-snaps/manage-updates/' }
        @{ Id = 'SystemTemp'; Name = 'Temporary files that survive a reboot'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Temporary files'
            Path = @('/var/tmp')
            What = 'Scratch files that programs expect to keep across a restart.'
            IfGone = 'A program that still needs one of them fails or starts over.'
            Volatility = 'grows with use'
            Source = 'https://specifications.freedesktop.org/fhs/latest-single/' }
        @{ Id = 'LinuxTemp'; Name = 'Temporary files'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Temporary files'
            Path = @('/tmp')
            What = 'Scratch files programs keep during a run; often cleared at boot and often a memory filesystem.'
            IfGone = 'A running program that still needs one of them fails or starts over.'
            Volatility = 'grows with use'
            Source = 'https://specifications.freedesktop.org/fhs/latest-single/' }
        @{ Id = 'AptPackageCache'; Name = 'APT package cache'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'System cache'
            Path = @('/var/cache/apt/archives')
            What = 'Downloaded .deb packages apt keeps so it can reinstall without the network; needs root to empty.'
            IfGone = 'apt downloads them again when a package is installed; clean with apt-get clean rather than deleting by hand.'
            Volatility = 'grows on installs'
            Cleaner = 'apt-get clean'
            Source = 'https://manpages.debian.org/testing/apt/apt-get.8.en.html' }
        @{ Id = 'DnfPackageCache'; Name = 'DNF package cache'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'System cache'
            Path = @('/var/cache/dnf')
            What = 'Cached package metadata and packages dnf keeps; needs root to remove.'
            IfGone = 'dnf downloads them again on the next update; clean with dnf clean all.'
            Volatility = 'grows on installs'
            Cleaner = 'dnf clean all'
            Source = 'https://dnf.readthedocs.io/en/latest/command_ref.html' }
        @{ Id = 'TrashLinux'; Name = 'Trash'; Group = 'Investigate'; Platform = 'Linux'; Mode = 'None'; Kind = 'Trash'
            Path = @('~/.local/share/Trash')
            What = 'Files you moved to the trash.'
            IfGone = 'They are gone for good.'
            Volatility = 'grows with deletes'
            Cleaner = 'gio trash --empty'
            Source = 'https://specifications.freedesktop.org/trash/latest/' }

        @{ Id = 'HuggingFaceModels'; Name = 'Hugging Face models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'AI models'
            Path = @('~/.cache/huggingface')
            What = 'AI models and datasets downloaded by Hugging Face tools; Groundskeeper never removes them.'
            IfGone = 'They download again when used, which can take hours on a slow line.'
            Volatility = 'grows on downloads'
            Cleaner = 'hf cache prune'
            Source = 'https://huggingface.co/docs/huggingface_hub/guides/manage-cache' }
        @{ Id = 'ModelScopeModels'; Name = 'ModelScope models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'AI models'
            Path = @('~/.cache/modelscope')
            What = 'AI models and datasets downloaded by ModelScope tools; Groundskeeper never removes them.'
            IfGone = 'They download again when used, which can be slow, and a model that is no longer published cannot be fetched at all.'
            Volatility = 'grows on downloads'
            Source = 'https://modelscope.cn/docs/models/download' }
        @{ Id = 'PlaywrightBrowsers'; Name = 'Playwright browsers'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Test browsers'
            Path = @('~/.cache/ms-playwright', '%LOCALAPPDATA%\ms-playwright')
            What = 'The browser builds Playwright downloads for automation; a program may be using one right now.'
            IfGone = 'Playwright downloads the builds again with playwright install, and automation that needs one fails until then.'
            Volatility = 'grows on updates'
            Cleaner = 'npx playwright uninstall'
            Source = 'https://playwright.dev/docs/browsers' }
        @{ Id = 'PuppeteerBrowsers'; Name = 'Puppeteer browsers'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Test browsers'
            Path = @('~/.cache/puppeteer', '%USERPROFILE%\.cache\puppeteer')
            What = 'The Chrome builds Puppeteer downloads for automation; a program may be using one right now.'
            IfGone = 'Puppeteer downloads the build again on install, and automation that needs one fails until then.'
            Volatility = 'grows on updates'
            Source = 'https://pptr.dev/browsers-api' }
        @{ Id = 'OllamaModels'; Name = 'Ollama models'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'AI models'
            Path = @('~/.ollama/models')
            What = 'Language models pulled for Ollama; Groundskeeper never removes them.'
            IfGone = 'Each has to be pulled again before it can be used.'
            Volatility = 'grows on downloads'
            Cleaner = 'ollama rm <model>'
            Source = 'https://docs.ollama.com/faq' }
        @{ Id = 'DockerData'; Name = 'Docker images and containers'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Containers'
            Path = @('~/.docker/desktop', '~/.local/share/docker', '/var/lib/docker')
            What = 'The disk Docker keeps its images, containers and volumes in; Docker Desktop stores it in a sparse virtual disk that can look far larger than the space it uses, while native Docker uses an ordinary folder (the data-root).'
            IfGone = 'Images are pulled again, and anything stored only in a container or volume is lost. docker info --format "{{.DockerRootDir}}" shows the data folder. docker system prune is information only, never a safe cleanup: it removes stopped containers, unused networks and images, and can delete things you still want.'
            Volatility = 'grows with use'
            Cleaner = 'docker system prune'
            Source = 'https://docs.docker.com/engine/storage/' }
        @{ Id = 'PodmanStorage'; Name = 'Podman images and containers'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Containers'
            Path = @('~/.local/share/containers', '/var/lib/containers')
            What = 'The storage Podman keeps its images and containers in.'
            IfGone = 'Images are pulled again, and anything stored only in a container or volume is lost. podman system prune is information only, never a safe cleanup: it removes stopped containers, unused networks and images, and can delete things you still want.'
            Volatility = 'grows with use'
            Cleaner = 'podman system prune'
            Source = 'https://docs.podman.io/en/latest/markdown/podman-system-prune.1.html' }
        @{ Id = 'ClaudeFileHistory'; Name = 'Claude saved file history'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'App history'
            Path = @('~/.claude/file-history')
            What = 'Earlier copies of files Claude Code edited, used for checkpoint restore.'
            IfGone = 'You can no longer rewind to those copies.'
            Volatility = 'grows with edits'
            Cleaner = 'claude purge <project>'
            Source = 'https://code.claude.com/docs/en/claude-directory.md' }
        @{ Id = 'Downloads'; Name = 'Downloads folder'; Group = 'Investigate'; Platform = 'Any'; Mode = 'None'; Kind = 'Your files'
            Path = @('~/Downloads')
            What = 'Whatever you downloaded and kept.'
            IfGone = 'Only you know which of it you still need.'
            Volatility = 'grows on downloads'
            Source = 'https://specifications.freedesktop.org/basedir/latest/' }
    )

    # package tool caches, found where the tool is set to keep them: the tool is asked, then its
    # environment variable, then its default folder. Suffix is the part of that folder that is the cache.
    ToolRules = @(
        @{ Id = 'NpmCache'; Name = 'Node package cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'npm'; Arguments = @('config', 'get', 'cache'); Environment = @('npm_config_cache'); Suffix = '_cacache'
            Default = '~/.npm'; DefaultWindows = '%LOCALAPPDATA%\npm-cache'
            What = 'Packages npm downloaded earlier.'
            IfGone = 'npm downloads them again the next time it needs them.'
            Volatility = 'grows on installs'
            Cleaner = 'npm cache clean --force'
            Source = 'https://docs.npmjs.com/cli/v10/commands/npm-cache' }
        @{ Id = 'PipCache'; Name = 'Python download cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'pip'; Arguments = @('cache', 'dir'); Environment = @('PIP_CACHE_DIR'); Suffix = ''
            Default = '~/.cache/pip'; DefaultWindows = '%LOCALAPPDATA%\pip\Cache'
            What = 'Packages pip downloaded earlier.'
            IfGone = 'pip downloads them again the next time it needs them.'
            Volatility = 'grows on installs'
            Cleaner = 'pip cache purge'
            Source = 'https://pip.pypa.io/en/stable/cli/pip_cache/' }
        @{ Id = 'YarnCache'; Name = 'Yarn package cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'yarn'; Arguments = @('cache', 'dir'); Environment = @('YARN_CACHE_FOLDER'); Suffix = ''
            Default = '~/.cache/yarn'; DefaultWindows = '%LOCALAPPDATA%\Yarn\Cache'
            What = 'Packages yarn downloaded earlier.'
            IfGone = 'yarn downloads them again the next time it needs them.'
            Volatility = 'grows on installs'
            Cleaner = 'yarn cache clean'
            Source = 'https://classic.yarnpkg.com/en/docs/cli/cache' }
        @{ Id = 'GoBuildCache'; Name = 'Go build cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Build cache'
            Command = 'go'; Arguments = @('env', 'GOCACHE'); Environment = @('GOCACHE'); Suffix = ''
            Default = '~/.cache/go-build'; DefaultWindows = '%LOCALAPPDATA%\go-build'
            What = 'Compiled pieces of Go programs.'
            IfGone = 'Go compiles them again on the next build, which is slower once.'
            Volatility = 'grows with use'
            Cleaner = 'go clean -cache'
            Source = 'https://pkg.go.dev/cmd/go#hdr-Build_and_test_caching' }
        @{ Id = 'GoModuleCache'; Name = 'Go module downloads'; Group = 'Investigate'; Mode = 'None'; Kind = 'Package cache'
            Command = 'go'; Arguments = @('env', 'GOMODCACHE'); Environment = @('GOMODCACHE'); Suffix = ''
            Default = '~/go/pkg/mod'; DefaultWindows = '%USERPROFILE%\go\pkg\mod'
            What = 'Source of every Go module a project used, kept read-only.'
            IfGone = 'Go downloads them again, which needs the network; clean it with go clean -modcache.'
            Volatility = 'grows with use'
            Cleaner = 'go clean -modcache'
            Source = 'https://go.dev/ref/mod#module-cache' }
        @{ Id = 'CargoDownloadCache'; Name = 'Rust package downloads'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = ''; Arguments = @(); Environment = @('CARGO_HOME'); Suffix = 'registry/cache'
            Default = '~/.cargo'; DefaultWindows = '%USERPROFILE%\.cargo'
            What = 'Rust package archives cargo downloaded earlier.'
            IfGone = 'cargo downloads them again the next time a build needs them.'
            Volatility = 'grows on installs'
            Source = 'https://doc.rust-lang.org/cargo/guide/cargo-home.html' }
        @{ Id = 'GradleCache'; Name = 'Gradle download cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Build cache'
            Command = ''; Arguments = @(); Environment = @('GRADLE_USER_HOME'); Suffix = 'caches'
            Default = '~/.gradle'; DefaultWindows = '%USERPROFILE%\.gradle'
            What = 'Libraries and build output Gradle kept from earlier builds.'
            IfGone = 'Gradle downloads and rebuilds them on the next build, which is slower once.'
            Volatility = 'grows on installs'
            Source = 'https://docs.gradle.org/current/userguide/directory_layout.html' }
        @{ Id = 'NuGetHttpCache'; Name = 'NuGet download cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Package cache'
            Command = 'dotnet'; Arguments = @('nuget', 'locals', 'all', '--list'); Parse = 'http-cache'; Environment = @(); Suffix = ''
            Default = '~/.local/share/NuGet/http-cache'; DefaultWindows = '%LOCALAPPDATA%\NuGet\v3-cache'
            What = 'Package listings and downloads NuGet kept.'
            IfGone = 'NuGet downloads them again the next time it restores.'
            Volatility = 'grows on installs'
            Cleaner = 'dotnet nuget locals http-cache --clear'
            Source = 'https://learn.microsoft.com/en-us/nuget/consume-packages/managing-the-global-packages-and-cache-folders' }
        @{ Id = 'NuGetPackages'; Name = 'NuGet package store'; Group = 'Investigate'; Mode = 'None'; Kind = 'Package cache'
            Command = 'dotnet'; Arguments = @('nuget', 'locals', 'all', '--list'); Parse = 'global-packages'; Environment = @('NUGET_PACKAGES'); Suffix = ''
            Default = '~/.nuget/packages'; DefaultWindows = '%USERPROFILE%\.nuget\packages'
            What = 'Every package version any project on this machine restored.'
            IfGone = 'Projects restore them again, which needs the network and the package source.'
            Volatility = 'grows on installs'
            Cleaner = 'dotnet nuget locals global-packages --clear'
            Source = 'https://learn.microsoft.com/en-us/nuget/consume-packages/managing-the-global-packages-and-cache-folders' }
    )

    # folders recognised by name; Roots limits where the name counts (empty means anywhere)
    NameRules = @(
        @{ Id = 'AppCacheFolder'; Name = 'Browser or app cache'; Group = 'Safe'; Mode = 'Contents'; Kind = 'App cache'
            Names = @('Cache', 'Code Cache', 'GPUCache', 'ShaderCache', 'GrShaderCache', 'GraphiteDawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache', 'DawnCache', 'CachedData', 'CachedExtensionVSIXs', 'CachedProfilesData', 'Cached Theme Pak')
            Roots = @('~/.config', '~/.local/share', '~/.var/app', '~/snap', '%APPDATA%', '%LOCALAPPDATA%')
            What = 'The cache a browser or an Electron app keeps inside its own data folder.'
            IfGone = 'The app builds it again, so its next start or page loads are slower once.'
            Volatility = 'grows with browsing'
            Source = 'https://chromium.googlesource.com/chromium/src/+/main/docs/user_data_dir.md' }
        @{ Id = 'PythonBytecode'; Name = 'Python compiled files'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Build cache'
            Names = @('__pycache__'); Roots = @()
            What = 'Compiled copies of Python files.'
            IfGone = 'Python compiles them again the next time the code runs.'
            Volatility = 'grows with use'
            Source = 'https://docs.python.org/3/tutorial/modules.html#compiled-python-files' }
        @{ Id = 'ProjectDependencies'; Name = 'Project dependencies'; Group = 'Investigate'; Mode = 'None'; Kind = 'Project dependencies'
            Names = @('node_modules'); Roots = @()
            What = 'The packages one JavaScript project installed.'
            IfGone = 'npm install rebuilds it, which needs the network and the lock file.'
            Volatility = 'grows on installs'
            Source = 'https://docs.npmjs.com/cli/v10/configuring-npm/folders' }
        @{ Id = 'GitRepository'; Name = 'Git repository'; Group = 'Investigate'; Mode = 'None'; Kind = 'Git repository'
            Names = @('.git'); Roots = @()
            What = 'The history, branches and settings of a git working tree; the working files around it hold your uncommitted changes. Groundskeeper never removes a git working tree.'
            IfGone = 'Never delete this folder; you lose the project history and branches. Shrink it with git gc or git gc --prune=now.'
            Volatility = 'grows with edits'
            Cleaner = 'git gc'
            Source = 'https://git-scm.com/docs/git-gc' }
        @{ Id = 'ChromiumBrowserProfile'; Name = 'Chromium browser profile'; Group = 'Investigate'; Mode = 'None'; Kind = 'Browser profile'
            Names = @('User Data'); Roots = @('~/.config', '%APPDATA%', '%LOCALAPPDATA%')
            What = 'A Chromium browser profile for Chrome, Edge, Brave or an Electron app: bookmarks, passwords, history, extensions and saved pages. Groundskeeper never removes a browser profile.'
            IfGone = 'Never delete this folder; you lose bookmarks, passwords and extensions. Clear cache folders inside it, or use the browser settings to clear browsing data.'
            Volatility = 'grows with browsing'
            Cleaner = 'Browser settings > Clear browsing data'
            Source = 'https://chromium.googlesource.com/chromium/src/+/main/docs/user_data_dir.md' }
        @{ Id = 'MozillaProfile'; Name = 'Firefox or Thunderbird profile'; Group = 'Investigate'; Mode = 'None'; Kind = 'Browser profile'
            Names = @('.mozilla', 'Mozilla'); Roots = @()
            What = 'A Firefox or Thunderbird profile: bookmarks, passwords, mail, history and extensions. Groundskeeper never removes a browser profile.'
            IfGone = 'Never delete this folder; you lose bookmarks, passwords and mail. Clear cache folders inside it, or use the browser settings to clear browsing data.'
            Volatility = 'grows with browsing'
            Cleaner = 'Browser settings > Clear browsing data'
            Source = 'https://support.mozilla.org/en-US/kb/profiles-where-firefox-stores-user-data' }
        @{ Id = 'SharedAppCache'; Name = 'App cache for all users'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'
            Names = @('Cache', 'Code Cache', 'GPUCache', 'ShaderCache'); Roots = @('%ProgramData%')
            What = 'A cache a program keeps for every user of the machine; needs administrator rights.'
            IfGone = 'The program builds it again.'
            Volatility = 'grows with browsing'
            Cleaner = 'cleanmgr'
            Source = 'https://learn.microsoft.com/en-us/windows/win32/shell/knownfolderid' }
        @{ Id = 'FlatpakAndSnapCache'; Name = 'Sandboxed app cache'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'
            Names = @('.cache'); Roots = @('~/snap', '~/.var/app')
            What = 'The cache folder of a snap or flatpak app.'
            IfGone = 'The app builds it again, unless it stored something there that only it knows.'
            Volatility = 'grows with use'
            Source = 'https://docs.flatpak.org/en/latest/sandbox-permissions.html' }
        @{ Id = 'CacheNamedFolder'; Name = 'Folder named like a cache'; Group = 'Investigate'; Mode = 'None'; Kind = 'Unknown cache'
            Names = @('.cache', 'caches', 'cache', '.tmp'); Roots = @()
            What = 'A folder whose name says cache, in a place nothing here knows.'
            IfGone = 'Only the program or project that made it knows whether it is rebuilt.'
            Volatility = 'grows with use'
            Source = 'https://specifications.freedesktop.org/basedir/latest/' }
    )

    # a marker file shows what its folder is
    MarkerRules = @(
        @{ Id = 'TaggedCache'; Name = 'Cache the program marked'; Group = 'Safe'; Mode = 'Contents'; Kind = 'Tagged cache'
            Marker = 'CACHEDIR.TAG'
            What = 'A folder whose program wrote a valid CACHEDIR.TAG, the standard way to say this folder only holds a cache.'
            IfGone = 'The program fills it again.'
            Volatility = 'grows with use'
            Source = 'https://bford.info/cachedir/' }
        @{ Id = 'VirtualEnvironment'; Name = 'Python virtual environment'; Group = 'Investigate'; Mode = 'None'; Kind = 'Virtual environment'
            Marker = 'pyvenv.cfg'
            What = 'The Python and the packages one project installed for itself.'
            IfGone = 'The project needs the environment made and its packages installed again.'
            Volatility = 'stable'
            Source = 'https://docs.python.org/3/library/venv.html' }
    )

    # every folder directly inside these is a place of its own
    ChildRules = @(
        @{ Id = 'UserCacheFolder'; Name = 'Folder in the user cache'; Group = 'Investigate'; Mode = 'None'; Kind = 'App cache'
            Roots = @('~/.cache', '%XDG_CACHE_HOME%')
            What = 'A folder one program keeps in your cache directory.'
            IfGone = 'The program is meant to rebuild it, but only the program knows whether it still can.'
            Volatility = 'grows with use'
            Source = 'https://specifications.freedesktop.org/basedir/latest/' }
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
        SmallPlaceBytes         = 10485760
        LargeFileListBytes      = 268435456
        LargestFileCount        = 15
        ManySmallFilesCount     = 100000
        SmallFileAverageBytes   = 65536
    }
}
