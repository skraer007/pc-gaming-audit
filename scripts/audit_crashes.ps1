param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [int]$SinceDays = 30,
    [string[]]$WerRoots = @('C:\ProgramData\Microsoft\Windows\WER\ReportQueue', 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive')
)
# Read-only: aggregates Application Error (1000), Application Hang (1002),
# WER AppCrash/BEX64 reports (ReportQueue + ReportArchive) and CrashDumps by exe/module/exception code.
$WerRoots = @($WerRoots | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }
function Trim-Text([string]$s, [int]$n) {
    if (-not $s) { return '' }
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt $n) { return $s.Substring(0, $n) + '...' }
    return $s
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
            $list.Add([pscustomobject]@{
                Source = $source; Folder = $d.FullName; EventType = ([string]$h['EventType']); Time = $time;
                AppName = $appName; Module = $mod; ExceptionCode = $exc
            })
        } catch { }
    }
    return $list
}

$now = Get-Date
$since = $now.AddDays(-$SinceDays)
W ('checked_at=' + $now.ToString('yyyy-MM-dd HH:mm:ss') + ' | window_days=' + $SinceDays)

W ''
W ('=== Application Error (1000) / Application Hang (1002) (last ' + $SinceDays + 'd) ===')
$appEv = @(Get-WinEvent -FilterHashtable @{LogName='Application'; StartTime=$since; Id=1000,1002} -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -eq 'Application Error' -or $_.ProviderName -eq 'Application Hang' })
W ('events=' + $appEv.Count)
$parsed = New-Object 'System.Collections.Generic.List[object]'
foreach ($e in $appEv) {
    $m = [string]$e.Message
    $exe = ''; $mod = ''; $exc = ''
    if ($m -match '(?:\u0418\u043c\u044f \u0441\u0431\u043e\u0439\u043d\u043e\u0433\u043e \u043f\u0440\u0438\u043b\u043e\u0436\u0435\u043d\u0438\u044f|Faulting application name):\s*([^,\r\n]+)') { $exe = $Matches[1].Trim() }
    if (-not $exe -and $m -match '(?:\u0418\u043c\u044f \u0437\u0430\u0432\u0438\u0441\u0448\u0435\u0433\u043e \u043f\u0440\u0438\u043b\u043e\u0436\u0435\u043d\u0438\u044f|Application Name):\s*([^,\r\n]+)') { $exe = $Matches[1].Trim() }
    if (-not $exe -and $m -match '([\w\-\.]+\.exe)') { $exe = $Matches[1] }
    if ($m -match '(?:\u0418\u043c\u044f \u0441\u0431\u043e\u0439\u043d\u043e\u0433\u043e \u043c\u043e\u0434\u0443\u043b\u044f|Faulting module name):\s*([^,\r\n]+)') { $mod = $Matches[1].Trim() }
    if ($m -match '(?:\u041a\u043e\u0434 \u0438\u0441\u043a\u043b\u044e\u0447\u0435\u043d\u0438\u044f|Exception code):\s*([^,\r\n ]+)') { $exc = $Matches[1].Trim() }
    if (-not $exe) { $exe = '(unknown)' }
    $parsed.Add([pscustomobject]@{ Time = $e.TimeCreated; Id = $e.Id; Exe = $exe; Module = $mod; Exc = $exc; Sample = (Trim-Text $m 200) })
}
$grp = @($parsed | Group-Object { $_.Exe + ' | module=' + $_.Module + ' | exc=' + $_.Exc } | Sort-Object Count -Descending)
if ($grp.Count -eq 0) { W '  none' }
foreach ($g in @($grp | Select-Object -First 25)) {
    $first = ($g.Group | Sort-Object Time | Select-Object -First 1)
    $last = ($g.Group | Sort-Object Time | Select-Object -Last 1)
    W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $first.Time.ToString('yyyy-MM-dd') + ' .. ' + $last.Time.ToString('yyyy-MM-dd HH:mm'))
    W ('      ' + $first.Sample)
}

W ''
W '=== WER AppCrash / BEX64 (ReportQueue + ReportArchive) ==='
$wer = @()
foreach ($wr in @($WerRoots)) {
    if (-not $wr -or -not (Test-Path -LiteralPath $wr)) { continue }
    $src = 'Archive'
    if ((Split-Path -Leaf $wr) -match '(?i)Queue') { $src = 'Queue' }
    $wer += @(Get-WerReports $wr $src)
}
$crashes = @($wer | Where-Object { $_.EventType -match '(?i)APPCRASH|BEX64|AppHang' })
W ('parsed_report_wer=' + $wer.Count + ' | crash_reports=' + $crashes.Count + ' | in_window=' + @($crashes | Where-Object { $_.Time -ge $since }).Count)
$grpW = @($crashes | Group-Object { $_.EventType + ' | ' + $_.AppName + ' | module=' + $_.Module + ' | exc=' + $_.ExceptionCode } | Sort-Object Count -Descending)
foreach ($g in @($grpW | Select-Object -First 25)) {
    $first = ($g.Group | Sort-Object Time | Select-Object -First 1)
    $last = ($g.Group | Sort-Object Time | Select-Object -Last 1)
    W ('  ' + $g.Count + 'x | ' + $g.Name + ' | ' + $first.Time.ToString('yyyy-MM-dd') + ' .. ' + $last.Time.ToString('yyyy-MM-dd HH:mm'))
}

W ''
W '=== CrashDumps folder ==='
$cd = Join-Path $env:LOCALAPPDATA 'CrashDumps'
if (-not (Test-Path -LiteralPath $cd)) { W ('  ' + $cd + ' | not found') }
else {
    $files = @(Get-ChildItem -LiteralPath $cd -Filter '*.dmp' -File -ErrorAction SilentlyContinue)
    W ('  ' + $cd + ' | dumps=' + $files.Count)
    $byExe = @($files | Group-Object { ($_.BaseName -replace '((\s*\(\d+\))?\.\d+|\s*\(\d+\))$', '') } | Sort-Object Count -Descending | Select-Object -First 10)
    foreach ($g in $byExe) {
        $last = ($g.Group | Sort-Object LastWriteTime | Select-Object -Last 1)
        W ('    ' + $g.Count + 'x | ' + $g.Name + ' | last=' + $last.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
    }
}

$outPath = Join-Path $OutDir 'crashes_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
