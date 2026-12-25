# Installs HomeFilter on this computer, breaks it in every way we could think of, and checks that the internet stays on,
# that it repairs itself, and that uninstalling leaves nothing behind. ONLY for a throw-away Windows computer.
# -How update: starts from version 2.4.2, with Windows Security as it normally is.
# -How fresh:  starts from nothing, with Windows Security at its strictest. (2.4.2 itself is flagged at that level.)
param([Parameter(Mandatory)][string]$Programs, [ValidateSet('update', 'fresh')][string]$How = 'fresh', [switch]$FunctionsOnly)
$ErrorActionPreference = 'Continue'
$setup = "$Programs\HomeFilter-Setup.exe"; $broken = "$Programs\broken.exe"; $before = "$Programs\before.exe"
$dir = "$env:ProgramFiles\HomeFilter"; $exe = "$dir\HomeFilter.exe"; $data = "$env:ProgramData\HomeFilter"
$api = 'http://127.0.0.1:47800'; $password = 'test-password-1'
$script:bad = 0; $script:count = 0; $lines = @()

# says on GitHub which part it is at, while it runs: if this computer loses its connection, that shows where.
# Only once per part: GitHub ignores them when there are many.
function Report($text, $part = '') {
    if (-not $env:REPORT) { return }
    $b = @{ state = 'success'; context = "test $($env:PROCESSOR_ARCHITECTURE) $How$part"; description = $text.Substring(0, [math]::Min(130, $text.Length)) } | ConvertTo-Json
    try { $null = Invoke-RestMethod "https://api.github.com/repos/$($env:GITHUB_REPOSITORY)/statuses/$($env:GITHUB_SHA)" -Method Post -Body $b -Headers @{ Authorization = "Bearer $($env:REPORT)" } -TimeoutSec 8 } catch { }
}
function Check([string]$name, $ok, $extra = '') {
    $script:count++
    if ($ok) { $line = "PASS  $name" } else { $script:bad++; $line = "FAIL  $name   $extra"; if ($script:bad -le 12) { Report "$name $extra" " problem $($script:bad)" } }
    if ($ok -and $extra) { $line += "   ($extra)" }
    Write-Host "$(Get-Date -Format HH:mm:ss)  $line"; $script:lines += $line
}
function Section($t) { Write-Host "`n--- $t  ($(Get-Date -Format HH:mm:ss))"; $script:lines += "--- $t"; Report "$($script:count - $script:bad) of $($script:count) passed so far, now: $t" }
function Ping-App { try { Invoke-RestMethod "$api/api/ping" -TimeoutSec 3 } catch { $null } }
function Post($path, $body, $token) { Invoke-RestMethod "$api$path" -Method Post -Body ($body | ConvertTo-Json) -ContentType 'application/json' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 20 }
function Find([string]$name) {
    # asks Windows, like a browser does, and never from its memory
    Clear-DnsClientCache
    try { @([System.Net.Dns]::GetHostAddresses($name) | ForEach-Object { $_.ToString() }) } catch { @() }
}
$script:n = 0
$blockPage = '192.0.2.53', '127.53.80.1'    # the block page's own address, and the one it uses without it
function Online { $script:n++; $a = Find 'example.com'; $a.Count -gt 0 -and -not (Compare-Object $a $blockPage -IncludeEqual -ExcludeDifferent) -and $a -notcontains '127.0.0.1' }
function Blocks($site = 'bet365.com') { $a = Find $site; $a.Count -gt 0 -and @($a | Where-Object { $_ -notin $blockPage }).Count -eq 0 }
function Filtering { (Find 'check.homefilter.test') -contains '127.0.0.1' }
function Wait-For([scriptblock]$what, [int]$seconds) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt $seconds) { if (& $what) { return [math]::Round($sw.Elapsed.TotalSeconds, 1) }; Start-Sleep -Milliseconds 300 }
    return $null
}
function Net-Settings {
    foreach ($f in 'Tcpip', 'Tcpip6') { Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Services\$f\Parameters\Interfaces" | ForEach-Object { $s = $_.GetValue('NameServer'); if ($s) { "$f $($_.PSChildName) $s" } } }
}
function Quiet([string]$program, [string]$what) {
    $r = "$env:TEMP\hf-result.json"; Remove-Item $r -ErrorAction SilentlyContinue
    $p = Start-Process $program -ArgumentList "$what --quiet --result `"$r`"" -PassThru -Wait
    $j = $null; if (Test-Path $r) { $j = Get-Content $r -Raw | ConvertFrom-Json }
    [pscustomobject]@{ Code = $p.ExitCode; Result = $j }
}
# the usual test after breaking something: how long was the internet gone, and does the filter come back by itself?
function Survives([string]$what, [int]$offline = 15, [int]$repair = 60) {
    $on = Wait-For { Online } 120
    Check "${what}: the internet works" ($null -ne $on -and $on -le $offline) "after $on s"
    $f = Wait-For { (Filtering) -and (Blocks) } 180
    Check "${what}: the filter is back by itself" ($null -ne $f -and $f -le $repair) "after $f s more"
}

$nic = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Sort-Object RouteMetric | Select-Object -First 1).InterfaceIndex
$original = @(Net-Settings)
Get-CimInstance Win32_OperatingSystem | ForEach-Object { Write-Host "$($_.Caption) $($_.Version)" }

Section 'Windows Security'
# A new version is unknown to Windows Security until Microsoft has checked it, and then the scanner stops it halfway. To see
# before that whether HomeFilter itself works, -FunctionsOnly leaves GitHub's computer as it comes (its disk is not scanned).
# That run says nothing about Windows Security: no version is released before the normal run and the download pass too.
if (-not $FunctionsOnly) {
# these test computers come with the whole disk excluded from scanning (and on some, the scanner off): undo that
foreach ($p in @((Get-MpPreference).ExclusionPath)) { if ($p) { Remove-MpPreference -ExclusionPath $p } }
# except GitHub's own program that runs this test: with the scanner on it gets removed, and the test loses its connection
$agent = @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -like '*\Temp\provj*' } | ForEach-Object ExecutablePath | Select-Object -Unique)
Write-Host "GitHub's own program: $agent"; Report "$agent" ' agent'
foreach ($a in $agent) { if ($a -notlike '*HomeFilter*') { Add-MpPreference -ExclusionPath $a, (Get-Item $a).FullName } }
Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction SilentlyContinue
Set-MpPreference -DisableBehaviorMonitoring $false -ErrorAction SilentlyContinue
Set-MpPreference -DisableIOAVProtection $false -ErrorAction SilentlyContinue
Set-MpPreference -MAPSReporting Advanced -SubmitSamplesConsent SendSafeSamples -ErrorAction SilentlyContinue
# much stricter than normal: this level caught 2.3.2, the version Windows Security removed on December 23, 2026
if ($How -eq 'fresh') { Set-MpPreference -CloudBlockLevel HighPlus -CloudExtendedTimeout 50 -PUAProtection Enabled -ErrorAction SilentlyContinue }
$null = Wait-For { $s = Get-MpComputerStatus; $s.RealTimeProtectionEnabled -and $s.BehaviorMonitorEnabled } 60
$s = Get-MpComputerStatus
Check 'the virus scanner is on' ($s.RealTimeProtectionEnabled -and $s.BehaviorMonitorEnabled)
}
function Flagged { @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { "$($_.Resources) $($_.ProcessName)" -match 'HomeFilter(Guard|-Setup)?\.exe|\\(Program Files|ProgramData)\\HomeFilter\\|\\bin\\(broken|before)\.exe' })
}
function Other-Hits { @(Get-MpThreatDetection -ErrorAction SilentlyContinue | ForEach-Object { "$($_.Resources) by $($_.ProcessName)" }) }
function Scan($path) { $m = "$env:ProgramFiles\Windows Defender\MpCmdRun.exe"; & $m -Scan -ScanType 3 -File $path -DisableRemediation | Out-Host; $LASTEXITCODE }
if (-not $FunctionsOnly) { Check 'the setup file is clean' ((Scan $setup) -eq 0) }

function First-Setup {
    $cfg = Get-Content "$data\config.json" -Raw | ConvertFrom-Json
    $token = (Post '/api/setup' @{ token = $cfg.setupToken; password = $password; blocked = @('social') }).token
    Post '/api/admin/sites' @{ block = @('mysite.org') } $token | Out-Null
}
Section $(if ($How -eq 'update') { 'Updating from 2.4.2' } else { 'Installing' })
if ($How -eq 'update') {
    $old = Start-Process $before -ArgumentList '--install' -PassThru
    $t = Wait-For { $p = Ping-App; $p -and $p.version -eq '2.4.2' } 240
    Check '2.4.2 is installed' ($null -ne $t) "after $t s"
    Start-Sleep 5; $old | Stop-Process -Force -ErrorAction SilentlyContinue
    First-Setup
}
$r = Quiet $setup '--install'
Check 'the setup works' ($r.Code -eq 0) ($r.Result | ConvertTo-Json -Compress -Depth 5)
$r.Result.checks | ForEach-Object { Write-Host "      $($_.ok)  $($_.title) $($_.problem)" }
Check 'the new version runs' ((Ping-App).version -eq (Get-Item $setup).VersionInfo.ProductVersion.Split('+')[0])
if ($How -eq 'fresh') { First-Setup }
Check 'the password works' ((Post '/api/login' @{ password = $password }).token)
Check 'the rules work' ((Blocks 'mysite.org') -and (Blocks 'facebook.com'))
Check 'the old guard script is gone' (-not (Get-ScheduledTask -TaskName 'HomeFilter Guard' -ErrorAction SilentlyContinue))
Check 'harmful websites are blocked' (Blocks)
Check 'normal websites open' (Online)
function Own-Address { @(Get-NetIPAddress -IPAddress 192.0.2.53 -ErrorAction SilentlyContinue).Count -eq 1 -and (Find 'bet365.com') -contains '192.0.2.53' }
$t = Wait-For { Own-Address } 60
Check 'the block page has its own address' ($null -ne $t) "after $t s"
function Page-Answers($a, $port) { $c = New-Object Net.Sockets.TcpClient; try { $c.ConnectAsync($a, $port).Wait(4000) -and $c.Connected } catch { $false } finally { $c.Close() } }
Check 'the block page answers there' ((Page-Answers 192.0.2.53 443) -and (Page-Answers 192.0.2.53 80))
$page = & curl.exe -s -k --max-time 10 --ssl-no-revoke -H 'Accept: text/html' -o NUL -w '%{http_code}' https://bet365.com/
Check 'a blocked website shows the block page' ($page -eq '403') $page
Remove-NetIPAddress -IPAddress 192.0.2.53 -Confirm:$false -ErrorAction SilentlyContinue
$t = Wait-For { Own-Address } 90
Check 'the address comes back by itself' ($null -ne $t) "after $t s"
# Chrome remembers the block page's address for a minute: an allowed website that still arrives there has to open all the same
$page = & curl.exe -s --max-time 20 --ssl-no-revoke --resolve example.com:443:192.0.2.53 https://example.com/ | Out-String
Check 'an allowed website is passed on, with its own certificate' ($page -like '*Example Domain*') $page.Substring(0, [math]::Min(80, $page.Length))
$page = & curl.exe -s --max-time 20 --resolve example.com:80:192.0.2.53 http://example.com/ | Out-String
# (when Windows' own web service has port 80, the block page stays for up to a minute, and opens the website after that)
$owner = @(Get-NetTCPConnection -LocalPort 80 -State Listen -ErrorAction SilentlyContinue | ForEach-Object { "$($_.LocalAddress) $((Get-Process -Id $_.OwningProcess).Name)" }) -join ', '
Check 'also without https' ($page -like '*Example Domain*' -or $owner -like '*System*') "port 80: $owner; $($page.Substring(0, [math]::Min(80, $page.Length)))"
$token = (Post '/api/login' @{ password = $password }).token

function Not-Flagged($when) { $f = Flagged; Check "Windows Security has nothing against it ($when)" ($f.Count -eq 0) ($f | ForEach-Object { "$((Get-MpThreat | Where-Object ThreatID -eq $_.ThreatID).ThreatName) $($_.Resources)" }) }
Not-Flagged 'after installing'
$i = 0; Other-Hits | Select-Object -First 3 | ForEach-Object { $i++; Write-Host "Windows Security found: $_"; Report $_ " found $i"; if ($_.Length -gt 130) { Report $_.Substring(130) " found $i more" } }

Section 'Breaking it on purpose'
Get-Process HomeFilter | Stop-Process -Force
Survives 'the filter crashes' 10 30

1..4 | ForEach-Object { Get-Process HomeFilter -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 3 }
Survives 'the filter crashes four times in a row' 15 60

Add-Type -Namespace T -Name Nt -MemberDefinition '[DllImport("ntdll.dll")] public static extern int NtSuspendProcess(IntPtr h);'
[void][T.Nt]::NtSuspendProcess((Get-Process HomeFilter | Where-Object SessionId -eq 0).Handle)
Survives 'the filter freezes' 20 60

Get-Process HomeFilterGuard | Stop-Process -Force
$g = Wait-For { (Get-Service HomeFilterGuard).Status -eq 'Running' } 60
Check 'the guard comes back when it crashes' ($null -ne $g) "after $g s"

Get-Process HomeFilterGuard, HomeFilter | Stop-Process -Force
Survives 'both crash together' 15 60

Stop-Service HomeFilter -Force -ErrorAction SilentlyContinue
Survives 'the service is stopped by hand' 10 60

sc.exe delete HomeFilter | Out-Null; Get-Process HomeFilter | Stop-Process -Force
Survives 'the service is deleted' 20 90

Section 'Lost and damaged files'
function Without-Filter([scriptblock]$change) {
    Stop-Service HomeFilterGuard -Force; Stop-Service HomeFilter -Force; & $change; Start-Service HomeFilterGuard
}
Without-Filter { Remove-Item "$data\config.json*" -Force }
Survives 'all settings files are deleted' 15 60
Check 'the password still works' ((Post '/api/login' @{ password = $password }).token)
Check 'the rules are still there' (Blocks 'mysite.org')
Without-Filter { $b = [IO.File]::ReadAllBytes($exe); for ($i = 20000; $i -lt 60000; $i++) { $b[$i] = 0 }; [IO.File]::WriteAllBytes($exe, $b) }
Survives 'the program file is damaged' 15 90
Check 'the guard put the working version back' ((Get-FileHash $exe).Hash -eq (Get-FileHash $setup).Hash)

Section 'Settings of Windows that someone changes'
Set-DnsClientServerAddress -InterfaceIndex $nic -ServerAddresses 9.9.9.9
function Dns4 { "$((Get-DnsClientServerAddress -InterfaceIndex $nic -AddressFamily IPv4).ServerAddresses)" }
Check 'the DNS is really changed' ((Dns4) -eq '9.9.9.9') (Dns4)
$f = Wait-For { (Dns4) -eq '127.0.0.1' -and (Filtering) } 60
Check 'the DNS is changed by hand: the filter takes over again' ($null -ne $f) "after $f s"
Set-DnsClientServerAddress -InterfaceIndex $nic -ResetServerAddresses
$f = Wait-For { (Dns4) -eq '127.0.0.1' -and (Filtering) } 60
Check 'the DNS is reset, as on a new network: the filter takes over again' ($null -ne $f) "after $f s"
Remove-Item 'HKLM:\SOFTWARE\Policies\Google\Chrome' -Recurse -Force
Check 'the browser rules are really gone' (-not (Test-Path 'HKLM:\SOFTWARE\Policies\Google\Chrome'))
$f = Wait-For { (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome' -ErrorAction SilentlyContinue).DnsOverHttpsMode -eq 'off' } 60
Check 'the browser rules are deleted: they come back' ($null -ne $f) "after $f s"

Section 'A new version that does not work'
$r = Quiet $broken '--install'
Check 'the setup goes back to the version that worked' ($r.Code -eq 2 -and $r.Result.wentBackTo) "code $($r.Code) $($r.Result.error)"
Check 'and it filters' ((Ping-App) -and (Filtering) -and (Blocks) -and (Online))
Check 'the setup says so' ($r.Result.warning -like '*went back*') $r.Result.warning

Section 'The program is removed, as Windows Security did this morning'
Stop-Service HomeFilterGuard -Force; Get-Process HomeFilter | Stop-Process -Force; Start-Sleep 1; Get-Process HomeFilter -ErrorAction SilentlyContinue | Stop-Process -Force
# Windows starts the service again by itself, and a running program can't be deleted: try until it's really gone
$gone = Wait-For { Get-Process HomeFilter -ErrorAction SilentlyContinue | Stop-Process -Force; Remove-Item $exe -Force -ErrorAction SilentlyContinue; -not (Test-Path $exe) } 20
Start-Service HomeFilterGuard
Check 'the program is really gone' ($null -ne $gone) "after $gone s"
$on = Wait-For { Online } 120
Check 'the internet works' ($null -ne $on -and $on -le 20) "after $on s"
Check 'the family filter is used' ((Get-DnsClientServerAddress -InterfaceIndex $nic -AddressFamily IPv4).ServerAddresses -contains '1.1.1.3')
Start-Sleep 12
Check 'the person at the screen is told' ((Get-Content "$data\guard.log" -Raw) -like '*Told the person*') (Get-Content "$data\guard.log" -Tail 6 | Out-String)
Check 'the removed file is not put back secretly' (-not (Test-Path $exe))
$r = Quiet $setup '--install'
Check 'installing again repairs it, with the settings kept' ($r.Code -eq 0 -and (Post '/api/login' @{ password = $password }).token) ($r.Result | ConvertTo-Json -Compress -Depth 5)

Section 'Edge and Chrome'
$edgeExe = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"; $token = (Post '/api/login' @{ password = $password }).token
function In-Edge($url) {
    # what Edge shows for an address, with its rules, in a profile of its own
    $out = "$env:TEMP\edge-out.txt"; $prof = "$env:TEMP\edge-$([guid]::NewGuid())"
    $p = Start-Process $edgeExe -ArgumentList "--headless --disable-gpu --no-first-run --user-data-dir=`"$prof`" --dump-dom $url" -RedirectStandardOutput $out -PassThru
    if (-not $p.WaitForExit(40000)) { $p | Stop-Process -Force }
    [string](Get-Content $out -Raw)
}
function List($path) { $k = Get-Item "HKLM:\SOFTWARE\Policies\$path" -ErrorAction SilentlyContinue; if ($k) { @($k.GetValueNames() | ForEach-Object { $k.GetValue($_) }) } else { @() } }
$one = 'a' * 32; $two = 'b' * 32
$panel = In-Edge "$api/"; $site = In-Edge 'http://example.com/'
Check 'Edge opens the admin panel' ($panel -like '*HomeFilter*') $panel.Length
Check 'Edge does not open websites while it has no picture filter' ($site -notlike '*Example Domain*') $site.Length
Check 'private windows are not allowed' ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome').IncognitoModeAvailability -eq 1 -and (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Edge').InPrivateModeAvailability -eq 1)
Post '/api/admin/browsers' @{ chromeId = $one; edgeId = '' } $token | Out-Null; Start-Sleep 1
Check 'the picture filter is put into Chrome' ((List 'Google\Chrome\ExtensionInstallForcelist') -like "$one;*")
Post '/api/admin/browsers' @{ chromeId = $two; edgeId = '' } $token | Out-Null; Start-Sleep 1
$l = @(List 'Google\Chrome\ExtensionInstallForcelist')
Check 'an extension used before is let go' ($l.Count -eq 1 -and $l[0] -like "$two;*" -and -not (Test-Path "HKLM:\SOFTWARE\Policies\Google\Chrome\3rdparty\extensions\$one")) "$l"
Invoke-RestMethod "$api/api/ext?browser=edge" | Out-Null; Start-Sleep 2
$site = In-Edge 'http://example.com/'
Check 'Edge opens websites once its picture filter answers' ($site -like '*Example Domain*') $site.Length

Section 'Rules of version 2.7'
foreach ($h in @('www.google.com', 'forcesafesearch.google.com'), @('www.bing.com', 'strict.bing.com'), @('duckduckgo.com', 'safe.duckduckgo.com'), @('search.brave.com', 'safesearch.brave.com'), @('www.ecosia.org', 'strict-safe-search.ecosia.org'), @('pixabay.com', 'safesearch.pixabay.com'), @('yandex.com', 'familysearch.yandex.ru'), @('www.youtube.com', 'restrictmoderate.youtube.com')) {
    $got = Find $h[0]; $want = @(Find $h[1]) + @(Resolve-DnsName $h[1] -Type A -Server 1.1.1.1 -DnsOnly -ErrorAction SilentlyContinue | Where-Object IPAddress | ForEach-Object IPAddress)   # these differ by place: ask the network's own DNS too
    $same = @($got | ForEach-Object { ($_ -split '\.')[0..1] -join '.' } | Where-Object { $_ -in @($want | ForEach-Object { ($_ -split '\.')[0..1] -join '.' }) })
    Check "$($h[0]) goes to its filtered address" ($got.Count -gt 0 -and $want.Count -gt 0 -and $same.Count -gt 0) "$got | $want"
}
Check 'filtered search opens safely' ((Invoke-WebRequest 'https://duckduckgo.com/' -UseBasicParsing -TimeoutSec 20).StatusCode -eq 200)
Check 'a search website without safe search is blocked' (Blocks 'search.yahoo.com')
# the real mail servers of Google, with an address that can't exist: only the sign-in is refused
$mail = "$env:TEMP\hf-mail.ps1"; Copy-Item $exe "$env:TEMP\hf-mail.exe" -Force
Set-Content $mail @'
$t = [Reflection.Assembly]::LoadFrom("$env:TEMP\hf-mail.exe").GetType('HomeFilter.EmailApprovals')
"IMAP: " + $t.GetMethod('Test').Invoke($null, @('hf@gmail.com', 'abcdabcdabcdabcd'))
try { $t.GetMethod('Send', [Reflection.BindingFlags]'NonPublic,Static').Invoke($null, @('hf@gmail.com', 'abcdabcdabcdabcd', 'test', 'test', $null, $null)); 'SMTP: sent' }
catch { $e = $_.Exception; while ($e.InnerException) { $e = $e.InnerException }; "SMTP: $($e.Message)" }
'@
$said = (powershell.exe -NoProfile -ExecutionPolicy Bypass -File $mail) -join ' '
Check "it reaches Gmail's inbox, and Google asks for the right password" ($said -like "*IMAP: Gmail didn't accept the password*") $said
# (after a wrong password Google hangs up, and Windows only says that)
Check 'it reaches the server that sends email' ($said -match 'SMTP: .*(5\.7\.|[Aa]uthenticat|not accepted|connectionclosed)') $said
$t443 = $null; try { $t443 = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 443); $t443.Start() } catch { }
Check 'another program can use 127.0.0.1:443' ($null -ne $t443 -and $t443.Server.IsBound); if ($t443) { $t443.Stop() }
$ff = "$env:ProgramFiles\Mozilla Firefox"
if (Test-Path "$ff\firefox.exe") {
    Start-Process "$ff\firefox.exe" 'about:blank'
    $t = Wait-For { -not (Get-Process firefox -ErrorAction SilentlyContinue) -and ((Get-Content "$data\homefilter.log" -Raw) -like '*Closed Firefox*') } 30
    Check 'Firefox is closed' ($null -ne $t) "after $t s"
    $copy = "$env:TEMP\notes"; Copy-Item $ff $copy -Recurse; Rename-Item "$copy\firefox.exe" 'notes.exe'
    Start-Process "$copy\notes.exe" 'about:blank'; Start-Sleep 1; $ran = [bool](Get-Process notes -ErrorAction SilentlyContinue)
    $t = Wait-For { -not (Get-Process notes -ErrorAction SilentlyContinue) } 30
    Check 'also with another file name' ($null -ne $t) "ran: $ran, closed after $t s"
}
Copy-Item "$env:WINDIR\System32\timeout.exe" "$env:TEMP\arc.exe"; $o = Start-Process "$env:TEMP\arc.exe" '/t 15 /nobreak' -PassThru; Start-Sleep 8
Check 'another program with the same file name is left alone' (-not $o.HasExited); if (-not $o.HasExited) { $o | Stop-Process -Force }

Section 'Use of the computer'
Start-Sleep 20
$p1 = Get-Process HomeFilter, HomeFilterGuard | Where-Object SessionId -eq 0; $c1 = ($p1 | Measure-Object CPU -Sum).Sum; Start-Sleep 60
$p2 = Get-Process HomeFilter, HomeFilterGuard | Where-Object SessionId -eq 0; $c2 = ($p2 | Measure-Object CPU -Sum).Sum
$p2 | ForEach-Object { Write-Host ("      {0}: {1:N0} MB in use, {2:N0} MB private" -f $_.Name, ($_.WorkingSet64 / 1MB), ($_.PrivateMemorySize64 / 1MB)) }
Check 'almost no processor time when nothing happens' (($c2 - $c1) -lt 1.2) ("{0:N2} s in 60 s" -f ($c2 - $c1))

Section 'Removing it'
$r = Start-Process $exe -ArgumentList '--uninstall --quiet --password wrong-one' -PassThru -Wait
Check 'a wrong password does not remove it' ($r.ExitCode -eq 3 -and (Filtering))
$token = (Post '/api/login' @{ password = $password }).token
Post '/api/admin/uninstall' @{ password = $password } $token | Out-Null
$t = Wait-For { -not (Test-Path $dir) -and -not (Test-Path $data) -and -not (Get-Service HomeFilter, HomeFilterGuard -ErrorAction SilentlyContinue) } 90
Check 'the program, its data and its services are gone' ($null -ne $t) "after $t s; left: $(@($dir, $data | Where-Object { Test-Path $_ } | Get-ChildItem -Recurse -ErrorAction SilentlyContinue | ForEach-Object Name) -join ', ')"
Check 'the internet works' ($null -ne (Wait-For { Online } 20))
# the test typed in 9.9.9.9 by hand on one network: the last address a person chose is what they get back
$now = @(Net-Settings | Where-Object { $_ -notlike '* 9.9.9.9' })
Check 'the internet settings are as before, without HomeFilter in them' (($now -join '|') -eq ($original -join '|')) "before: $original  now: $now"
Check 'no browser rules are left' (-not (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Google\Chrome' -ErrorAction SilentlyContinue).DnsOverHttpsMode)
Check 'no extension stays forced in a browser' (@(@(List 'Google\Chrome\ExtensionInstallForcelist') + @(List 'Microsoft\Edge\ExtensionInstallForcelist') + @(List 'Microsoft\Edge\URLBlocklist') | Where-Object { $_ }).Count -eq 0)
Check 'the address of the block page is gone' (-not (Get-NetIPAddress -IPAddress 192.0.2.53 -ErrorAction SilentlyContinue))
Check 'no certificate is left' (@(Get-ChildItem Cert:\LocalMachine\Root | Where-Object Subject -like '*HomeFilter*').Count -eq 0)
Check 'no copy of the settings is left in Windows' (-not (Test-Path 'HKLM:\SOFTWARE\HomeFilter'))

Section 'What Windows Security thought of all this'
Start-Sleep 20
$found = Flagged
Check 'HomeFilter was never flagged' ($found.Count -eq 0) ($found | ForEach-Object { "$($_.ThreatID) $($_.Resources)" })

if (-not $FunctionsOnly) {
# last, because cleaning this up can take the scanner minutes and slow everything else down
# the harmless standard file that every scanner has to notice
$eicar = "$env:TEMP\eicar.com"
$t = Wait-For { try { [IO.File]::WriteAllText($eicar, ('X5O!P%@AP[4\PZX54(P^)7CC)7}$' + 'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*')) } catch { }; Start-Sleep 5
    @(Get-MpThreatDetection | Where-Object { "$($_.Resources)" -like '*eicar*' }).Count -gt 0 } 90
Check 'the scanner was really working: it notices a test file' ($null -ne $t) "after $t s"
}

Write-Host "`n$($script:count - $script:bad) of $($script:count) passed"
if ($env:GITHUB_STEP_SUMMARY) { $lines -join "`n`n" | Out-File $env:GITHUB_STEP_SUMMARY -Append -Encoding utf8 }
if ($script:bad) { exit 1 }
