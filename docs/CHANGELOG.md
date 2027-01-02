# Changelog

## [2027.01.02.161] - Preserve pool loading when Witness is absent
Preserve pool loading when Witness is absent
A consumer without Write-Log retains source states on success and receives the missing script error on failure.

Files changed:
- Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psm1: lines 30-31, 51-53, 56-58, 61-63

## [2027.01.02.160] - Initialize Witness before loading the shared pool
Initialize Witness before loading the shared pool
Record each source and verified load in the first session log, preserve failed imports and apply the configured banner fields. Test cold imports separately from cached modules.

Files changed:
- Tests/Groundskeeper.Module.Tests.ps1: lines 17-28, 32-57, 194-198, 200-201, 208-227
- Modules/DivergentCortex.Witness/Public/Initialize-Log.ps1: lines 144-159, 161-169
- Modules/DivergentCortex.Witness/tests/Witness.FailurePath.Tests.ps1: lines 14-19, 22, 24, 52
- Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psm1: lines 49, 52, 55
- DivergentCortex.Groundskeeper.psm1: lines 29, 31, 54-70
- Modules/DivergentCortex.Witness/Public/Write-Log.ps1: line 171

## [2027.01.02.159] - Resolve linked catalog parents in physical order
Resolve linked catalog parents in physical order
Walk catalog paths from the root before interpreting relative link targets. Reject denied ancestry, distinguish missing optional programs from failed lookups, and keep the default folder available. Cover access failures and nested links with disposable fixtures.

Files changed:
- Tests/Read-KeeperCatalog.Tests.ps1: lines 24-78
- Private/Catalog/Resolve-KeeperToolFolder.ps1: lines 76-82, 84-86, 88
- Private/Catalog/Get-KeeperCatalogPlace.ps1: lines 73, 76, 78-82, 84-87, 90, 93, 96-103, 105-106, 108-114, 116-120, 122, 125-156, 158-159, 161-165, 245-249, 251-253, 270-272, 283-284, 286-288, 291, 295, 301

## [2027.01.02.158] - Unload the reporting test module only when present
Unload the reporting test module only when present
Propagate a real unload error while allowing a fresh test session.

Files changed:
- Tests/Get-KeeperHtmlReport.Tests.ps1: line 19

## [2027.01.02.157] - Trace report formatting and surface console failures
Trace report formatting and surface console failures
Record routine formatter, HTML and map work at Verbose and warn when console encoding or color detection falls back. Require a successful du process and valid measurement before using its output.

Files changed:
- Private/Reporting/Get-KeeperMap.ps1: lines 126, 151
- Private/Reporting/Format-KeeperSize.ps1: line 55
- Private/Reporting/Get-KeeperHtmlBar.ps1: line 42
- Private/Reporting/Get-KeeperHtmlScanDetail.ps1: line 40
- Private/Reporting/Get-KeeperHtmlSummary.ps1: line 43
- Private/Reporting/Get-KeeperHtmlTreemap.ps1: line 36
- Tests/Get-KeeperHtmlReport.Tests.ps1: lines 45-51
- Private/Reporting/Get-KeeperMapIndex.ps1: line 42

## [2027.01.02.156] - Reject empty CSS and JavaScript before building the report
Reject empty CSS and JavaScript before building the report
Return AssetUnreadable for blank required assets and leave the report unwritten. A whitespace-only stylesheet now exercises this failure path.

Files changed:
- Tests/Get-KeeperHtmlReport.Tests.ps1: lines 129-138
- Private/Reporting/Get-KeeperHtmlPage.ps1: lines 118-121

## [2027.01.02.155] - Reject catalog paths with unverifiable ancestors
Reject catalog paths with unverifiable ancestors
Check each parent and linked target before considering a chosen path. Report failed lookups separately from absent optional folders. Verify catalog expansion and tool path resolution. Exercise missing metadata in a disposable catalog.

Files changed:
- Tests/Read-KeeperCatalog.Tests.ps1: lines 19, 23-38
- Private/Catalog/Expand-KeeperCatalogPath.ps1: line 61
- Private/Catalog/Resolve-KeeperToolFolder.ps1: lines 141-146, 148-151, 153-156
- Private/Catalog/Get-KeeperCatalogPlace.ps1: lines 67-76, 78-80, 82-84, 86-118, 123-125, 138-144, 146-148, 150-153, 156-165, 169-175, 203-211, 242-243, 251-254, 257

## [2027.01.02.154] - Deliver Witness session diagnostics on the first run
Deliver Witness session diagnostics on the first run
Create the log directory before session probes and retain validated UID outcomes, native failure details and optional desktop fallbacks. Match packaged rotation and banner paths literally.

Files changed:
- Modules/DivergentCortex.Witness/DivergentCortex.Witness.psm1: line 36
- Modules/DivergentCortex.Witness/Public/Write-Log.ps1: line 286
- Modules/DivergentCortex.Witness/Private/Get-BannerConfig.ps1: lines 44, 51
- Modules/DivergentCortex.Witness/Public/Initialize-Log.ps1: lines 122, 134-137
- Modules/DivergentCortex.Witness/Private/Get-PlatformContext.ps1: lines 14, 16, 20, 23-25, 33-38, 50, 52-56, 58-61, 68, 71-82, 88, 139-140, 142-182, 184, 199, 201, 203-205, 208, 210-224, 237-254, 256-257
- Modules/DivergentCortex.Witness/tests/Witness.FailurePath.Tests.ps1: lines 25-45

## [2027.01.02.153] - Check the standalone pool loader and Witness reorder example
Check the standalone pool loader and Witness reorder example
A missing module source now aborts import and names the failing path in the log. Disposable fixtures exercise that failure and the example's real missing-file diagnostic.

Files changed:
- Tests/Groundskeeper.Module.Tests.ps1: lines 155-177
- Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psm1: lines 14-16, 19, 21, 44-55
- Modules/DivergentCortex.Witness/examples/Example-Usage.ps1: lines 12, 15-17, 19, 23-26, 28, 30, 38-41, 75-81, 85-86, 89, 91-93, 96, 104-107

## [2027.01.02.152] - Describe the HTML components and parent index
Describe the HTML components and parent index
Document how the bar, scan details, summary, treemap and parent lookup contribute to the report.

Files changed:
- Private/Reporting/Get-KeeperHtmlBar.ps1: lines 4, 7
- Private/Reporting/Get-KeeperHtmlScanDetail.ps1: lines 4, 7
- Private/Reporting/Get-KeeperHtmlSummary.ps1: lines 4, 7
- Private/Reporting/Get-KeeperHtmlTreemap.ps1: lines 4, 7
- Private/Reporting/Get-KeeperMapIndex.ps1: lines 4, 7

## [2027.01.02.151] - Verify HTML report writes and preserve each piped size
Verify HTML report writes and preserve each piped size
Separate asset reads, report directory creation, file writing and byte verification. Report link lookup failures with their paths. Format each pipeline element independently. Cover failed parent creation and multi-value size formatting with disposable fixtures.

Files changed:
- Tests/Get-KeeperHtmlReport.Tests.ps1: lines 116-127, 129-140
- Private/Reporting/Format-KeeperSize.ps1: lines 51, 53-55, 57-59, 61-72
- Private/Reporting/Get-KeeperHtmlPage.ps1: lines 111-123, 125-126
- Private/Reporting/Get-KeeperMap.ps1: lines 291-293, 296
- Private/Reporting/Get-KeeperHtmlReport.ps1: lines 151, 153-155, 158-168, 171-184, 205
- Private/Reporting/Get-KeeperHtmlBar.ps1: lines 4-6
- Private/Reporting/Get-KeeperHtmlScanDetail.ps1: lines 4-6
- Private/Reporting/Get-KeeperHtmlSummary.ps1: lines 4-6
- Private/Reporting/Get-KeeperHtmlTreemap.ps1: lines 4-6
- Private/Reporting/Get-KeeperMapIndex.ps1: lines 4-6

## [2027.01.02.150] - Validate session results and load the packaged runspace commands explicitly
Validate session results and load the packaged runspace commands explicitly
The bundled Witness rejects failed session output, records retention listing failures and refuses a file in place of a log directory. The runspace loader names the packaged scripts and checks for the Witness function without swallowing command errors. The failure suite exercises these Witness boundaries.

Files changed:
- Modules/DivergentCortex.Invoke-Runspaces/DivergentCortex.Invoke-Runspaces.psm1: lines 29-44
- Modules/DivergentCortex.Witness/DivergentCortex.Witness.psm1: lines 18-22
- Modules/DivergentCortex.Invoke-Runspaces/Private/Close-RunspacePoolSession.ps1: line 17
- Modules/DivergentCortex.Invoke-Runspaces/Public/Invoke-RunspacePool.ps1: line 85
- Modules/DivergentCortex.Invoke-Runspaces/Public/Register-RunspaceFunction.ps1: lines 28, 31, 53
- Modules/DivergentCortex.Witness/Private/Clear-LogFile.ps1: lines 52-60, 74-75, 77-81, 84-86, 88-93
- Modules/DivergentCortex.Witness/Private/ConvertTo-WitnessRedactedText.ps1: lines 38, 69, 71-76
- Modules/DivergentCortex.Witness/Private/Get-BannerConfig.ps1: lines 22, 31-33, 36-37
- Modules/DivergentCortex.Witness/Private/Get-PlatformContext.ps1: lines 25-61, 95, 166-167, 170, 177, 179-186, 189, 192-196, 199, 221-226, 228
- Modules/DivergentCortex.Witness/Private/Invoke-WitnessRotation.ps1: lines 52, 71, 74
- Modules/DivergentCortex.Witness/Private/New-WitnessLogDirectory.ps1: lines 32-34, 38
- Modules/DivergentCortex.Witness/tests/Witness.FailurePath.Tests.ps1: lines 19, 21-53

## [2027.01.01.149] - Complete the private cleanup script headers
Complete the private cleanup script headers

Add the existing Groundskeeper ownership and license banner to the drive transfer, verification and removal scripts. All 99 Private and five Public scripts now carry the banner in comment-based help.

Files changed:
- Private/Cleanup/NativeDestinations.ps1: lines 5-22
- Private/Cleanup/TransferVerification.ps1: lines 5-22
- Private/Cleanup/VerifiedRemoval.ps1: lines 5-22

## [2027.01.01.148] - Check permissions and links before backup or removal
Check permissions and links before backup or removal

Groundskeeper inspects each path component before it accepts a missing destination. Failed inspections stop the operation. Backup, archive and Trash logs record the actions inside their error handlers. The included Witness copy validates the Unix identity command before reporting root. Tests cover an inaccessible directory, a linked parent and invalid UID output. Added the project banner to Invoke-KeeperPathAction.

Files changed:
- Tests/Invoke-Groundskeeper.PathActions.Tests.ps1: lines 18-41
- Private/Cleanup/TransferVerification.ps1: lines 9-10, 31, 33, 35-38, 41-66, 424-428
- Modules/DivergentCortex.Witness/Private/Get-PlatformContext.ps1: lines 1-24, 108-111, 114
- Modules/DivergentCortex.Witness/tests/DivergentCortex.Witness.Tests.ps1: lines 101-118
- Private/Cleanup/VerifiedRemoval.ps1: lines 30-31, 34, 40, 42-43, 45, 51, 55-56, 58, 64, 68-69, 71, 77, 79-80, 83, 89, 101-102, 104, 110, 121-122, 125, 131, 156-157, 159, 165, 204-205, 207, 213, 218-219, 223, 229-231, 233, 239, 250-251, 263, 269, 275-276, 283, 289, 294-295, 297, 303, 305-306, 308, 314, 316-317, 319, 325, 340-341, 343, 349, 393-394, 397, 403, 413-414, 418, 424-426, 432, 438, 443-445, 454, 469-470, 473-478, 481, 484
- Private/Cleanup/NativeDestinations.ps1: lines 83, 99-100, 102, 108, 209-210, 212, 218, 233-234, 236, 242, 247-248, 251, 257, 267-268, 278, 284, 294-295, 301, 307
- Private/Cleanup/Invoke-KeeperPathAction.ps1: lines 5-22

## [2027.01.01.147] - Document public command logging outcomes and the root changelog link
Document public command logging outcomes and the root changelog link

ARCHITECTURE states the start, verified-success and early-exit logging contract of the five public commands and the loader's failure behavior, and names the elevated Windows PowerShell 5.1 reader and its disk-open call for the surface scan. RUNBOOK records what -PublicCommands runs and which platform cases skip on Linux. INDEX lists the root CHANGELOG.md symlink and the public module test coverage. .gitignore stops ignoring the root changelog symlink so the standalone artifact carries it.

Files changed:
- docs/ARCHITECTURE.md: lines 22, 135, 176-177
- docs/INDEX.md: lines 23, 54
- docs/RUNBOOK.md: line 264
- .gitignore: line 9 removed
- CHANGELOG.md: root symbolic link to docs/CHANGELOG.md

Files changed:
- links_probe.py: removed
- docs/ARCHITECTURE.md: lines 22, 135, 176-177
- docs/INDEX.md: lines 23, 54
- docs/RUNBOOK.md: line 264
- .gitignore: line 9

## [2027.01.01.146] - Correct the 2027.01.01.138 changed-file list
Corrects [2027.01.01.138].

Correct the 2027.01.01.138 changed-file list

The 2027.01.01.138 entry listed four files for commit 1908532c927eb48ba0ff9e15c37a3ec213eb5339 and omitted seven paths that commit changed:
- Public/Get-Groundskeeper.ps1: lines 154-160, 197, 209, 217, 223-226
- Public/Invoke-Groundskeeper.ps1: lines 152, 154, 158, 166, 171-172, 175, 183-218
- README.md: line 54
- Tests/Groundskeeper.Module.Tests.ps1: lines 116, 123-154
- docs/ARCHITECTURE.md: line 17
- docs/CHANGELOG.md: lines 3-13
- docs/INDEX.md: line 44

## [2027.01.01.145] - Match the storage finder, cleanup and drive-test documentation to the code
Match the storage finder, cleanup and drive-test documentation to the code

RUNBOOK completes the found-place signal table with the thresholds from the catalog Review settings (large folder, huge file, old data, backup or snapshot, copy, log folder, many small files, old large files, fastest growers) and states that the Accounted for line measures the scan; describes what -Investigate returns; records the cleanup refusals for drives, the home folder, links, mount points and mounted filesystems inside, path resolution through linked parent folders, link removal without following and the logged decisions and outcomes; replaces the missing Warning health field with HealthStatus, Reason and the SMART counters. ARCHITECTURE records drive selection exclusions, process scan failure and unreadable evidence, mount-point refusal, link handling and result statuses for storage cleanup, destination source safeguards, Host/Origin/Sec-Fetch-Site checks on the live page, the USB capacity size rules and how Message and Reason are filled. README states the mounted-filesystem refusal, link removal rule and logged confirmations. ModuleVersion moves to this entry.

Files changed:
- docs/RUNBOOK.md: lines 7, 11-19, 21, 30, 58, 69-70, 133
- docs/ARCHITECTURE.md: lines 33-35, 45, 47, 57, 63, 65, 69, 72-77, 83, 103, 145, 155
- README.md: lines 87-88

## [2027.01.01.144] - Describe bounded native commands and progress reporting in the architecture
Describe bounded native commands and progress reporting in the architecture
ARCHITECTURE adds a Progress section (main-thread Write-Progress bars, the shared pool ETA and its failure handling, the whole-scan bar from ExpectedBytes, transfer verification and drive test bars) and a Native commands section (Invoke-KeeperNativeCommand closes standard input, holds one deadline of 60 seconds by default with the per-caller limits, returns Success, ExitCode, StandardOutput, StandardError, TimedOut, ElapsedMilliseconds and Reason, ends the program tree on timeout where the runtime allows it, and logs one Warning with elapsed time and the Get-KeeperRedactedTail output tail on a start failure, timeout or non-zero exit). INDEX names progress and bounded native commands in its Architecture summary. ModuleVersion moves to this entry.

Files changed:
- docs/ARCHITECTURE.md: lines 162-168
- docs/INDEX.md: line 5

Files changed:
- docs/ARCHITECTURE.md: lines 162-169
- docs/INDEX.md: line 5

## [2027.01.01.143] - Match the pool, recovery and ZIP documentation to the code
Match the pool, recovery and ZIP documentation to the code

ARCHITECTURE describes Invoke-KeeperTransferBatch by the checks it makes (its own worker error queue and per-entry worker status, not pool chunk statuses), reports RecoveryPath only when a pre-commit restore cannot be verified, names the holding path in Reason on CleanupIncomplete, lists the live page idle timer inputs (page load, plan, clean or close), includes marker rules beyond CACHEDIR.TAG, and says only lines a command marks for the host print on screen. RUNBOOK adds -Force to the selected-place cleanup example, describes the HHmmss_fff/ ZIP entry prefix and states that links become symlink -> target text markers. ModuleVersion moves to this entry.

Files changed:
- docs/ARCHITECTURE.md: lines 42, 81, 83, 108, 164
- docs/RUNBOOK.md: lines 50, 82

## [2027.01.01.142] - Documentation matches the storage, destination and drive code (#4436)
Documentation matches the storage, destination and drive code (#4436)

ARCHITECTURE describes the import order, the five pool workers and their SyncHash keys, the destination actions (local backup, backup verification, project ZIP, Google Drive and Trash), the finding sources, Get-KeeperHtmlPage and the lines that print on screen. INDEX adds the manifest, loader, format file, bundled Modules and repository files and moves the PathActions test into the Tests list. README matches the INDEX and architecture summaries. The Gemini and Grok inventory and report-only clutter documentation from 2026-12-20 was removed with those features on 2026-12-23 and remains only in this history. ModuleVersion moves to this entry.

Files changed:
- docs/ARCHITECTURE.md: lines 17-19, 41-42, 51, 72, 75-84, 90, 92, 158, 160, 164
- docs/INDEX.md: lines 5, 13-22, 29, 37, 62
- README.md: lines 115-116

## [2027.01.01.141] - Verify Google Drive uploads before removing originals (#4795)
Verify Google Drive uploads before removing originals (#4795)

Applying a Drive transfer now checks the whole batch before removal, then rechecks each original and remote copy. Use -KeepSource for upload only. Preview remains the default. PathAction reports SourceRemoved.

Files changed:
- scripts/Measure-StandalonePackage.ps1: removed
- scripts/Test-TrashDecline.ps1: removed
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.140] - Preflight multiple local backups and preserve symbolic links
Preflight multiple local backups and preserve symbolic links

Public/Invoke-Groundskeeper and Private/Cleanup check combined space and report each path separately. Keep links without following targets, identify staging and recovery locations, and preserve ZIP times. README, the runbook and PathActions tests cover local and Drive retention. Drive keeps originals and unsuccessful local staging remains available for inspection.

Files changed:
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.139] - Retain worker diagnostics and attribute storage failures to their operations
Retain worker diagnostics and attribute storage failures to their operations

Private/Cleanup now logs failures directly at filesystem and native calls, preserves rollback details and checks worker inputs, results, progress, errors and status in SyncHash. Private/Scanning distinguishes unrelated unreadable process data. Tests/Invoke-Groundskeeper.PathActions.Tests.ps1 covers real Linux process inspection and failed worker evidence. The runbook documents the limits.

Files changed:
- scripts/Measure-StandalonePackage.ps1: removed
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.138] - Align the standalone storage package and public command outcomes
Align the standalone storage package and public command outcomes

Refresh bundled Witness to 2026.12.30.068 and retain the standalone pool. Report incomplete scans, rejected selections, previews and confirmed results directly from Get-Groundskeeper and Invoke-Groundskeeper. Cover early exits and native pipeline consumption in public tests.

Files changed:
- Modules/DivergentCortex.Witness/DivergentCortex.Witness.psd1: line 16
- Modules/DivergentCortex.Witness/Private/Get-BannerConfig.ps1: lines 31-32
- Modules/DivergentCortex.Witness/tests/DivergentCortex.Witness.Tests.ps1: lines 19-20, 23, 27-46, 517-519, 521, 527-535, 1109, 1111, 1118-1119, 1163, 1165, 1169
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.137] - Protect mounted catalog folders and record confirmation outcomes
Protect mounted catalog folders and record confirmation outcomes

Apply mount protection to selected Investigate IDs. Log each confirmation decision and native fixture measurement through Witness. Archive the one-off storage check and document how Force and explicit selection interact.

Files changed:
- scripts/Test-StorageReview.ps1: removed
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.136] - Verify path operations at the point of execution
Verify path operations at the point of execution

Use shared workers for file discovery, copying and hashing. Refuse nested archive storage and unverified removal. Flush private ZIPs and preserve entry timestamps. Report incomplete cleanup separately. Check rclone diagnostics and native Trash outcomes, keep explicit confirmation prompts and prefer the shared Witness module with a standalone fallback.

Files changed:
- docs/RUNBOOK.md: changed
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.135] - Require explicit confirmation for permanent removal
Require explicit confirmation for permanent removal

Named paths and selected Investigate IDs require YES even with Force or disabled confirmation prompts. Log folders qualify for investigation at 128 MiB. The disk usage fixture reports native measurement errors. Add a read-only storage finding check with isolated history.

Files changed:
- Config/StorageCatalog.psd1: line 461
- Private/Catalog/Read-KeeperCatalog.ps1: line 61
- Private/Cleanup/Invoke-KeeperStorageCleanup.ps1: lines 1-11, 36-37, 44, 80, 118-127, 141
- Tests/Get-KeeperMap.Tests.ps1: lines 30-33
- Private/Cleanup/Remove-KeeperStorageItem.ps1: lines 58-59, 112-115
- Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1: lines 61-75, 197, 201-202, 223, 228-230
- scripts/Test-StorageReview.ps1: new file
- docs/ARCHITECTURE.md: lines 69-71
- docs/RUNBOOK.md: line 54
- Public/Invoke-Groundskeeper.ps1: lines 41-42
- DivergentCortex.Groundskeeper.psd1: line 32

## [2027.01.01.134] - Verified backups, project archives, Google Drive and Trash

Invoke-Groundskeeper can verify a local copy before replacing the original with a link,
create and verify a project ZIP, upload with visible rclone progress and per-file checks,
or move named items to native Trash. All actions preview by default.

## [2027.01.01.133] - Invoke-Groundskeeper help lists all four refusals
Invoke-Groundskeeper help lists all four refusals

The help left out that a path which is itself a link is refused. ModuleVersion moves to this entry.

## [2027.01.01.132] - Catalog descriptions match what -Path can delete
Catalog descriptions match what -Path can delete

Seven catalog descriptions and one table row in ARCHITECTURE said Groundskeeper never removes models, browser profiles or git folders. They now say those places stay unless you name them. ModuleVersion moves to this entry.

## [2027.01.01.131] - Docs say what -Path does and what it refuses
Docs say what -Path does and what it refuses

README, RUNBOOK, ARCHITECTURE and the storage catalog notes no longer say that Investigate places can never be removed. They explain that the user can name one, and what is still refused.

## [2027.01.01.130] - Invoke-Groundskeeper deletes the files and folders you name
Invoke-Groundskeeper deletes the files and folders you name

- New -Path parameter: names files or folders to delete for good, whatever group they are in. It previews size and status, asks before each delete with -Apply, and with -Force it does not ask and also removes a path a program has open.
- -ItemId now empties a catalog place in the Investigate group too. Before, it was skipped without a word, even with -Force.
- A whole drive, the home folder or a folder that holds it, and a folder with another drive mounted inside it are still refused. Paths are checked at their real location when a folder above them is a link.
- Skipped, refused and failed places are named on screen with the reason, and the closing line says how much was freed and where the log is.
- The Investigate total says "your call" instead of "never removed".
- Tests cover named files and folders, a path in use, refused targets and a path through a link. The map test accepts the extra block a filesystem may use for a file.

## [2027.01.01.129] - The storage finder and the delete accept a path or id the user names
The storage finder and the delete accept a path or id the user names

- Get-KeeperStorageFinding takes Path. Each named file or folder becomes a catalog entry for that run, so it gets the same existence, in-use and size checks as a listed place. A place named by ItemId or Path can be Ready whatever group it is in.
- Remove-KeeperStorageItem no longer refuses a place because it is marked Investigate. A named path is deleted as a whole, a catalog folder is emptied as before, and Force removes a place that is in use.
- The three helper files and the OpenOnly option started in 2027.01.01.128 are removed. The existing functions do the work.

## [2027.01.01.128] - Progress lines, a faster place sort and clearer names in the storage report
Progress lines, a faster place sort and clearer names in the storage report

- Get-Groundskeeper now prints what it is doing at each step and a closing line, and its warnings show on screen even with ConsoleLog off. Before, a failed scan printed nothing at all.
- Get-KeeperHitPlace checks each matched folder with set lookups instead of running through every known place. On a drive with about 50,000 matches the old version took 53 seconds with nothing on screen.
- Folders found by a name or marker rule are named by where they are, such as webapp/site/node_modules, instead of repeating the rule name on every row.
- Files dated in the future no longer give a negative age. The table shows "future" and LastUsed keeps the date.
- Work in progress in the same entry: Remove-KeeperEntry, Get-KeeperChosenPath, Remove-KeeperChosenPath and the OpenOnly option were started for deleting a named path. They are replaced in the next entry by changes to the existing functions.

## [2026.12.31.127] - README pictures, shorter architecture guide, steadier scan test
README pictures, shorter architecture guide, steadier scan test

- README: first picture is the live cleanup page with the confirmation showing, then the storage table and the treemap. The folders in them are made up.
- docs/ARCHITECTURE.md: rewritten in short sections with the current function names.
- .gitignore: skips local editor settings and browser captures. `.vscode/settings.json` is no longer tracked.
- Tests/Get-KeeperDirectoryScan.Tests.ps1: the large file check compares with `du` instead of a fixed size, because a filesystem can use an extra block for the same file.
- Full test run: 253 passed, 0 failed, 1 skipped.

## [2026.12.31.126] - New README with screenshots
New README with screenshots
The README now opens with the live page, then the storage list and the HTML report, with a banner and screenshots in `docs/images/` made from an invented home folder. The longer explanations moved to the runbook, which gained a Storage reports section and a shorter Windows check.

## [2026.12.31.125] - Module rename finished and tested
Module rename finished and tested
Every test file uses the new module name and the process scan mocks no longer carry the unused Seats and Holders fields. Full suite: 253 passed, 0 failed, 1 skipped.

## [2026.12.31.124] - Module rename in the tests, part 4
Module rename in the tests, part 4
The storage, cleanup, catalog, tool folder and page tests use the new module name.

## [2026.12.31.123] - Finish the module rename in the tests, part 3. The report, map, coverage, layout, volume and history tests use the new module name.
Finish the module rename in the tests, part 3. The report, map, coverage, layout, volume and history tests use the new module name.

## [2026.12.31.122] - Finish the module rename in the tests, part 2. The report, map and investigation tests use the new module name, and their process scan mocks no longer carry the unused Seats and Holders fields.
Finish the module rename in the tests, part 2. The report, map and investigation tests use the new module name, and their process scan mocks no longer carry the unused Seats and Holders fields.

## [2026.12.31.121] - Finish the module rename in the manifest and the tests, part 1
### Finish the module rename in the manifest and the tests, part 1
The manifest now points at `DivergentCortex.Groundskeeper.psm1` and `DivergentCortex.Groundskeeper.Format.ps1xml`, so the module loads again. The first group of test files uses the new module name.

## [2026.12.31.120] - Module is now named DivergentCortex.Groundskeeper
Module is now named DivergentCortex.Groundskeeper

- The manifest, loader and format file carry the DivergentCortex prefix, the same way DivergentCortex.Witness and DivergentCortex.Invoke-Runspaces do. The five commands and the repository keep their names. Import DivergentCortex.Groundskeeper.psd1 instead of Groundskeeper.psd1.
- The process scan no longer looks for named programs or reads their start times. Nothing in the module used either. It still reports every path a running program holds, and an incomplete scan still counts every folder as in use.
- Get-KeeperProcessStartTime is removed because nothing calls it.
- The tests are being moved to the new name, so the suite does not pass at this entry.

## [2026.12.30.119] - Capacity test messages say what happened and what is left on the drive
Capacity test messages say what happened and what is left on the drive

- A refused capacity test now says in plain words that no drive is mounted, the drive could not be described or its free space is unknown. It used to show the internal code.
- When the test files could not be removed, for example because the drive never came back, the message says they may still be on the drive and how their names start.
- Four new test cases cover these messages. Full suite: 253 passed, 0 failed, 1 skipped.

## [2026.12.30.118] - Say in the README how several drives are scanned
Say in the README how several drives are scanned

- The README states that Linux reads several drives at the same time and that the Windows surface scan is not proven.
- The module version matches this entry.

## [2026.12.30.117] - Document the drive testing folders and the parallel surface scan
Document the drive testing folders and the parallel surface scan

- `docs/INDEX.md` lists the five folders under `Private/DriveTesting`.
- Architecture and runbook say that Linux reads all chosen disks at the same time, and that the Windows surface scan is unproven and expected to fail when it opens the disk.

## [2026.12.30.116] - Move the read and write tests into their own folder
Move the read and write tests into their own folder

- `Private/DriveTesting/ReadWrite` holds the file read and write tests. The files are moved unchanged.
- Two tests that inspect the drive testing code now look inside the subfolders.

## [2026.12.30.115] - Move the capacity test into its own folder
Move the capacity test into its own folder

- `Private/DriveTesting/Capacity` holds the fake capacity test. The files are moved unchanged.

## [2026.12.30.114] - Keep the disk reset check with the surface scan that uses it
Keep the disk reset check with the surface scan that uses it

- `Get-KeeperDiskEvent` and `Get-KeeperDiskLink` move to `Private/DriveTesting/Surface`, because only the surface scan calls them.
- The remaining surface scan helpers join them there. The files are moved unchanged.

## [2026.12.30.113] - Move the surface scan readers into their own folder
Move the surface scan readers into their own folder

- `Private/DriveTesting/Surface` holds the surface scan and its Linux and Windows disk readers. The files are moved unchanged.

## [2026.12.30.112] - Move administrator access and drive health code into their own folders
Move administrator access and drive health code into their own folders

- `Private/DriveTesting/Access` holds the administrator access checks.
- `Private/DriveTesting/Health` holds the health report and SMART code. The files are moved unchanged.

## [2026.12.30.111] - Start sorting the drive testing code into folders by job
Start sorting the drive testing code into folders by job

- Administrator access code moves to `Private/DriveTesting/Access`. The files are moved unchanged.

## [2026.12.30.110] - Surface scan reads several disks at the same time
Surface scan reads several disks at the same time

- `Invoke-KeeperDriveSelection` collects the chosen disks and makes one surface scan call, so administrator access is asked for once.
- `Invoke-KeeperLinuxDiskRead` starts one `dd` per disk with 16 MiB direct reads and returns one result per disk in order.
- Tests cover two disks read together, one approval for several disks, and the single call from the picker.

## [2026.12.30.109] - Read several disks at the same time in a surface scan
Read several disks at the same time in a surface scan

- On Linux each selected disk gets its own dd reader, so scanning several disks takes about as long as the slowest one. Administrator access is asked for once for all of them, each disk has its own progress bar, and an error on one disk does not stop the others.
- dd reads 16 MiB blocks and skips the memory cache. A pass now means the bytes came from the disk. On an NVMe drive, reading a file this way was about three times faster than with 1 MiB blocks.
- FailedRangeBytes covers up to 16 MiB to match the block size.
- Test-KeeperDriveSurface takes several paths. Complete-KeeperSurfaceRecord decides whether each scan passed.

## [2026.12.30.108] - Build the remaining HTML report sections in their own functions
Build the remaining HTML report sections in their own functions

- Get-KeeperHtmlTreemap, Get-KeeperHtmlTree and Get-KeeperHtmlScanDetail each build one section. ConvertTo-KeeperHtmlReport puts the page together, with a try/catch only around building the sections.
- Test suite: 247 passed, 0 failed, 1 skipped on Linux.

## [2026.12.30.107] - Split the folder scan, the tree listing and the HTML report
Split the folder scan, the tree listing and the HTML report

- Get-KeeperDirectoryScan keeps only the shared pool call inside its first try/catch. Add-KeeperScanWave adds each wave to the model, and a wave that cannot be added ends the scan instead of leaving wrong sizes.
- Get-KeeperMapNode groups the scan by folder in Get-KeeperMapIndex.
- The HTML report is built from separate section functions instead of one 240-line try/catch.

## [2026.12.30.106] - Missing SMART values stay empty
Missing SMART values stay empty

- A temperature, wear, hours, power cycles or size the drive did not report stays empty and is never shown as zero. Tests cover missing, zero and wrong-type values.
- Get-KeeperDriveSpace, Expand-KeeperCatalogPath and Test-KeeperDriveRead keep only the risky calls inside try/catch. Results are worked out afterwards.

## [2026.12.30.105] - A try/catch covers only the call that can fail
A try/catch covers only the call that can fail

- Get-KeeperGrowth has no try/catch around its arithmetic. Get-KeeperScanHistory now checks saved times and sizes when it reads them, and skips a snapshot with a bad time.
- Reading and parsing the scan history, resolving its path and parsing SMART data each have their own small try/catch.
- A SMART value of the wrong type is left out instead of discarding the drive's health verdict.
- Get-KeeperFoundPlace runs its three searches one after another, so a failure in one is logged and the others still run.

## [2026.12.30.104] - Split the size and name search into separate jobs
Split the size and name search into separate jobs

- Finding places by size and name was one 290-line function inside a single try/catch. The work now sits in Get-KeeperFoundFolderMap, Get-KeeperHugeFilePlace, Get-KeeperFolderReason, Get-KeeperLargeFolderPlace and Get-KeeperOldFilePlace, with New-KeeperFoundPlace and Add-KeeperListedSize shared between them.
- ModuleVersion was set to 2026.12.30.103.

## [2026.12.30.103] - Docs match the drive checks, and the module is ready to try
Docs match the drive checks, and the module is ready to try

- README, RUNBOOK and ARCHITECTURE say that whole-disk scans and most health reports need administrator rights, that the module asks for them itself, and that running the whole module under sudo leaves log files owned by root.
- The runbook covers the system log check, ConnectionUnstable, CacheBypassed, the empty lost+found rule and what to do when administrator access is refused.
- ARCHITECTURE describes the shared result records, the administrator read path, the split capacity test and the cleanup refusals. INDEX lists the four new test files.
- The manifest description mentions the drive checks, a license link is included, and ModuleVersion moves to this entry's version.
- scripts/remove_unused_files.sh is no longer tracked and is ignored. The local file stays.
- Test suite: 243 passed, 0 failed, 1 skipped on Linux. A real sudo prompt, a full scan of a real disk and Windows are not yet tested.

## [2026.12.30.102] - Log completed reads and document the test runner
Log completed reads and document the test runner

- Get-KeeperSetting, Get-KeeperDriveSpace, Read-KeeperCatalog and Get-KeeperCatalogPlace now log a Verbose line when a read succeeds, not only when it starts or fails.
- Tests/Invoke-GroundskeeperTests.ps1 has comment-based help covering its exit code, its parameter and an example.
- Test suite: 243 passed, 0 failed, 1 skipped on Linux.

## [2026.12.30.101] - Failure lines name the source line, and more steps log their result
Failure lines name the source line, and more steps log their result

- Every catch in the report, map and live page code logs the action, target, error type, line and message.
- The live page listener, tool lookup, page assets and report path log their success as well as their start.
- Get-KeeperFoundPlace says its list is incomplete when it stops early.
- Cleanup tests now cover a drive mounted inside a place, an unreadable mount table and a place that cannot be measured again. Full suite: 243 passed, 0 failed, 1 skipped before the logging edits in this entry.
- On a real machine the system log check read the kernel log for both drives, and a 1 MiB write test read back past the cache on an NVMe drive.

## [2026.12.30.100] - Drive commands show a short table with plain words
Drive commands show a short table with plain words

- Test-GroundskeeperDrive, Get-GroundskeeperDriveHealth and the drive list now show a short table on screen. Every property stays on the object, and Format-List * shows them all.
- New Message property says in plain words what a result means. Reason keeps the code for scripts.
- Every drive test returns the same properties, including previews and refusals. Windows and Linux health records match too.
- Help for both commands says to start PowerShell normally, because running the module under sudo leaves log files owned by root. It also covers the cache bypass, the system log check and lost+found.
- New tests cover connection drops, an unreadable system log, lost+found, partial file cleanup and the plain text. Two of them were failing when this was written and are being corrected.

## [2026.12.30.099] - No nested try/catch left anywhere in the module, and two cleanup fixes
No nested try/catch left anywhere in the module, and two cleanup fixes

- A parse of all 81 function files finds no nested try and no throw. Full suite: 226 passed, 0 failed, 1 skipped.
- Remove-KeeperStorageItem: when the measurement after a cleanup failed, the whole place was reported as freed. It now reports FreedSizeUnknown and claims nothing.
- Remove-KeeperStorageItem refuses a place that has another filesystem mounted inside it, because the delete would have reached into that drive. It also refuses when the mount table cannot be read. Listing and deleting are logged before they run.
- Save-KeeperScanHistory creates the folder, saves and tidies up as separate steps, each logged.
- Read-KeeperDirectoryWorker lists a folder, reads its entries and checks cache tags as separate steps. A cache tag that cannot be read is now listed as unreadable instead of silently counting as invalid.
- Get-KeeperActiveProcessPath logs a process start time it cannot read. Get-KeeperDirectoryScan and Show-Groundskeeper lost try/catch blocks around calls that do not fail.

## [2026.12.30.098] - No nested try/catch left in the drive test code
No nested try/catch left in the drive test code

- Invoke-KeeperWindowsDiskRead: the elevated worker and the parent each run their steps one after another. The disk is closed in one place, and drives that return no counters are named in the log.
- Test-KeeperDriveWrite and Test-KeeperDriveRead build their result with New-KeeperDriveTestRecord, so every drive test returns the same properties.
- Remove-KeeperDriveTestFile also removes the empty file an interrupted write can leave behind.
- A parse of all 81 function files finds no nested try in Private/DriveTesting. Six remain elsewhere: Get-KeeperActiveProcessPath, Get-KeeperDirectoryScan, Read-KeeperDirectoryWorker (2), Save-KeeperScanHistory and Show-Groundskeeper.
- Full suite: 225 passed, 0 failed, 2 skipped. The Windows reader has not been run on Windows.

## [2026.12.30.097] - Drive tests rebuilt without nested try/catch, one step per function
Drive tests rebuilt without nested try/catch, one step per function

Work in progress on the drive test code. The full suite last passed (225 passed, 0 failed, 2 skipped) after the read, write and cleanup changes. It has not run yet with the capacity and surface changes. Nothing here has been run against a real disk or on Windows.

- Test-KeeperDriveWrite, Test-KeeperDriveRead and Remove-KeeperDriveTestFile no longer nest try/catch. Writing and reading back moved to Write-KeeperDriveTestFile and Read-KeeperDriveTestFile.
- The write test reads its data back past the system's file cache where the filesystem allows it. CacheBypassed on the result says whether that worked.
- Test-KeeperDriveCapacity is now checks, then write, reconnect, read and remove, with the work in Write-KeeperCapacityData, Read-KeeperCapacityData and Remove-KeeperCapacityData. Get-KeeperVolumeContent lists the top folder for both emptiness checks and leaves out only a real, readable, empty lost+found.
- A test file from a write that stopped early is now removed when its random prefix still matches. Before, its shorter length made cleanup leave it behind.
- Test-KeeperDriveSurface closes the disk on every path and always records its duration. It checks the system log for resets and I/O errors of the scanned disk (Get-KeeperDiskLink, Get-KeeperDiskEvent). Any such line means the scan does not pass, and an unreadable log is stated in the message.
- The elevated Windows reader reports which drives returned no reliability counters instead of hiding the error.
- New shared helpers: New-KeeperDriveTestRecord, New-KeeperDriveHealthRecord, Get-KeeperReasonText and Complete-KeeperDriveRecord. The last three are not in use yet.

## [2026.12.23.096] - Module manifest version follows the changelog slot
Module manifest version follows the changelog slot

ModuleVersion is set to 2026.12.23.095, the slot of the latest entry. The full Pester suite passes: 156 tests, 155 passed, 0 failed, 1 skipped. Windows is not yet proven.

## [2026.12.23.095] - Found-place wording and docs for the new finder features
Found-place wording and docs for the new finder features

The old-large-file rows are labelled by kind (for example "Old .gguf files") and drop the trailing "at least N days ago" text. A backup or snapshot place no longer gets the old-data reason repeated as a second sentence. INDEX.md lists the catalog, finder, hit, coverage, investigate, history and settings helpers and their tests. ARCHITECTURE.md gains a section on finding places across the drives and a logging note on the ConsoleLog setting. README.md describes the whole-drive report: large folders and files, many small files, large old files by kind, fastest growers from saved scans, the accounted-for line, `-Investigate`, `-HistoryPath`, whole-drive progress and the quiet console default. Windows is not yet proven for any of this.

## [2026.12.23.094] - Many-small-files folders, old large files by kind and whole-drive scan progress
Many-small-files folders, old large files by kind and whole-drive scan progress

The default report now names two more kinds of place and shows one progress bar with a time estimate for the drive scan.

- Get-KeeperFoundPlace names a folder that holds at least ManySmallFilesCount files (default 100000) averaging under SmallFileAverageBytes (default 64 KiB), counting only the files not already listed in a place inside it, so no file is counted twice. The two keys are in the catalog Review block and in the built-in defaults.
- Get-KeeperFoundPlace also groups large files (at least LargeFileListBytes) that nothing has written to for StaleDays by kind (disk image, archive, video, database dump, database, or the extension) into one Investigate row per kind with the count, total size and file list. Files already listed by a place, a claimed folder or the huge-file list are left out.
- Get-KeeperDirectoryScan gained ExpectedBytes. With it the main thread shows one progress bar for the whole scan: percent of the expected bytes found, folders read and the time left, closed when the scan ends. Get-KeeperStorageFinding passes the used space of the drives. The progress call has its own boundary and stops after a failure.
- Get-KeeperStorageFinding help names UsedBytes in its output and Get-Groundskeeper help gained a -Investigate example.
- Tests added to Tests/Get-KeeperFoundPlace.Tests.ps1 for both new place kinds. Windows is not yet proven.

## [2026.12.23.093] - Log lines stay off the screen by default
Log lines stay off the screen by default

Get-Groundskeeper, Show-Groundskeeper and Invoke-Groundskeeper no longer print Write-Log lines on screen; they still go to the log file.

- Groundskeeper.psm1 reads the new ConsoleLog setting after the private functions load and, unless it is On, sets the Write-Log WriteBackToHost default to false in the module scope and in the pool module scope (the pool module logs from its own scope). No Witness or pool module file changed.
- Config/Settings.psd1 and Get-KeeperSetting gained ConsoleLog (default Off); setting it to On prints the log lines again.
- Tests/Groundskeeper.Module.Tests.ps1 checks both scope defaults and that the setting file value is read.

## [2026.12.23.092] - Saved scan history and fastest growers
Saved scan history and fastest growers

The default Get-Groundskeeper now remembers its last five scans and names the places that grew since the previous one.

- Resolve-KeeperHistoryPath names the history file: scans.json under XDG_STATE_HOME or .local/state in the home folder, LOCALAPPDATA on Windows, or a path passed with -HistoryPath. A Pester run may only use a file inside its test drive, so the real history is never read or rewritten by a test.
- Get-KeeperScanHistory reads the snapshots (a missing file is an empty history, a broken one is reported); Save-KeeperScanHistory adds the new scan (time, used and scanned bytes, the 300 largest places), keeps the newest five and writes through a temporary file.
- Get-KeeperGrowth compares each place with the newest snapshot and returns the places that gained at least 1 MiB, fastest per day first, with the change in bytes, the change in percent and the days between the scans (Group Growing, typed Groundskeeper.Growth and Groundskeeper.StorageRow).
- Get-Groundskeeper gained -HistoryPath and emits the growth rows after the coverage line and before the drives.
- Tests/Get-KeeperScanHistory.Tests.ps1 covers the path boundary, the five-snapshot cut, missing and broken files, the growth rules and a two-scan run of Get-Groundskeeper. Windows is not yet proven.

## [2026.12.23.091] - Get-Groundskeeper -Investigate looks inside one place
Get-Groundskeeper -Investigate looks inside one place

Get-Groundskeeper -Investigate takes a folder path or words from the name, id or path of a place in the list and returns an overview, the largest sub-folders, the files sitting directly in the folder, its largest files and its biggest kinds of file, with raw sizes and the age of the newest file. A path to a file is read as its folder. Nothing is changed. The earlier entry that said the function was not reachable is superseded by this one. Tests/Get-KeeperInvestigation.Tests.ps1 builds a small folder tree and checks the overview, the sub-folder order, the direct files, the large files with their kind, the biggest kinds, a place found by name from supplied records and the no-match answer. Windows is unproven.

## [2026.12.23.090] - Coverage line, fewer small places, and a function that looks inside a place
Coverage line, fewer small places, and a function that looks inside a place

Get-Groundskeeper now ends its list with one Coverage row that states how much of the used drive space the scan accounted for and, when it is under 99 percent, what can hold the rest: places the scan could not open (the first few named), file system overhead, and files deleted while still held open. It comes from the new Private/Get-KeeperScanCoverage.ps1 and the finder now returns UsedBytes for it. The table view shows the Why text of a found place in its last column. The smallest removable place that is listed on its own is now 10 MiB instead of 1 MiB, so thousands of tiny compiled-file folders fold into one line per rule. New Private/Get-KeeperInvestigation.ps1 reads one folder, or the places whose name, id or path match some text, and returns an overview, the largest sub-folders, the files directly in it, its largest files and its biggest kinds of file; it is not reachable from Get-Groundskeeper yet. Tests/Get-KeeperScanCoverage.Tests.ps1 covers the coverage record. Windows is unproven.

## [2026.12.23.089] - Finder lists large and named places on the whole drive, with no double counting
Finder lists large and named places on the whole drive, with no double counting

The storage finder now passes its scan to Get-KeeperFoundPlace, so large, old, backup-like and log folders and huge files appear as Investigate beside the places the catalog rules find, measured from the same scan. Only catalog places that can be cleaned are checked against running processes; places the scan found are shown with Status Found and are never offered for removal, which removes a 90 s process scan over tens of thousands of folders. A folder an Investigate rule claims is never also listed as Safe to clean, a folder that holds an existing place is skipped, and a place with many folders shows the first folder and a count in Path. Fixed a cast failure that stopped found places on drives over 2 GiB, covered by a test that passes a drive size above 2 GiB. New Tests/Get-KeeperFoundPlace.Tests.ps1 covers huge files, backup and log folders, container suppression and the leftover part of a partly listed folder; Tests/Get-KeeperHitPlace.Tests.ps1 covers the Investigate-over-Safe rule. Windows is unproven.

## [2026.12.23.088] - Found places: large, old, backup-like, log and copy folders and huge files named as Investigate
Found places: large, old, backup-like, log and copy folders and huge files named as Investigate

Added Private/Get-KeeperFoundPlace.ps1, which reads one scan and lists as Investigate every folder that is large (a share of the drive's used space), old and big, named like a backup or snapshot, a big log folder or a copy, plus single files over the huge-file limit. A folder is left out when the places listed inside it already hold ContainerShare of its size, and a listed folder shows only the part those places do not hold. The catalog Review block gained LargeFileListBytes, the smallest file the scan keeps for the ranked list. Get-KeeperMapModel now asks the finder for catalog places only, a Pester run of the finder never scans the real drives unless a scan root is named, and Tests/Get-KeeperHitPlace.Tests.ps1 covers the name, marker and child rules on a synthetic folder tree. The new function is not wired into the finder yet and has no tests yet. Windows is unproven.

## [2026.12.23.087] - Finder reads every catalog rule and scans the drives for places
Finder reads every catalog rule and scans the drives for places

Get-KeeperStorageFinding now loads the catalog through Read-KeeperCatalog and builds places from the Items, the ToolRules (the package tool is asked for its cache folder) and the ChildRules (every folder directly inside ~/.cache is a place of its own to investigate). Unless told to measure the catalog only, it scans every local fixed drive in one pass on the shared pool with the folder names and marker files of the NameRules and MarkerRules, and Get-KeeperHitPlace turns the hits into places: a valid CACHEDIR.TAG or a cache folder under an app config root is Safe to clean, a node_modules, .git, browser profile or virtual environment is Investigate. Hits inside a place already listed or inside another hit are counted once, a Safe hit that holds the home folder or an Investigate place is refused, and small hits fold into one line per rule. A place the scan found is listed as Safe to clean with status Found and CanClean false: Invoke-Groundskeeper still cleans only catalog items and tool rules, which it re-checks by id. Records now also carry Kind, Why, LengthBytes, Volatility and Cleaner. A Pester run never scans the real drives unless it names ScanRoot. The catalog gains the Review setting SmallPlaceBytes. Not yet covered by tests; the existing finder tests are updated next.

## [2026.12.23.086] - Catalog rule groundwork: tool folder lookup, catalog loader, command runner
Catalog rule groundwork: tool folder lookup, catalog loader, command runner

Added Resolve-KeeperToolFolder, which finds a package tool's cache folder by asking the tool, then its environment variable, then its default folder, and adds the rule's suffix. It uses the restored Invoke-KeeperNativeCommand (time-limited, input closed) and Get-KeeperRedactedTail, and the new Expand-KeeperCatalogPath, which expands ~ and %NAME% and reports an unset variable instead of guessing. Added Read-KeeperCatalog, which validates every catalog section (Items, ToolRules, NameRules, MarkerRules, ChildRules): Group must be Safe or Investigate, an Investigate entry must have Mode None, optional Volatility and Cleaner (and Kind, What, IfGone, Source) must be strings, and Review numbers fall back to defaults. Read-KeeperCatalog is not wired into the finder yet. Tests/Resolve-KeeperToolFolder.Tests.ps1 covers the expander and the tool lookup (6 passed on Linux; Windows not run).

## [2026.12.23.085] - Tree view lists two levels by default
Tree view lists two levels by default

Get-KeeperMap now defaults MaxDepth to 2 instead of 3, so a home folder fits on a screen; large folders are still named at every level shown by the name share. Observed full run: 104 tests, 103 passed, 0 failed, 1 skipped.

## [2026.12.23.084] - Tree names every large folder instead of folding it into a smaller-folders line
Tree names every large folder instead of folding it into a smaller-folders line

Get-KeeperMapNode gets NameShare (default 0.01): a folder whose total is at least that share of the root is always listed by name, even past Top, so a large folder never hides inside a roll-up line. NameShare 0 turns it off. One new test checks the count and size of the named folders against the scan; the roll-up test passes NameShare 0. Observed run of the map test file: 14 of 14 passed.

## [2026.12.23.083] - Catalog names the ModelScope, Playwright and Puppeteer download folders
Catalog names the ModelScope, Playwright and Puppeteer download folders

Three more places are listed by name as Investigate with Mode None and a plain reason each: ModelScope models, Playwright browsers and Puppeteer browsers. They were found only as unnamed folders in the user cache before. None is ever removed by Groundskeeper.

## [2026.12.23.082] - Docs for the report folder; live page and extension tests use on-disk sizes
Docs for the report folder; live page and extension tests use on-disk sizes

README and ARCHITECTURE describe the default report folder, the ReportFolder setting, -SettingsPath and the printed path. The live page tests expect the place size as du reports it for the plan and the freed total, and the scan test expects the extension total to be at least the file length with its file count. Run result before this change: 99 of 103 passed, with these three expectations failing.

## [2026.12.23.081] - Get-Groundskeeper -Html prints where the report is and gets a -SettingsPath
Get-Groundskeeper -Html prints where the report is and gets a -SettingsPath

After writing the report, Get-Groundskeeper -Html prints the full path of the file and a file link to it on screen, in addition to the record and the log line. A new -SettingsPath parameter points at another settings file; -OutFile still wins over the setting. The reports folder is ignored by git because a report lists real folders of the machine. New tests cover the default folder from the settings (created when missing, time-stamped name, path printed), -OutFile ahead of the setting, the shipped default and the fall back for a missing or invalid file, and a relative folder resolving under the Groundskeeper folder. Not yet run.

## [2026.12.23.080] - HTML report default folder is a setting
HTML report default folder is a setting

A new Config/Settings.psd1 holds ReportFolder (default reports, taken from the Groundskeeper folder; a full path or ~ also works). Get-KeeperSetting reads it, fills defaults for anything missing and warns on a value that is not text, so a bad file never stops a report. Get-KeeperHtmlReport writes to a time-stamped file in that folder when -OutFile is not given (it used to write to the temp folder) and creates the folder when missing; -OutFile still wins. Not yet run.

## [2026.12.23.079] - HTML report test compares the root size with du
HTML report test compares the root size with du

The report record test expects the root size that du reports for the fixture on Linux and a length floor elsewhere. Not yet run.

## [2026.12.23.078] - Rendered tree, summary and finder tests use on-disk sizes; empty places are judged by file count
Rendered tree, summary and finder tests use on-disk sizes; empty places are judged by file count

The tree line and summary tests expect the size of the fixture as du reports it, and the finder test expects the place size as du reports it for the folder. A place with no files is now left out of the finder result by its file count, because an empty folder still occupies one directory block on disk and its byte count is no longer zero. Not yet run.

## [2026.12.23.077] - Tree node tests compare folded sizes with du
Tree node tests compare folded sizes with du

The folded smaller-folders line and the other-files line are now compared with what du reports for the same fixture folders (the other-files line includes the folder's own directory block, as du does). The rendered tree and summary tests follow next. Not yet run.

## [2026.12.23.076] - Scan tests compare the on-disk size with du
Scan tests compare the on-disk size with du

The scan tests now expect the allocated size that du -x -B1 reports for the same fixture (read on Linux; elsewhere they check it is at least the file length) and separately check the summed file length. A separate fixture with a 1 GiB sparse file, a hard link pair and a small file gave the same numbers as du for every folder and for the root (3149824, 8192, 16384, 3170304 bytes): the sparse file counted as zero, the hard link once, a one-byte file as 4096. Not yet verified on Windows.

## [2026.12.23.075] - HTML report and live page tests use the Investigate group
HTML report and live page tests use the Investigate group

Both test files build an Investigate catalog entry, and the report test expects the Investigate mark. Not yet run.

## [2026.12.23.074] - Cleanup tests use the Investigate group
Cleanup tests use the Investigate group

The cleanup tests build an Investigate entry and expect its status and refusal under that name. Not yet run.

## [2026.12.23.073] - Finder tests use the Investigate group and its order
Finder tests use the Investigate group and its order

The finder tests build Investigate entries, expect Investigate places first and then the largest Safe to clean place, and expect the Investigate total row by that name. Not yet run.

## [2026.12.23.072] - Help text, report header and map tests follow the Investigate name
Help text, report header and map tests follow the Investigate name

Help text in the cleanup, live page and map functions says Investigate instead of the old group name, the HTML report column header reads Last used, and the map tests use the Investigate group and its bracket label. The finder tests are being moved to the new group name and Investigate-first order; the rest of the test files follow. Not yet run.

## [2026.12.23.071] - Totals and HTML report use the Investigate group and LastUsed
Totals and HTML report use the Investigate group and LastUsed

Get-KeeperStorageTotal now returns the Investigate row first and the Safe to clean row second. ConvertTo-KeeperHtmlReport reads the Investigate total, labels the stat, legend, tile and table marks Investigate, and reads the LastUsed date. The tests for these still use the old names and are renamed next, so a test run before that shows failures.

## [2026.12.23.070] - Storage finder: the group is now named Investigate
Storage finder: the group is now named Investigate

Get-KeeperStorageFinding reads the catalog group Investigate (it rejected every Investigate entry before, because it only accepted the old name), reports the group and status as Investigate, orders Investigate places before Safe to clean, and names the date column LastUsed. An Investigate entry must still have Mode None. Not yet run: the consumers (cleanup, totals, map, HTML report, views) and the tests still use the old name and are renamed next.

## [2026.12.23.069] - Storage-only takeout verified: import, module tests, boundary tests and the plugin search
Storage-only takeout verified: import, module tests, boundary tests and the plugin search

Proof run after the takeout. Import: the module loads and exports Get-Groundskeeper, Invoke-Groundskeeper, Show-Groundskeeper and SyncHash; Public plus Private scripts went from 68 (8 Public, 60 Private) to 29 (3 Public, 26 Private). The first import after the takeout failed because Groundskeeper.Format.ps1xml began with a blank line before the XML declaration; rewriting it without the blank line fixed it. Tests: Groundskeeper.Module.Tests.ps1 5 of 5 pass, Groundskeeper.TestBoundary.Tests.ps1 4 of 4 pass. The whole Tests folder ran 99 tests: 84 pass, 14 fail, 1 skipped. The 14 failures are expectations written for file lengths and the old group name, not takeout breakage: four Get-KeeperDirectoryScan and three map, HTML and live page size checks now see allocated on-disk sizes, three Get-KeeperStorageFinding checks still expect the previous catalog shape and group name, and four map and live page checks follow from those. They are fixed with the finder and group rename in the next change; no test has been edited to pass. Search: a content search of the project for plugin, marketplace, codex, gemini, grok, raven, retention, provider, ConfigPath, -Plugins, Clutter, the retired helper names and the retired config path finds only this changelog, the bundled Witness module, the PowerShell provider API in Get-KeeperHtmlReport and the runbook, and the Module test that asserts those switches are gone. Invoke-GroundskeeperTests.ps1 -PublicCommands now points at Groundskeeper.Module.Tests.ps1. Windows is not proven: nothing here ran on a Windows machine.

## [2026.12.23.068] - README, architecture and index describe a storage tool only
README, architecture and index describe a storage tool only

README.md, docs/ARCHITECTURE.md and docs/INDEX.md are rewritten for the storage finder and cleaner: two groups (Investigate and Safe to clean), the catalog as knowledge, on-disk sizes, the map and HTML report, the live page, the pooled process scan and the module layout. The plugin, provider, health record, retention, clutter and scheduled-run sections and every file they listed are gone. INDEX now lists the three public commands, every helper and test that remains, and links docs/RUNBOOK.md. The runbook line that said import calls the removed pool registration helper now says the registration loop lives in Groundskeeper.psm1 and logs a failure at Error. The text now names the Investigate group; the finder, totals, report and tests still use the older group name in code and are renamed in the next change.

## [2026.12.23.067] - Process helpers describe folders and running programs, not plugins
Process helpers describe folders and running programs, not plugins

Get-KeeperActiveProcessPath and Get-KeeperProcessReference keep their behavior, parameters and outputs; only their help text, example paths and the progress label (now "Scanning /proc for programs holding the folders") stopped naming plugin caches and versions. The Format view file was rewritten once more because it began with a blank line before the XML declaration, which made the module fail to import.

## [2026.12.23.066] - Tests and manifest follow the storage-only module
Tests and manifest follow the storage-only module

The plugin, provider and health tests leave with the code they covered: the progress, scoping and module-level plugin test files are archived. A new Groundskeeper.Module.Tests.ps1 covers what remains of module loading: Write-Log comes from the bundled Witness manifest and is not exported, the module exports exactly the three commands and the SyncHash variable, Get-Groundskeeper and Invoke-Groundskeeper offer no plugin, cache, provider or config switches, and the shared pool functions register. The test boundary file no longer carries the cache version and plugin update cases, and its header names the one remaining deleting function. The manifest synopsis now reads as a storage finder and cleaner and the Groundskeeper view file holds only the storage row view. These tests were written but not yet run when this entry was recorded; the proof is in the next entry.

## [2026.12.23.065] - Scan reads the space files really use on disk, reports name and marker hits, and the catalog is knowledge for any place
Scan reads the space files really use on disk, reports name and marker hits, and the catalog is knowledge for any place
Private/Initialize-KeeperDiskNative.ps1 is new. It compiles a small C# 5 helper once per process: on Linux it asks statx for the allocated blocks, link count, inode and device of each file; on Windows it uses GetCompressedFileSizeW for files of 1 MiB or more; anything it cannot read falls back to the length rounded up to 4096. Read-KeeperDirectoryWorker now returns allocated bytes beside the file length, names the hard links it met, and reports folders whose name is in a name set and files that match a marker set (a CACHEDIR.TAG counts only when its first 43 bytes carry the standard signature). Get-KeeperDirectoryScan passes the sets and the on-disk switch to the pool, counts each hard-linked inode once, keeps file length as a second set of totals (FolderOwnLength, FolderTotalLength), reports DiskSizeSource (OnDisk or FileLength), returns NameHit and MarkerHit, and no longer treats a mount that is itself a scan root as a boundary, so scanning / and /home together does not count twice.

Config/StorageCatalog.psd1 is now a catalog of knowledge: fixed places, tool cache rules, name rules, marker rules and child rules, every entry with a Kind, What, IfGone and a Source, and only two group tokens, Safe and Investigate (an Investigate entry is never removed). Optional Volatility and Cleaner text fields were added by the catalog owner; Cleaner is display text and is never run.

Groundskeeper.psd1 now describes a storage tool: the description and tags no longer mention plugins or providers.

Proof is pending for this entry: the scan, worker, native helper and catalog changes have been written but not yet run against a fixture or compared with du, and the loader that reads the new catalog sections is not written yet. A later entry records the du comparison and the test run.

## [2026.12.23.064] - Groundskeeper is storage only: the plugin, provider, cache retention and health code leaves the module
Groundskeeper is storage only: the plugin, provider, cache retention and health code leaves the module
The plugin update, provider inventory, cache version retention, clutter and health report code now lives in the PluginMaintenance module (a separate project that loads on its own and does not import Groundskeeper). Its files in this repository were archived with Axon, not deleted: 33 Private functions (plugin status and inventories for Codex, Gemini, Grok and Antigravity, provider update, cache version plan and removal, retention rules, disk threshold, clutter report, health rows, maintenance lock, native command runner, redacted tail, file set and cache candidate sizing, byte parsing and the pool registration function), 5 Public functions (Get-KeeperHealthReport, Get-KeeperPluginStatus, Invoke-KeeperCacheRetention, Invoke-KeeperMaintenance, Invoke-KeeperPluginMaintenance), 8 tests that covered them, Config/CacheRetentionRules.psd1, the deploy/systemd units and both scripts under scripts/. Before archiving, every file was compared with its PluginMaintenance copy: all were identical apart from the module name, and the one newer Groundskeeper change (a scheduled unit that previews by default and removes only when -Remove is added) was carried over to PluginMaintenance.

Get-Groundskeeper lost -Plugins, -Cache, -Storage, -Clutter, -Provider and -ConfigPath, and Invoke-Groundskeeper lost -Plugins, -Cache, -Provider and -ConfigPath. Invoke-Groundskeeper now takes -Apply, -Force, -CatalogPath and -ItemId and runs the storage cleanup only. Both help texts say Investigate where they said Your call. Groundskeeper.Format.ps1xml keeps only the Groundskeeper.StorageRow view.

Register-KeeperPoolWorker is gone. Groundskeeper.psm1 registers the five functions the pool needs (Get-WindowsErrorCode, Get-KeeperProcessStartTime, Get-KeeperProcessReference, Read-KeeperProcessWorker and Read-KeeperDirectoryWorker) with a short loop that calls Register-RunspaceFunction and logs a failed registration at Error. The cache sizing workers are not registered any more. The shared pool module is unchanged.

Proof for this entry is the import and test run recorded in the next entry; this entry describes the files only.

## [2026.12.22.063] - Architecture and index cover the storage, map, HTML and live page features
Architecture and index cover the storage, map, HTML and live page features

docs/ARCHITECTURE.md now opens with the three commands and has sections for the storage catalog and cleanup (findings, re-check before delete, preview, prompt and force modes, the Pester TestDrive boundary), the directory scan, map and HTML report, and the live page security model (loopback listener, 48 hex key, Host, Origin and Sec-Fetch-Site checks, ids not paths, re-check before delete, 64 KB cap, ping, first-load and idle limits). docs/INDEX.md lists the storage catalog, the report assets and every new public, private and test file.

## [2026.12.22.062] - Rewrite README, deploy files and workflow script for the storage commands
Rewrite README, deploy files and workflow script for the storage commands

README.md is rewritten around the three commands: see what can be cleaned (Get-Groundskeeper), map a folder with -Tree and -Html, clean with Invoke-Groundskeeper -Apply and -Force or -ItemId, clean from a live page with Show-Groundskeeper and its loopback security rules, plugins and caches, the test boundary, and scheduling. deploy/systemd/keeper-cache-retention.service is report-only (no -Remove, user-home path, /usr/bin/pwsh) and deploy/systemd/README.md says removal is opt-in by adding -Remove. scripts/Show-GroundskeeperWorkflow.ps1 names -Plugins -Cache -Storage -Clutter on its two Get-Groundskeeper calls; the default fixture workflow ran clean (preview 1 candidate, apply removed 1, freed 34 bytes, temp-dir fixture only).

## [2026.12.22.061] - Live page covered by tests and a real end-to-end run
Live page covered by tests and a real end-to-end run

Show-Groundskeeper.Tests.ps1 (20 tests, all passing) drives the server in the test's own thread with a real HTTP client and proves: loopback-only listener with a 48 character key, page and safe headers, the static report left unchanged, refusal of a wrong key, foreign Host, foreign Origin, missing Origin, cross-site fetch, wrong method, unknown action, non-JSON content type, a body over 64 KB, bad JSON and path-like ids, plan by id with no path in the answer, a clean that empties only the Safe to clean place (folder kept, Your call place untouched), the page rebuilt after a clean, and the close, first-load, ping and idle limits. A scripted real run (server on its own thread, client on another, request-by-request) cleaned 3,000,000 bytes from the Safe to clean fixture place, left the Your call fixture file, refused the foreign Origin and the wrong key, and ended with reason PageFinished. Groundskeeper.Tests.ps1 now expects the third exported function.

## [2026.12.22.060] - Show-Groundskeeper serves the storage report as a local live page
Show-Groundskeeper serves the storage report as a local live page

Show-Groundskeeper scans a folder once and serves the report from a listener bound to 127.0.0.1 only, on a chosen or random free port, under a random 48 character key in the address. New-KeeperLiveSession opens the listener and builds the page; Resolve-KeeperLiveRequest checks every request (Host, Origin required on POST, Sec-Fetch-Site, the key compared in constant time, method, JSON content type, 64 KB body limit, id shape) and runs ping, plan, clean and close; the page sends place ids only, the server looks each up in its own cleanup list, accepts only Safe to clean places and checks each again (exists, not a link, not in use) inside Remove-KeeperStorageItem before emptying it, logging every removal. Invoke-KeeperLiveRequest pumps one request at a time, adds no-store, nosniff, no-referrer and frame-deny headers, and ends the session on Finish, a missing first page load, a stopped ping, or idle time. The key is never logged. Exported from the manifest and the module file; Tests/Show-Groundskeeper.Tests.ps1 added.

## [2026.12.22.059] - HTML page builder split out and live mode switch added
HTML page builder split out and live mode switch added

Get-KeeperHtmlPage now runs the map model, the cleanup totals and the drive list and returns the page text; Get-KeeperHtmlReport only validates the output file name and writes the page. ConvertTo-KeeperHtmlReport takes -Live, which adds a Clean now section (buttons, a confirm block and a result line), a keeper-live marker and connect-src 'self' in the content security policy; the static report is unchanged. Assets/report.js gains the live branch: it sends only item ids to the plan, clean, close and ping addresses under its own key path, shows the list and total the server returns with textContent only, asks once, and locks the page when the server stops. Get-KeeperHtmlReport.Tests.ps1 passes 11 of 11 after the split (page 20,746 bytes for the fixture).

## [2026.12.22.058] - Get-Groundskeeper -Html writes the self-contained HTML storage report
Get-Groundskeeper -Html writes the self-contained HTML storage report

Get-Groundskeeper takes -Html and -OutFile: it scans the folder once (default the home folder, -Path, -MaxDepth, -Top as for -Tree), writes the report to a .html or .htm file (default a time-stamped file in the temporary folder) and returns one Groundskeeper.HtmlReport record (Path, SizeBytes, RootPath, RootBytes, Folders, Files, CleanupPlaces, ReadyBytes, Complete, GeneratedAt). The OUTPUTS help names the report record and the -Tree text lines. The report says "1 file" where it counted one. Tests/Get-KeeperHtmlReport.Tests.ps1 (11 tests, all under TestDrive): before the change every test failed with "A parameter cannot be found that matches parameter name 'Html'"; after it, the file and record match, the page is one inline style and one inline script with a policy that blocks everything else and no outside address, hostile names are encoded, only the 2 ready Safe to clean places get a checkbox, the 3 folders above a cleanup place start open, the tree and treemap list the folders, a name that is not .html and a path outside TestDrive are refused with nothing written, and a missing folder writes nothing. Full suite: 233 total, 232 passed, 0 failed, 1 skipped.

## [2026.12.22.057] - HTML storage report builder and its page assets
HTML storage report builder and its page assets

Added Private/Get-KeeperHtmlReport.ps1 (scans once through Get-KeeperMapModel, reads the group totals and the drives, loads the page assets from Assets, writes UTF-8 without a byte order mark, refuses a file name that is not .html or .htm and a path outside TestDrive while a test runs, creates the missing parent folder), Private/ConvertTo-KeeperHtmlReport.ps1 (one self-contained page: header totals, cleanup list with a checkbox only on ready Safe to clean places, build-the-command box with Copy, squarified treemap of the top level, collapsible folder tree whose ancestors of cleanup places start open, drives, what the scan skipped; every name and path is HTML-encoded; a content security policy blocks anything loaded from outside), Assets/report.css and Assets/report.js. A fixture run through the module wrote an 18,719 byte page with 0 outside addresses, 3 tiles, 1 checkbox, 4 open folders above the cleanup places.

## [2026.12.22.056] - Squarified treemap layout for the HTML storage report
Squarified treemap layout for the HTML storage report

Added Private/Get-KeeperTreemapLayout.ps1: lays sizes out as a squarified treemap (largest first, rows along the shorter side, a row grows while the worst tile stays at least as square) and returns one rectangle per positive value with its input index. Tiles fill the space exactly and each tile's area is its value's share. Tests/Get-KeeperTreemapLayout.Tests.ps1 (4 tests): exact area shares, tiles inside the space with no overlap, zero and negative values get no tile and keep input indexes, empty list and single value.

## [2026.12.22.055] - Storage map model: one scan and cleanup list feed every view
Storage map model: one scan and cleanup list feed every view
Private/Get-KeeperMapModel.ps1 scans the folder once (unless a scan is given), reads the cleanup list (unless findings are given), maps every cleanup place to its tag and builds the ordered node list with Get-KeeperMapNode, returning Success, Scan, Finding, TagByPath, Node, RootIndex, RootPath and RootBytes. Get-KeeperMap now calls it instead of doing the scan, the finding read and the tagging inline, so the console tree and the coming HTML report draw from the same model. A folder that does not exist still returns a failed model with Reason RootMissing and the tree prints nothing. Tests/Get-KeeperMap.Tests.ps1 passes 13 of 13 through the refactor with no test changes.

## [2026.12.22.054] - Test boundary covers plugin updates and marketplace refresh as well
Test boundary covers plugin updates and marketplace refresh as well
A test run can no longer start a provider program against the real provider homes. Invoke-KeeperProviderPluginUpdate refuses a non-preview update or refresh whose provider home is outside TestDrive (Reason TestBoundary, Error log line, no provider program started, nothing read back). Invoke-KeeperPluginMaintenance refuses an Update run for a provider whose home is outside TestDrive, records the failure with exit code 5 and moves on. Test-KeeperTestBoundary now also allows the TestDrive folder itself, not only paths below it. Tests/Groundskeeper.TestBoundary.Tests.ps1 grows to 8 tests: a plugin update against the real Claude home is refused with the provider lookup and status read never called, and an Update run on the shipped config calls Invoke-KeeperProviderPluginUpdate zero times and reports one failure. The plugin apply protection tests in Tests/Groundskeeper.Tests.ps1 build their provider config under TestDrive. Suite results: TestBoundary 8 of 8, Groundskeeper.Tests 24 of 24, cache retention 38 of 38.

## [2026.12.22.053] - Correction: the test run named in this slot really emptied four places on the machine
Corrects [2026.12.22.050].

Correction: the test run named in this slot really emptied four places on the machine
Slot 2026.12.22.050 changed five older tests to pass -Plugins because a bare call had become the storage cleanup. Before that fix, one full-suite run (10:23:39) called Invoke-Groundskeeper -Provider Claude -Apply -Confirm:$false on the shipped Config/StorageCatalog.psd1 and really emptied four Safe to clean places: npm package cache 28,139,749,379 bytes, thumbnails 201,763,331 bytes, cargo downloads 24,806,462 bytes, pip cache 12,977 bytes, total 28,366,332,149 bytes. It was a test run, not an intended cleanup. Every place rebuilds itself on next use and nothing in Your call was touched. The earlier statement that someone else cleaned them was wrong. Tests are now fenced to the test folder, see the test boundary entry.

## [2026.12.22.052] - Test boundary: a test run can no longer delete anything outside the test folder
Test boundary: a test run can no longer delete anything outside the test folder
A test run is detected by a Pester frame on the call stack, and the Pester TestDrive folder is the only place it may change. Private/Test-KeeperTestBoundary.ps1 answers that question (UnderTest, Root, Allowed). Remove-KeeperStorageItem and Remove-KeeperCacheVersion refuse any path outside TestDrive with Reason TestBoundary and an Error log line. Invoke-KeeperStorageCleanup with -Apply refuses a catalog outside TestDrive before it scans, so a test that forgets -CatalogPath can no longer reach Config/StorageCatalog.psd1. Outside Pester nothing changes. Tests/Groundskeeper.TestBoundary.Tests.ps1 (6 tests) proves each refusal: -Apply -Force on the shipped catalog removes nothing and calls neither Get-KeeperStorageFinding nor Remove-KeeperStorageItem, a place outside TestDrive keeps its file even when the catalog sits inside TestDrive, a cache version folder outside TestDrive is refused, and the same call inside TestDrive still deletes. Tests/Invoke-KeeperCacheRetention.Tests.ps1 now builds its fixture under TestDrive instead of the system temp folder. Full suite after the guard: 216 tests, 215 passed, 1 skipped, 0 failed, and a read-only default report afterwards shows the real machine unchanged (drive free 134.2 GB, Safe to clean 119 KB).

## [2026.12.22.051] - Storage tree: Get-Groundskeeper -Tree prints the Get-DowserMap layout, largest first, with the cleanup list marked
Storage tree: Get-Groundskeeper -Tree prints the Get-DowserMap layout, largest first, with the cleanup list marked

Added Get-Groundskeeper -Tree (with -Path, -MaxDepth, -Top, -Show, -Ascii, -NoColor). It maps the home folder, or -Path, from one scan on the shared pool and prints the tree the way Get-DowserMap does: the full path trunk, the same box-drawing connectors, the same folder and file markers, folder names ending in the directory separator, and a bracket after the name with the size, file count or age chosen by -Show. Groundskeeper changes only the order (largest first at every level), adds colour by share of the mapped folder when the console can show it (off with -NoColor, a redirected output or NO_COLOR), adds a bracket at the end of a line for a place on the cleanup list ([safe to clean] or [your call]), and puts the totals under the tree the way -EmitSummary does. Nothing is left out without a line: each level shows its largest Top folders and folds the rest into one line with their count and size, files under 1 MiB fold into one "other files" line per folder, links are listed with their target and not followed, folders on other filesystems are listed and not entered, and unreadable places are counted and named in the summary. A cleanup place and every folder above it is always listed, whatever the depth or Top. Dowser's default excludes do not apply.

New private functions: Get-KeeperMap (the printer), Get-KeeperMapNode (turns the scan model into the ordered lines) and Format-KeeperAge. Tests/Get-KeeperMap.Tests.ps1 adds 13 tests (node order and roll-ups, forced cleanup places, links, layout, tags, ASCII, summary, the public switch). Real home folder, read-only: 586,167 folders, 5,001,142 files, 1.2 TB, 636 lines at -MaxDepth 2 -Top 8, 0 worker failures, about 22 s.

Adapted from Dowser (Dowser itself is unchanged): Public/Get-DowserMap.ps1 (tree characters, markers, trunk, annotations, summary), Public/Measure-DowserDiskUsage.ps1 (the scan, earlier entries), Private/Format-DowserSize.ps1 (the existing Format-KeeperSize) and Private/Format-DowserAge.ps1 (Format-KeeperAge). Author block kept.

## [2026.12.22.050] - Cleanup total row in the shared storage view; older Invoke-Groundskeeper tests name -Plugins
Cleanup total row in the shared storage view; older Invoke-Groundskeeper tests name -Plugins

The Groundskeeper.StorageRow view now renders the CleanupTotal row that Invoke-Groundskeeper -Apply returns (Name Freed, the bytes freed, status done or N failed, N place(s) cleaned). Five older tests in Tests/Groundskeeper.Tests.ps1 that called a bare or provider-only Invoke-Groundskeeper now pass -Plugins (and -Plugins -Cache for the logging test), because a bare call is the storage cleanup.

Proof: before these edits the full suite reported TOTAL=197 PASSED=191 FAILED=5 SKIPPED=1 (the five were those Invoke-Groundskeeper calls); after, TOTAL=197 PASSED=196 FAILED=0 SKIPPED=1. A fixture run of Invoke-Groundskeeper -Apply -Force printed the test cache as Removed, the Your call place as Your call, one Freed row, and one Drive row (the bind-mount duplicate is gone).

## [2026.12.22.049] - Invoke-Groundskeeper cleans the storage list: -Apply asks each time, -Apply -Force does not
Invoke-Groundskeeper cleans the storage list: -Apply asks each time, -Apply -Force does not

Invoke-Groundskeeper with nothing after it now shows the same list as Get-Groundskeeper and removes nothing. -Apply empties every Safe to clean place that is Ready, asking before each one through ShouldProcess; -Apply -Force or -Apply -Confirm:$false does not ask; -Force without -Apply changes nothing; -WhatIf removes nothing and marks the place Preview. Your call places are never touched. -Plugins and -Cache still run the older plugin and cache work, but a bare Invoke-Groundskeeper no longer runs them (pass both switches to get the old default). New -Force, -CatalogPath and -ItemId parameters; -Force is documented in the help.

New private functions: Invoke-KeeperStorageCleanup (list, ask, apply, CleanupTotal row, drive rows), Remove-KeeperStorageItem (looks the place up in the catalog again right before the delete, so exists, not a link, not a drive root or home, and not held open are all re-checked; deletes the contents of each folder and keeps the folder; removes a link inside a place without following it; measures again afterwards so FreedBytes is what left the disk; every removal is logged), and Get-KeeperStorageTotal (the group totals, moved out of Get-Groundskeeper because Invoke now needs them too).

Proof: before, Invoke-Groundskeeper had no -Force ("A parameter cannot be found that matches parameter name 'Force'") and a bare call ran plugin and cache maintenance; after, Tests/Invoke-Groundskeeper.StorageCleanup.Tests.ps1 (12 tests, all under TestDrive with a test catalog) reports TOTAL=12 PASSED=12 FAILED=0: preview removes nothing, -Force without -Apply removes nothing, -Apply -Force empties the ready place (10000 bytes freed, folder kept) and leaves the busy place and the Your call place, -Apply -Confirm:$false does the same, a link inside the place is removed and its target survives, -WhatIf removes nothing, a place that turns busy between the list and the delete is skipped, the id filter limits the work, and Remove-KeeperStorageItem refuses a Your call place.

## [2026.12.22.048] - Tests for the storage finding, the drive list and the default report
Tests for the storage finding, the drive list and the default report

Tests/Get-KeeperStorageFinding.Tests.ps1 (14 tests) builds small catalogs under TestDrive with absolute paths and proves: Safe to clean and Your call grouping with the largest Safe place first, In use detection from a held file, Not checked when the process scan fails, a rejected entry named while good entries are kept, a home-folder entry refused before any scan, empty and missing places left out, a link not followed, the id filter, a missing catalog reported without a throw, the shipped StorageCatalog.psd1 passing its own checks, drive rows of at least 1 GiB with the shared row type and no repeated bind mount, and the default Get-Groundskeeper report (record order, one shared row type, raw-byte group totals, ready bytes counting only cleanable places, a Warning and no output when the catalog cannot be read).

Proof: Invoke-Pester on the file reports TOTAL=14 PASSED=14 FAILED=0 SKIPPED=0.

## [2026.12.22.047] - Default Get-Groundskeeper report renders as one table
Default Get-Groundskeeper report renders as one table

Findings, group totals and drive rows now share the row type Groundskeeper.StorageRow (inserted ahead of Groundskeeper.StorageFinding, StorageTotal and DriveSpace) and one view in Groundskeeper.Format.ps1xml, so PowerShell prints one table instead of a table followed by lists. The view's ScriptBlock cells escape the call operator as &amp; (an unescaped & stopped the format file from loading: "An error occurred while parsing EntityName. Line 220"). Drive rows that repeat another mount (bind mounts such as /var/snap/firefox/common/host-hunspell) are dropped when format and size match and free space is within 256 MiB, replacing the exact free-space key that missed them. The health-section tests in Tests/Groundskeeper.Tests.ps1 now pass -Plugins -Cache -Storage -Clutter because a bare Get-Groundskeeper is the storage report.

Proof: before, the default report printed the first table then lists for totals and drives, and the format file failed to load after the view rework; after, the real-machine report prints 13 rows in one table with both totals and the drives (one root drive row after the bind-mount fix is applied), and the full suite reports TOTAL=171 PASSED=170 FAILED=0 SKIPPED=1 (it was FAILED=9 on the 'Groundskeeper health sections' tests before the explicit switches).

## [2026.12.22.046] - Get-Groundskeeper with no switch now scans the machine and lists what can be cleaned
Get-Groundskeeper with no switch now scans the machine and lists what can be cleaned

Get-Groundskeeper with nothing after it measures the places in the new Config/StorageCatalog.psd1 (Linux and Windows entries) and returns them in two groups, Safe to clean and Your call, largest first inside each group, then one total per group and the free space of every real drive. Each place has a plain name, one line on what it is and one on what happens if it goes, raw bytes, age of its newest file and a status. Safe to clean entries are checked against running processes (In use, Not checked when the process list cannot be read, Ready otherwise); Your call entries are only measured and are never offered for removal. Get-KeeperStorageFinding reads and validates the catalog (an entry that is a drive root, the home folder or a folder holding it is refused), sizes every place in one scan on the shared pool, and returns a structured result. Get-KeeperDriveSpace lists fixed drives and skips virtual and duplicate mounts. Get-KeeperDirectoryScan now takes several roots, reports a missing root without failing, and carries the newest file time of every folder (Read-KeeperDirectoryWorker returns it). The new records share one table view, Groundskeeper.StorageRow, so the findings, totals and drives print as one table. -Plugins, -Cache, -Storage and -Clutter return the earlier health rows as before.

Real machine, read-only: 9 places found in 4.4 s (scan) plus 2.6 s (process check), 28366332149 bytes ready to clean, 0 worker failures.

## [2026.12.22.045] - Storage scan engine on the shared runspace pool: folder worker, wave scan and mount list
Storage scan engine on the shared runspace pool: folder worker, wave scan and mount list

Adds the engine the storage tool is built on. Read-KeeperDirectoryWorker is adapted from Dowser Public/Measure-DowserDiskUsage.ps1 (folder walk, size credit, large files, extension totals) and Private/Invoke-DowserMapIndexWorker.ps1 (one worker lists folders for the pool); Dowser itself is unchanged and nothing links to it. It opens a few levels of one folder inside a pool runspace and returns the sizes, the folders it did not open yet, the larger files, extension totals, and every link, other-filesystem folder and unreadable entry it left out with the reason, so nothing is skipped silently. Get-KeeperDirectoryScan runs the tree in waves on the one bundled pool (Invoke-RunspacePool, the same pool the process and cache scans use), checks the pool errors and chunk status after every wave, merges each wave into one model and rolls sizes up from the leaves; links are never followed and folders on another filesystem are listed and not entered by default. A failed or incomplete wave stops the scan, keeps what was read and returns Complete false with the reason. Get-KeeperMountPoint reads the Linux mount table (octal escapes decoded) so the scan can stay on one filesystem; Windows keeps volume mounts behind reparse points the scan does not follow. Register-KeeperPoolWorker registers the new worker with the pool (11 functions).

Proof: new Pester file Tests/Get-KeeperDirectoryScan.Tests.ps1, 10 passed and 1 skipped on Linux (sizes roll up across waves, same totals for 1 and 16 levels per wave, link listed and not followed, other-filesystem folder listed and not entered, unreadable folder listed, missing root, incomplete wave stops the scan, mount list). Read-only scan of the home folder through the pool: 625531 folders, 5041913 files, 1386832038866 bytes, 6 waves, 0 worker failures, 38987 links and 2 other-filesystem folders listed, 542 unreadable listed, 22.5 s.

## [2026.12.22.044] - Witness and the runspace pool now ship inside Groundskeeper. Modules/psrunspaces is copied unchanged from the shared psrunspaces module (DivergentCortex.Invoke-Runspaces version 2026.12.20.2238) and Modules/DivergentCortex.Witness from the Witness module (version 2026.11.30.067); Groundskeeper.psm1 and the two scripts import both from the Modules folder instead of the shared _modules link, so a plain clone runs. The README install steps shrink to clone and import. The Witness test reads its reference from Modules. Full suite 160 of 160 passed through axon_run_script after the move, with the process scan and cache sizing running on the bundled pool (1302 of 1302 items, 24 of 24 chunks, 0 failures).
Witness and the runspace pool now ship inside Groundskeeper. Modules/psrunspaces is copied unchanged from the shared psrunspaces module (DivergentCortex.Invoke-Runspaces version 2026.12.20.2238) and Modules/DivergentCortex.Witness from the Witness module (version 2026.11.30.067); Groundskeeper.psm1 and the two scripts import both from the Modules folder instead of the shared _modules link, so a plain clone runs. The README install steps shrink to clone and import. The Witness test reads its reference from Modules. Full suite 160 of 160 passed through axon_run_script after the move, with the process scan and cache sizing running on the bundled pool (1302 of 1302 items, 24 of 24 chunks, 0 failures).

## [2026.12.22.043] - Document per-section scoping, the shared Codex list, partial timeout output and the clutter total
Document per-section scoping, the shared Codex list, partial timeout output and the clutter total

README, ARCHITECTURE and INDEX describe the per-switch scoping, the one Codex list per run, the partial output and redacted stderr tail on a timeout, the per-provider row results and the ordered clutter table with its closing total, and list the new helpers and tests. A tail test fixture now uses a neutral path. A real Get-Groundskeeper -Storage run on this machine took under 2 seconds with one Storage health row and no plugin or Codex work in its log; Curt's earlier run took over 2 minutes.

## [2026.12.22.042] - Tests for per-section scoping, the shared Codex plugin list and the clutter report order
Tests for per-section scoping, the shared Codex plugin list and the clutter report order

Tests/Get-Groundskeeper.Scoping.Tests.ps1 (12 tests) proves that a storage-only report starts no plugin status and runs only the DiskThreshold rules, that a clutter-only report asks plugin status for Gemini alone, that Codex is started once when two callers share a run cache and again for another Codex home or without a cache, and that clutter rows come out failed first, largest first, with a closing total that leaves unsized rows out.

## [2026.12.22.041] - Give each plugin status row the result of its own provider
Give each plugin status row the result of its own provider

Get-KeeperPluginStatus stamped the overall success on every row, so one failing provider (Codex) made all ten rows count as failed assessments. Each row now carries Success and ExitCode from its own provider's inventory, and the health report's failed_plugin_assessments counts only the failing provider. A test with one provider passing and one failing proves the good row stays successful.

## [2026.12.22.040] - Keep what a hung provider program wrote and log a redacted tail of its standard error
Keep what a hung provider program wrote and log a redacted tail of its standard error

Invoke-KeeperNativeCommand reads output in pieces, so a program that hits the time limit now leaves what it had written in StandardOutput and StandardError instead of nothing. The timeout warning ends with a redacted tail of standard error (standard output when standard error is empty, or says the program had written no output), and the non-zero exit warning carries the standard error tail too. New private Get-KeeperRedactedTail flattens the text, redacts Bearer and Basic credentials, values after token, secret, password, api key, authorization or credential names, and unbroken runs of 32 or more key characters, and keeps the last 400 characters. The result keeps the raw text; only the log line is cleaned. Tests: 17 for the runner (5 new) and 6 for the tail cleaner.

## [2026.12.22.039] - Run only the checks each report section needs; size and rank the clutter rows and total them
Run only the checks each report section needs; size and rank the clutter rows and total them

Get-KeeperHealthReport takes IncludeSection and Get-Groundskeeper passes the sections its switches name, so -Storage now runs only the free-space rules (no plugin status, no cache or clutter scan, no Codex), -Cache only the versioned cache rules, -Clutter only the clutter rules plus Gemini plugin status for the unloaded copies, and -Plugins only plugin status. The progress bar counts only the stages that run. Unloaded Gemini copies are now measured on the shared runspace pool, so their rows carry a size and the age of their newest file. Clutter rows with nothing stale are left out, the reason reads as a count and age ("3 entries older than 14 days, the oldest 96 days old") instead of repeating the report-only wording, rows are ordered largest first with failed assessments first, and a closing Clutter total row gives the bytes removal would free and says once that clutter is only reported. Get-KeeperClutterReport returns OldestStaleDays; records keep raw bytes. New private Format-KeeperClutterSection. Full suite 137 of 137.

## [2026.12.22.038] - Close the standard input of provider programs, share one Codex plugin list per run, let cache retention run one rule type
Close the standard input of provider programs, share one Codex plugin list per run, let cache retention run one rule type

Invoke-KeeperNativeCommand now starts every program with its standard input redirected and closed, so a program that reads input sees end of input at once instead of waiting on the terminal. A fixture that reads stdin timed out after 5.6 s before the change and finishes after it. New Get-KeeperCodexPluginList runs `codex plugin list --json` once per run, stores the whole result (a failure or timeout included) in a run cache, and hands it to plugin status and to the Codex cache rule through the new CodexListCache parameter, so a hung Codex costs one bounded wait instead of two. Invoke-KeeperCacheRetention gained RuleType (VersionedCache, DiskThreshold, Clutter) so a caller can run one kind of rule; the help no longer names Measure-KeeperDirectory or Measure-KeeperDiskUsage, which do not exist. Full suite 137 of 137.

## [2026.12.21.037] - Gemini plugin copies are verified current by content, because Antigravity writes no version
Gemini plugin copies are verified current by content, because Antigravity writes no version

Antigravity writes an installed plugin's plugin.json with only the plugin name, so no Gemini copy can ever show a version. Test-KeeperPluginContentCurrent now compares the marketplace source's skills, agents, commands, hooks, .mcp.json and hooks.json files by SHA-256 with the installed copy, skipping .git, .remember, cache and node_modules folders and allowing files the installer adds. Get-KeeperGeminiPluginInventory uses it when the copy has no version and the source has one: identical content reports the source version as installed (reason ContentMatchesSource), differing content is ContentDiffersFromSource, a source with nothing to compare is NoComparableContent, and the health report shows the last two as Stale copy. Get-KeeperRegisteredPluginVersion returns the resolved SourceRoot. ARCHITECTURE.md describes the loader-based Gemini reader in place of the retired directory-scan description. Tests: Gemini inventory 12 of 12 (content-verified and content-stale fixtures added), full suite 136 of 136.

## [2026.12.21.036] - Native command runner logs its kill and release steps, names what it did at the deadline, and plugin status times shared-store providers
Native command runner logs its kill and release steps, names what it did at the deadline, and plugin status times shared-store providers

Invoke-KeeperNativeCommand now starts the program, waits for it, ends it and releases its handle as four separate steps. Each step logs its attempt at Verbose and its outcome (a kill is Info), and a failure to end or release logs a Warning with the exception type and line. A failure while waiting or reading is a distinct reason, NativeCommandWaitFailed, and ends a program that is still running instead of leaving it behind. The timeout Warning now says whether the program was ended or left alone because it had already exited while a child kept its output open. Get-KeeperPluginStatus logs the elapsed time at Info for a provider that shares an installation store. Get-KeeperHealthReport takes the stage bar to 100 percent before it closes. ARCHITECTURE.md states the PowerShell 7 versus 5.1 kill behavior and the held-output case. Tests: native runner 12 of 12, progress 10 of 10, full suite 134 of 134.

## [2026.12.21.035] - Pester coverage for the progress bars, per-provider timing and held-open output
Pester coverage for the progress bars, per-provider timing and held-open output

Get-Groundskeeper.Progress.Tests.ps1 mocks Write-Progress and Write-Log and asserts the plugin status bar (position, percent, estimate from the second provider, completion), the per-provider Info and Warning lines with elapsed milliseconds, the disk-check and clutter bars reaching n of n and closing, and the three-stage assessment bar on id 1. Invoke-KeeperNativeCommand tests add a program that exits while a child holds its output open (ends at the limit, not at the child's end) and the elapsed time in the start-failure warning. Two runner comments were shortened. Full Pester suite 130 of 130.

## [2026.12.21.034] - Bounded native waits and progress rework: per-provider plugin timing, disk and stage progress, runner hardening
Bounded native waits and progress rework: per-provider plugin timing, disk and stage progress, runner hardening

The native command runner now shares one deadline across the exit wait and the output reads, ends the whole process tree on timeout where PowerShell 7 allows it, and reports elapsed time on a start failure. Get-KeeperPluginStatus logs one Info line per provider with its elapsed milliseconds (Warning with the reason on failure). Invoke-KeeperCacheRetention shows a disk-check progress bar and its clutter bar now reaches n of n. Get-KeeperHealthReport shows a three-stage assessment bar. ARCHITECTURE no longer claims update commands are time-limited. Full Pester suite 119 of 119 after these edits.

## [2026.12.21.033] - Document the bounded provider commands and the progress bars
Document the bounded provider commands and the progress bars

ARCHITECTURE.md describes Invoke-KeeperNativeCommand (60 second limit, Warning on a timeout) and the progress bars in Get-KeeperPluginStatus and for the Clutter rules; INDEX.md lists the new helper and its tests.

## [2026.12.21.032] - Bound provider command waits and show progress during plugin status and clutter scans
Bound provider command waits and show progress during plugin status and clutter scans

Provider command-line calls (codex marketplace list, codex plugin list for status and for cache folders, grok plugin list, agy plugin list) now run through the new private Invoke-KeeperNativeCommand. It starts the program with output captured, waits up to 60 seconds, ends a program that does not finish and returns Success, ExitCode, StandardOutput, StandardError, TimedOut, ElapsedMilliseconds and Reason. A timeout, a non-zero exit or a start failure logs one Warning that names the program and its elapsed time, so a hung provider CLI is a bounded wait with a visible reason instead of a silent stall. Get-KeeperPluginStatus shows a Write-Progress bar per provider with an ETA and ends with -Completed, and its completion line carries elapsed_ms. Invoke-KeeperCacheRetention shows a progress bar with an ETA across the Clutter rules. Pester: 119 of 119 pass, including 7 new tests for the runner (output, stderr split, exit code, argument and environment handling, a hanging program ended at its limit, a program that cannot start).

## [2026.12.20.031] - Retired plugin list confirmed against the marketplace ruling
Corrects [2026.12.20.030].

Retired plugin list confirmed against the marketplace ruling

Slot 2026.12.20.030 said the retired list was pending confirmation. It is now confirmed. The operator ruling relayed by Marauder (inbox 180861) says the marketplace ships cortex-toolbox, myelindrite, liber-aerie and caledon only, so cortex-valhalla, warden, cortex-codex and career-vulture are retired. The operator review (inbox 181094 item 8) also names the stray 5.5 GiB 'MyelinDrite local' folder, which is why the RetiredPlugins list carries the capital-M name 'MyelinDrite'. The shipped lowercase myelindrite plugin is not retired: the match is case-exact, and a Codex plugin that 'codex plugin list' reports installed keeps its version, so career-vulture 2026.11.29.841 stays Current and kept while Codex reports it installed. No change to Config/CacheRetentionRules.psd1 was needed. Nothing is removed without -Remove.

## [2026.12.20.030] - Docs describe the case-exact retired match and the Codex installed inventory
Docs describe the case-exact retired match and the Codex installed inventory
The architecture and index docs and the Invoke-KeeperCacheRetention help state that retired plugin names match exactly, that an installed version is always kept (Claude from installed_plugins.json, Codex from codex plugin list), and that an unreadable inventory keeps every version. The retired list in the Codex rule (cortex-valhalla, warden, cortex-codex, career-vulture, MyelinDrite) comes from the operator review and is pending confirmation against the marketplace ruling; career-vulture stays kept while Codex reports it installed. Module version 2026.12.20.030.

## [2026.12.20.029] - Retired plugin matching is case-exact and Codex installed versions are protected
Retired plugin matching is case-exact and Codex installed versions are protected
A plugin the rule lists in RetiredPlugins now matches the folder name exactly, so the retired MyelinDrite plugin no longer marks the live lowercase myelindrite install as retired. Codex has no installed_plugins.json, so Get-KeeperCodexInstalledCachePath reads codex plugin list and the cache folder of every installed plugin is kept (Installed), including an installed plugin that is also listed as retired such as career-vulture; when the inventory cannot be read every Codex version is kept and the failure is counted. The Invoke-KeeperCacheRetention help now says every non-link version is sized on the pool. Pester covers the side-by-side MyelinDrite and myelindrite folders, an installed retired plugin, and the Codex inventory success, failure and empty cases.

## [2026.12.20.028] - Cache record and retention documentation matches the code
Cache record and retention documentation matches the code
The architecture and index docs now describe Register-KeeperPoolWorker, the WorkerStatus Complete requirement in the process scan, pooled version sizing, why plugin status reads stay serial, orphan-only and retired-plugin handling, the "may be in use" holder wording, plain-word reasons and the content-sized table view. The Get-KeeperCacheVersionPlan and Get-KeeperRetentionRule help now state that a retired plugin gets no seat-start inference and that RetiredPlugins is a rule entry.

## [2026.12.20.027] - Health report reasons are plain words, the table sizes to its content and one-off warnings print once
Health report reasons are plain words, the table sizes to its content and one-off warnings print once
- Get-KeeperReasonText turns every internal reason code (RegisteredSourceManifest, UnversionedCopy, NoRootPluginJson, ShipsWithAntigravity and the rest) into a sentence; Get-KeeperHealthReport applies it to plugin, unloaded copy, storage and clutter reasons, and the status "Stale (unversioned copy)" is now "Stale copy".
- The health table view uses AutoSize with no fixed widths, so the Item and Status columns fit their content, and the Size column shows only sizes. Counts moved into the reason text, for example "4334 stale entries under this folder".
- The retention warning says which problem it found: "finished with 1 failure(s)" or "finished with 1 disk threshold breach(es)", or both.
- A staged copy that lags its source is warned about once per run, not once per provider, using a marker in the shared catalog cache.
- The CodexPluginCache rule lists RetiredPlugins (cortex-valhalla, warden, cortex-codex, career-vulture, MyelinDrite). A retired plugin is protected only by an observed process hold or an unreadable state, never by a seat start-time inference, so its versions show as removal candidates. Nothing is removed without -Remove.

## [2026.12.20.026] - Cache version reasons say only what was observed; orphan marker folders and retired plugins are labeled
Cache version reasons say only what was observed; orphan marker folders and retired plugins are labeled
- A seat inferred from its start time is now reported as "may be in use: seat X started while this version was the newest or the one before it, so it could have loaded it"; the old text claimed a load that was never observed.
- A holder with no seat id in its environment (for example a headless codex run whose identity is scrubbed by design) is named "codex pid N (no seat id in its environment)".
- A version folder that holds only Claude's .orphaned_at marker is flagged OrphanOnly: it takes no Newest slot, is never inferred as loaded, and is reported as an orphaned marker folder that is not a real install.
- A VersionedCache rule can list RetiredPlugins. Their versions get no Newest or order protection, so they show as removal candidates once no process holds them, and a held one says it is kept only for its protector. Nothing is removed without -Remove.
- Get-KeeperRetentionRule carries RetiredPlugins on every rule shape and rejects a name that is not a single folder name. Tests/Get-KeeperCacheVersionStatus.Tests.ps1 grows to 12 tests that build an orphan folder and a retired plugin.

## [2026.12.20.025] - Per-version cache sizing runs on the shared pool and the process scan checks chunk completion
Per-version cache sizing runs on the shared pool and the process scan checks chunk completion
- Invoke-KeeperCacheRetention sizes every version folder through Invoke-RunspacePool (worker Measure-KeeperCacheWorker, activity Measuring cache versions), reads the sizes back by path, and keeps a folder as Unmeasured when the pool returned no size for it.
- Register-KeeperPoolWorker replaces Register-KeeperProcessWorker and registers the process scan worker and the sizing worker together; a registration record with Status Refused or Failed counts as a failure. Measure-KeeperCacheCandidate no longer calls Write-Log, because it now also runs inside the pool.
- Get-KeeperActiveProcessPath treats the scan as incomplete (ProcessScanIncomplete, every folder in use) unless every InvokeRunspacePool_WorkerStatus value is Complete, no worker error was recorded and one reference came back per process folder.
- Tests/Get-KeeperActiveProcessPath.Tests.ps1 covers the complete scan and the four incomplete cases; the Groundskeeper suite passes 100 of 100.

## [2026.12.20.024] - The process scan runs on the shared runspace pool and each health section prints as one titled table
The process scan runs on the shared runspace pool and each health section prints as one titled table

Get-KeeperActiveProcessPath hands the /proc folders to Invoke-RunspacePool with the module's own SyncHash; Read-KeeperProcessWorker returns one record per process and the main thread builds the holders and seats, logs a Warning for a seat whose start time cannot be read, and treats worker failures or a short result count as ProcessScanIncomplete so every version is kept. The scan logs Info intent before it starts and Success at the end with processes scanned, held paths, seats matched, unreadable reads skipped and duration_ms. On this machine the scan of about 1400 processes takes 2.5 to 4.9 s instead of 8.5 s and the full Pester suite runs in about 77 s instead of 178 s.

The health view orders its columns Provider, Item, Version, Available, Status, Size, Reason so Status stays visible in an 80 column console, and Get-KeeperHealthReport emits the rows of each section together so each section prints one table instead of repeating a header. README, ARCHITECTURE and INDEX describe the cache records, the single view, the pool scan and the exported SyncHash; the manifest version is 2026.12.20.024.

## [2026.12.20.023] - One table view for every health section, and the process reader runs on the shared pool
One table view for every health section, and the process reader runs on the shared pool

Every health row now shares the type Groundskeeper.HealthReportRow listed first, with one view grouped by Section, so Plugin, Cache, Storage and Clutter each print as a titled table instead of lists after the first record type. Columns: Provider, Item, Version, Available, Size, Status, Reason; storage free space and minimum show in GiB, cache and clutter sizes in MiB or GiB, while the records keep raw bytes. The health tests assert the per-version cache records (one removal candidate, one protected, one summary row), the single table view and the new Get-KeeperCacheVersionStatus reasons.

Get-KeeperProcessReference and Get-KeeperProcessStartTime no longer log, so they can run inside pool runspaces; the start time failure reason now travels in SeatStartReason. Register-KeeperProcessWorker registers them, Get-WindowsErrorCode and Read-KeeperProcessWorker with the psrunspaces pool at module load. The module imports psrunspaces, owns one synchronized SyncHash exported as the variable SyncHash (manifest VariablesToExport), and the manifest lists it.

## [2026.12.20.022] - Cache health lists one record per cached version and names who holds it
Cache health lists one record per cached version and names who holds it

Get-KeeperProcessReference now returns the program name and the SYNAPSE_AGENT_ID value of each process (that one variable only), Get-KeeperActiveProcessPath returns Holders, Get-KeeperSeatVersionHold returns HeldBy, and Get-KeeperCacheVersionPlan puts "seat <agent id> pid <n>" on each version a process holds or a seat loaded at start. Invoke-KeeperCacheRetention measures every non-link version, not only removal candidates. Get-KeeperCacheVersionStatus turns a row into Current, Protected or Removal candidate with a reason that names its protector. Get-KeeperHealthReport emits one Cache health row per version plus one summary row per rule, one Clutter health row per rule, and a Storage reason that says what to do; New-KeeperHealthRow carries SizeBytes and every row is typed Groundskeeper.HealthReportRow first.

## [2026.12.20.021] - Gemini reader follows the Antigravity loader, and Available reports what a fresh install delivers
Gemini reader follows the Antigravity loader, and Available reports what a fresh install delivers

Groundskeeper.psm1 no longer sets a Write-Log default that turned console output off, and imports Witness globally so shared module functions resolve the same Write-Log. Get-KeeperAntigravityPluginList runs `agy plugin list --json` and Get-KeeperGeminiPluginInventory reports that list: manifest version against the registered marketplace source manifest, a copy with no version whose source has one as Stale (unversioned copy), built-in plugins such as swarm as Built in, and folders the loader does not list as Unloaded copy clutter rows. Get-KeeperManifestVersion is the one manifest reader. Get-KeeperRegisteredPluginVersion now notices a marketplace entry served from ./staged/<name>, compares it with plugins/<name>, and reports SourceVersion and StagedCopyStale; the health report shows Status Stale staged copy with the source version in Reason. Pester suite 87 of 87.

## [2026.12.20.020] - Review rework: retire the shared health view, ignore the root changelog link, document the rule provider
Review rework: retire the shared health view, ignore the root changelog link, document the rule provider

The generic health table view is removed: every row carries a section type that selects its own view first, so the shared view could never be chosen. The rule provider is documented in the README, the clutter reader resolves link chains with Get-Item alone so a loop or an unreadable link fails the rule closed, the root CHANGELOG.md link is ignored so it cannot be added back, and ModuleVersion is set to 2026.12.20.020 to match this slot.

## [2026.12.20.019] - Review rework: provider on every rule, 5.1-safe clutter reader, fail-closed Grok inventory, logged refresh failures
Review rework: provider on every rule, 5.1-safe clutter reader, fail-closed Grok inventory, logged refresh failures

Every retention rule now carries a Provider (its own entry, else the provider its name starts with, else Custom), and the health report and the flat cache records read it from the rule instead of each guessing from the rule name. A rule file that cannot be loaded now reports an assessment failure on the cache, clutter and storage sections instead of storage alone.

The clutter reader no longer uses EnumerationOptions or ResolveLinkTarget: entries are enumerated and measured with calls that exist on Windows PowerShell 5.1 and links are followed one hop at a time. A protecting link that cannot be read now fails the rule closed instead of being treated as absent; a link that does not exist protects nothing.

The Grok reader treats a machine with no grok program as an empty inventory, and fails closed when the listing is not a JSON list or an entry has no plugin name.

Plugin maintenance now logs a failed refresh-state read, a missing provider program and a thrown refresh at Warning, records them as failures, and restores the config directory variable without suppressing errors.

Tests assert record count and type names across a view, the provider on custom rules, the rule-load failure on all three sections, Grok list shape and absent program, and link chains.

## [2026.12.20.018] - Groundskeeper: document providers, clutter and the version-authority cause, and set the module version
Groundskeeper: document providers, clutter and the version-authority cause, and set the module version

- README describes the managed and inventory-only providers, the report-only clutter rules and how KeepTargetOf protects the binary a launcher points at. ARCHITECTURE explains why Claude and Codex can report different available versions from one marketplace (each reads a different plugin manifest).
- The rule file comments describe the Clutter fields and InventoryOnly in short notes.
- Groundskeeper.psd1 sets ModuleVersion to this slot and adds the gemini and grok tags.

## [2026.12.20.017] - Groundskeeper: per-section health views, clutter section, and start and completion logging for the public commands
Groundskeeper: per-section health views, clutter section, and start and completion logging for the public commands

- Health rows are built by the new private New-KeeperHealthRow with one shared fifteen-property set and a type per section (PluginHealthRow, CacheHealthRow, StorageHealthRow, ClutterHealthRow) above the shared HealthReportRow. Groundskeeper.Format.ps1xml gives each section its own table view: storage and cache sizes print in GiB, MiB or KiB while Value keeps the raw bytes, plugins show unrecorded for a provider that keeps no version, and cache rows name their rule.
- Cache health is reported per rule (Claude and Codex plugin caches separately) instead of one aggregate, so the Target column is no longer empty. Invoke-KeeperCacheRetention returns CacheRuleNames and ClutterChecks in its summary and reports Clutter rules without removing anything.
- Get-Groundskeeper gains a Clutter switch and reports Inventory only for Gemini and Grok rows. Get-Groundskeeper and Invoke-Groundskeeper log Info at start and Success, or Warning on failure, at completion with totals. Gemini and Grok are accepted by every provider parameter.
- The shipped rule file test checks the three rule types by count, and the README, ARCHITECTURE and rule-file comments describe the providers, the clutter report and the version-authority cause of a Claude and Codex mismatch.

## [2026.12.20.016] - Groundskeeper: clutter report and Gemini and Grok installed-plugin readers
Groundskeeper: clutter report and Gemini and Grok installed-plugin readers

- Added Get-KeeperClutterReport, which counts the entries a Clutter rule matches, the ones older than MinAgeDays by their newest file and the bytes they hold, protects the targets of links named in KeepTargetOf, and fails closed when a protecting link cannot be resolved. It reports only and never removes.
- Added Get-KeeperGeminiPluginInventory, which lists the plugin copies under the Gemini plugin root with the manifest version when recorded and labels a copy whose manifest name differs from its folder as a duplicate.
- Added Get-KeeperGrokPluginInventory, which maps the output of grok plugin list --json and fails with the native exit code or InstalledInventoryUnavailable instead of reading a broken listing as empty.
- Neither reader can report a latest version or an update.
- Get-KeeperProviderPluginStatus dispatches Gemini and Grok to these readers; Get-KeeperPluginStatus and Invoke-KeeperPluginMaintenance accept both providers, and Invoke-KeeperPluginMaintenance leaves inventory-only providers alone.

## [2026.12.20.015] - Groundskeeper: clutter rule type, inventory-only providers, and repo hygiene groundwork
Groundskeeper: clutter rule type, inventory-only providers, and repo hygiene groundwork

- Added the Clutter rule type to Get-KeeperRetentionRule (Path, Pattern, EntryKind, MinAgeDays, KeepTargetOf), validated so a bad kind, a missing pattern or a pattern holding a separator is rejected. Every rule object now carries the same property set.
- Get-KeeperLifecycleConfig exposes PluginRoot and InventoryOnly for each provider.
- Config/CacheRetentionRules.psd1 gains Gemini and Grok as inventory-only providers and report-only clutter rules for Raven security state, session-env, file-history, .claude.json temp files, the Gemini stale snapshot and old Grok binaries.
- .gitignore ignores /.reviews/; the root CHANGELOG.md link to docs/CHANGELOG.md is untracked so one public changelog remains.
- Added Pester files for the clutter report, the Gemini inventory and the Grok inventory, plus health-section, inventory-only and public-logging cases in Groundskeeper.Tests.ps1. The readers, views and command logging land in the following entries.

## [2026.12.16.014] - Require post-update verification in the selected provider scope
Require post-update verification in the selected provider scope

Carry the configured provider home into application and inventory read-back. Only a unique installation in the selected scope at the expected version counts as updated. Document standalone Witness setup and both public workflows.

## [2026.12.16.013] - Preview the same updates shown by assessment
Preview the same updates shown by assessment

Plugin preview uses the configured provider inventory, skips shared installation stores and does not take an apply lock. The read-only live demonstration exposes proposal and update totals. Keep only the canonical Witness import, explicitly export no aliases, and document provider ownership and version authority.

## [2026.12.16.012] - Show authoritative managed plugin health in the default assessment
Show authoritative managed plugin health in the default assessment

Join installed custom plugins to registered marketplace catalogs and use the matching Claude or Codex source manifest. Count each shared Claude installation store once. Keep managed plugin, cache, and identified storage rows as pipeline objects, and display them in a grouped four-column view. Routine diagnostics remain in Witness logs unless verbose or debug output is requested.

## [2026.12.16.011] - Provide a read-only installed assessment demonstration
Provide a read-only installed assessment demonstration

AssessInstalled runs the unmodified assessment against the actual environment without applying maintenance. Canonical Witness import no longer emits a warning about its command verbs.

## [2026.12.16.010] - Resolve plugin versions from registered marketplace sources
Resolve plugin versions from registered marketplace sources

Read the local catalog once per resolved path and apply the provider manifest precedence. The fixture exercises different Claude and Codex source versions and a missing catalog entry.

## [2026.12.16.009] - Use canonical Witness and demonstrate the public workflow
Use canonical Witness and demonstrate the public workflow

Load Witness through the project-relative dependency path for module and scheduled execution. Read the Groundskeeper version from its packaging manifest. The public test checks the loaded Witness version and source hash. A disposable workflow demonstrates assessment, cache preview and apply without accessing real cache roots.

## [2026.12.16.008] - Protect active and disabled provider environments
Protect active and disabled provider environments

Plugin application skips a provider with an active seat or process-held cache paths and refuses application when protection configuration or process inspection is unavailable. Explicit selection no longer bypasses the enabled-provider setting. Preview stays available, and WhatIf cannot refresh a marketplace.

## [2026.12.16.007] - Run public command tests separately from cache fixtures
Run public command tests separately from cache fixtures

The PublicCommands switch runs the public Pester fixture without starting long-lived cache-holder processes. The suite also checks that an active provider prevents plugin mutation.

## [2026.12.16.006] - Keep storage rule identity in assessment records
Keep storage rule identity in assessment records

Storage rows expose their rule, path, mount and minimum free byte count. PowerShell callers can filter multiple storage thresholds by rule name without unpacking a report object.

## [2026.12.16.005] - Forward confirmation controls in cache fixture tests
Forward confirmation controls in cache fixture tests

Pass explicit WhatIf and Confirm values through the fixture proxy. Dry runs skip candidates without an input prompt, and explicit noninteractive removal remains limited to disposable fixtures.

## [2026.12.16.004] - Add public command regression coverage
Add public command regression coverage

Verify storage rule identity and numeric free space through the PowerShell pipeline. Cover invalid provider binding and both safeguards that prevent provider-scoped maintenance from applying unscoped cache rules.

## [2026.12.16.003] - Constrain provider-scoped maintenance
Constrain provider-scoped maintenance

A named provider now selects plugin maintenance only. Combining a named provider with an explicit cache operation is rejected before maintenance. Select cache roots through a rules file instead.

## [2026.12.16.002] - Separate scheduled cache retention from plugin updates
Separate scheduled cache retention from plugin updates

The scheduled runner now previews cache rules by default and limits Remove to cache maintenance. Updating plugins requires a separate UpdatePlugins switch. Conflicting switches fail before maintenance, and the runner preserves the highest operation exit code.

## [2026.11.23.1] - 2026-11-23

- Initial standalone release, extracted from the Dowser module.
- Prunes stale plugin cache versions by rule, keeps anything a running process or agent seat depends on, and reports low free disk space.
- Preview by default. Deleting needs -Remove and honors -WhatIf and -Confirm.
