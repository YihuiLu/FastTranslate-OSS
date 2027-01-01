# Observe clipboard metadata only in the signed-in desktop session.
# 仅在已登录的交互桌面会话中观测剪贴板元数据。
# Use fresh signal paths. Wait for ReadyPath, timestamp test steps with [DateTime]::UtcNow.ToString('o'), then create StopPath.
# 使用全新的信号路径。等待 ReadyPath 出现，用 [DateTime]::UtcNow.ToString('o') 记录各测试步骤，最后创建 StopPath。
[CmdletBinding()]
param(
    [ValidateRange(1, 300)][int]$Seconds = 60,
    [ValidateRange(5, 1000)][int]$IntervalMs = 10,
    [string]$ReadyPath,
    [string]$StopPath
)

$ErrorActionPreference = 'Stop'
if ([System.Diagnostics.Process]::GetCurrentProcess().SessionId -eq 0) {
    throw 'An interactive desktop session is required.'
}
if ($ReadyPath) { $ReadyPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReadyPath) }
if ($StopPath) { $StopPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($StopPath) }
if ($StopPath -and ($StopPath -eq $ReadyPath -or [IO.File]::Exists($StopPath))) {
    throw 'Expected a separate, unused stop signal path.'
}

if (-not ('FastTranslate.Checks.ClipboardMetadata' -as [type])) {
    Add-Type -Namespace FastTranslate.Checks -Name ClipboardMetadata -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();
[System.Runtime.InteropServices.DllImport("user32.dll")] private static extern IntPtr GetClipboardOwner();
[System.Runtime.InteropServices.DllImport("user32.dll")] private static extern IntPtr GetOpenClipboardWindow();
[System.Runtime.InteropServices.DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
[System.Runtime.InteropServices.DllImport("user32.dll")] private static extern int CountClipboardFormats();
[System.Runtime.InteropServices.DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[System.Runtime.InteropServices.DllImport("kernel32.dll")] private static extern ulong GetTickCount64();

private static uint WindowProcess(IntPtr h)
{
    uint pid;
    return h != IntPtr.Zero && GetWindowThreadProcessId(h, out pid) != 0 ? pid : 0u;
}

private static string Label(uint pid)
{
    if (pid == 0) return "none:0";
    string name = "unknown";
    try
    {
        using (var p = System.Diagnostics.Process.GetProcessById((int)pid))
            name = System.Text.RegularExpressions.Regex.Replace(p.ProcessName, @"[^A-Za-z0-9._-]", "_");
    }
    catch (ArgumentException) { }
    catch (InvalidOperationException) { }
    catch (System.ComponentModel.Win32Exception) { }
    return name + ":" + pid;
}

// A changing sequence during sampling makes attribution unreliable. An owner is not necessarily the writer.
// 采样期间序号变化时不能可靠归因。剪贴板所属进程也未必是写入者。
public static string Sample(string kind, uint current, uint previous)
{
    DateTime time = DateTime.UtcNow;
    ulong tick = GetTickCount64();
    uint fg = WindowProcess(GetForegroundWindow());
    uint owner = WindowProcess(GetClipboardOwner());
    uint opener = WindowProcess(GetOpenClipboardWindow());
    int formats = CountClipboardFormats();
    bool stable = current != 0 && GetClipboardSequenceNumber() == current;
    return String.Format(System.Globalization.CultureInfo.InvariantCulture,
        "time={0:o} tick={1} event={2} seq={3} delta={4} foreground={5} owner={6} opener={7} formats={8} stable={9}",
        time, tick, kind, current, unchecked(current - previous), Label(fg), Label(owner), Label(opener), formats, stable);
}
"@
}

$previous = [FastTranslate.Checks.ClipboardMetadata]::GetClipboardSequenceNumber()
[FastTranslate.Checks.ClipboardMetadata]::Sample('start', $previous, $previous)
if ($ReadyPath) {
    [IO.File]::Open($ReadyPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None).Dispose()
}

$clock = [System.Diagnostics.Stopwatch]::StartNew()
do {
    [System.Threading.Thread]::Sleep($IntervalMs)
    $current = [FastTranslate.Checks.ClipboardMetadata]::GetClipboardSequenceNumber()
    if ($current -ne $previous) {
        [FastTranslate.Checks.ClipboardMetadata]::Sample('change', $current, $previous)
        $previous = $current
    }
} while ($clock.Elapsed.TotalSeconds -lt $Seconds -and !($StopPath -and [IO.File]::Exists($StopPath)))

$current = [FastTranslate.Checks.ClipboardMetadata]::GetClipboardSequenceNumber()
[FastTranslate.Checks.ClipboardMetadata]::Sample('end', $current, $previous)
