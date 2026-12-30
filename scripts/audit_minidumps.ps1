param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [int]$SinceDays = 30,
    [int]$TimelineMinutes = 2,
    [string]$MinidumpDir = 'C:\Windows\Minidump',
    [string[]]$WerRoots = @('C:\ProgramData\Microsoft\Windows\WER\ReportQueue', 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive'),
    [switch]$NoArchiveWer
)
# Read-only: crash dumps, BugCheck/Kernel-Power events, WER ReportQueue + ReportArchive
# (LiveKernelEvent / AppCrash), USBXHCI-Operational ID 50, and a small correlation timeline.
$WerRoots = @($WerRoots | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

$names = @{
    0x0A = 'IRQL_NOT_LESS_OR_EQUAL'; 0x1A = 'MEMORY_MANAGEMENT'; 0x1E = 'KMODE_EXCEPTION_NOT_HANDLED';
    0x3B = 'SYSTEM_SERVICE_EXCEPTION'; 0x50 = 'PAGE_FAULT_IN_NONPAGED_AREA'; 0x7E = 'SYSTEM_THREAD_EXCEPTION_NOT_HANDLED';
    0x8E = 'KERNEL_MODE_EXCEPTION_NOT_HANDLED'; 0x9F = 'DRIVER_POWER_STATE_FAILURE'; 0x101 = 'CLOCK_WATCHDOG_TIMEOUT';
    0x116 = 'VIDEO_TDR_FAILURE'; 0x119 = 'VIDEO_SCHEDULER_INTERNAL_ERROR'; 0x124 = 'WHEA_UNCORRECTABLE_ERROR';
    0x133 = 'DPC_WATCHDOG_VIOLATION'; 0x139 = 'KERNEL_SECURITY_CHECK_FAILURE'; 0xD1 = 'DRIVER_IRQL_NOT_LESS_OR_EQUAL';
    0xEF = 'CRITICAL_PROCESS_DIED'; 0xC2 = 'BAD_POOL_CALLER'; 0xC5 = 'DRIVER_CORRUPTED_EXPOOL'; 0x4E = 'PFN_LIST_CORRUPT';
    0x20001 = 'HYPERVISOR_ERROR'
}
$liveNames = @{
    0x144 = 'USBXHCI'; 0x15E = 'NDIS'; 0x117 = 'VIDEO_TDR_TIMEOUT_DETECTED'; 0x141 = 'VIDEO_ENGINE_TIMEOUT_DETECTED';
    0x1C4 = 'USBXHCI_PORT'; 0x1C5 = 'USBXHCI_PORT'
}
function Get-BugcheckName([int64]$code) {
    if ($names.ContainsKey([int]$code)) { return [string]$names[[int]$code] }
    $base = [int]($code -band 0xFFFF)
    if ($names.ContainsKey($base)) {
        if ($code -gt 0xFFFF -and $base -eq 0x7E) { return ([string]$names[$base] + '_M') }
        return ([string]$names[$base] + ' (masked 0x' + $code.ToString('X') + ')')
    }
    return '?'
}
function Convert-HexCode([string]$s) {
    if (-not $s) { return $null }
    $t = $s.Trim()
    if ($t -match '^0x[0-9A-Fa-f]+$') { try { return [Convert]::ToInt64($t.Substring(2), 16) } catch { return $null } }
    if ($t -match '^[0-9A-Fa-f]+$') { try { return [Convert]::ToInt64($t, 16) } catch { return $null } }
    return $null
}
function Read-WerFile([string]$path) {
    $bytes = [IO.File]::ReadAllBytes($path)
    $txt = ''
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $txt = [Text.Encoding]::Unicode.GetString($bytes, 2, $bytes.Length - 2)
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
        $txt = [Text.Encoding]::BigEndianUnicode.GetString($bytes, 2, $bytes.Length - 2)
    } else {
        $txt = [Text.Encoding]::UTF8.GetString($bytes)
    }
    $h = @{}
    foreach ($line in ($txt -split "`r?`n")) {
        $line = $line.Trim()
        if (-not $line) { continue }
        $i = $line.IndexOf('=')
        if ($i -lt 1) { continue }
        $h[$line.Substring(0, $i).Trim()] = $line.Substring($i + 1).Trim()
    }
    return $h
}
function Get-WerReports([string]$root, [string]$source) {
    $list = New-Object 'System.Collections.Generic.List[object]'
    if (-not (Test-Path -LiteralPath $root)) { return @() }
    foreach ($d in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
        $wer = Join-Path $d.FullName 'Report.wer'
        if (-not (Test-Path -LiteralPath $wer)) { continue }
        try {
            $h = Read-WerFile $wer
            $sig = @{}
            for ($i = 0; $i -lt 16; $i++) {
                $n = $h['Sig[' + $i + '].Name']
                $v = $h['Sig[' + $i + '].Value']
                if ($n) { $sig[[string]$n] = [string]$v }
            }
            $time = $d.LastWriteTime
            $etRaw = $h['EventTime']
            if ($etRaw) {
                $ft = [int64]0
                if ([int64]::TryParse($etRaw, [ref]$ft) -and $ft -gt 100000000000000000) {
                    try { $time = [DateTime]::FromFileTimeUtc($ft).ToLocalTime() } catch { }
                } else {
                    try { $time = [datetime]::Parse($etRaw, [Globalization.CultureInfo]::InvariantCulture) } catch { }
                }
            }
            $appName = ''
            if ($sig.ContainsKey('Application Name')) { $appName = $sig['Application Name'] }
            elseif ($sig.ContainsKey('AppName')) { $appName = $sig['AppName'] }
            if (-not $appName) { $appName = [string]$h['AppName'] }
            $mod = ''
            if ($sig.ContainsKey('Faulting Module Name')) { $mod = $sig['Faulting Module Name'] }
            $exc = ''
            if ($sig.ContainsKey('Exception Code')) { $exc = $sig['Exception Code'] }
            $codeStr = ''
            if ($sig.ContainsKey('Code')) { $codeStr = $sig['Code'] }
            if (-not $codeStr -and $h['EventType'] -match '(?i)LiveKernel') {
                for ($i = 0; $i -lt 16; $i++) { if ($h['Sig[' + $i + '].Name'] -eq 'Code') { $codeStr = $h['Sig[' + $i + '].Value'] } }
            }
            $code = $null
            if ($codeStr) { $code = Convert-HexCode $codeStr }
            $list.Add([pscustomobject]@{
                Source = $source; Folder = $d.FullName; WerPath = $wer; EventType = ([string]$h['EventType']); Time = $time;
                Code = $code; CodeRaw = $codeStr; AppName = $appName; Module = $mod; ExceptionCode = $exc;
                BootId = [string]$h['BootId']; ReportId = [string]$h['ReportIdentifier']
            })
        } catch { }
    }
    return $list
}
function Trim-Text([string]$s, [int]$n) {
    if (-not $s) { return '' }
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt $n) { return $s.Substring(0, $n) + '...' }
    return $s
}

$now = Get-Date
$since = $now.AddDays(-$SinceDays)
$elevated = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
W ('checked_at=' + $now.ToString('yyyy-MM-dd HH:mm:ss') + ' | elevated=' + $elevated + ' | window_days=' + $SinceDays)
W '=== BugCheck 1001 events (System, full log, last 20) ==='
$bc = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001} -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match 'BugCheck|WER-SystemErrorReporting' } | Sort-Object TimeCreated)
W ('count=' + $bc.Count)
foreach ($e in @($bc | Select-Object -Last 20)) {
    W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | ' + (Trim-Text $e.Message 260))
}

W '=== Kernel-Power 41 / EventLog 6008 (full log, last 20) ==='
$kp = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=41,6008} -ErrorAction SilentlyContinue | Sort-Object TimeCreated)
W ('count=' + $kp.Count)
foreach ($e in @($kp | Select-Object -Last 20)) {
    W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' id=' + $e.Id + ' | ' + (Trim-Text $e.Message 180))
}

W ('=== Minidump headers (' + $MinidumpDir + ') ===')
$dmpFiles = @(Get-ChildItem -LiteralPath $MinidumpDir -Filter '*.dmp' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
W ('files=' + $dmpFiles.Count)
$dumpAnchors = New-Object 'System.Collections.Generic.List[object]'
foreach ($f in $dmpFiles) {
    try {
        $fs = [System.IO.File]::OpenRead($f.FullName)
        $buf = New-Object 'byte[]' 128
        $n = $fs.Read($buf, 0, $buf.Length)
        $fs.Close()
        if ($n -lt 0x60) { W ('  ' + $f.Name + ' | too small/read=' + $n); continue }
        $sig = [System.Text.Encoding]::ASCII.GetString($buf, 0, 4)
        $val = [System.Text.Encoding]::ASCII.GetString($buf, 4, 4)
        $bcc = [BitConverter]::ToUInt32($buf, 0x38)
        $p1 = [BitConverter]::ToUInt64($buf, 0x40)
        $p2 = [BitConverter]::ToUInt64($buf, 0x48)
        $p3 = [BitConverter]::ToUInt64($buf, 0x50)
        $p4 = [BitConverter]::ToUInt64($buf, 0x58)
        $nm = Get-BugcheckName ([int64]$bcc)
        W ('  ' + $f.Name + ' | ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | size=' + $f.Length + ' | sig=' + $sig + ' val=' + $val + ' | bugcheck=0x' + $bcc.ToString('X8') + ' (' + $nm + ')')
        W ('      p1=0x' + $p1.ToString('X') + ' p2=0x' + $p2.ToString('X') + ' p3=0x' + $p3.ToString('X') + ' p4=0x' + $p4.ToString('X'))
        $dumpAnchors.Add([pscustomobject]@{ Time = $f.LastWriteTime; Label = ('minidump ' + $f.Name + ' 0x' + $bcc.ToString('X')) })
    } catch { W ('  ' + $f.Name + ' | parse error: ' + $_.Exception.Message) }
}

W '=== LiveKernelReports / MEMORY.DMP files ==='
foreach ($p in @('C:\Windows\LiveKernelReports', 'C:\Windows\MEMORY.DMP')) {
    if (Test-Path -LiteralPath $p) {
        $it = Get-Item -LiteralPath $p -ErrorAction SilentlyContinue
        if ($it.PSIsContainer) {
            $all = @(Get-ChildItem -LiteralPath $p -Recurse -File -ErrorAction SilentlyContinue)
            $fs = @($all | Sort-Object LastWriteTime | Select-Object -Last 15)
            W ('  ' + $p + ' | files=' + $all.Count)
            foreach ($f in $fs) { W ('    ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $f.Length + ' | ' + $f.FullName) }
        } else {
            W ('  ' + $p + ' | ' + $it.Length + ' bytes | ' + $it.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
        }
    } else { W ('  ' + $p + ' | NOT FOUND') }
}

W '=== WER ReportQueue + ReportArchive ==='
$wer = @()
foreach ($wr in @($WerRoots)) {
    if (-not $wr) { continue }
    $exists = Test-Path -LiteralPath $wr
    $src = 'Archive'
    if ((Split-Path -Leaf $wr) -match '(?i)Queue') { $src = 'Queue' }
    W ('  ' + $src + '=' + $(if ($exists) { 'present' } else { 'MISSING' }) + ' (' + $wr + ')')
    if ($exists) { $wer += @(Get-WerReports $wr $src) }
}
W ('  parsed Report.wer files=' + $wer.Count + ' (queue=' + @($wer | Where-Object { $_.Source -eq 'Queue' }).Count + ', archive=' + @($wer | Where-Object { $_.Source -eq 'Archive' }).Count + ')')
$byType = $wer | Group-Object EventType | Sort-Object Count -Descending
foreach ($g in $byType) { W ('  type=' + $g.Name + ': ' + $g.Count) }

if (-not $NoArchiveWer -and $wer.Count -gt 0) {
    $evRoot = Join-Path $OutDir 'wer_evidence'
    New-Item -ItemType Directory -Path $evRoot -Force | Out-Null
    $copied = 0
    foreach ($r in $wer) {
        try {
            $safe = (($r.Source + '_' + (Split-Path -Leaf $r.Folder)) -replace '[^A-Za-z0-9_.-]', '_')
            Copy-Item -LiteralPath $r.WerPath -Destination (Join-Path $evRoot ($safe + '_Report.wer')) -Force
            $copied++
        } catch { }
    }
    W ('  archived Report.wer copies=' + $copied + ' -> ' + $evRoot)
}

W ''
W '=== LiveKernelEvent summary (ReportQueue + ReportArchive) ==='
$lk = @($wer | Where-Object { $_.EventType -match '(?i)LiveKernel' -or $_.Folder -match '(?i)LiveKernel' -or ($_.CodeRaw -match '^0x[0-9A-Fa-f]+$' -and $_.EventType -eq 'LiveKernelEvent') })
if ($lk.Count -eq 0) {
    W '  no LiveKernelEvent reports found in WER (ReportQueue/ReportArchive)'
} else {
    W ('  total LiveKernelEvent reports=' + $lk.Count + ' | in_last_' + $SinceDays + 'd=' + @($lk | Where-Object { $_.Time -ge $since }).Count)
    $lkGroups = @($lk | Group-Object { [string]$_.Code }) | Sort-Object Count -Descending
    foreach ($g in $lkGroups) {
        $codeNum = $null
        if ($g.Name -and $g.Name -ne '') { $codeNum = [int64]$g.Name }
        $cname = '?'
        if ($null -ne $codeNum) {
            if ($liveNames.ContainsKey([int]$codeNum)) { $cname = [string]$liveNames[[int]$codeNum] }
            else { $cname = 'UNKNOWN_LIVE_CODE' }
        }
        $times = @($g.Group | Sort-Object Time)
        $inWin = @($times | Where-Object { $_.Time -ge $since })
        $first = $times[0].Time; $last = $times[$times.Count - 1].Time
        $gapTxt = ''
        if ($times.Count -ge 2) {
            $gaps = @()
            for ($i = 1; $i -lt $times.Count; $i++) { $gaps += ($times[$i].Time - $times[$i - 1].Time).TotalMinutes }
            $avgGap = ($gaps | Measure-Object -Average).Average
            $gapTxt = ' | avg_gap_min=' + [math]::Round($avgGap, 1) + ' | last_gap_min=' + [math]::Round($gaps[$gaps.Count - 1], 1)
        }
        $codeTxt = 'n/a'
        if ($null -ne $codeNum) { $codeTxt = '0x' + $codeNum.ToString('X') }
        W ('  code=' + $codeTxt + ' (' + $cname + ') | total=' + $g.Count + ' | in_window=' + $inWin.Count + ' | ' + $first.ToString('yyyy-MM-dd HH:mm') + ' .. ' + $last.ToString('yyyy-MM-dd HH:mm') + $gapTxt)
        $recent = @($times | Select-Object -Last 8)
        W ('    recent: ' + (($recent | ForEach-Object { $_.Time.ToString('yyyy-MM-dd HH:mm:ss') + '(' + $_.Source + ')' }) -join ' | '))
        foreach ($r in $recent) { $dumpAnchors.Add([pscustomobject]@{ Time = $r.Time; Label = ('LiveKernelEvent ' + $codeTxt + ' ' + $cname) }) }
    }
}
W '=== AppCrash/BEX64 WER counts (details: audit_crashes.ps1) ==='
$appWer = @($wer | Where-Object { $_.EventType -match '(?i)APPCRASH|BEX64|AppHang' -or $_.EventType -eq 'BEX64' })
$byApp = $appWer | Group-Object { $_.EventType + ' | ' + $_.AppName + ' | ' + $_.Module + ' | ' + $_.ExceptionCode } | Sort-Object Count -Descending
if ($byApp.Count -eq 0) { W '  none' }
foreach ($g in @($byApp | Select-Object -First 15)) {
    $last = ($g.Group | Sort-Object Time | Select-Object -Last 1)
    W ('  ' + $g.Count + 'x | ' + $g.Name + ' | last=' + $last.Time.ToString('yyyy-MM-dd HH:mm:ss'))
}

W ''
W ('=== USBXHCI-Operational Event ID 50 (last ' + $SinceDays + 'd) ===')
$usbLogs = @(Get-WinEvent -ListLog '*USBXHCI*' -ErrorAction SilentlyContinue | ForEach-Object { $_.LogName })
$usbEvents = @()
if ($usbLogs.Count -eq 0) { W '  channel not found - UNVERIFIED' }
foreach ($ul in $usbLogs) {
    $uev = @()
    try { $uev = @(Get-WinEvent -FilterHashtable @{LogName=$ul; Id=50; StartTime=$since} -ErrorAction Stop) } catch { }
    W ('  log=' + $ul + ' | id50_count=' + $uev.Count)
    foreach ($e in $uev) { $usbEvents += $e }
}
if ($usbEvents.Count -gt 0) {
    $byDev = @{}
    foreach ($e in $usbEvents) {
        $m = [string]$e.Message
        $dev = ''
        if ($m -match '((?:PCI|USB)\\[A-Za-z0-9&_]+)') { $dev = $Matches[1] }
        if (-not $dev) { $dev = '(unknown device)' }
        if (-not $byDev.ContainsKey($dev)) { $byDev[$dev] = 0 }
        $byDev[$dev]++
    }
    W '  by device:'
    foreach ($k in ($byDev.Keys | Sort-Object { $byDev[$_] } -Descending)) { W ('    ' + $byDev[$k] + 'x | ' + $k) }
    W '  last 5:'
    foreach ($e in @($usbEvents | Sort-Object TimeCreated | Select-Object -Last 5)) {
        W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + (Trim-Text $e.Message 220))
    }
} else { W '  no ID 50 events in window' }

W ''
W ('=== Correlations (USBXHCI ID 50 around LiveKernelEvent, +-' + $TimelineMinutes + ' min) ===')
if ($lk.Count -gt 0) {
    $lkTimes = @($lk | Sort-Object Time | ForEach-Object { $_.Time })
    $matched = 0
    foreach ($e in $usbEvents) {
        foreach ($t in $lkTimes) {
            if ([math]::Abs(($e.TimeCreated - $t).TotalMinutes) -le $TimelineMinutes) { $matched++; break }
        }
    }
    W ('  LiveKernelEvent reports=' + $lk.Count + ' | USBXHCI id50=' + $usbEvents.Count + ' | USBXHCI events within +/-' + $TimelineMinutes + ' min of a LiveKernelEvent=' + $matched)
} else { W '  no LiveKernelEvent reports to correlate' }

W ''
W ('=== Timeline around crash anchors (+/-' + $TimelineMinutes + ' min, last 5 anchors) ===')
foreach ($e in @($bc | Select-Object -Last 10)) { $dumpAnchors.Add([pscustomobject]@{ Time = $e.TimeCreated; Label = 'BugCheck 1001' }) }
foreach ($e in @($kp | Select-Object -Last 10)) { $dumpAnchors.Add([pscustomobject]@{ Time = $e.TimeCreated; Label = ('Kernel-Power/6008 id=' + $e.Id) }) }
$anchorTimes = @($dumpAnchors | Sort-Object Time -Descending)
$seenAnchors = @{}
$shown = 0
foreach ($a in $anchorTimes) {
    $keyT = $a.Time.ToString('yyyy-MM-dd HH:mm')
    if ($seenAnchors.ContainsKey($keyT)) { continue }
    $seenAnchors[$keyT] = $true
    if ($shown -ge 5) { break }
    $shown++
    $t0 = $a.Time.AddMinutes(-$TimelineMinutes)
    $t1 = $a.Time.AddMinutes($TimelineMinutes)
    W ('  --- anchor: ' + $a.Time.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $a.Label + ' ---')
    $rel = @()
    foreach ($log in @('System', 'Application')) {
        $evs = @()
        try { $evs = @(Get-WinEvent -FilterHashtable @{LogName=$log; StartTime=$t0; EndTime=$t1} -ErrorAction Stop) } catch { }
        foreach ($e in $evs) {
            $prov = [string]$e.ProviderName
            $msg = [string]$e.Message
            if ($prov -match '(?i)USB|TPM|Kernel-PnP|Netwtw|ndis|WHEA|nvlddmkm|Display|disk|storahci|stornvme|BugCheck|Kernel-Power|EventLog|Application Error|Windows Error Reporting|Service Control Manager|amd|Radeon|Netwtw|WLAN|Dhcp|DNS' -or $msg -match '(?i)USBXHCI|TPM|NDIS|Netwtw|amdxx|LiveKernel|BugCheck|Kernel-Power') {
                $rel += [pscustomobject]@{ Time = $e.TimeCreated; Log = $log; Provider = $prov; Id = $e.Id; Level = $e.Level; Msg = (Trim-Text $msg 150) }
            }
        }
    }
    $rel = @($rel | Sort-Object Time)
    if ($rel.Count -eq 0) { W '    (no matching events in this window)' }
    foreach ($r in @($rel | Select-Object -First 15)) {
        W ('    ' + $r.Time.ToString('HH:mm:ss') + ' | ' + $r.Log + ' | lvl=' + $r.Level + ' | ' + $r.Provider + ' id=' + $r.Id + ' | ' + $r.Msg)
    }
}

$outPath = Join-Path $OutDir 'minidumps_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
