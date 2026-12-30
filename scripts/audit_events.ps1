param(
  [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
  [int]$SinceDays = 30
)
# Read-only event log audit with recency windows (24h/7d/30d), freshness tags,
# noise classification, and recurring top lists.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s){ $out.Add($s) }
function TrimMsg($e, [int]$n){
  $m = $e.Message
  if(-not $m){ return '' }
  $m = ($m -replace '\s+',' ').Trim()
  if($m.Length -gt $n){ $m = $m.Substring(0,$n) + '...' }
  return $m
}
$now = Get-Date
if ($SinceDays -lt 1) { $SinceDays = 30 }
$since = $now.AddDays(-$SinceDays)
$since24 = $now.AddHours(-24)
$since7 = $now.AddDays(-7)
$since14 = $now.AddDays(-14)
$since30 = $now.AddDays(-30)

function Get-LogEvents([string]$logName, $levels, [datetime]$start) {
  try {
    return @(Get-WinEvent -FilterHashtable @{LogName=$logName; Level=$levels; StartTime=$start} -ErrorAction Stop)
  } catch { return @() }
}
function Get-FreshTag([datetime]$last) {
  if ($last -ge $since7) { return 'FRESH' }
  if ($last -lt $since14) { return 'STALE' }
  return 'RECENT'
}
function Test-Noise([string]$provider, [int]$id) {
  if ($provider -eq 'DistributedCOM' -and $id -eq 10016) { return $true }
  if ($provider -match 'Firewall' -and $id -eq 2042) { return $true }
  if ($provider -match '\.NET Runtime' -and $id -eq 1022) { return $true }
  return $false
}
function Count-Since($arr, [datetime]$t) {
  return @($arr | Where-Object { $_.TimeCreated -ge $t }).Count
}

W '================ LOG COVERAGE ================'
$sOld = Get-WinEvent -LogName System -Oldest -MaxEvents 1
$sNew = Get-WinEvent -LogName System -MaxEvents 1
$aOld = Get-WinEvent -LogName Application -Oldest -MaxEvents 1
$aNew = Get-WinEvent -LogName Application -MaxEvents 1
W ('System: ' + $sOld.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' .. ' + $sNew.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' oldestRec=' + $sOld.RecordId + ' newestRec=' + $sNew.RecordId)
W ('Application: ' + $aOld.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' .. ' + $aNew.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' oldestRec=' + $aOld.RecordId + ' newestRec=' + $aNew.RecordId)
W ('checked_at=' + $now.ToString('yyyy-MM-dd HH:mm:ss') + ' | detail_window_days=' + $SinceDays)

W ''
W '================ FRESHNESS WINDOWS ================'
$sysE = Get-LogEvents 'System' @(1,2) $since
$sysW = Get-LogEvents 'System' @(3) $since
$appE = Get-LogEvents 'Application' @(1,2) $since
$appW = Get-LogEvents 'Application' @(3) $since
W ('window | System err/crit | System warn | Application err/crit | Application warn')
foreach ($win in @(@{N='24h';T=$since24}, @{N='7d';T=$since7}, @{N='30d';T=$since30})) {
  W ('  ' + $win.N.PadRight(5) + ' | ' + (Count-Since $sysE $win.T) + ' | ' + (Count-Since $sysW $win.T) + ' | ' + (Count-Since $appE $win.T) + ' | ' + (Count-Since $appW $win.T))
}
if ($SinceDays -lt 30) { W ('  note: 30d counts are limited to the loaded ' + $SinceDays + 'd window') }

W ''
W '================ BLUESCREEN / CRASH HISTORY (full log) ================'
$bc = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001} -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match 'WER-SystemErrorReporting|BugCheck' } | Sort-Object TimeCreated)
if($bc.Count -gt 0){
  W ('BugCheck 1001 events: ' + $bc.Count)
  foreach($e in ($bc | Select-Object -Last 20)){
    W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | ' + (TrimMsg $e 300))
  }
} else { W 'BugCheck 1001 events: none in System log' }
$kp = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=41,6008} -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match 'Kernel-Power|EventLog' } | Sort-Object TimeCreated)
if($kp.Count -gt 0){
  W ('Kernel-Power 41 / 6008 events: ' + $kp.Count)
  foreach($e in ($kp | Select-Object -Last 20)){ W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | id=' + $e.Id + ' | ' + (TrimMsg $e 160)) }
} else { W 'Kernel-Power 41 / 6008: none' }
W ''
W '--- Minidump / LiveKernel / WER file counts (detailed parsing: audit_minidumps.ps1) ---'
foreach($p in 'C:\Windows\Minidump','C:\Windows\LiveKernelReports','C:\ProgramData\Microsoft\Windows\WER\ReportQueue','C:\ProgramData\Microsoft\Windows\WER\ReportArchive'){
  if(Test-Path -LiteralPath $p){
    $fs = @(Get-ChildItem -LiteralPath $p -Recurse -File -ErrorAction SilentlyContinue)
    $last = @($fs | Sort-Object LastWriteTime | Select-Object -Last 1)
    W ('  ' + $p + ': ' + $fs.Count + ' files' + $(if ($last.Count -gt 0) { ' | newest=' + $last[0].LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') } else { '' }))
  } else { W ('  ' + $p + ': not found') }
}
$md = Get-Item -LiteralPath 'C:\Windows\MEMORY.DMP' -ErrorAction SilentlyContinue
if($md){ W ('  MEMORY.DMP: ' + $md.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $md.Length + ' bytes') } else { W '  MEMORY.DMP: none' }

W ''
W ('================ LIVE KERNEL / USBXHCI-OPERATIONAL (last ' + $SinceDays + 'd) ================')
$usbLogs = @(Get-WinEvent -ListLog '*USBXHCI*' -ErrorAction SilentlyContinue | ForEach-Object { $_.LogName })
if ($usbLogs.Count -eq 0) { W '  USBXHCI operational log not found' }
foreach ($ul in $usbLogs) {
  $uev = @()
  try { $uev = @(Get-WinEvent -FilterHashtable @{LogName=$ul; Id=50; StartTime=$since} -ErrorAction Stop) } catch { }
  W ('  log=' + $ul + ' | id50_count=' + $uev.Count)
  if ($uev.Count -gt 0) {
    $byDay = $uev | Group-Object { $_.TimeCreated.ToString('yyyy-MM-dd') } | Sort-Object Name
    foreach ($g in $byDay) { W ('    ' + $g.Name + ': ' + $g.Count) }
    foreach ($e in @($uev | Sort-Object TimeCreated | Select-Object -Last 5)) {
      W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + (TrimMsg $e 240))
    }
  }
}

W ''
W ('================ SYSTEM ERRORS/CRITICAL (last ' + $SinceDays + 'd) ================')
W ('total system errors/critical in window: ' + $sysE.Count)
$grp = $sysE | Group-Object { $_.ProviderName + ' | id=' + $_.Id + ' | lvl=' + $_.Level } | Sort-Object Count -Descending
foreach($g in ($grp | Select-Object -First 40)){
  $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  $kind = if (Test-Noise $first.ProviderName $first.Id) { 'NOISE' } else { 'SIGNAL' }
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $kind + ' | ' + (Get-FreshTag $last.TimeCreated) + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $last 170))
}

W ''
W '================ FRESH & RECURRING (noise excluded, count >= 3) ================'
function Write-Recurring([string]$title, $events, [int]$minCount) {
  W ('--- ' + $title + ' ---')
  $groups = @($events | Where-Object { -not (Test-Noise $_.ProviderName $_.Id) } | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Where-Object { $_.Count -ge $minCount } | Sort-Object Count -Descending | Select-Object -First 10)
  if ($groups.Count -eq 0) { W '  none'; return }
  foreach ($g in $groups) {
    $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
    $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
    W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + (Get-FreshTag $last.TimeCreated) + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $last 170))
  }
}
Write-Recurring '7d recurring' @($sysE | Where-Object { $_.TimeCreated -ge $since7 }) 3
Write-Recurring '30d recurring' @($sysE | Where-Object { $_.TimeCreated -ge $since30 }) 3
Write-Recurring 'Application 7d recurring' @($appE | Where-Object { $_.TimeCreated -ge $since7 }) 3

W ''
W ('================ SYSTEM WARNINGS (LEVEL 3, last ' + $SinceDays + 'd) ================')
W ('total system warnings in window: ' + $sysW.Count)
$grpW = $sysW | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Sort-Object Count -Descending
foreach($g in ($grpW | Select-Object -First 40)){
  $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  $kind = if (Test-Noise $first.ProviderName $first.Id) { 'NOISE' } else { 'SIGNAL' }
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $kind + ' | ' + (Get-FreshTag $last.TimeCreated) + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $last 170))
}

W ''
W ('================ DISK / STORAGE / WHEA DETAIL (last ' + $SinceDays + 'd) ================')
$providers = @('disk','storahci','stornvme','volmgr','Ntfs','partmgr','Microsoft-Windows-WHEA-Logger','Microsoft-Windows-StorPort')
$diskEv = @()
try {
  $diskEv = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$since; ProviderName=$providers} -ErrorAction Stop)
} catch {
  $diskEv = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$since} -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match '^(disk|storahci|stornvme|volmgr|Ntfs|partmgr|Microsoft-Windows-WHEA-Logger|Microsoft-Windows-StorPort)' })
}
W ('disk/storage/WHEA events in window (all levels): ' + $diskEv.Count)
foreach($g in ($diskEv | Group-Object { $_.ProviderName + ' | id=' + $_.Id + ' | lvl=' + $_.Level } | Sort-Object Count -Descending)){
  $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + (Get-FreshTag $last.TimeCreated) + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $last 180))
}
W ''
W '--- disk 153 / storahci / WHEA by date and disk number ---'
$d153 = @($diskEv | Where-Object { $_.ProviderName -eq 'disk' -and $_.Id -eq 153 })
if($d153.Count -gt 0){
  W ('disk 153 retry events: ' + $d153.Count)
  $byDay = $d153 | Group-Object { $_.TimeCreated.ToString('yyyy-MM-dd') } | Sort-Object Name
  foreach($g in $byDay){
    $disks = @()
    foreach($e in $g.Group){ $m = $e.Message; if($m -match '(?:\u0434\u0438\u0441\u043a|Disk)\s+(\d+)'){ $disks += $Matches[1] } }
    $dk = ($disks | Group-Object | ForEach-Object { $_.Name + 'x' + $_.Count }) -join ','
    W ('  ' + $g.Name + ': ' + $g.Count + ' events | diskNums=' + $dk)
  }
  W ''
  W '  last 5 disk 153 samples:'
  foreach($e in ($d153 | Sort-Object TimeCreated | Select-Object -Last 5)){ W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + (TrimMsg $e 200)) }
} else { W 'disk 153 retry events: none in window' }
W ''
W '--- WHEA-Logger all events in window ---'
$whea = @($diskEv | Where-Object { $_.ProviderName -match 'WHEA' })
if($whea.Count -gt 0){
  foreach($e in ($whea | Sort-Object TimeCreated)){ W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | id=' + $e.Id + ' | lvl=' + $e.LevelDisplayName + ' | ' + (TrimMsg $e 90)) }
} else { W '  none' }
W ''
W '--- physical disks mapping ---'
$pd = Get-CimInstance Win32_DiskDrive
foreach($d in $pd){ W ('  Index=' + $d.Index + ' | ' + $d.Model + ' | ' + $d.InterfaceType + ' | ' + $d.Size + ' | PNP=' + $d.PNPDeviceID) }
$part = Get-CimInstance Win32_DiskDriveToDiskPartition
$ld = Get-CimInstance Win32_LogicalDiskToPartition
$parts = Get-CimInstance Win32_DiskPartition
$lds = Get-CimInstance Win32_LogicalDisk
foreach($l in $lds){
  $got = ''
  foreach($x in $ld){ if($x.Dependent.DeviceID -eq $l.DeviceID){ $got = $x.Antecedent.DeviceID } }
  W ('  ' + $l.DeviceID + ' | ' + $l.VolumeName + ' | size=' + $l.Size + ' | ' + $got)
}
foreach($p in $parts){
  $disk = ''
  foreach($x in $part){ if($x.Dependent.DeviceID -eq $p.DeviceID){ $disk = $x.Antecedent.DeviceID } }
  W ('  ' + $p.DeviceID + ' | ' + $p.Type + ' | ' + $p.Size + ' | ' + $disk)
}

W ''
W ('================ DCOM DETAIL (last ' + $SinceDays + 'd) ================')
$dcom = @($sysE | Where-Object { $_.ProviderName -match 'DistributedCOM' })
W ('DCOM errors total: ' + $dcom.Count)
foreach($g in ($dcom | Group-Object Id | Sort-Object Count -Descending)){
  W ('  id=' + $g.Name + ': ' + $g.Count)
  foreach($e in ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)){ W ('    sample: ' + (TrimMsg $e 320)) }
}
$clsid = @{}
foreach($e in $dcom){
  $m = $e.Message
  if($m -match 'CLSID\s*\{([0-9A-Fa-f-]+)\}'){ $c = $Matches[1] } else { continue }
  $app = ''
  if($m -match 'APPID\s*\{([0-9A-Fa-f-]+)\}'){ $app = $Matches[1] }
  $key = $c + '|' + $app
  if(-not $clsid.ContainsKey($key)){ $clsid[$key] = @{ N=0; First=$e.TimeCreated; Last=$e.TimeCreated } }
  $clsid[$key].N++
  if($e.TimeCreated -lt $clsid[$key].First){ $clsid[$key].First = $e.TimeCreated }
  if($e.TimeCreated -gt $clsid[$key].Last){ $clsid[$key].Last = $e.TimeCreated }
}
W '  DCOM by CLSID/APPID:'
foreach($k in ($clsid.Keys | Sort-Object { $clsid[$_].N } -Descending)){
  $c = ($k -split '\|')[0]
  $nm = ''
  $rk = 'Registry::HKEY_CLASSES_ROOT\CLSID\{' + $c + '}'
  if(Test-Path -LiteralPath $rk){
    $nm = (Get-ItemProperty -LiteralPath $rk -ErrorAction SilentlyContinue).'(default)'
    $ls = (Get-ItemProperty -LiteralPath ($rk + '\LocalServer32') -ErrorAction SilentlyContinue).'(default)'
    if($ls){ $nm = $nm + ' | ' + $ls }
  }
  W ('    ' + $clsid[$k].N + 'x | ' + $k + ' | name=' + $nm + ' | ' + $clsid[$k].First.ToString('yyyy-MM-dd') + ' .. ' + $clsid[$k].Last.ToString('yyyy-MM-dd'))
}

W ''
W ('================ SCHANNEL / FIREWALL / SCM (last ' + $SinceDays + 'd) ================')
foreach($pr in 'Schannel','Microsoft-Windows-Windows Firewall With Advanced Security','Service Control Manager','volsnap','Microsoft-Windows-DeviceAssociationService','Microsoft-Windows-WindowsUpdateClient'){
  $x = @($sysE | Where-Object { $_.ProviderName -eq $pr })
  $xw = @($sysW | Where-Object { $_.ProviderName -eq $pr })
  W ('--- ' + $pr + ': errors=' + $x.Count + ' warnings=' + $xw.Count)
  $all = @($x) + @($xw)
  foreach($g in ($all | Group-Object Id | Sort-Object Count -Descending | Select-Object -First 8)){
    $f = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
    $l = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
    W ('    id=' + $g.Name + ': ' + $g.Count + 'x | ' + $f.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $l.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $f 200))
  }
}

W ''
W ('================ APPLICATION ERRORS (last ' + $SinceDays + 'd) ================')
W ('total application errors/critical in window: ' + $appE.Count)
foreach($g in ($appE | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Sort-Object Count -Descending | Select-Object -First 30)){
  $f = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $l = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  $kind = if (Test-Noise $f.ProviderName $f.Id) { 'NOISE' } else { 'SIGNAL' }
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $kind + ' | ' + (Get-FreshTag $l.TimeCreated) + ' | ' + $f.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $l.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $l 170))
}
W ''
W '--- Application Error/Hang by exe ---'
$crash = @($appE | Where-Object { $_.ProviderName -in 'Application Error','Application Hang','Windows Error Reporting','.NET Runtime','Microsoft-Windows-Application Error' })
$byExe = @{}
foreach($e in $crash){
  $m = $e.Message
  $exe = ''
  if($e.ProviderName -eq 'Application Error' -and $m -match '^\u0418\u043c\u044f \u0441\u0431\u043e\u0439\u043d\u043e\u0433\u043e \u043f\u0440\u0438\u043b\u043e\u0436\u0435\u043d\u0438\u044f:\s*([^,]+)' ){ $exe = $Matches[1] }
  elseif($e.ProviderName -eq 'Application Error' -and $m -match '^Faulting application name:\s*([^,]+)'){ $exe = $Matches[1] }
  elseif($m -match '([\w\-\.]+\.exe)'){ $exe = $Matches[1] }
  if(-not $exe){ $exe = '(unknown)' }
  $key = $e.ProviderName + ' | ' + $exe
  if(-not $byExe.ContainsKey($key)){ $byExe[$key] = @{ N=0; First=$e.TimeCreated; Last=$e.TimeCreated; Sample=(TrimMsg $e 150) } }
  $byExe[$key].N++
  if($e.TimeCreated -lt $byExe[$key].First){ $byExe[$key].First = $e.TimeCreated }
  if($e.TimeCreated -gt $byExe[$key].Last){ $byExe[$key].Last = $e.TimeCreated }
}
foreach($k in ($byExe.Keys | Sort-Object { $byExe[$_].N } -Descending)){
  W ('  ' + $byExe[$k].N + 'x | ' + $k + ' | ' + (Get-FreshTag $byExe[$k].Last) + ' | ' + $byExe[$k].First.ToString('yyyy-MM-dd') + ' .. ' + $byExe[$k].Last.ToString('yyyy-MM-dd'))
  W ('      ' + $byExe[$k].Sample)
}

W ''
W ('================ APPLICATION WARNINGS (last ' + $SinceDays + 'd) ================')
W ('total application warnings in window: ' + $appW.Count)
foreach($g in ($appW | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Sort-Object Count -Descending | Select-Object -First 20)){
  $f = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $l = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  $kind = if (Test-Noise $f.ProviderName $f.Id) { 'NOISE' } else { 'SIGNAL' }
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $kind + ' | ' + (Get-FreshTag $l.TimeCreated) + ' | ' + $f.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $l.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $l 170))
}

$outPath = Join-Path $OutDir 'events_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
