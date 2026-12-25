# In a real Chrome: no website opens in incognito until "Allow in Incognito" is on for the picture filter in every profile.
# Chrome is opened again after that. A new profile closes incognito without it. ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$Programs)
$ErrorActionPreference = 'Continue'
$data = "$env:ProgramData\HomeFilter"; $api = 'http://127.0.0.1:47800'; $id = 'cbmidoipnhmaploadbgkggpkkeheobpf'; $script:bad = 0
function Check($name, $ok, $extra = '') { if (-not $ok) { $script:bad++ }; Write-Host "$(Get-Date -Format HH:mm:ss)  $(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $extra" }
function Post($path, $body, $token) { Invoke-RestMethod "$api$path" -Method Post -Body ($body | ConvertTo-Json) -ContentType 'application/json' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 30 }
function Browsers { (Invoke-RestMethod "$api/api/admin/state" -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 20).browsers }
function Closed { @((Browsers).incognitoClosed) -contains $env:USERNAME }
function Wait-For([scriptblock]$what, [int]$seconds) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $seconds) { if (& $what) { return [math]::Round($sw.Elapsed.TotalSeconds) }; Start-Sleep 1 }; return $null }

# Chrome's own remote control. It isn't available for the standard profile folder, so the profiles live elsewhere, and the
# standard folder is a link to them.
function Pages { try { @(Invoke-RestMethod 'http://127.0.0.1:9333/json' -TimeoutSec 5 | ForEach-Object { $_ }) } catch { Write-Host "      remote control: $_"; @() } }
function Ask($page, $method, $params) {
    if (-not $page) { return }
    $ws = New-Object Net.WebSockets.ClientWebSocket; $none = [Threading.CancellationToken]::None
    $ws.ConnectAsync([Uri]$page.webSocketDebuggerUrl, $none).Wait()
    $bytes = [Text.Encoding]::UTF8.GetBytes((@{ id = 1; method = $method; params = $params } | ConvertTo-Json -Depth 5 -Compress))
    $ws.SendAsync((New-Object ArraySegment[byte] (, $bytes)), 'Text', $true, $none).Wait()
    $buf = New-Object byte[] 262144; $text = ''
    do { $r = $ws.ReceiveAsync((New-Object ArraySegment[byte] (, $buf)), $none).Result; $text += [Text.Encoding]::UTF8.GetString($buf, 0, $r.Count) } while (-not $r.EndOfMessage)
    $ws.Dispose(); $a = $text | ConvertFrom-Json
    if ($a.error -or $a.result.exceptionDetails) { Write-Host "      remote control: $($text.Substring(0, [math]::Min(400, $text.Length)))" }
    $a
}
function Run-In($page, $js) { (Ask $page 'Runtime.evaluate' @{ expression = $js; awaitPromise = $true; returnByValue = $true }).result.result.value }
function Allow([bool]$on) {
    $p = Invoke-RestMethod 'http://127.0.0.1:9333/json/new?chrome://extensions' -Method Put; Start-Sleep 3      # (a program can't open this page with its address alone)
    Run-In $p "new Promise(r => chrome.developerPrivate.updateExtensionConfiguration({ extensionId: '$id', incognitoAccess: $("$on".ToLower()) }, () => chrome.developerPrivate.getExtensionInfo('$id', i => r(JSON.stringify(i.incognitoAccess)))))"
}
# the rule as Chrome itself knows it
function ChromeSays {
    $p = Invoke-RestMethod 'http://127.0.0.1:9333/json/new?chrome://policy' -Method Put; Start-Sleep 3
    Write-Host "      Chrome says: $(Run-In $p '(() => { const o = [], f = (r) => r.querySelectorAll("*").forEach((e) => { if (e.shadowRoot) f(e.shadowRoot); if (e.classList && e.classList.contains("policy") && e.classList.contains("row") && /Incog/.test(e.textContent)) o.push(e.textContent.replace(/\s+/g, " ").trim()); }); f(document); return o.join(" ; "); })()')"
    Write-Host "      the rule in Windows: '$(Rule)'"
}
$script:n = 0
# opens a website in incognito, and tells whether it really appeared
function Opens {
    $script:n++; $u = "http://example.com/?n=$script:n"
    Start-Process $chrome -ArgumentList "--user-data-dir=$profiles --incognito $u"
    for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep 1
        $p = Pages | Where-Object url -like "*n=$script:n*" | Select-Object -First 1
        if ($p) { $t = Run-In $p 'document.body ? document.body.innerText : ""'; if ($t) { $script:said = ($t -replace '\s+', ' ').Substring(0, [math]::Min(90, ($t -replace '\s+', ' ').Length)); return $t -match 'Example Domain|This domain is for use' } }
    }
    $script:said = 'no page'; return $false
}

$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
Check 'Chrome is on this computer' (Test-Path $chrome) (Get-Item $chrome).VersionInfo.ProductVersion
$profiles = 'C:\hf-profiles'; New-Item -ItemType Directory $profiles -Force | Out-Null
$std = "$env:LOCALAPPDATA\Google\Chrome\User Data"; New-Item -ItemType Directory (Split-Path $std) -Force | Out-Null
if (Test-Path $std) { Rename-Item $std 'User Data before' }
New-Item -ItemType Junction -Path $std -Target $profiles | Out-Null

function Rule { $k = Get-Item 'HKCU:\Software\Policies\Google\Chrome\IncognitoModeUrlBlocklist' -ErrorAction SilentlyContinue; if ($k) { ($k.GetValueNames() | ForEach-Object { $k.GetValue($_) }) -join ' ' } else { '' } }
# somebody else who used this computer and isn't signed in now, with the rule still in their settings
& net.exe user other 'Test-1-pass!' /add | Out-Null
$cred = New-Object Management.Automation.PSCredential 'other', (ConvertTo-SecureString 'Test-1-pass!' -AsPlainText -Force)
Start-Process cmd.exe -ArgumentList '/c exit' -Credential $cred -LoadUserProfile -WorkingDirectory 'C:\Windows' -Wait; Start-Sleep 5
$other = 'C:\Users\other\NTUSER.DAT'; $otherKey = 'HKU\other\Software\Policies\Google\Chrome\IncognitoModeUrlBlocklist'
& reg.exe load HKU\other $other; & reg.exe add $otherKey /v 1 /d '*' /f; [gc]::Collect(); & reg.exe unload HKU\other

$p = Start-Process "$Programs\HomeFilter-Setup.exe" -ArgumentList '--install --quiet' -PassThru -Wait
Check 'installed' ($p.ExitCode -eq 0)
$token = (Post '/api/setup' @{ token = (Get-Content "$data\config.json" -Raw | ConvertFrom-Json).setupToken; password = 'test-password-1'; blocked = @('social') }).token
Post '/api/admin/browsers' @{ chromeId = $id; edgeId = ''; blockPrivateWindows = $false } $token | Out-Null
Start-Sleep 3
Start-Process $chrome -ArgumentList "--user-data-dir=$profiles --remote-debugging-port=9333 --no-first-run --no-default-browser-check about:blank"
$t = Wait-For { $s = (Browsers).seen.chrome; $null -ne $s -and $s -lt 60 } 200
Check 'the picture filter came from the store and answers' ($null -ne $t) "after $t s"
Wait-For { (Browsers).incognito.Count -gt 0 } 40 | Out-Null      # Chrome writes a new profile's files after a few seconds
$b = Browsers
Check 'HomeFilter sees the profile, and that the filter is not allowed in incognito' ($b.incognito.Count -eq 1 -and -not $b.incognito[0].allowed -and (Closed)) ($b.incognito | ConvertTo-Json -Compress)
if (-not $b.incognito) { Get-ChildItem $profiles, "$std\Default" | Select-Object -ExpandProperty FullName; Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\S-1-5-21-*' | Select-Object -ExpandProperty ProfileImagePath }
Check 'the rule counts for this Windows user' ((Rule) -eq '*') (Rule)
Check 'no website opens in incognito' (-not (Opens)) $said

Write-Host "      the switch now: $(Allow $true)"
$t = Wait-For { -not (Closed) } 60
Check 'HomeFilter notices that it was allowed' ($null -ne $t) "after $t s"
Get-Process chrome -ErrorAction SilentlyContinue | ForEach-Object { $_.CloseMainWindow() | Out-Null }; Start-Sleep 3
Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2
Start-Process $chrome -ArgumentList "--user-data-dir=$profiles --remote-debugging-port=9333 --no-first-run --no-default-browser-check about:blank"; Start-Sleep 8
$ok = Opens
Check 'and websites open in incognito, after Chrome was opened again' $ok $said
foreach ($f in 'Preferences', 'Secure Preferences') { $x = (Get-Content "$profiles\Default\$f" -Raw | ConvertFrom-Json).extensions.settings.$id; Write-Host "      $f knows the extension: $($null -ne $x), incognito: $($x.incognito)" }

Start-Process $chrome -ArgumentList "--user-data-dir=$profiles --profile-directory=`"Profile 1`" --no-first-run about:blank"
$t = Wait-For { Closed } 60
Write-Host "      the rule in Windows: '$(Rule)'"
Check 'a new profile closes it again' ($null -ne $t) "after $t s: $((Browsers).incognito | ConvertTo-Json -Compress)"
$sw = [Diagnostics.Stopwatch]::StartNew(); $ok = $true
while ($ok -and $sw.Elapsed.TotalSeconds -lt 45) { $ok = Opens; Write-Host "      $([math]::Round($sw.Elapsed.TotalSeconds)) s: $said" }
if ($ok) { ChromeSays }
Check 'in the first profile too' (-not $ok) "after $([math]::Round($sw.Elapsed.TotalSeconds)) s: $said"
Get-WinEvent -LogName 'Microsoft-Windows-GroupPolicy/Operational' -MaxEvents 60 -ErrorAction SilentlyContinue | Where-Object Id -in 4004, 4005, 4006, 4007, 8004, 8005, 8006, 8007 | ForEach-Object { "$($_.TimeCreated.ToString('HH:mm:ss')) $($_.Id) $($_.Message.Split([char]10)[0])" }

Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 3
$p = Start-Process "$env:ProgramFiles\HomeFilter\HomeFilter.exe" -ArgumentList '--uninstall --quiet --password test-password-1' -PassThru -Wait
Check 'removing HomeFilter takes the rule away' ((Rule) -eq '') (Rule)
& reg.exe load HKU\other $other | Out-Null; $left = (& reg.exe query $otherKey 2>$null) -join ' '; [gc]::Collect(); & reg.exe unload HKU\other | Out-Null
Check 'also from a person who is not signed in' ($left -notlike '*REG_SZ*') $left
Get-Content "$data\*.log" -Tail 12 -ErrorAction SilentlyContinue
exit $script:bad
