#
# Rule set for Invoke-KeeperCacheRetention.
#
# VersionedCache rules prune <Root>/<marketplace>/<plugin>/<version> folders:
#   Marketplaces      marketplace folder names under Root
#   Plugins           plugin folder names under each marketplace
#   KeepNewest        newest versions kept per plugin, by dotted version number
#   InstalledManifest installed_plugins.json whose installPath values are always kept
#                     (omit when the cache has no such manifest)
#   QuietMinutes      a version with a file written inside this window is left alone
#   SeatProcessNames  program names of the seats that load plugins from this cache. A seat reads
#                     its plugin files into memory when it starts and keeps none open, so the
#                     version it loaded is found from its start time: the newest version the
#                     cache held then, and the next older one, are kept. A seat whose start time
#                     cannot be read keeps every version.
#   RootAliases       other spellings of Root that a process may use (a link into it)
#   RetiredPlugins    plugin folder names that are no longer published. Their versions get no
#                     newest-version protection, so they are listed as removal candidates once no
#                     process holds them. Nothing is removed unless a removal run is requested.
#
# DiskThreshold rules report when free space on the filesystem holding Path drops below MinFree.
#   MinFree           size string such as 20GB
#
# Clutter rules only report, they never remove or move anything
#   Path              folder holding the entries
#   Pattern           wildcard for entry names directly under Path, no separators
#   EntryKind         File or Directory
#   MinAgeDays        stale when the newest file is older than this
#   KeepTargetOf      links whose resolved targets are never stale
#
# a provider with InventoryOnly is listed but never updated or pruned
#   PluginRoot        folder holding that provider's plugin copies
#
# A leading ~ in Root, InstalledManifest, Path or KeepTargetOf expands to the current user's home folder.
#
@{
    Marketplace = @{
        Include = @('divergentcortex')
        Exclude = @('claude-plugins-official', 'openai-primary-runtime', 'openai-bundled', 'openai-curated', 'openai-curated-remote')
        RefreshIntervalMinutes = 60
    }
    Providers = @{
        Claude = @{ Enabled = $true; Home = '~/.claude'; CacheRoot = '~/.claude/plugins/cache'; SeatProcessNames = @('claude') }
        Raven = @{ Enabled = $true; Home = '~/.claude/ravens'; CacheRoot = '~/.claude/ravens/plugins/cache'; SeatProcessNames = @('claude') }
        Codex = @{ Enabled = $true; Home = '~/.codex'; CacheRoot = '~/.codex/plugins/cache'; SeatProcessNames = @('codex') }
        Gemini = @{ Enabled = $true; Home = '~/.gemini'; PluginRoot = '~/.gemini/config/plugins'; InventoryOnly = $true }
        Grok = @{ Enabled = $true; Home = '~/.grok'; InventoryOnly = $true }
    }
    Rules = @(
        @{
            Name              = 'ClaudePluginCache'
            Type              = 'VersionedCache'
            Root              = '~/.claude/plugins/cache'
            RootAliases       = @('~/.claude/ravens/plugins/cache')
            SeatProcessNames  = @('claude')
            DynamicDiscovery  = $true
            IncludeMarketplaces = @('divergentcortex')
            ExcludeMarketplaces = @('claude-plugins-official')
            KeepNewest        = 2
            InstalledManifest = '~/.claude/plugins/installed_plugins.json'
            QuietMinutes      = 60
        }
        @{
            Name             = 'CodexPluginCache'
            Type             = 'VersionedCache'
            Root             = '~/.codex/plugins/cache'
            SeatProcessNames = @('codex')
            DynamicDiscovery = $true
            IncludeMarketplaces = @('divergentcortex')
            ExcludeMarketplaces = @('openai-primary-runtime', 'openai-bundled', 'openai-curated', 'openai-curated-remote')
            RetiredPlugins   = @('cortex-valhalla', 'warden', 'cortex-codex', 'career-vulture', 'MyelinDrite')
            KeepNewest       = 2
            QuietMinutes     = 60
        }
        @{
            Name    = 'RootFilesystemFreeSpace'
            Type    = 'DiskThreshold'
            Path    = '/'
            MinFree = '50GB'
        }
        @{
            Name       = 'RavenSecurityWarningState'
            Type       = 'Clutter'
            Path       = '~/.claude/ravens/security'
            Pattern    = 'security_warnings_state_*'
            EntryKind  = 'File'
            MinAgeDays = 7
        }
        @{
            Name       = 'RavenSessionEnv'
            Type       = 'Clutter'
            Path       = '~/.claude/ravens/session-env'
            Pattern    = '*'
            EntryKind  = 'Directory'
            MinAgeDays = 14
        }
        @{
            Name       = 'RavenFileHistory'
            Type       = 'Clutter'
            Path       = '~/.claude/ravens/file-history'
            Pattern    = '*'
            EntryKind  = 'Directory'
            MinAgeDays = 30
        }
        @{
            Name       = 'RavenClaudeJsonTemp'
            Type       = 'Clutter'
            Path       = '~/.claude/ravens'
            Pattern    = '.claude.json.tmp.*'
            EntryKind  = 'File'
            MinAgeDays = 1
        }
        @{
            Name       = 'GeminiStaleSnapshot'
            Type       = 'Clutter'
            Path       = '~/.gemini/config/plugins'
            Pattern    = '*.stale-snapshot'
            EntryKind  = 'Directory'
            MinAgeDays = 30
        }
        @{
            Name         = 'GrokOldBinaries'
            Type         = 'Clutter'
            Path         = '~/.grok/downloads'
            Pattern      = 'grok-*'
            EntryKind    = 'File'
            MinAgeDays   = 30
            KeepTargetOf = @('~/.grok/bin/grok', '~/.grok/bin/agent', '~/.local/bin/grok')
        }
    )
}
