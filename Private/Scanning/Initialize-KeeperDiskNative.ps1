
function Initialize-KeeperDiskNative {
    <#
    .SYNOPSIS
        Loads the small native helper that reads the space a file really uses on disk.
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
        A file's length is not the space it uses: a sparse file or a compressed one uses less, and
        every small file uses a whole block. The helper reads the allocated blocks of a file on
        Linux through the statx system call (with its link count, inode and device so hard links can
        be counted once) and on Windows through GetCompressedFileSizeW for files of 1 MiB or more.
        Anything it cannot read falls back to the length rounded up to 4096 bytes. The class is
        compiled once for the process; the pool runspaces find it by name, so the scan calls this
        before it starts the pool. On a platform with no reader the helper stays unloaded and the
        scan reports file lengths instead.
    .EXAMPLE
        Initialize-KeeperDiskNative

        Returns Success, Mode (Linux, Windows or None) and a Reason on failure.
    .OUTPUTS
        PSCustomObject with Success, Mode and Reason.
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param()

    $source = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class KeeperDiskNative
{
    public static int Mode;

    [ThreadStatic] private static byte[] statBuffer;

    [DllImport("libc", EntryPoint = "statx", SetLastError = true)]
    private static extern int statx(int dirfd, byte[] pathname, int flags, uint mask, byte[] buffer);

    [DllImport("kernel32.dll", EntryPoint = "GetCompressedFileSizeW", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetCompressedFileSizeW(string fileName, out uint fileSizeHigh);

    private static long RoundUp(long length)
    {
        if (length <= 0) { return 0; }
        return ((length + 4095L) / 4096L) * 4096L;
    }

    public static long Allocated(string path, long length, long[] meta)
    {
        meta[0] = 1; meta[1] = 0; meta[2] = 0;
        if (Mode == 1)
        {
            try
            {
                byte[] buffer = statBuffer;
                if (buffer == null) { buffer = new byte[256]; statBuffer = buffer; }
                byte[] name = Encoding.UTF8.GetBytes(path + "\0");
                int result = statx(-100, name, 0x900, 0x7ff, buffer);
                if (result == 0)
                {
                    meta[0] = (long)BitConverter.ToUInt32(buffer, 16);
                    meta[1] = (long)BitConverter.ToUInt64(buffer, 32);
                    meta[2] = ((long)BitConverter.ToUInt32(buffer, 136) << 32) | (long)BitConverter.ToUInt32(buffer, 140);
                    return (long)(BitConverter.ToUInt64(buffer, 48) * 512UL);
                }
            }
            catch (Exception) { }
            return RoundUp(length);
        }
        if (Mode == 2 && length >= 1048576L)
        {
            try
            {
                uint high;
                uint low = GetCompressedFileSizeW(path, out high);
                if (low != 0xFFFFFFFF || Marshal.GetLastWin32Error() == 0)
                {
                    return (long)(((ulong)high << 32) | (ulong)low);
                }
            }
            catch (Exception) { }
        }
        return RoundUp(length);
    }
}
'@

    $mode = if ($IsLinux) {
        1 
    }
    elseif ($IsWindows) {
        2 
    }
    else {
        0 
    }
    $modeName = @('None', 'Linux', 'Windows')[$mode]
    if ($mode -eq 0) {
        Write-Log "DiskNative has no on-disk reader for this platform, so sizes are file lengths" -Severity Warning
        return [pscustomobject]@{ Success = $false; Mode = $modeName; Reason = 'PlatformNotSupported' }
    }
    if (-not ('KeeperDiskNative' -as [type])) {
        try {
            Write-Log "Attempting DiskNative compile for $modeName" -Severity Verbose
            Add-Type -TypeDefinition $source -Language CSharp -ErrorAction Stop
            Write-Log "DiskNative compile succeeded for $modeName" -Severity Verbose
        }
        catch {
            Write-Log "DiskNative compile failed, so sizes are file lengths: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
            return [pscustomobject]@{ Success = $false; Mode = $modeName; Reason = 'CompileFailed' }
        }
    }
    try {
        [KeeperDiskNative]::Mode = $mode
        $probe = [long[]]::new(3)
        $null = [KeeperDiskNative]::Allocated($script:KeeperRoot, 0, $probe)
        if ($mode -eq 1 -and $probe[1] -eq 0) {
            [KeeperDiskNative]::Mode = 0
            Write-Log 'DiskNative statx returned no inode for a folder that exists, so sizes are file lengths' -Severity Warning
            return [pscustomobject]@{ Success = $false; Mode = $modeName; Reason = 'StatxUnavailable' }
        }
    }
    catch {
        [KeeperDiskNative]::Mode = 0
        Write-Log "DiskNative probe failed, so sizes are file lengths: $($_.Exception.GetType().Name) at line $($_.InvocationInfo.ScriptLineNumber): $($_.Exception.Message)" -Severity Warning
        return [pscustomobject]@{ Success = $false; Mode = $modeName; Reason = 'ProbeFailed' }
    }
    return [pscustomobject]@{ Success = $true; Mode = $modeName; Reason = $null }
}
