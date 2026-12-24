# what a Windows program and Google's mail server say to each other, with an address that can't exist
$ErrorActionPreference = 'Continue'
$w = "$env:TEMP\m"; New-Item -ItemType Directory -Force $w | Out-Null; Set-Location $w
function Talk([string]$name, [int]$port, [string]$hello) {
    Write-Host "`n=== $name, port $port, EHLO $hello"
    try {
        $c = [Net.Sockets.TcpClient]::new('smtp.gmail.com', $port); $c.ReceiveTimeout = 15000; $s = $c.GetStream()
        function Tls { $t = [Net.Security.SslStream]::new($s); $t.AuthenticateAsClient('smtp.gmail.com'); $script:p = "$($t.SslProtocol)"; $t }
        if ($port -eq 465) { $s = Tls }
        $say = { param($line) $b = [Text.Encoding]::ASCII.GetBytes("$line`r`n"); $s.Write($b, 0, $b.Length); $s.Flush() }
        $hear = { $all = ''; do { $l = ''; while (($x = $s.ReadByte()) -ge 0 -and $x -ne 10) { if ($x -ne 13) { $l += [char]$x } }; if ($x -lt 0) { return "$all [closed]" }; $all += "$l / " } while ($l.Length -gt 3 -and $l[3] -eq '-'); $all }
        Write-Host "hello: $(& $hear)"
        & $say "EHLO $hello"; Write-Host "EHLO: $(& $hear)"
        if ($port -eq 587) { & $say 'STARTTLS'; Write-Host "STARTTLS: $(& $hear)"; $s = Tls; Write-Host $script:p; & $say "EHLO $hello"; Write-Host "EHLO: $(& $hear)" }
        & $say 'AUTH LOGIN'; Write-Host "AUTH: $(& $hear)"
        & $say ([Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('hf@gmail.com'))); Write-Host "name: $(& $hear)"
        & $say ([Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('abcdabcdabcdabcd'))); Write-Host "password: $(& $hear)"
        $c.Close()
    } catch { Write-Host "ERROR $($_.Exception.Message)" }
}
Write-Host "computer: $([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().HostName) $env:COMPUTERNAME"
Add-Type -OutputAssembly "$w\s.exe" -OutputType ConsoleApplication -ReferencedAssemblies System -TypeDefinition @'
using System; using System.Net; using System.Net.Mail;
class P { static void Main(string[] a) { if (a.Length > 0) ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
  try { using (var s = new SmtpClient("smtp.gmail.com", 587) { EnableSsl = true, Timeout = 20000, UseDefaultCredentials = false, Credentials = new NetworkCredential("hf@gmail.com", "abcdabcdabcdabcd") })
    s.Send(new MailMessage("hf@gmail.com", "hf@gmail.com", "test", "test")); Console.WriteLine("sent"); }
  catch (Exception e) { for (; e != null; e = e.InnerException) Console.WriteLine(e.GetType().Name + ": " + e.Message); } } }
'@
Set-Content "$w\s.exe.config" '<configuration><startup><supportedRuntime version="v4.0" sku=".NETFramework,Version=v4.8"/></startup><system.diagnostics><trace autoflush="true"/><sources><source name="System.Net" maxdatasize="600"><listeners><add name="f"/></listeners></source><source name="System.Net.Sockets" maxdatasize="600"><listeners><add name="f"/></listeners></source></sources><switches><add name="System.Net" value="Verbose"/><add name="System.Net.Sockets" value="Verbose"/></switches><sharedListeners><add name="f" type="System.Diagnostics.TextWriterTraceListener" initializeData="net.log"/></sharedListeners></system.diagnostics></configuration>'
Write-Host "`n=== as it is"; & "$w\s.exe"
Get-Content "$w\net.log" | Where-Object { $_ -match 'Smtp|Auth|Module|Exception|Error|Decrypt|Encrypt|returned|closed' -and $_ -notmatch '[0-9A-F]{8} : ' } | Select-Object -Last 60
# the same words, by hand, and then going on after the wrong password
$c = [Net.Sockets.TcpClient]::new('smtp.gmail.com', 465); $c.ReceiveTimeout = 15000; $s = [Net.Security.SslStream]::new($c.GetStream()); $s.AuthenticateAsClient('smtp.gmail.com')
$say = { param($line) $b = [Text.Encoding]::ASCII.GetBytes("$line`r`n"); $s.Write($b, 0, $b.Length); $s.Flush() }
$hear = { $all = ''; do { $l = ''; while (($x = $s.ReadByte()) -ge 0 -and $x -ne 10) { if ($x -ne 13) { $l += [char]$x } }; if ($x -lt 0) { return "$all [closed]" }; $all += "$l / " } while ($l.Length -gt 3 -and $l[3] -eq '-'); $all }
$x64 = { param($t) [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($t)) }
Write-Host "`n=== going on after a wrong password"; & $hear
foreach ($line in 'EHLO test', "AUTH login $(& $x64 'hf@gmail.com')", (& $x64 'abcdabcdabcdabcd'), 'MAIL FROM:<hf@gmail.com>') { & $say $line; Write-Host "$(($line -split ' ')[0..1]) -> $(& $hear)" }
