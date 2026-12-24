# What Windows Security (normal settings) does with HomeFilter after it's installed from a file that was downloaded with a
# browser. The setup file itself lies in an excluded folder here, so that only the installed copy is judged.
# ONLY for a throw-away Windows computer.
param([Parameter(Mandatory)][string]$File, [string]$Name = 'setup', [switch]$Trust)
$ErrorActionPreference = 'Continue'
function Report($text, $what) {
    Write-Host "$(Get-Date -Format HH:mm:ss)  ${what}: $text"
    if ($env:REPORT) { $b = @{ state = 'success'; context = "installed $($env:PROCESSOR_ARCHITECTURE) $Name $what"; description = "$text".Substring(0, [Math]::Min(138, "$text".Length)) } | ConvertTo-Json
        try { $null = Invoke-RestMethod "https://api.github.com/repos/$($env:GITHUB_REPOSITORY)/statuses/$($env:GITHUB_SHA)" -Method Post -Body $b -Headers @{ Authorization = "Bearer $($env:REPORT)" } -TimeoutSec 20 } catch { "$_" } }
}
foreach ($p in @((Get-MpPreference).ExclusionPath)) { if ($p) { Remove-MpPreference -ExclusionPath $p } }
foreach ($a in @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -like '*\Temp\provj*' } | ForEach-Object ExecutablePath | Select-Object -Unique)) { Add-MpPreference -ExclusionPath $a, (Get-Item $a).FullName }
Set-MpPreference -DisableRealtimeMonitoring $false; Set-MpPreference -DisableIOAVProtection $false; Set-MpPreference -DisableBehaviorMonitoring $false; Set-MpPreference -DisableScriptScanning $false; Set-MpPreference -DisableArchiveScanning $false
Set-MpPreference -MAPSReporting Advanced -SubmitSamplesConsent SendSafeSamples -DisableBlockAtFirstSeen $false
Update-MpSignature -ErrorAction SilentlyContinue
function Ready { try { $s = Get-MpComputerStatus -ErrorAction Stop; $s.IoavProtectionEnabled -and $s.RealTimeProtectionEnabled } catch { $false } }
for ($i = 0; $i -lt 48 -and -not (Ready); $i++) { Start-Sleep 5 }
$ready = Ready; Report "ready $ready, $((Get-MpComputerStatus).AntivirusSignatureVersion)" 'scanner'

$from = "$env:TEMP\hf-from"; New-Item -ItemType Directory -Force $from | Out-Null; Add-MpPreference -ExclusionPath $from
# -Trust: the owner told Windows Security not to check HomeFilter's own folder (only that one; its data folder is still checked)
if ($Trust) { New-Item -ItemType Directory -Force "$env:ProgramFiles\HomeFilter" | Out-Null; Add-MpPreference -ExclusionPath "$env:ProgramFiles\HomeFilter" }
$setup = "$from\HomeFilter-Setup.exe"; Copy-Item $File $setup
# the mark a browser puts on a download
Set-Content -Path $setup -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3`r`nHostUrl=https://raw.githubusercontent.com/simonl6224/homefilter-updates/main/HomeFilter-Setup.exe"
# (started directly: otherwise Windows asks "do you want to run this file?", and nobody is here to click Run)
$info = New-Object Diagnostics.ProcessStartInfo $setup, '--install --quiet'; $info.UseShellExecute = $false
$p = [Diagnostics.Process]::Start($info); $null = $p.WaitForExit(240000)
$exe = "$env:ProgramFiles\HomeFilter\HomeFilter.exe"
Report "code $($p.ExitCode), marked: $([bool](Get-Item $exe -Stream Zone.Identifier -ErrorAction SilentlyContinue))" 'installed'
function Hits { @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { "$($_.Resources)" -match 'HomeFilter' }) }
# with -Trust it has to stay for longer, while it is used
for ($i = 0; $i -lt $(if ($Trust) { 48 } else { 18 }) -and (Hits).Count -eq 0; $i++) {
    Start-Sleep 10; if ($Trust) { Clear-DnsClientCache; $a = try { [Net.Dns]::GetHostAddresses('bet365.com') | ForEach-Object { "$_" } } catch { }; if ($i -gt 6 -and "$a" -notmatch '127\.53\.80\.1') { $missed++ } }
}
if ($Trust) { Report "a harmful website was not blocked $([int]$missed) times of 41" 'filtering'; Restart-Service HomeFilter -Force; Start-Sleep 30 }
& "$env:ProgramFiles\Windows Defender\MpCmdRun.exe" -Scan -ScanType 3 -File "$env:ProgramFiles\HomeFilter" -DisableRemediation | Out-Host; $scan = $LASTEXITCODE
Start-Sleep 10; $hits = Hits
$names = @($hits | ForEach-Object { $id = $_.ThreatID; (Get-MpThreat | Where-Object ThreatID -eq $id).ThreatName } | Select-Object -Unique) -join ', '
$still = Test-Path $exe
$runs = try { (Invoke-RestMethod 'http://127.0.0.1:47800/api/ping' -TimeoutSec 5).ok } catch { $false }
$flagged = $hits.Count -gt 0 -or $scan -eq 2 -or -not $still
Report "$(if ($flagged) { 'FLAGGED' } else { 'clean' }) scan=$scan file there=$still runs=$runs $names" 'result'
$hits | ForEach-Object { Write-Host "$($_.Resources)" }
if ($missed -or $flagged -or -not $runs -or -not $ready) { exit 1 }
