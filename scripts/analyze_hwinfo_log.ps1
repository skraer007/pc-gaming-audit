param(
    [string]$Path = '',
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Analyzes an HWiNFO sensor CSV log: temperatures, clocks, power, fans, throttling flags.
# Read-only for the log; writes a compact summary to _pc_audit/hwinfo_analysis.txt.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture

function W([string]$s) { Write-Output $s }
function Split-CsvLine([string]$line, [char]$delim) {
    $fields = New-Object 'System.Collections.Generic.List[string]'
    $sb = New-Object System.Text.StringBuilder
    $inQ = $false
    for ($i = 0; $i -lt $line.Length; $i++) {
        $c = $line[$i]
        if ($inQ) {
            if ($c -eq '"') {
                if (($i + 1) -lt $line.Length -and $line[$i + 1] -eq '"') { [void]$sb.Append('"'); $i++ }
                else { $inQ = $false }
            } else { [void]$sb.Append($c) }
        } else {
            if ($c -eq '"') { $inQ = $true }
            elseif ($c -eq $delim) { $fields.Add($sb.ToString()); [void]$sb.Clear() }
            else { [void]$sb.Append($c) }
        }
    }
    $fields.Add($sb.ToString())
    return $fields
}
function Count-Delim([string]$line, [char]$delim) {
    $n = 0; $inQ = $false
    for ($i = 0; $i -lt $line.Length; $i++) {
        $c = $line[$i]
        if ($c -eq '"') { $inQ = -not $inQ }
        elseif (-not $inQ -and $c -eq $delim) { $n++ }
    }
    return $n
}
function Parse-Number([string]$s) {
    if (-not $s) { return $null }
    $t = $s.Trim().Replace([char]0xA0, ' ').Replace(' ', '')
    $t = $t -replace '(?i)(rpm|mhz|ghz|w|v|a|%|gb|mb|kb|\u00B0c|c)$', ''
    $t = $t.Replace([string][char]0x00B0, '').Trim()
    if (-not $t) { return $null }
    if ($t -match '^[-+]?\d{1,3}(,\d{3})+(\.\d+)?$') { $t = $t.Replace(',', '') }
    else { $t = $t.Replace(',', '.') }
    $d = 0.0
    if ([double]::TryParse($t, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$d)) { return $d }
    return $null
}
function Parse-DateTime([string]$d, [string]$t) {
    $s = ($d + ' ' + $t).Trim()
    $dt = [datetime]::MinValue
    foreach ($cname in @('ru-RU', 'en-US', '')) {
        $ci = [Globalization.CultureInfo]::InvariantCulture
        if ($cname) { try { $ci = [Globalization.CultureInfo]::GetCultureInfo($cname) } catch { } }
        if ([datetime]::TryParse($s, $ci, [Globalization.DateTimeStyles]::None, [ref]$dt)) { return $dt }
    }
    return $null
}

if (-not $Path) {
    $logs = Join-Path $OutDir 'logs'
    if (Test-Path -LiteralPath $logs) {
        $f = @(Get-ChildItem -LiteralPath $logs -Filter '*.csv' -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1)
        if ($f.Count -gt 0) { $Path = $f[0].FullName }
    }
}
if (-not $Path -and (Test-Path -LiteralPath (Join-Path $OutDir 'hwinfo.csv'))) { $Path = Join-Path $OutDir 'hwinfo.csv' }
if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { throw 'HWiNFO CSV log not found. Put hwinfo.csv into _pc_audit/logs/ or pass -Path.' }

$lines = @(Get-Content -LiteralPath $Path -Encoding UTF8 -ErrorAction Stop)
if ($lines.Count -lt 2) { throw 'HWiNFO CSV is empty or has only one line.' }
$headerLine = $lines[0]
$delim = ','
if ((Count-Delim $headerLine ';') -gt (Count-Delim $headerLine ',')) { $delim = ';' }
$headers = @(Split-CsvLine $headerLine $delim | ForEach-Object { $_.Trim() })
W ('file=' + $Path + ' | delimiter=' + $delim + ' | columns=' + $headers.Count + ' | lines=' + $lines.Count)

# Pick columns of interest
$picked = New-Object 'System.Collections.Generic.List[object]'
$catRegex = [ordered]@{
    cpu_temp = '(?i)(^|[^A-Za-z])(CPU|Tctl|Tdie).*(Tctl/Tdie|Tdie|Package|Core Max|Temperature|Temp)(?![A-Za-z])'
    gpu_temp = '(?i)GPU.*(Temperature|Temp)(?![A-Za-z])'
    gpu_mem = '(?i)(GPU.*Memory.*(Junction|Temp|Temperature)|VRAM.*Temp)'
    gpu_hotspot = '(?i)GPU.*(Hot ?Spot|Hotspot|Junction)'
    cpu_clock = '(?i)CPU.*Clock(?!.*(Bus|Memory|Uncore|GPU))'
    gpu_clock = '(?i)GPU.*(Core)?.*Clock(?!.*Memory)'
    cpu_power = '(?i)CPU.*Power(?!.*(Limit|GPU))'
    gpu_power = '(?i)GPU.*Power'
    fan = '(?i)Fan.*(RPM|Speed)|RPM'
}
$excludeRegex = '(?i)(GPU.*(Memory|Hot|Junction)|Power Limit|Performance Limit)'
$selectedIdx = @{}
for ($i = 0; $i -lt $headers.Count; $i++) {
    $h = $headers[$i]
    if ($i -eq 0 -and $h -match '(?i)^Date$') { continue }
    if ($h -match '(?i)^Time$') { continue }
    if ($h -match '(?i)(Thermal Throttling|Performance Limit|PROCHOT)') {
        if ($picked.Count -lt 60) {
            $picked.Add([pscustomobject]@{ Index = $i; Header = $h; Category = 'throttle' })
            $selectedIdx[$i] = $true
        }
        continue
    }
    foreach ($cat in $catRegex.Keys) {
        if ($h -match $catRegex[$cat]) {
            if ($cat -eq 'cpu_temp' -and $h -match '(?i)Power|Usage|Clock|Voltage|VID|Limit') { continue }
            if ($cat -eq 'gpu_temp' -and $h -match $excludeRegex) { continue }
            if ($cat -eq 'gpu_hotspot' -and $h -match '(?i)Memory') { continue }
            if ($cat -eq 'gpu_clock' -and $h -match '(?i)Memory') { continue }
            if ($cat -eq 'cpu_clock' -and $h -match '(?i)GPU|Bus|Memory|Uncore') { continue }
            if ($picked.Count -lt 60) {
                $picked.Add([pscustomobject]@{ Index = $i; Header = $h; Category = $cat })
                $selectedIdx[$i] = $true
            }
            break
        }
    }
}
$dateIdx = -1; $timeIdx = -1
for ($i = 0; $i -lt $headers.Count; $i++) {
    if ($dateIdx -lt 0 -and $headers[$i] -match '(?i)^Date$') { $dateIdx = $i }
    if ($timeIdx -lt 0 -and $headers[$i] -match '(?i)^Time$') { $timeIdx = $i }
}
if ($picked.Count -eq 0) {
    W 'UNVERIFIED: no known sensor columns matched.'
    W ('header sample: ' + (($headers | Select-Object -First 12) -join ' | '))
    exit 2
}

$stats = @{}
foreach ($p in $picked) {
    $stats[$p.Index] = [pscustomobject]@{ Header = $p.Header; Category = $p.Category; Count = 0; Sum = 0.0; Min = $null; Max = $null; First = $null; Last = $null }
}
$firstTime = $null; $lastTime = $null; $rows = 0
for ($li = 1; $li -lt $lines.Count; $li++) {
    $line = $lines[$li]
    if (-not $line -or $line.Trim() -eq '') { continue }
    $fields = @(Split-CsvLine $line $delim)
    if ($fields.Count -lt 2) { continue }
    $any = $false
    foreach ($p in $picked) {
        if ($p.Index -ge $fields.Count) { continue }
        $num = Parse-Number $fields[$p.Index]
        if ($null -eq $num) { continue }
        $st = $stats[$p.Index]
        if ($st.Count -eq 0) { $st.Min = $num; $st.Max = $num; $st.First = $num } else {
            if ($num -lt $st.Min) { $st.Min = $num }
            if ($num -gt $st.Max) { $st.Max = $num }
        }
        $st.Sum += $num; $st.Count++; $st.Last = $num
        $any = $true
    }
    if ($any) {
        $rows++
        if ($dateIdx -ge 0 -and $timeIdx -ge 0 -and $dateIdx -lt $fields.Count -and $timeIdx -lt $fields.Count) {
            if ($null -eq $firstTime) {
                $dt = Parse-DateTime $fields[$dateIdx] $fields[$timeIdx]
                if ($dt) { $firstTime = $dt }
            }
            $dt2 = Parse-DateTime $fields[$dateIdx] $fields[$timeIdx]
            if ($dt2) { $lastTime = $dt2 }
        }
    }
}

$out = New-Object 'System.Collections.Generic.List[string]'
$out.Add('HWiNFO LOG ANALYSIS')
$out.Add('====================')
$out.Add('file=' + $Path)
$out.Add('data_rows=' + $rows + ' | columns_used=' + $picked.Count)
if ($firstTime -and $lastTime -and $lastTime -gt $firstTime) {
    $dur = $lastTime - $firstTime
    $out.Add('duration=' + $dur.ToString('hh\:mm\:ss') + ' | from=' + $firstTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | to=' + $lastTime.ToString('yyyy-MM-dd HH:mm:ss'))
} else {
    $out.Add('duration=UNVERIFIED (date/time columns not parsed)')
}
$out.Add('')

$order = @('cpu_temp', 'gpu_temp', 'gpu_hotspot', 'gpu_mem', 'cpu_clock', 'gpu_clock', 'cpu_power', 'gpu_power', 'fan', 'throttle')
$titles = @{
    cpu_temp = 'CPU TEMPERATURE'; gpu_temp = 'GPU TEMPERATURE'; gpu_hotspot = 'GPU HOTSPOT'; gpu_mem = 'GPU MEMORY TEMPERATURE';
    cpu_clock = 'CPU CLOCK'; gpu_clock = 'GPU CLOCK'; cpu_power = 'CPU POWER'; gpu_power = 'GPU POWER'; fan = 'FANS'; throttle = 'THROTTLING / LIMIT FLAGS'
}
$flags = New-Object 'System.Collections.Generic.List[string]'
$maxCpuTemp = $null; $maxGpuTemp = $null; $maxHotspot = $null; $maxGpuMem = $null; $throttleActive = $false
foreach ($cat in $order) {
    $items = @($picked | Where-Object { $_.Category -eq $cat })
    if ($items.Count -eq 0) { continue }
    $out.Add('--- ' + $titles[$cat] + ' ---')
    $shown = 0
    foreach ($p in $items) {
        $st = $stats[$p.Index]
        if ($st.Count -eq 0) { continue }
        $avg = $st.Sum / $st.Count
        $out.Add(('  ' + $st.Header + ' | avg=' + [math]::Round($avg, 2) + ' | min=' + [math]::Round($st.Min, 2) + ' | max=' + [math]::Round($st.Max, 2) + ' | last=' + [math]::Round($st.Last, 2) + ' | samples=' + $st.Count))
        if ($cat -eq 'cpu_temp') { if ($null -eq $maxCpuTemp -or $st.Max -gt $maxCpuTemp) { $maxCpuTemp = $st.Max } }
        if ($cat -eq 'gpu_temp') { if ($null -eq $maxGpuTemp -or $st.Max -gt $maxGpuTemp) { $maxGpuTemp = $st.Max } }
        if ($cat -eq 'gpu_hotspot') { if ($null -eq $maxHotspot -or $st.Max -gt $maxHotspot) { $maxHotspot = $st.Max } }
        if ($cat -eq 'gpu_mem') { if ($null -eq $maxGpuMem -or $st.Max -gt $maxGpuMem) { $maxGpuMem = $st.Max } }
        if ($cat -eq 'throttle' -and $st.Max -gt 0) { $throttleActive = $true }
        $shown++
        if ($shown -ge 6) { break }
    }
    if ($shown -eq 0) { $out.Add('  no numeric data') }
    $out.Add('')
}
if ($null -ne $maxCpuTemp -and $maxCpuTemp -ge 95) { $flags.Add('CPU temperature reached ' + [math]::Round($maxCpuTemp, 1) + ' C (high; possible thermal throttling)') }
if ($null -ne $maxGpuTemp -and $maxGpuTemp -ge 85) { $flags.Add('GPU temperature reached ' + [math]::Round($maxGpuTemp, 1) + ' C (high; check cooling/fan curve)') }
if ($null -ne $maxHotspot -and $maxHotspot -ge 100) { $flags.Add('GPU hotspot reached ' + [math]::Round($maxHotspot, 1) + ' C (high)') }
if ($null -ne $maxGpuMem -and $maxGpuMem -ge 100) { $flags.Add('GPU memory temperature reached ' + [math]::Round($maxGpuMem, 1) + ' C (high)') }
if ($throttleActive) { $flags.Add('A throttling/performance-limit flag was active during the test') }
$out.Add('--- NOTES / FLAGS ---')
if ($flags.Count -eq 0) { $out.Add('  no threshold flags; interpret temperatures together with the game load and cooling') }
foreach ($f in $flags) { $out.Add('  FLAG: ' + $f) }
$out.Add('  Thresholds are generic warnings, not a diagnosis.')
$out.Add('  Compare the same game/scene before and after changes; do not compare idle with gameplay.')

if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$outPath = Join-Path $OutDir 'hwinfo_analysis.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
W ('written ' + $outPath + ' lines=' + $out.Count)
W ('duration_rows=' + $rows + ' | cpu_temp_max=' + $maxCpuTemp + ' | gpu_temp_max=' + $maxGpuTemp + ' | hotspot_max=' + $maxHotspot + ' | gpu_mem_max=' + $maxGpuMem + ' | throttle_flag=' + $throttleActive)
