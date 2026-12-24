# Edge opens when its picture filter answers, and closes again when Edge is open but the filter doesn't answer any more.
# There is no picture filter in this Edge: the test answers in its place. ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$Programs)
$ErrorActionPreference = 'Continue'
$data = "$env:ProgramData\HomeFilter"; $api = 'http://127.0.0.1:47800'; $script:bad = 0
function Check($name, $ok, $extra = '') { if (-not $ok) { $script:bad++ }; Write-Host "$(Get-Date -Format HH:mm:ss)  $(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $extra" }
function Post($path, $body, $token) { Invoke-RestMethod "$api$path" -Method Post -Body ($body | ConvertTo-Json) -ContentType 'application/json' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 30 }
function Closed { $k = Get-Item 'HKLM:\SOFTWARE\Policies\Microsoft\Edge\URLBlocklist' -ErrorAction SilentlyContinue; [bool]($k -and @($k.GetValueNames() | ForEach-Object { $k.GetValue($_) }) -contains '*') }
function Answer { $null = Invoke-RestMethod "$api/api/ext?browser=edge&profile=test" -TimeoutSec 5 }
function Wait-For([scriptblock]$what, [int]$seconds) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $seconds) { if (& $what) { return [math]::Round($sw.Elapsed.TotalSeconds) }; Start-Sleep 2 }; return $null }

$p = Start-Process "$Programs\HomeFilter-Setup.exe" -ArgumentList '--install --quiet' -PassThru -Wait
Check 'installed' ($p.ExitCode -eq 0)
$cfg = Get-Content "$data\config.json" -Raw | ConvertFrom-Json
$null = Post '/api/setup' @{ token = $cfg.setupToken; password = 'test-password-1'; blocked = @('social') }
Check 'Edge starts closed for websites' ($null -ne (Wait-For { Closed } 60))
Answer
Check 'it opens when its picture filter answers' ($null -ne (Wait-For { -not (Closed) } 60))
Get-Process msedge -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 400
Check 'it stays open while nobody uses Edge' (-not (Closed))
$edge = "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
Start-Process $edge -ArgumentList '--no-first-run https://example.com'
Start-Sleep 20; Write-Host "Edge runs $(@(Get-Process msedge -ErrorAction SilentlyContinue).Count) programs in session $((Get-Process -Id $PID).SessionId), locked: $(@(Get-Process LogonUI -ErrorAction SilentlyContinue).Count)"
$t = Wait-For { Closed } 480
Check 'it closes when it is open and the filter does not answer' ($null -ne $t -and $t -gt 200) "after $t s"
Answer
Check 'and opens again when the filter is back' ($null -ne (Wait-For { -not (Closed) } 60))
Get-Content "$data\*.log" -Tail 12
exit $script:bad
