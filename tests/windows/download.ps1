# Downloads the setup file the way a browser does it (with the internet mark, and handed to Windows Security the way
# Chrome and Edge do) with today's virus definitions and the normal settings of a home computer. Says exactly what is flagged.
# -File: tests this file as if it came from -Url, and fails when it is flagged (every release has to pass this).
param([string]$Url, [string]$File = '', [string]$Also = '', [string]$Work = "$env:TEMP\hf-download")
$ErrorActionPreference = 'Continue'; $script:bad = 0
function Report($text, $name) {
    Write-Host "$name : $text"
    if ($env:REPORT) { $b = @{ state = 'success'; context = "download $($env:PROCESSOR_ARCHITECTURE) $name"; description = "$text".Substring(0, [Math]::Min(138, "$text".Length)) } | ConvertTo-Json
        try { $null = Invoke-RestMethod "https://api.github.com/repos/$($env:GITHUB_REPOSITORY)/statuses/$($env:GITHUB_SHA)" -Method Post -Body $b -Headers @{ Authorization = "Bearer $($env:REPORT)" } -TimeoutSec 20 } catch { "$_" } }
}
foreach ($p in @((Get-MpPreference).ExclusionPath)) { if ($p) { Remove-MpPreference -ExclusionPath $p } }
# GitHub's own program that runs this test (see run.ps1)
foreach ($a in @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -like '*\Temp\provj*' } | ForEach-Object ExecutablePath | Select-Object -Unique)) { Add-MpPreference -ExclusionPath $a, (Get-Item $a).FullName }
Set-MpPreference -DisableRealtimeMonitoring $false; Set-MpPreference -DisableIOAVProtection $false; Set-MpPreference -DisableBehaviorMonitoring $false; Set-MpPreference -DisableScriptScanning $false; Set-MpPreference -DisableArchiveScanning $false
Set-MpPreference -MAPSReporting Advanced -SubmitSamplesConsent SendSafeSamples -DisableBlockAtFirstSeen $false
$was = (Get-MpComputerStatus).AntivirusSignatureVersion
Update-MpSignature -ErrorAction SilentlyContinue
function Ready { try { (Get-MpComputerStatus -ErrorAction Stop).IoavProtectionEnabled } catch { $false } }     # (it restarts after new definitions)
for ($i = 0; $i -lt 48 -and -not (Ready); $i++) { Start-Sleep 5 }
$s = Get-MpComputerStatus; Report "$was -> $($s.AntivirusSignatureVersion) engine $($s.AMEngineVersion) realtime $($s.RealTimeProtectionEnabled) ioav $($s.IoavProtectionEnabled)" 'definitions'
& "$env:ProgramFiles\Windows Defender\MpCmdRun.exe" -ValidateMapsConnection | Out-Host; Report "exit code $LASTEXITCODE (0 = works)" 'cloud check'

Add-Type @'
using System; using System.Runtime.InteropServices;
[ComImport, Guid("73DB1241-1E85-4581-8E4F-A81E1D0F8C57"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAttachmentExecute {
  void SetClientTitle([MarshalAs(UnmanagedType.LPWStr)] string t); void SetClientGuid(ref Guid g);
  void SetLocalPath([MarshalAs(UnmanagedType.LPWStr)] string p); void SetFileName([MarshalAs(UnmanagedType.LPWStr)] string n);
  void SetSource([MarshalAs(UnmanagedType.LPWStr)] string s); void SetReferrer([MarshalAs(UnmanagedType.LPWStr)] string r);
  [PreserveSig] int CheckPolicy(); [PreserveSig] int Prompt(IntPtr h, int p, out int a); [PreserveSig] int Save(); }
public static class Browser {
  public static int Save(string path, string url) {
    var o = (IAttachmentExecute)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("4125DD96-E03A-4103-8F70-E0597D803B9C")));
    var g = new Guid("2676A9A2-D919-4FEE-9187-152100393AB2"); o.SetClientGuid(ref g); o.SetLocalPath(path); o.SetSource(url); return o.Save(); } }
'@
# one download; what Windows Security says about it
function Try-It($name, $file, [byte[]]$bytes) {
    $dir = "$Work\$([guid]::NewGuid().ToString('N').Substring(0,8))"; New-Item -ItemType Directory -Force $dir | Out-Null; $path = "$dir\$file"
    # first a plain copy without the internet mark, scanned by itself, as the installation test did
    $plain = 'blocked'; try { [IO.File]::WriteAllBytes("$dir\plain-$file", $bytes); & "$env:ProgramFiles\Windows Defender\MpCmdRun.exe" -Scan -ScanType 3 -File "$dir\plain-$file" -DisableRemediation | Out-Host; $plain = $LASTEXITCODE } catch { }
    try { [IO.File]::WriteAllBytes($path, $bytes); $code = '0x{0:X8}' -f [Browser]::Save($path, $Url) } catch { $code = $_.Exception.GetBaseException().Message }
    Start-Sleep 12
    & "$env:ProgramFiles\Windows Defender\MpCmdRun.exe" -Scan -ScanType 3 -File $path -DisableRemediation | Out-Host; $scan = $LASTEXITCODE
    $hits = @(Get-MpThreatDetection | Where-Object { "$($_.Resources)" -like "*$([IO.Path]::GetFileName($dir))*" })
    $names = @($hits | ForEach-Object { $id = $_.ThreatID; (Get-MpThreat | Where-Object ThreatID -eq $id).ThreatName } | Select-Object -Unique) -join ', '
    $parts = @($hits | ForEach-Object { $_.Resources } | ForEach-Object { $_ -replace '^.*->', '' } | Select-Object -Unique) -join ' ; '
    $flagged = $hits.Count -gt 0 -or $scan -eq 2 -or $code -ne '0x00000000'
    if ($flagged) { $script:bad++ }
    Report "$(if ($flagged) { 'FLAGGED' } else { 'clean' }) plain=$plain save=$code scan=$scan $names | $parts" $name
}
[Net.ServicePointManager]::SecurityProtocol = 'Tls12'
$exe = if ($File) { [IO.File]::ReadAllBytes($File) } else { (New-Object Net.WebClient).DownloadData($Url) }
Report ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($exe)) -replace '-').ToLower() 'file'
Try-It 'setup' 'HomeFilter-Setup.exe' $exe; $setupBad = $script:bad
if ($Also) { Try-It 'other version' 'HomeFilter-other.exe' ((New-Object Net.WebClient).DownloadData($Also)) }
# the parts inside it, each by itself
Add-Type -AssemblyName System.IO.Compression
$asm = [Reflection.Assembly]::Load($exe)
foreach ($res in $asm.GetManifestResourceNames() | Where-Object { $_ -like '*extension.zip' }) {
    $m = New-Object IO.MemoryStream; $asm.GetManifestResourceStream($res).CopyTo($m); Try-It 'extension zip' 'extension.zip' $m.ToArray()
    $zip = New-Object IO.Compression.ZipArchive($m)
    foreach ($e in $zip.Entries | Where-Object { $_.Name -like '*.js' }) { $f = New-Object IO.MemoryStream; $e.Open().CopyTo($f); Try-It "part $($e.Name)" $e.Name $f.ToArray() }
}
# the scanner was really working
Try-It 'test file (must be flagged)' 'eicar.com' ([Text.Encoding]::ASCII.GetBytes('X5O!P%@AP[4\PZX54(P^)7CC)7}$' + 'EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*'))
if ($script:bad -eq 0) { Report 'the scanner missed the test file, so this result says nothing' 'problem'; exit 1 }
if ($File -and $setupBad) { exit 1 }
exit 0
