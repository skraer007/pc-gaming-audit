param(
  [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
$ErrorActionPreference = 'SilentlyContinue'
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

W '================ LOG COVERAGE ================'
$sOld = Get-WinEvent -LogName System -Oldest -MaxEvents 1
$sNew = Get-WinEvent -LogName System -MaxEvents 1
$aOld = Get-WinEvent -LogName Application -Oldest -MaxEvents 1
$aNew = Get-WinEvent -LogName Application -MaxEvents 1
W ('System: ' + $sOld.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' .. ' + $sNew.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' oldestRec=' + $sOld.RecordId + ' newestRec=' + $sNew.RecordId)
W ('Application: ' + $aOld.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' .. ' + $aNew.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' oldestRec=' + $aOld.RecordId + ' newestRec=' + $aNew.RecordId)

W ''
W '================ BLUESCREEN / CRASH HISTORY ================'
$bc = Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001} | Where-Object { $_.ProviderName -match 'WER-SystemErrorReporting|BugCheck' }
if($bc){
  W ('BugCheck 1001 events: ' + $bc.Count)
  foreach($e in ($bc | Sort-Object TimeCreated)){
    W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | ' + (TrimMsg $e 300))
  }
} else { W 'BugCheck 1001 events: none in System log' }
$kp = Get-WinEvent -FilterHashtable @{LogName='System'; Id=41,6008} | Where-Object { $_.ProviderName -match 'Kernel-Power|EventLog' }
if($kp){
  W ('Kernel-Power 41 / 6008 events: ' + $kp.Count)
  foreach($e in ($kp | Sort-Object TimeCreated)){ W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | id=' + $e.Id + ' | ' + (TrimMsg $e 160)) }
} else { W 'Kernel-Power 41 / 6008: none' }
W ''
W '--- Minidump files ---'
foreach($p in 'C:\Windows\Minidump','C:\Windows\LiveKernelReports'){
  if(Test-Path -LiteralPath $p){
    $fs = Get-ChildItem -LiteralPath $p -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime
    W ('  ' + $p + ': ' + $fs.Count + ' files')
    foreach($f in ($fs | Select-Object -Last 30)){ W ('    ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $f.Length + ' | ' + $f.FullName) }
  } else { W ('  ' + $p + ': not found') }
}
$md = Get-Item -LiteralPath 'C:\Windows\MEMORY.DMP' -ErrorAction SilentlyContinue
if($md){ W ('  MEMORY.DMP: ' + $md.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $md.Length + ' bytes') } else { W '  MEMORY.DMP: none' }
W ''
W '--- WER Kernel reports ---'
$wer = 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive'
if(Test-Path -LiteralPath $wer){
  $k = Get-ChildItem -LiteralPath $wer -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'Kernel|BlueScreen|LiveKernel' } | Sort-Object LastWriteTime
  W ('  Kernel-related WER folders: ' + $k.Count)
  foreach($d in ($k | Select-Object -Last 30)){ W ('    ' + $d.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $d.Name) }
} else { W '  WER ReportArchive not found' }

W ''
W '================ SYSTEM EVENTS (LEVELS 1-2) ================'
$sysE = Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2}
W ('total system errors/critical: ' + $sysE.Count)
$grp = $sysE | Group-Object { $_.ProviderName + ' | id=' + $_.Id + ' | lvl=' + $_.Level } | Sort-Object Count -Descending
foreach($g in ($grp | Select-Object -First 40)){
  $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $first 170))
}
W ''
W '================ SYSTEM WARNINGS (LEVEL 3) ================'
$sysW = Get-WinEvent -FilterHashtable @{LogName='System'; Level=3}
W ('total system warnings: ' + $sysW.Count)
$grpW = $sysW | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Sort-Object Count -Descending
foreach($g in ($grpW | Select-Object -First 40)){
  $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $first 170))
}
W ''
W '================ DISK / STORAGE / WHEA DETAIL ================'
$diskEv = Get-WinEvent -FilterHashtable @{LogName='System'} | Where-Object { $_.ProviderName -match '^(disk|storahci|stornvme|volmgr|Ntfs|partmgr|Microsoft-Windows-WHEA-Logger|Microsoft-Windows-StorPort)' }
W ('disk/storage/WHEA total events (all levels): ' + $diskEv.Count)
foreach($g in ($diskEv | Group-Object { $_.ProviderName + ' | id=' + $_.Id + ' | lvl=' + $_.Level } | Sort-Object Count -Descending)){
  $first = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $last = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $first.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $last.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $first 180))
}
W ''
W '--- disk 153 / storahci / WHEA by date and disk number ---'
$d153 = $diskEv | Where-Object { $_.ProviderName -eq 'disk' -and $_.Id -eq 153 }
if($d153){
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
} else { W 'disk 153 retry events: none' }
W ''
W '--- WHEA-Logger all events ---'
$whea = $diskEv | Where-Object { $_.ProviderName -match 'WHEA' }
if($whea){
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
W '================ DCOM DETAIL ================'
$dcom = $sysE | Where-Object { $_.ProviderName -match 'DistributedCOM' }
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
W '================ SCHANNEL / FIREWALL / SCM ================'
foreach($pr in 'Schannel','Microsoft-Windows-Windows Firewall With Advanced Security','Service Control Manager','volsnap','Microsoft-Windows-DeviceAssociationService','Microsoft-Windows-WindowsUpdateClient'){
  $x = $sysE | Where-Object { $_.ProviderName -eq $pr }
  $xw = $sysW | Where-Object { $_.ProviderName -eq $pr }
  W ('--- ' + $pr + ': errors=' + $x.Count + ' warnings=' + $xw.Count)
  $all = @($x) + @($xw)
  foreach($g in ($all | Group-Object Id | Sort-Object Count -Descending | Select-Object -First 8)){
    $f = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
    W ('    id=' + $g.Name + ': ' + $g.Count + 'x | ' + $f.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $f 200))
  }
}

W ''
W '================ APPLICATION ERRORS ================'
$appE = Get-WinEvent -FilterHashtable @{LogName='Application'; Level=1,2}
W ('total application errors/critical: ' + $appE.Count)
foreach($g in ($appE | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Sort-Object Count -Descending | Select-Object -First 30)){
  $f = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $l = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $f.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $l.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $f 170))
}
W ''
W '--- Application Error/Hang by exe ---'
$crash = $appE | Where-Object { $_.ProviderName -in 'Application Error','Application Hang','Windows Error Reporting','.NET Runtime','Microsoft-Windows-Application Error' }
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
  W ('  ' + $byExe[$k].N + 'x | ' + $k + ' | ' + $byExe[$k].First.ToString('yyyy-MM-dd') + ' .. ' + $byExe[$k].Last.ToString('yyyy-MM-dd'))
  W ('      ' + $byExe[$k].Sample)
}

W ''
W '================ APPLICATION WARNINGS ================'
$appW = Get-WinEvent -FilterHashtable @{LogName='Application'; Level=3}
W ('total application warnings: ' + $appW.Count)
foreach($g in ($appW | Group-Object { $_.ProviderName + ' | id=' + $_.Id } | Sort-Object Count -Descending | Select-Object -First 20)){
  $f = ($g.Group | Sort-Object TimeCreated | Select-Object -First 1)
  $l = ($g.Group | Sort-Object TimeCreated | Select-Object -Last 1)
  W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $f.TimeCreated.ToString('yyyy-MM-dd') + ' .. ' + $l.TimeCreated.ToString('yyyy-MM-dd') + ' | ' + (TrimMsg $f 170))
}

$outPath = Join-Path $OutDir 'events_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
