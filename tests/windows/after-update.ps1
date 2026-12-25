# What the app says in the minutes after a real update: an installed version gets the newest one from the public page, with
# Chrome open the whole time. Nothing may stay wrong, and nobody should have to do anything. ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$From, [string]$To = '3.0.1', [int]$Minutes = 5)
$ErrorActionPreference = 'Continue'
$data = "$env:ProgramData\HomeFilter"; $api = 'http://127.0.0.1:47800'; $script:bad = 0
function Check($name, $ok, $extra = '') { if (-not $ok) { $script:bad++ }; Write-Host "$(Get-Date -Format HH:mm:ss)  $(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $extra" }
function Post($path, $body, $token) { Invoke-RestMethod "$api$path" -Method Post -Body ($body | ConvertTo-Json) -ContentType 'application/json' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 60 }
function State { try { Invoke-RestMethod "$api/api/admin/state" -Headers @{ Authorization = "Bearer $script:token" } -TimeoutSec 5 } catch { if ("$_" -match '401|sign') { try { $script:token = (Post '/api/login' @{ password = 'test-password-1' }).token } catch { } }; $null } }
$p = Start-Process $From -ArgumentList '--install --quiet' -PassThru -Wait
$token = (Post '/api/setup' @{ token = (Get-Content "$data\config.json" -Raw | ConvertFrom-Json).setupToken; password = 'test-password-1'; blocked = @('social') }).token
Check 'the earlier version is installed' ($p.ExitCode -eq 0) (State).version
$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
if (Test-Path $chrome) {
    Start-Process $chrome -ArgumentList '--no-first-run --no-default-browser-check https://example.com'
    for ($i = 0; $i -lt 120; $i++) { $s = (State).browsers.seen.chrome; if ($null -ne $s -and $s -lt 60) { break }; Start-Sleep 2 }
    Check 'Chrome answers before the update' ($null -ne $s -and $s -lt 60)
}
$guard = (Get-CimInstance Win32_Service -Filter "Name='HomeFilterGuard'").ProcessId
Post '/api/admin/update' @{ check = $true; install = $true } $token | Out-Null
$sw = [Diagnostics.Stopwatch]::StartNew(); $last = ''; $done = $null; $times = @{}
while ($sw.Elapsed.TotalMinutes -lt 10 -and ($null -eq $done -or $sw.Elapsed.TotalSeconds - $done -lt $Minutes * 60)) {
    $s = State; $g = "$((Get-Service HomeFilterGuard -ErrorAction SilentlyContinue).Status)"
    if ($s -and $s.version -eq $To -and $null -eq $done) { $done = $sw.Elapsed.TotalSeconds }
    $says = @($s.health | Where-Object level -ne 'info' | ForEach-Object title)
    if ($s -and (Test-Path $chrome) -and -not $s.browsers.justStarted -and -not ($null -ne $s.browsers.seen.chrome -and $s.browsers.seen.chrome -lt 180)) { $says += "Chrome isn't answering" }
    $now = "$(if ($s) { $s.version } else { 'no answer' }) | guard service: $g | the app says: $($says -join ' + ')"
    if ($now -ne $last) { Write-Host ("{0,6:N0} s  {1}" -f $sw.Elapsed.TotalSeconds, $now); $last = $now }
    if ($null -ne $done) { foreach ($x in $says) { $times[$x] = [math]::Round($sw.Elapsed.TotalSeconds - $done) } }
    Start-Sleep 1
}
Check 'the update installed itself' ($null -ne $done) "after $([math]::Round($done)) s"
foreach ($x in $times.Keys) { Check "`"$x`" doesn't stay" ($times[$x] -lt 20) "until $($times[$x]) s after the new version answered" }
Check 'the guard runs' ((Get-Service HomeFilterGuard).Status -eq 'Running') "process $guard -> $((Get-CimInstance Win32_Service -Filter "Name='HomeFilterGuard'").ProcessId)"
Write-Host '--- guard.log'; Get-Content "$data\guard.log" -ErrorAction SilentlyContinue
Write-Host '--- homefilter.log'; Get-Content "$data\homefilter.log" -Tail 70
Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Service Control Manager' } -MaxEvents 40 -ErrorAction SilentlyContinue | Where-Object Message -like '*HomeFilter*' | ForEach-Object { "$($_.TimeCreated.ToString('HH:mm:ss')) $($_.Message)" }
exit $script:bad
