# Runbook

## Storage reports

### What gets listed

`Get-Groundskeeper` starts from the storage catalog, `Config/StorageCatalog.psd1`, which names the known places. It then scans every local fixed drive in one pass and adds what the catalog does not name:

| Listed as | When |
| --- | --- |
| Large folder | At least 5 percent of the used space and at least 2 GiB |
| Huge file | One file of at least 5 GiB, up to the 15 largest |
| Old data | A folder of at least 5 GiB with nothing in it changed for 180 days |
| Backup or snapshot | A folder of at least 512 MiB, unchanged for 30 days, whose name matches one of backup, bak, preflight, snapshot, archive, dump or old as a word |
| Copy | A folder of at least 1 GiB whose name holds the word copy or ends in a number in parentheses, such as `(1)` |
| Log folder | A folder of at least 128 MiB named `log`, `logs` or `logging` |
| Many small files | At least 100,000 files of its own averaging under 64 KiB |
| Old large files | Files of at least 256 MiB not touched for 180 days, one row per file type, such as `Old .gguf files` |
| Fastest growers | From the second scan on, places that gained at least 1 MiB since the last one, fastest per day first, up to 10 |

The limits are the `Review` settings in the catalog file. Each byte is counted in one place only: a found folder shows the part of itself that is not already inside a listed place. The "Accounted for" line says how much of the used space the scan accounted for. If a lot is missing, see [Drive full, no folder looks big](#drive-full-no-folder-looks-big).

### Look inside one place

```powershell
Get-Groundskeeper -Investigate ~/Downloads
Get-Groundskeeper -Investigate Downloads
```

Takes a path or a name from the list and shows an overview, the largest folders, the files directly inside it, its largest files and its biggest file kinds.

### Map a folder

```powershell
Get-Groundskeeper -Tree -MaxDepth 2
Get-Groundskeeper -Html -OutFile ~/keeper.html
```

`-Path` picks the folder and defaults to your home folder. `-MaxDepth` sets how deep the tree goes, and `-Top` how many entries each level lists before the rest fold into one line. The scan stays on one filesystem and does not follow links. It reports everything it left out.

### Settings

| Setting | Where | Effect |
| --- | --- | --- |
| `ReportFolder` | `Config/Settings.psd1` | Where `-Html` saves without `-OutFile`. The default is `reports` in the module folder |
| `ConsoleLog` | `Config/Settings.psd1` | `On` prints routine log lines on screen as well as in the log file |
| `KEEPER_LOG_PATH` | Environment variable | Log file to use, for example when the module folder is read-only |

`-SettingsPath`, `-CatalogPath` and `-HistoryPath` use a different file for one run.

### Clean without questions

```powershell
Invoke-Groundskeeper -Apply -ItemId 'NpmCache', 'PipCache' -Force
Invoke-Groundskeeper -Apply -Force
```

`-ItemId` limits cleanup to the places you name. `-Force` skips ordinary Safe prompts and does nothing without `-Apply`. Named paths and Investigate IDs require a separate YES, even with `-Confirm:$false`.

### Delete something from Investigate

```powershell
Invoke-Groundskeeper -Path ~/vm/old-server.vmdk, ~/Videos/raw
Invoke-Groundskeeper -Path ~/vm/old-server.vmdk, ~/Videos/raw -Apply
```

The first line shows the sizes and whether a program has them open. The second asks about each one and deletes it for good. Type YES for each path. `-Force` permits a named path that is in use and still requires YES. Close the program first when you can.

Groundskeeper refuses a whole drive, the home folder or a folder that holds it, a link at the named location, and a mount point, even with `-Force`. A path through a linked parent folder is checked at its real location, a link inside a removed folder is removed without being followed, and on Linux a folder with another filesystem mounted inside it is refused. Skipped, refused and failed places are named with the reason; each confirmation decision and removal goes to the log, and the closing line names the log file.

### Back up, archive or move a path to Trash

Run these previews in PowerShell. Check the printed source, destination and action, then add `-Apply` to the command you want. Plain `-Path` with `-Apply` permanently deletes the named item.

```powershell
Invoke-Groundskeeper -Path ./reports -BackupTo /mnt/backup/reports -KeepSource
Invoke-Groundskeeper -Path ./reports -VerifyBackup /mnt/backup/reports -KeepSource
Invoke-Groundskeeper -Path ./reports -GoogleDrive 'work:Backups'
Invoke-Groundskeeper -Path ./reports -Archive
Invoke-Groundskeeper -Path ./reports -Archive -RemoveSource
Invoke-Groundskeeper -Path ./reports -Trash
```

**Local copies.** Local backups and project archives require PowerShell 7.3 or later. A reduced process scan or unreadable process evidence relevant to the source prevents irreversible removal. Linux reports unrelated reads separately. Windows open-handle verification remains unproven. Mount the target and check the volume first. Supply one source and its exact destination under an existing parent. For several inputs use `-Path ./reports, ./notes.txt -BackupTo /mnt/backup -KeepSource`. Choose an existing directory and distinct source names. Groundskeeper checks combined file bytes against available space before copying. Inspect RequiredBytes and AvailableBytes for totals and Links for preserved symbolic link targets. Relative targets retain their original text and may resolve differently after relocation. PartialPath identifies this run’s staging location on failure. `-BackupTo` creates a new copy. `-VerifyBackup` checks an existing copy without writing to it. Both compare tree entries and SHA-256 file hashes. **Omitting `-KeepSource` replaces the original with a symbolic link to the verified destination** after a final source check. Keep that destination mounted. File content checks do not certify ownership, ACLs, hard-link relationships or extended attributes.

**Google Drive.** Configure a Google Drive remote with `rclone config` first. The example sends reports to `work:Backups/reports`. Groundskeeper runs rclone in the foreground with `--progress --stats=1s --checksum --immutable`. It refuses links and conflicting changes, checks remote directories, sizes and MD5 hashes, then **removes the original on `-Apply` unless you specify `-KeepSource`**. Preview changes nothing. The entire batch must verify before removal starts. Groundskeeper checks each source again for changes and use. Empty trees are retained. Removal is sequential. If cleanup fails, earlier removals are not rolled back. Check SourceRemoved and RecoveryPath on each PathAction. A failed transfer may leave files on Drive. Check each DriveUploadFile record and the final PathAction status.

**Project ZIP.** The command refuses a source containing `.archive` or `.git` entries. Groundskeeper looks upwards for an existing `.archive` directory or a Git root where it can create one. Each run adds a timestamped ZIP whose entries sit under a `HHmmss_fff/` prefix with paths relative to the source. It reads every entry back and compares SHA-256 hashes. Links within the tree become `symlink -> target` text markers and are not followed. Add `-RemoveSource` only when you want the verified ZIP to replace the original content. No link is left for this operation.

**Trash.** Groundskeeper uses Linux `gio trash` or the Windows Recycle Bin. If unavailable, the operation fails without falling back to permanent deletion. Restore through the desktop Trash or Recycle Bin.

Watch the foreground progress and check Status, Reason and LogPath. SizeBytes measures source data for transfers. Trash moves a whole path without scanning its contents. CleanupIncomplete means the verified destination exists and original cleanup needs inspection. If interrupted, check the log for a `.partial-<unique-id>` staging path or a `.verified-<unique-id>` original awaiting cleanup. Inspect both locations before retrying. Stop applications writing to the source or destination before starting.

### Live page options

`Show-Groundskeeper -Port` picks the port, `-NoBrowser` prints the address instead of opening it, and `-IdleMinutes` changes the 30-minute limit. Anyone who has the address while the page runs can use it, so do not share it.

## Drive testing

If you need to recover irreplaceable files from a failing disk, prioritize recovery before putting it under load. A read-only scan can still stress the hardware. Never write to suspect media that contains anything valuable.

### Choose a check

Run `Test-GroundskeeperDrive` in an interactive terminal. Match the drive model and size, choose its number or **A** for all drives, and then pick **H** or **S**. Press **Q** or Enter to cancel. These choices cannot start write tests. Use `-List` for inventory alone. The bare command also lists drives when input is redirected.

| Question | Check | What a good result establishes |
| --- | --- | --- |
| Is the drive reporting trouble? | **H**, `Get-GroundskeeperDriveHealth` or `Test-GroundskeeperDrive -All` | Available health indicators show no reported fault. |
| Why do copies fail? | **S** or `-SurfaceScan` | The system read the reported disk span without an error, and logged no resets or I/O errors for the disk. |
| Does one file keep changing? | `-Path` with a file | Repeated reads produced matching lengths and SHA-256 digests. Caches may serve those reads. |
| Can I write and read a sample? | `-WriteVerify` | One temporary file matched when read back. `CacheBypassed` says whether the data came from the drive or may have come from memory. |
| Does a new USB disk retain its advertised capacity? | `-CapacityTest` | The verified region retained distinct random blocks across a reconnect. Untested bytes remain unknown. |

### Administrator access

Start PowerShell normally. When a drive refuses your account, the command says which drive and asks before it continues. On Linux it then uses `sudo`, and only `smartctl` or `dd` runs as root. On Windows a UAC prompt starts a separate reader. The write tests never ask for administrator rights.

If you decline, sign-in fails or the session cannot show a prompt, the result says the drive was not checked. That is not a verdict on the drive. Scripts and redirected input cannot answer the prompt, so run these checks in a terminal.

If the whole module was once run under `sudo`, files in its `logs` folder may belong to root and normal runs cannot write to them. On Linux, `sudo chown -R "$USER" logs` from the module folder gives them back.

### Read the results

The table shows the main fields and a plain sentence in `Message`. Scripts should use `Status` and `Reason`, which are stable codes. Add `| Format-List *` to see every field.

```powershell
Test-GroundskeeperDrive -List
Get-GroundskeeperDriveHealth | Format-List *
Test-GroundskeeperDrive -Path ~/Downloads/archive.bin -Passes 3
Test-GroundskeeperDrive -All -SurfaceScan -WhatIf
```

Health reports are per device. On Windows, Storage may expose temperature, wear and operating hours. A Win32 inventory fallback leaves health unknown. On Linux, check `Source`, `Reason` and `SmartExitCode`. A missing `smartctl`, denied access or a USB adapter that hides SMART data can leave health unknown. Missing counters are not zero. Review `HealthStatus`, `Reason` and the SMART counters (`MediaErrors`, `PendingSectors`, `ReallocatedSectors`, `OfflineUncorrectable`, `CriticalWarning`). A reported media error or a past SMART warning gives `Warning`; `Unhealthy` indicates a current reported fault. No long SMART self-test is started.

For a single surface scan, supply a whole disk such as `/dev/sdb` or `\\.\PhysicalDrive2`. A Windows drive letter names a volume. Check the disk number with `Get-Disk` before using a raw path. The picker can resolve Storage IDs for you. The batch preview above opens no disks for a scan. Removing `-WhatIf` requests confirmation for the selection. Linux then reads all the disks at the same time, and Windows reads one after another. The Windows surface scan has not been proven and is expected to fail when it opens the disk.

A surface failure reports `BytesRead`, `FailedRangeStart` and `FailedRangeBytes` where available. These values identify the first incomplete read, up to 16 MiB long, not an exact bad sector or every fault. A controller can return repeated data and still pass a surface scan.

The system can hide a dropped connection by retrying the read. The scan therefore checks the system log for resets and I/O errors on that disk while it ran, and reports them in `SystemLogEventCount` and `SystemLogEvent`. When `SystemLogRead` is false the log could not be read, and a pass cannot rule out dropped connections.

A file test accepts 2 to 10 passes, default 2, and refuses empty files and links. Pause programs modifying the file before interpreting a mismatch.

### Write tests

**Both tests can cause data loss on faulty or counterfeit media.** A controller can redirect writes into previously used storage. Preview the exact path. Use a directory on a trusted drive for a bounded sample, or a disposable empty USB disk for capacity testing. These examples only preview.

```powershell
Test-GroundskeeperDrive -Path /mnt/archive -WriteVerify -SizeMB 64 -WhatIf
Test-GroundskeeperDrive -Path /media/usb -CapacityTest -WhatIf
Test-GroundskeeperDrive -Path 'E:\' -CapacityTest -WhatIf
```

For a sample, replace `-WhatIf` with `-Confirm` after reviewing the target. The default is 64 MiB, the range is 1 to 1024 MiB and the filesystem must have another 256 MiB free. Directory links and junctions are refused.

For capacity verification, run PowerShell from a different disk and keep it open.

1. Select the exact mount root of one writable USB filesystem. The disk must have no other partitions or files, including hidden and system folders. The one exception is the empty `lost+found` folder of a new ext4 drive. Your account usually cannot look inside it, so the test stops and shows the commands to check it and remove it when it is empty. Leave every other system folder alone. A populated, ambiguous, undersized or unsupported target is refused. Groundskeeper never formats the disk.
2. Check the device and planned byte count in the preview. Only for an empty disk you can afford to lose, replace `-WhatIf` with `-EmptyDeviceConfirmed -Confirm`. At least 90% of the stated capacity must be testable.
3. Wait for the eject prompt after all writes finish. Safely eject, wait for the reconnect prompt, then remount the same volume at the original path. The whole reconnect window is ten minutes.
4. Check `Status`, `Reason`, `VerifiedBytes` and `UnverifiedBytes`. `NotRun` is not a pass. `SuspectedFalseCapacity` can also mean media failure. `FirstMismatchOffset` is in the test data, not a physical disk address. A mismatch cannot establish the exact real capacity.

| Result | What to check |
| --- | --- |
| `UnsafeCapacityTarget` or `VolumeNotEmpty` | Verify the USB layout, mount root and available space. Leave existing data alone. |
| `LostFoundUnreadable` | Run the two commands in `Message`. Remove `lost+found` only when the first one prints nothing. |
| `ConnectionUnstable` | Every byte was read, but the system logged resets or I/O errors. Try another cable or port and scan again. If it repeats, do not trust the drive. |
| `ElevationDeclined`, `ElevationFailed` or `ElevationUnavailable` | The drive was not checked. Run the command again in a terminal and approve the prompt. |
| `ReconnectNotVerified` or `VolumeChanged` | Verification stopped. Confirm which device is mounted and inspect the log before retrying. |
| `TemporaryFileRemoved` is false | Check `TemporaryFilePath` or `TestFilePrefix`. Changed or incomplete files may be retained. Never bulk-delete matching names. |
| Missing commands after import | Check `Get-Command -Module DivergentCortex.Groundskeeper` against the five commands in the README. Look for `FunctionLoad` errors in the module log. |

Witness normally writes to `logs/keeper.module_YYYYMMDD.log` in the module. Set `KEEPER_LOG_PATH` to a writable log path before importing if necessary. Safety warnings and reconnect instructions appear even with routine console logging off.

## Drive full, no folder looks big

When a drive reports full but the folder scan accounts for only part of the used space, the rest is held by something a folder walk cannot see. The commands below confirm each holder. They are read-only unless a line says it changes the system.

### Linux

Check the filesystem and what the scan covers:

- `df -B1 <mount>` shows total, used and available bytes for one filesystem.
- `findmnt -t ext4,xfs,btrfs,zfs` lists real local filesystems; a mount not listed is skipped by default.

Find deleted files that a process still holds open (their blocks stay used until the process closes them):

- `sudo lsof +L1` lists unlinked files still open, with their size and process id.
- `sudo ls -l /proc/*/fd 2>/dev/null | grep deleted` is a fallback when lsof is missing.

Find filesystem snapshots, which hold blocks no folder owns:

- btrfs: `sudo btrfs filesystem usage /` and `sudo btrfs subvolume list /`.
- ZFS: `zfs list -o space` and `zfs list -t snapshot`.
- LVM thin: `sudo lvs -o lv_name,lv_attr,data_percent,lv_size`.

Find reserved blocks and filesystem metadata:

- `sudo tune2fs -l /dev/<device> | grep -E 'Block count|Reserved block count|Free blocks|Block size'`.
- `stat -f <mount>` shows blocks total, free and available; the gap between free and available is reserved space.

Find a sparse or virtual disk file that looks larger than the space it uses:

- Compare `du -h <file>` with `du -h --apparent-size <file>`; `stat <file>` shows the allocated blocks.
- For Docker, `docker system df` reads what the daemon reports for images, containers and volumes.

None of these change the system. To free a deleted-but-open file, restart or truncate the process that holds it.

### Windows

Run these from an elevated PowerShell or Command Prompt where marked.

Check drive space and allocation:

- `Get-PSDrive -PSProvider FileSystem` shows used and free bytes per drive.
- `fsutil volume diskfree C:` shows the same from the filesystem.

Find Volume Shadow Copies (System Restore, File History, Windows Backup), which are invisible to a folder walk:

- `vssadmin list shadows` (admin) lists each snapshot and its storage.
- `vssadmin list shadowstorage` (admin) shows how much space shadows use on each volume.

Find hibernation, page and swap files:

- `Get-Item -Force C:\hiberfil.sys, C:\pagefile.sys, C:\swapfile.sys | Select-Object Name, Length` (admin).
- `powercfg /hibernate off` (admin) removes hiberfil.sys; this changes the system.

Find NTFS metadata:

- `fsutil volume allocationreport C:` (admin) lists metadata usage for the volume.
- `fsutil fsinfo volumeinfo C:` shows the cluster size and volume flags.

Find sparse, compressed or cloud placeholder files whose logical size is not their local space:

- `fsutil sparse queryflag <file>` and `fsutil file layout <file>` show sparse and allocation state.
- A OneDrive placeholder reports the cloud size; read its local allocation with GetCompressedFileSizeW.

Find the component store, upgrade leftovers and the Recycle Bin:

- `Dism.exe /Online /Cleanup-Image /AnalyzeComponentStore` (admin, read-only) reports the real WinSxS size and reclaimable space.
- `Get-ChildItem C:\ -Force -Directory | Where-Object Name -in 'Windows.old','$Windows.~BT','$Windows.~WS'` lists upgrade folders.
- `Get-ChildItem 'C:\$Recycle.Bin' -Force -Recurse | Measure-Object Length -Sum` totals the Recycle Bin on that drive.

The reads above do not change the system. The two commands marked as changing state are named only so the reader does not confuse them with the reads.

## Checking reported sizes against du

Run on Linux, read-only. The tool reports space used on disk, so compare it with the allocated size du reports:

- `du -x -B1 <folder>` reports allocated bytes on one filesystem, counts hard links once and does not follow links. This is the command that matches the tool's on-disk size.
- `du -x -B1 --apparent-size <folder>` reports file lengths; the gap from the first command is sparse or compressed space, and the tool reports allocated space.
- `stat -f -c 'block=%S type=%T' <folder>` shows the filesystem block size and type.
- Run both against the same folder with no writes between runs. Small differences come from files that change during the scan, hard links crossing the top of the scanned folder, symlinks and folders the scan could not read.
- For a whole drive, `df -B1 <mount>` used bytes should equal the scan total plus the gap holders listed under "Drive full, no folder looks big".

On Windows, compare a folder's reported size with Explorer's "Size on disk" in Properties, and compare a file of 1 MiB or more with `fsutil file layout <file>`. Files under 1 MiB are counted as their length rounded up to 4096 bytes, which matches an NTFS 4 KiB cluster and differs on another cluster size.

## Running the tests

```powershell
./Tests/Invoke-GroundskeeperTests.ps1
./Tests/Invoke-GroundskeeperTests.ps1 -PublicCommands
```

Needs Pester 5. `-PublicCommands` runs only `Tests/Groundskeeper.Module.Tests.ps1`: module load, exports, rendered help and parameter descriptions, the storage-only command surface, the console log default, pool function registration, and public command preview and early-exit logging outcomes. Without the switch every file in `Tests/` runs. Cleanup tests stay inside Pester's `TestDrive`, and the drive tests use temporary files and simulated drives, so a passing run says nothing about a real drive. Platform cases marked `-Skip` do not run on another system; on Linux the no-mount-table fallback case is skipped because Linux supplies a mount table, and the physical-disk administrator read reports skipped when the machine exposes no physical disks. The in-use check has reduced coverage on Windows and macOS; Windows remains unproven as described under [Checking a Windows machine](#checking-a-windows-machine).

## Checking a Windows machine

Groundskeeper has not been run on a real Windows machine yet. These steps check it, and all of them only read. Do not clean anything until they pass.

1. Parse every module file with Windows PowerShell 5.1. From the project root in `powershell.exe`:

```powershell
$parseErrors = @()
Get-ChildItem -Path . -Recurse -File | Where-Object { $_.Extension -in '.ps1', '.psm1', '.psd1' -and $_.FullName -notmatch '[\\/]\.(git|archive)[\\/]' } | ForEach-Object {
    $file = $_.FullName
    $tokens = $null
    $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$errors)
    foreach ($item in $errors) { $parseErrors += "$($file):$($item.Extent.StartLineNumber): $($item.Message)" }
}
if ($parseErrors.Count) { $parseErrors; exit 1 }
"parse OK under $($PSVersionTable.PSVersion)"
```

2. Import under Windows PowerShell 5.1:

```powershell
Import-Module .\DivergentCortex.Groundskeeper.psd1 -Force -ErrorAction Stop
$PSVersionTable.PSVersion
```

Check for all five commands and no import errors. Run the following in the imported session.

```powershell
Get-Command -Module DivergentCortex.Groundskeeper
Get-Help Get-Groundskeeper -Full
Get-Help Invoke-Groundskeeper -Full
Get-Help Show-Groundskeeper -Full
Get-Help Get-GroundskeeperDriveHealth -Full
Get-Help Test-GroundskeeperDrive -Full
Test-GroundskeeperDrive -List
Test-GroundskeeperDrive -All -SurfaceScan -WhatIf
```

Verify that help explains each parameter and includes examples. Compare the inventory with Windows Storage. The preview must not start a surface read.

3. Run a read-only scan under Windows PowerShell 5.1:

```powershell
Get-Groundskeeper
```

Confirm the report prints without errors and that folder sizes match the checks in "Checking reported sizes against du".

4. Check the log for "DiskNative compile succeeded" with mode Windows. If it warns and falls back to file lengths instead, the sizes are file lengths rather than space on disk, and this step has failed.

5. Run the same read-only report under PowerShell 7 on the same folder and drive. Folder and drive sizes should match, apart from files that change during the scan.
