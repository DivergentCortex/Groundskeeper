# Runbook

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

## Windows proof plan

Every step below is read-only. Never run `Invoke-Groundskeeper -Apply` or a live page clean on the real machine.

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

2. Import under Windows PowerShell 5.1. Import registers the pool worker functions in `Groundskeeper.psm1`, and a refused or failed registration is logged at Error:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Import-Module .\Groundskeeper.psd1 -Force -ErrorAction Stop; Get-Command -Module Groundskeeper | Select-Object Name; 'import OK under ' + $PSVersionTable.PSVersion"
```

Check that the exported commands are `Get-Groundskeeper`, `Invoke-Groundskeeper` and `Show-Groundskeeper`, and that import prints no Error line.

3. Run a read-only scan under Windows PowerShell 5.1:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Import-Module .\Groundskeeper.psd1 -Force -ErrorAction Stop; Get-Groundskeeper"
```

Confirm the report prints without errors and that folder sizes match the checks in "Checking reported sizes against du". The same run exercises the `$IsWindows` and `$IsLinux` fallbacks that `Groundskeeper.psm1` defines for PowerShell 5.1, where those variables do not exist.

4. Confirm the on-disk reader on Windows: the log shows DiskNative compile succeeded with mode Windows, or it warns and falls back to file lengths. A fallback is a failed Windows size proof, not a pass.

5. Run the same read-only report under PowerShell 7 on the same folder and drive. Folder and drive sizes should match, apart from files that change during the scan.

Static checks already run on the scan path (PowerShell 7 parser and source review): no `??`, ternary `? :`, `EnumerationOptions`, `-Parallel`, `GetRelativePath`, `AsHashtable` or `System.Text.Json`; `$IsWindows`, `$IsLinux` and `$IsMacOS` are supplied by the manifest module fallback; `[System.IO.FileInfo]::LinkTarget` is used only on the Linux `/proc` path, while Windows 5.1 uses the `Get-Process` and `Get-CimInstance` path; the C# helper uses C# 5 syntax that the 5.1 `Add-Type` compiler accepts. Steps 1 and 2 must still pass on the Windows machine itself.
