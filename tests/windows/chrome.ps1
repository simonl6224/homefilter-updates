# After a normal setup, a real Chrome gets the picture filter from Google's store by itself, and it answers HomeFilter.
# ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$Programs)
$ErrorActionPreference = 'Continue'
$data = "$env:ProgramData\HomeFilter"; $api = 'http://127.0.0.1:47800'; $id = 'cbmidoipnhmaploadbgkggpkkeheobpf'; $script:bad = 0
function Check($name, $ok, $extra = '') { if (-not $ok) { $script:bad++ }; Write-Host "$(Get-Date -Format HH:mm:ss)  $(if ($ok) { 'PASS' } else { 'FAIL' })  $name  $extra" }
function Post($path, $body, $token) { Invoke-RestMethod "$api$path" -Method Post -Body ($body | ConvertTo-Json) -ContentType 'application/json' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 30 }
function Wait-For([scriptblock]$what, [int]$seconds) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.Elapsed.TotalSeconds -lt $seconds) { if (& $what) { return [math]::Round($sw.Elapsed.TotalSeconds) }; Start-Sleep 2 }; return $null }
function Forced { $k = Get-Item 'HKLM:\SOFTWARE\Policies\Google\Chrome\ExtensionInstallForcelist' -ErrorAction SilentlyContinue; if ($k) { @($k.GetValueNames() | ForEach-Object { $k.GetValue($_) }) } else { @() } }

$chrome = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
Check 'Chrome is on this computer' (Test-Path $chrome) (Get-Item $chrome -ErrorAction SilentlyContinue).VersionInfo.ProductVersion
Check 'this is a home computer, not one managed by a company' (-not (Get-CimInstance Win32_ComputerSystem).PartOfDomain)
$p = Start-Process "$Programs\HomeFilter-Setup.exe" -ArgumentList '--install --quiet' -PassThru -Wait
Check 'installed' ($p.ExitCode -eq 0)
$cfg = Get-Content "$data\config.json" -Raw | ConvertFrom-Json
$token = (Post '/api/setup' @{ token = $cfg.setupToken; password = 'test-password-1'; blocked = @('social') }).token
function Seen { $s = (Invoke-RestMethod "$api/api/admin/state" -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 20).browsers; $null -ne $s.seen.chrome -and $s.seen.chrome -lt 60 }
Check 'the setup tells Chrome to get it, without anybody typing its ID' ($null -ne (Wait-For { "$(Forced)" -like "*$id;*" } 60)) "$(Forced)"
Check 'it does not answer before Chrome opens' (-not (Seen))
Start-Process $chrome -ArgumentList '--no-first-run --no-default-browser-check https://example.com'
$t = Wait-For { Seen } 240
Check 'the picture filter installs itself and answers' ($null -ne $t) "after $t s"
$dir = Get-ChildItem "$env:LOCALAPPDATA\Google\Chrome\User Data\*\Extensions\$id\*" -Directory -ErrorAction SilentlyContinue
Check 'Chrome has it from the store' ($null -ne $dir) "$($dir.Name)"
Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 3
$p = Start-Process "$env:ProgramFiles\HomeFilter\HomeFilter.exe" -ArgumentList '--uninstall --quiet --password test-password-1' -PassThru -Wait
Check 'removing HomeFilter lets it go' ("$(Forced)" -notlike "*$id*") "$(Forced)"
Get-Content "$data\*.log" -Tail 12 -ErrorAction SilentlyContinue
exit $script:bad
