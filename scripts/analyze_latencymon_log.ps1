param(
    [string]$Path = '',
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Parses a saved LatencyMon text/HTML report: highest/average interrupt-to-process latency,
# ISR/DPC execution times, hard pagefaults, mentioned drivers. Writes latencymon_analysis.txt.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

function W([string]$s) { Write-Output $s }

if (-not $Path) {
    $logs = Join-Path $OutDir 'logs'
    if (Test-Path -LiteralPath $logs) {
        $files = @(Get-ChildItem -LiteralPath $logs -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '(?i)\.(txt|html|htm|log)$' } | Sort-Object LastWriteTime -Descending)
        $cand = @($files | Where-Object { $_.Name -match '(?i)latency' } | Select-Object -First 1)
        if ($cand.Count -eq 0) { $cand = @($files | Select-Object -First 1) }
        if ($cand.Count -gt 0) { $Path = $cand[0].FullName }
    }
}
if (-not $Path -and (Test-Path -LiteralPath (Join-Path $OutDir 'latencymon.txt'))) { $Path = Join-Path $OutDir 'latencymon.txt' }
if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { throw 'LatencyMon report not found. Save it as _pc_audit/logs/latencymon.txt (or .html) or pass -Path.' }

$raw = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
if (-not $raw) { throw 'LatencyMon report is empty.' }
$text = $raw
if ($Path -match '(?i)\.(html|htm)$' -or $text -match '(?i)<html|<body') {
    $text = $text -replace '(?is)<script.*?</script>', ' '
    $text = $text -replace '(?is)<style.*?</style>', ' '
    $text = $text -replace '(?i)<br\s*/?>', "`n"
    $text = $text -replace '(?i)</(p|div|tr|li|h\d)>', "`n"
    $text = $text -replace '(?is)<[^>]+>', ' '
}
$text = $text.Replace('&micro;s', 'us').Replace('&micro;', 'u').Replace('&#181;', 'u').Replace('&nbsp;', ' ').Replace('&amp;', '&')
$text = $text -replace [char]0x00B5, 'u'
$text = $text -replace [char]0x03BC, 'u'

function Get-Value([string]$pattern) {
    $m = [regex]::Match($text, $pattern, [Text.RegularExpressions.RegexOptions]::IgnoreCase)
    if (-not $m.Success) { return $null }
    $v = $m.Groups[1].Value.Trim().Replace(',', '.')
    $d = 0.0
    if ([double]::TryParse($v, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return $null
}
$highestProcess = Get-Value 'Highest measured interrupt to process latency[^:\r\n]*:\s*([0-9]+(?:[.,][0-9]+)?)'
$avgProcess = Get-Value 'Average measured interrupt to process latency[^:\r\n]*:\s*([0-9]+(?:[.,][0-9]+)?)'
$highestDpcLatency = Get-Value 'Highest measured interrupt to deferred procedure call latency[^:\r\n]*:\s*([0-9]+(?:[.,][0-9]+)?)'
$highestIsr = Get-Value 'Highest reported ISR routine execution time[^:\r\n]*:\s*([0-9]+(?:[.,][0-9]+)?)'
$highestDpc = Get-Value 'Highest reported DPC routine execution time[^:\r\n]*:\s*([0-9]+(?:[.,][0-9]+)?)'
$hardFaults = Get-Value 'Reported total hard pagefaults[^:\r\n]*:\s*([0-9]+(?:[.,][0-9]+)?)'

$drivers = New-Object 'System.Collections.Generic.List[string]'
foreach ($m in [regex]::Matches($text, '(?im)^\s*(?:Driver|\u0414\u0440\u0430\u0439\u0432\u0435\u0440)\s*[:\-]\s*(.+?)\s*$')) {
    $d = $m.Groups[1].Value.Trim()
    if ($d -and -not ($drivers -contains $d)) { $drivers.Add($d) }
}
if ($drivers.Count -eq 0) {
    foreach ($m in [regex]::Matches($text, '(?i)\b([A-Za-z0-9_\-]+\.sys)\b')) {
        $d = $m.Groups[1].Value
        if (-not ($drivers -contains $d)) { $drivers.Add($d) }
    }
}
$found = ($null -ne $highestProcess -or $null -ne $avgProcess -or $null -ne $highestIsr -or $null -ne $highestDpc -or $null -ne $hardFaults)

$out = New-Object 'System.Collections.Generic.List[string]'
$out.Add('LATENCYMON REPORT ANALYSIS')
$out.Add('===========================')
$out.Add('file=' + $Path)
if (-not $found) {
    $out.Add('UNVERIFIED: recognized LatencyMon fields were not found in this file.')
    $out.Add('Save the report from LatencyMon: File > Save Report, choose text/HTML, put it into _pc_audit/logs/.')
    $out.Add('')
    $out.Add('text_preview:')
    foreach ($l in @($text -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 15)) { $out.Add('  ' + $l.Trim()) }
} else {
    $out.Add('')
    $out.Add('--- KEY NUMBERS ---')
    if ($null -ne $highestProcess) { $out.Add('  highest interrupt-to-process latency (us): ' + [math]::Round($highestProcess, 2)) }
    if ($null -ne $avgProcess) { $out.Add('  average interrupt-to-process latency (us): ' + [math]::Round($avgProcess, 2)) }
    if ($null -ne $highestDpcLatency) { $out.Add('  highest interrupt-to-DPC latency (us): ' + [math]::Round($highestDpcLatency, 2)) }
    if ($null -ne $highestIsr) { $out.Add('  highest ISR routine execution time (us): ' + [math]::Round($highestIsr, 2)) }
    if ($null -ne $highestDpc) { $out.Add('  highest DPC routine execution time (us): ' + [math]::Round($highestDpc, 2)) }
    if ($null -ne $hardFaults) { $out.Add('  total hard pagefaults: ' + [math]::Round($hardFaults, 0)) }
    $out.Add('')
    $out.Add('--- DRIVERS MENTIONED ---')
    if ($drivers.Count -eq 0) { $out.Add('  none parsed') }
    else { foreach ($d in @($drivers | Select-Object -First 15)) { $out.Add('  ' + $d) } }
    $out.Add('')
    $out.Add('--- FLAGS ---')
    $flagCount = 0
    if ($null -ne $highestDpc -and $highestDpc -ge 1000) { $out.Add('  FLAG: highest DPC execution time >= 1000 us (driver/system delay; review the listed driver)'); $flagCount++ }
    if ($null -ne $highestIsr -and $highestIsr -ge 500) { $out.Add('  FLAG: highest ISR execution time >= 500 us (driver/system delay; review the listed driver)'); $flagCount++ }
    if ($null -ne $hardFaults -and $hardFaults -gt 0) { $out.Add('  FLAG: hard pagefaults were reported (check RAM/pagefile/background apps)'); $flagCount++ }
    if ($flagCount -eq 0) { $out.Add('  no threshold flags') }
    $out.Add('')
    $out.Add('--- HOW TO READ ---')
    $out.Add('  LatencyMon estimates system/driver delays. It is an input-lag proxy, not a direct')
    $out.Add('  measurement of mouse-click-to-screen delay. High DPC/ISR values point to a driver')
    $out.Add('  or background activity; check the driver names above and fresh event logs.')
}
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$outPath = Join-Path $OutDir 'latencymon_analysis.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
W ('written ' + $outPath + ' lines=' + $out.Count)
if ($found) {
    $parts = @()
    if ($null -ne $highestDpc) { $parts += ('dpc_max_us=' + [math]::Round($highestDpc, 2)) }
    if ($null -ne $highestIsr) { $parts += ('isr_max_us=' + [math]::Round($highestIsr, 2)) }
    if ($null -ne $highestProcess) { $parts += ('process_latency_max_us=' + [math]::Round($highestProcess, 2)) }
    if ($null -ne $hardFaults) { $parts += ('hard_pagefaults=' + [math]::Round($hardFaults, 0)) }
    W ('parsed | ' + ($parts -join ' | ') + ' | drivers=' + $drivers.Count)
} else {
    W 'UNVERIFIED report format'
}
