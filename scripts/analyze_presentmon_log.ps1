param(
    [string]$Path = '',
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Analyzes a PresentMon CSV log: average FPS, 1% low, 0.1% low, median frame time, stutters.
# Read-only for the log; writes a compact summary to _pc_audit/presentmon_analysis.txt.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

function W([string]$s) { Write-Output $s }
function To-Double([string]$s) {
    if ($null -eq $s) { return $null }
    $t = $s.Trim()
    if (-not $t) { return $null }
    $d = 0.0
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return $null
}

if (-not $Path) {
    $logs = Join-Path $OutDir 'logs'
    if (Test-Path -LiteralPath $logs) {
        $files = @(Get-ChildItem -LiteralPath $logs -Filter '*.csv' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending)
        $cand = @($files | Where-Object { $_.Name -match '(?i)present|frametime|fps|capture' } | Select-Object -First 1)
        if ($cand.Count -eq 0) { $cand = @($files | Where-Object { $_.Name -notmatch '(?i)hwinfo' } | Select-Object -First 1) }
        if ($cand.Count -gt 0) { $Path = $cand[0].FullName }
    }
}
if (-not $Path -and (Test-Path -LiteralPath (Join-Path $OutDir 'presentmon.csv'))) { $Path = Join-Path $OutDir 'presentmon.csv' }
if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { throw 'PresentMon CSV log not found. Put presentmon.csv into _pc_audit/logs/ or pass -Path.' }

$rows = @(Import-Csv -LiteralPath $Path -ErrorAction Stop)
if ($rows.Count -lt 10) { throw ('PresentMon CSV has too few rows: ' + $rows.Count) }
$props = @($rows[0].PSObject.Properties.Name)
function Find-Column([string[]]$candidates) {
    foreach ($c in $candidates) {
        foreach ($p in $props) { if ($p -ieq $c) { return $p } }
    }
    return ''
}
$colFrame = Find-Column @('msBetweenPresents', 'MsBetweenPresents', 'FrameTime', 'frameTime', 'msBetweenDisplayChange', 'MsBetweenDisplayChange', 'msInPresentAPI')
$colTime = Find-Column @('TimeInSeconds', 'timeInSeconds', 'CPUStartTime', 'Time', 'time')
$colApp = Find-Column @('Application', 'ProcessName', 'Process', 'application')
$colDropped = Find-Column @('Dropped', 'dropped', 'DroppedFrames')
if (-not $colFrame -and -not $colTime) {
    throw ('No known frame-time/time column found. Columns: ' + ($props -join ', '))
}
W ('file=' + $Path + ' | rows=' + $rows.Count + ' | frame_col=' + $(if ($colFrame) { $colFrame } else { '(time delta)' }) + ' | app_col=' + $(if ($colApp) { $colApp } else { '(none)' }))

# Collect frame times (ms) per application
$appData = @{}
$globalList = New-Object 'System.Collections.Generic.List[double]'
$droppedTotal = 0
$droppedKnown = $false
$skipped = 0
$prevTime = $null
$prevKey = ''
for ($i = 0; $i -lt $rows.Count; $i++) {
    $r = $rows[$i]
    $app = 'all'
    if ($colApp) {
        $a = [string]$r.$colApp
        if ($a) { $app = $a } else { $app = '(unknown)' }
    }
    $ms = $null
    if ($colFrame) {
        $ms = To-Double ([string]$r.$colFrame)
    } elseif ($colTime) {
        $t = To-Double ([string]$r.$colTime)
        if ($null -ne $t) {
            if ($null -ne $prevTime -and $app -eq $prevKey) { $ms = ($t - $prevTime) * 1000.0 }
            $prevTime = $t; $prevKey = $app
        }
    }
    if ($colDropped) {
        $dv = To-Double ([string]$r.$colDropped)
        if ($null -ne $dv) { $droppedKnown = $true; if ($dv -gt 0) { $droppedTotal += [int][math]::Round($dv) } }
    }
    if ($null -eq $ms) { $skipped++; continue }
    if ($ms -le 0 -or $ms -gt 10000) { $skipped++; continue }
    if (-not $appData.ContainsKey($app)) { $appData[$app] = New-Object 'System.Collections.Generic.List[double]' }
    $appData[$app].Add([double]$ms)
    $globalList.Add([double]$ms)
}
if ($globalList.Count -lt 10) { throw ('Not enough valid frame times parsed: ' + $globalList.Count) }

$out = New-Object 'System.Collections.Generic.List[string]'
$out.Add('PRESENTMON / FRAME-TIME ANALYSIS')
$out.Add('==================================')
$out.Add('file=' + $Path)
$out.Add('rows=' + $rows.Count + ' | valid_frames=' + $globalList.Count + ' | skipped=' + $skipped + ' | frame_col=' + $(if ($colFrame) { $colFrame } else { 'time delta' }))
if ($droppedKnown) { $out.Add('dropped_frames=' + $droppedTotal + ' (' + [math]::Round(100.0 * $droppedTotal / [math]::Max(1, $globalList.Count + $droppedTotal), 2) + '%)') }
else { $out.Add('dropped_frames=UNVERIFIED (column missing)') }
$out.Add('')

function Format-Stats([string]$label, $list) {
    $n = $list.Count
    if ($n -lt 10) { return @('  ' + $label + ' | too few frames (' + $n + ')') }
    $arr = $list.ToArray()
    [Array]::Sort($arr)
    $sum = 0.0
    foreach ($v in $arr) { $sum += $v }
    $avgMs = $sum / $n
    $avgFps = 1000.0 / $avgMs
    $median = $arr[[int]($n * 0.5)]
    $k1 = [int][math]::Max(1, [math]::Ceiling($n * 0.01))
    $k01 = [int][math]::Max(1, [math]::Ceiling($n * 0.001))
    $s1 = 0.0; for ($i = $n - $k1; $i -lt $n; $i++) { $s1 += $arr[$i] }
    $s01 = 0.0; for ($i = $n - $k01; $i -lt $n; $i++) { $s01 += $arr[$i] }
    $avg1Ms = $s1 / $k1
    $avg01Ms = $s01 / $k01
    $low1 = 1000.0 / $avg1Ms
    $low01 = 1000.0 / $avg01Ms
    $maxMs = $arr[$n - 1]
    $thr = $median * 2.0
    $stutter = 0
    foreach ($v in $arr) { if ($v -gt $thr) { $stutter++ } }
    $stutterPct = 100.0 * $stutter / $n
    $duration = $sum / 1000.0
    $lines = New-Object 'System.Collections.Generic.List[string]'
    $lines.Add('  ' + $label + ' | frames=' + $n + ' | duration=' + [math]::Round($duration, 1) + 's')
    $lines.Add('    avg_fps=' + [math]::Round($avgFps, 1) + ' | median_fps=' + [math]::Round(1000.0 / $median, 1) + ' | 1%_low_fps=' + [math]::Round($low1, 1) + ' | 0.1%_low_fps=' + [math]::Round($low01, 1))
    $lines.Add('    avg_frame_ms=' + [math]::Round($avgMs, 2) + ' | median_ms=' + [math]::Round($median, 2) + ' | worst_frame_ms=' + [math]::Round($maxMs, 2))
    $lines.Add('    stutters_over_2x_median=' + $stutter + ' (' + [math]::Round($stutterPct, 2) + '%)')
    return $lines
}

$out.Add('--- OVERALL ---')
foreach ($l in (Format-Stats 'all applications' $globalList)) { $out.Add($l) }
$out.Add('')
$out.Add('--- BY APPLICATION (top 5 by frames) ---')
$appNames = @($appData.Keys | Sort-Object { $appData[$_].Count } -Descending | Select-Object -First 5)
foreach ($an in $appNames) {
    foreach ($l in (Format-Stats ([string]$an) $appData[$an])) { $out.Add($l) }
}
$out.Add('')
$out.Add('--- HOW TO READ ---')
$out.Add('  avg_fps: average frames per second.')
$out.Add('  1%_low_fps: FPS in the slowest 1% of frames; this shows smoothness better than average FPS.')
$out.Add('  0.1%_low_fps: FPS in the worst 0.1% of frames; catches rare freezes.')
$out.Add('  stutters_over_2x_median: frames at least twice slower than the typical frame.')
$out.Add('  This is frame pacing, not real click-to-screen input lag.')
$out.Add('  Compare the same game, scene, settings and duration before/after changes.')

if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$outPath = Join-Path $OutDir 'presentmon_analysis.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
W ('written ' + $outPath + ' lines=' + $out.Count)
$arrAll = $globalList.ToArray(); [Array]::Sort($arrAll)
$sumAll = 0.0; foreach ($v in $arrAll) { $sumAll += $v }
$avgMsAll = $sumAll / $arrAll.Length
$k1 = [int][math]::Max(1, [math]::Ceiling($arrAll.Length * 0.01))
$s1 = 0.0; for ($i = $arrAll.Length - $k1; $i -lt $arrAll.Length; $i++) { $s1 += $arrAll[$i] }
W ('frames=' + $arrAll.Length + ' | avg_fps=' + [math]::Round(1000.0 / $avgMsAll, 1) + ' | 1%_low_fps=' + [math]::Round(1000.0 / ($s1 / $k1), 1))
