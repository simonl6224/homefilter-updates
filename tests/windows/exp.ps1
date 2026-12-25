$ErrorActionPreference = 'Continue'
Add-Type @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class N {
 [StructLayout(LayoutKind.Sequential)] public struct US { public ushort L, M; public IntPtr B; }
 [StructLayout(LayoutKind.Sequential)] public struct OA { public int Len; public IntPtr Root; public IntPtr Name; public uint Attr; public IntPtr SD, Q; }
 [DllImport("ntdll.dll")] static extern int NtOpenDirectoryObject(out IntPtr h, uint a, ref OA oa);
 [DllImport("ntdll.dll")] static extern int NtQueryDirectoryObject(IntPtr h, IntPtr buf, int len, bool single, bool restart, ref uint ctx, out uint ret);
 [DllImport("userenv.dll", SetLastError=true)] public static extern bool RefreshPolicyEx(bool machine, uint o);
 [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern IntPtr OpenEvent(uint a, bool i, string n);
 [DllImport("kernel32.dll", SetLastError=true)] static extern bool SetEvent(IntPtr h);
 public static string Signal(string n) { var h = OpenEvent(2, false, n); if (h == IntPtr.Zero) return n + ": cannot open, " + Marshal.GetLastWin32Error(); return n + ": " + SetEvent(h); }
 public static List<string> List(string dir) {
  var r = new List<string>(); var us = new US { L=(ushort)(dir.Length*2), M=(ushort)(dir.Length*2+2), B=Marshal.StringToHGlobalUni(dir) };
  var p = Marshal.AllocHGlobal(Marshal.SizeOf(us)); Marshal.StructureToPtr(us,p,false);
  var oa = new OA { Len=Marshal.SizeOf(typeof(OA)), Name=p, Attr=0x40 }; IntPtr h; int st = NtOpenDirectoryObject(out h, 1, ref oa); if (st!=0) { r.Add("status "+st.ToString("x")); return r; }
  var buf = Marshal.AllocHGlobal(65536); uint ctx=0, ret; bool first=true;
  while (true) { st = NtQueryDirectoryObject(h, buf, 65536, true, first, ref ctx, out ret); if (st != 0 && st != 0x105) break; first=false; var a=(US)Marshal.PtrToStructure(buf, typeof(US)); var b=(US)Marshal.PtrToStructure(IntPtr.Add(buf,Marshal.SizeOf(typeof(US))), typeof(US)); r.Add(Marshal.PtrToStringUni(b.B,b.L/2)+" | "+Marshal.PtrToStringUni(a.B,a.L/2)); }
  return r; }
}
'@
function Ask($page, $js) {
    $ws = New-Object Net.WebSockets.ClientWebSocket; $none = [Threading.CancellationToken]::None
    $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, $none).Wait()
    $b = [Text.Encoding]::UTF8.GetBytes((@{ id = 1; method = 'Runtime.evaluate'; params = @{ expression = $js; returnByValue = $true } } | ConvertTo-Json -Depth 5 -Compress))
    $ws.SendAsync((New-Object ArraySegment[byte] (, $b)), 'Text', $true, $none).Wait(); $buf = New-Object byte[] 262144; $t = ''
    do { $r = $ws.ReceiveAsync((New-Object ArraySegment[byte] (, $buf)), $none).Result; $t += [Text.Encoding]::UTF8.GetString($buf, 0, $r.Count) } while (-not $r.EndOfMessage)
    $ws.Dispose(); ($t | ConvertFrom-Json).result.result.value
}
function Knows {
    $p = Invoke-RestMethod 'http://127.0.0.1:9333/json/new?chrome://policy' -Method Put; Start-Sleep 2
    Ask $p '(() => { const o = [], f = (r) => r.querySelectorAll("*").forEach((e) => { if (e.shadowRoot) f(e.shadowRoot); if (e.classList && e.classList.contains("policy") && e.classList.contains("row") && /UrlBlocklist/.test(e.textContent)) o.push(e.textContent.replace(/\s+/g, " ").trim()); }); f(document); return o.join(" ; "); })()'
}
$key = 'HKLM:\SOFTWARE\Policies\Google\Chrome\IncognitoModeUrlBlocklist'; New-Item $key -Force | Out-Null
$script:v = 0
function Change { $script:v++; Set-ItemProperty $key -Name 1 -Value "try$script:v.example"; Start-Sleep 1; "--- the rule is now try$script:v.example" }
function Look($what) { foreach ($i in 1..3) { $k = Knows; if ($k -like "*try$script:v.example*") { break }; Start-Sleep 1 }; "$(if ($k -like "*try$script:v.example*") { 'FOLLOWS ' } else { 'not yet ' }) after ${what}: $k" }
Change
Start-Process "$env:ProgramFiles\Google\Chrome\Application\chrome.exe" -ArgumentList '--user-data-dir=C:\p --remote-debugging-port=9333 --no-first-run --no-default-browser-check about:blank'; Start-Sleep 8
Look 'the start'
'--- names'; $s = (Get-Process -Id $PID).SessionId
foreach ($d in '\BaseNamedObjects', "\Sessions\$s\BaseNamedObjects") { [N]::List($d) | Where-Object { $_ -match 'olicy|userenv|GP' } | ForEach-Object { "$d  $_" } }
Start-Sleep 5
Change; [N]::RefreshPolicyEx($true, 1); Start-Sleep 3; Look 'refresh of the computer'
Change; [N]::Signal('Global\userenv: Machine Group Policy has been applied'); Look 'the signal for the computer'
Change; [N]::Signal('Global\userenv: Machine Group Policy has been applied'); Look 'the signal for the computer, again'
Change; [N]::Signal('userenv: User Group Policy has been applied'); [N]::Signal('Global\userenv: User Group Policy has been applied'); Look 'the signal for the user'
