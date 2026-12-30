param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Read-only self-check: scans report markdown files and verifies that IPv4 addresses and
# 4-part version strings appear in the raw audit files. Catches retyped/hallucinated values.
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { throw ('OutDir not found: ' + $OutDir) }

$rawExt = @('.txt', '.json', '.csv', '.log', '.reg')
$skipNames = @('report.md', 'progress.md', 'stage2_report.md', 'final_tests.md', 'report_check.txt')
$ipRegex = '(?<![\d.])(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?![\d.])'
$verRegex = '\b\d{1,4}\.\d{1,6}\.\d{1,6}\.\d{1,6}\b'

function Get-Tokens([string]$text) {
    $ips = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($m in [regex]::Matches($text, $ipRegex)) { [void]$ips.Add($m.Value) }
    $vers = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($m in [regex]::Matches($text, $verRegex)) { [void]$vers.Add($m.Value) }
    return [pscustomobject]@{ Ips = $ips; Versions = $vers }
}

$rawFiles = @(Get-ChildItem -LiteralPath $OutDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object {
    $rawExt -contains $_.Extension.ToLowerInvariant() -and
    $_.Name -notin $skipNames -and
    $_.FullName -notmatch '(?i)\\tools\\' -and
    $_.FullName -notmatch '(?i)\\logs\\'
})
$allIps = New-Object 'System.Collections.Generic.HashSet[string]'
$allVers = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($f in $rawFiles) {
    try {
        $txt = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 -ErrorAction Stop
        if (-not $txt) { continue }
        foreach ($m in [regex]::Matches($txt, $ipRegex)) { [void]$allIps.Add($m.Value) }
        foreach ($m in [regex]::Matches($txt, $verRegex)) { [void]$allVers.Add($m.Value) }
    } catch { }
}

$reports = @(Get-ChildItem -LiteralPath $OutDir -Filter '*.md' -File -ErrorAction SilentlyContinue | Sort-Object Name)
if ($reports.Count -eq 0) { throw 'No markdown reports found in OutDir.' }

$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s); Write-Output $s }
W ('REPORT SELF-CHECK | checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
W ('raw_files_scanned=' + $rawFiles.Count + ' | ips_in_raw=' + $allIps.Count + ' | versions4_in_raw=' + $allVers.Count)
W ''
$mismatch = 0
$check = 0
foreach ($rep in $reports) {
    $txt = Get-Content -LiteralPath $rep.FullName -Raw -Encoding UTF8
    $repIps = @([regex]::Matches($txt, $ipRegex) | ForEach-Object { $_.Value } | Sort-Object -Unique)
    $repVers = @([regex]::Matches($txt, $verRegex) | ForEach-Object { $_.Value } | Sort-Object -Unique)
    W ('report=' + $rep.Name + ' | ipv4=' + $repIps.Count + ' | versions4=' + $repVers.Count)
    foreach ($ip in $repIps) {
        if (-not $allIps.Contains($ip)) {
            W ('  MISMATCH ipv4=' + $ip + ' | not found in raw audit files; copy the exact value from the source file')
            $mismatch++
        }
    }
    foreach ($v in $repVers) {
        if ($repIps -contains $v) { continue }
        if (-not $allVers.Contains($v)) {
            W ('  CHECK version4=' + $v + ' | not found in raw audit files; verify or mark as derived/UNVERIFIED')
            $check++
        }
    }
}
W ''
if ($mismatch -gt 0) { W ('RESULT=REVIEW | ipv4_mismatches=' + $mismatch + ' | version_checks=' + $check) }
elseif ($check -gt 0) { W ('RESULT=CHECK | ipv4_mismatches=0 | version_checks=' + $check) }
else { W 'RESULT=OK | all IPv4 and 4-part versions found in raw audit files' }

$outPath = Join-Path $OutDir 'report_check.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath)
