# HomeFilter updates itself: a good version must install by itself, a broken one must be undone and not tried again.
# Uses builds made for this test, which look for updates on this computer. ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$Programs)
$ErrorActionPreference = 'Continue'
$env:Path += ';C:\Program Files\Git\usr\bin'
$data = "$env:ProgramData\HomeFilter"; $api = 'http://127.0.0.1:47800'; $password = 'test-password-1'; $script:bad = 0
function Check($name, $ok, $extra = '') { if (-not $ok) { $script:bad++ }; Write-Host "$(Get-Date -Format HH:mm:ss)  $(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $extra" }
function Post($path, $body, $token) { Invoke-RestMethod "$api$path" -Method Post -Body ($body | ConvertTo-Json) -ContentType 'application/json' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 100 }
function Version { try { (Invoke-RestMethod "$api/api/ping" -TimeoutSec 3).version } catch { '' } }
function Filters { try { (Resolve-DnsName check.homefilter.test -Type A -DnsOnly -ErrorAction Stop).IPAddress -contains '127.0.0.1' } catch { $false } }
function SignIn { (Post '/api/login' @{ password = $password }).token }

$page = "$env:TEMP\page"; $key = "$env:TEMP\key.pem"; mkdir $page -Force | Out-Null
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out $key 2>$null
$web = Start-Process python -ArgumentList "-m http.server 8099 --bind 127.0.0.1 --directory `"$page`"" -PassThru -WindowStyle Hidden
function Offer($file, $version) { python tools\seal-update.py "$Programs\$file" $version $key $page }

$p = Start-Process "$Programs\update-base.exe" -ArgumentList '--install --quiet' -PassThru -Wait
Check 'the version to start from is installed' ($p.ExitCode -eq 0) (Version)
python -c "import subprocess,base64;m=subprocess.check_output(['openssl','rsa','-in',r'$key','-noout','-modulus'],text=True).strip().split('=')[1];print(base64.b64encode(bytes.fromhex(m)).decode())" | Out-File "$data\update-test-key.txt" -Encoding ascii
$cfg = Get-Content "$data\config.json" -Raw | ConvertFrom-Json
$token = (Post '/api/setup' @{ token = $cfg.setupToken; password = $password; blocked = @('social') }).token
Post '/api/admin/sites' @{ block = @('mysite.org') } $token | Out-Null
$base = Version

Offer 'update-good.exe' '9.9.8'
$sw = [Diagnostics.Stopwatch]::StartNew(); $gap = 0
Post '/api/admin/update' @{ check = $true; install = $true } $token | Out-Null
while ($sw.Elapsed.TotalSeconds -lt 180 -and (Version) -ne '9.9.8') { if (-not (Resolve-DnsName example.com -Type A -DnsOnly -ErrorAction SilentlyContinue)) { $gap++ }; Clear-DnsClientCache; Start-Sleep -Milliseconds 500 }
Check 'a new version installs itself' ((Version) -eq '9.9.8') "from $base to $(Version) after $([math]::Round($sw.Elapsed.TotalSeconds)) s"
Check 'the internet stays on during the update' ($gap -le 4) "$gap lookups failed"
for ($i = 0; $i -lt 90; $i++) { $s = Get-Content "$data\update-state.json" -Raw | ConvertFrom-Json; if (-not $s.trying) { break }; Start-Sleep 1 }
Check 'HomeFilter knows that it worked' (-not $s.trying -and -not $s.failed) ($s | ConvertTo-Json -Compress)
$token = SignIn
Check 'password and rules are kept, and it filters' ($token -and (Filters) -and @((Resolve-DnsName mysite.org -Type A -DnsOnly).IPAddress | Where-Object { $_ -in '192.0.2.53', '127.53.80.1' }).Count)

Offer 'update-broken.exe' '9.9.9'
Post '/api/admin/update' @{ check = $true; install = $true } $token | Out-Null
for ($i = 0; $i -lt 240; $i++) { $s = Get-Content "$data\update-state.json" -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json; if ($s.failed) { break }; Start-Sleep 1 }
Check 'a broken version is undone' ((Version) -eq '9.9.8' -and (Filters)) "$(Version) after $i s"
Check 'and is not tried again' ($s.failed -eq '9.9.9' -and -not $s.trying)
Check 'the internet works' ([bool](Resolve-DnsName example.com -Type A -DnsOnly -ErrorAction SilentlyContinue))
Check 'Windows Security has nothing against it' (@(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { "$($_.Resources) $($_.ProcessName)" -match 'HomeFilter(Guard|-Setup)?\.exe|\\(Program Files|ProgramData)\\HomeFilter\\|update-(base|good|broken)\.exe' }).Count -eq 0)
$web | Stop-Process -Force
if ($script:bad) { Get-Content "$data\homefilter.log" -Tail 60 -ErrorAction SilentlyContinue; Get-ChildItem $data | Out-String; exit 1 }
