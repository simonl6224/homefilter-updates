# Clicks through the setup window with the mouse, like a person, and takes pictures of what it shows.
# The pictures are written into the log as text (no storage needed). ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$Programs, [ValidateSet('fresh', 'update')][string]$From = 'fresh')
$ErrorActionPreference = 'Continue'
$api = 'http://127.0.0.1:47800'; $script:bad = 0
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
Add-Type @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
public static class Win {
    delegate bool Each(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(Each e, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, Each e, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, IntPtr e);
    public struct RECT { public int L, T, R, B; }
    public static string Text(IntPtr h) { var s = new StringBuilder(2000); GetWindowText(h, s, 2000); return s.ToString(); }
    public static IntPtr OfProgram(int pid) { IntPtr found = IntPtr.Zero; EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid && IsWindowVisible(h) && Text(h) != "") { found = h; return false; } return true; }, IntPtr.Zero); return found; }
    public static List<IntPtr> Children(IntPtr w) { var r = new List<IntPtr>(); EnumChildWindows(w, (h, l) => { if (IsWindowVisible(h) && Text(h) != "") r.Add(h); return true; }, IntPtr.Zero); return r; }
    public static bool Click(IntPtr w, string text) {
        foreach (var h in Children(w)) if (Text(h) == text) {
            RECT r; GetWindowRect(h, out r); SetForegroundWindow(w); System.Threading.Thread.Sleep(200);
            SetCursorPos((r.L + r.R) / 2, (r.T + r.B) / 2); System.Threading.Thread.Sleep(100);
            mouse_event(2, 0, 0, 0, IntPtr.Zero); mouse_event(4, 0, 0, 0, IntPtr.Zero); return true; }
        return false; }
}
'@
if (-not ('Win' -as [type])) { 'The test itself does not compile'; exit 1 }
function Check($name, $ok, $extra = '') { if (-not $ok) { $script:bad++ }; Write-Host "$(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $extra" }
function Picture($name) {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $img = New-Object Drawing.Bitmap $b.Width, $b.Height
    $g = [Drawing.Graphics]::FromImage($img); $g.CopyFromScreen(0, 0, 0, 0, $img.Size); $m = New-Object IO.MemoryStream
    $img.Save($m, [Drawing.Imaging.ImageFormat]::Jpeg); $t = [Convert]::ToBase64String($m.ToArray())
    for ($i = 0; $i -lt $t.Length; $i += 4000) { Write-Host "PICTURE $name $($t.Substring($i, [math]::Min(4000, $t.Length - $i)))" }
}
function Shown($p) { $w = [Win]::OfProgram($p.Id); if ($w -eq [IntPtr]::Zero) { return '' }; ([Win]::Children($w) | ForEach-Object { [Win]::Text($_) }) -join ' | ' }

if ($From -eq 'update') {
    $old = Start-Process "$Programs\before.exe" -ArgumentList '--install' -PassThru
    for ($i = 0; $i -lt 120; $i++) { try { if ((Invoke-RestMethod "$api/api/ping" -TimeoutSec 3).version -eq '2.4.2') { break } } catch { }; Start-Sleep 2 }
    Start-Sleep 5; $old | Stop-Process -Force -ErrorAction SilentlyContinue
}
$p = Start-Process "$Programs\HomeFilter-Setup.exe" -PassThru; Start-Sleep 5
$button = if ($From -eq 'update') { 'Update' } else { 'Install HomeFilter' }
Write-Host (Shown $p); Picture "$From-1-start"
Check "the button '$button' is there and can be clicked" ([Win]::Click([Win]::OfProgram($p.Id), $button))
Start-Sleep 4; Write-Host (Shown $p); Picture "$From-2-busy"
$end = ''; $sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt 240) { $end = Shown $p; if ($end -match 'is installed|is up to date|went wrong|kept the earlier') { break }; Start-Sleep 1 }
Start-Sleep 1; Picture "$From-3-done"
Check 'it finishes and says everything works' ($end -match 'Everything was checked and works') "after $([math]::Round($sw.Elapsed.TotalSeconds)) s: $end"
$next = if ($From -eq 'update') { 'Open HomeFilter' } else { 'Set up HomeFilter' }
if ($From -eq 'fresh') { Check "the button '$next' works" ([Win]::Click([Win]::OfProgram($p.Id), $next)); Start-Sleep 15; Picture "$From-4-app" }
Check 'the new version runs' ((Invoke-RestMethod "$api/api/ping" -TimeoutSec 5).version -ne '2.4.2')
if ($script:bad) { exit 1 }
