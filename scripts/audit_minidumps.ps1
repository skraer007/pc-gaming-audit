param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Read-only: lists crash dumps / WER kernel reports and parses minidump headers.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

$names = @{
    0x0A = 'IRQL_NOT_LESS_OR_EQUAL'; 0x1A = 'MEMORY_MANAGEMENT'; 0x1E = 'KMODE_EXCEPTION_NOT_HANDLED';
    0x3B = 'SYSTEM_SERVICE_EXCEPTION'; 0x50 = 'PAGE_FAULT_IN_NONPAGED_AREA'; 0x7E = 'SYSTEM_THREAD_EXCEPTION_NOT_HANDLED';
    0x9F = 'DRIVER_POWER_STATE_FAILURE'; 0x101 = 'CLOCK_WATCHDOG_TIMEOUT'; 0x116 = 'VIDEO_TDR_FAILURE';
    0x119 = 'VIDEO_SCHEDULER_INTERNAL_ERROR'; 0x124 = 'WHEA_UNCORRECTABLE_ERROR'; 0x133 = 'DPC_WATCHDOG_VIOLATION';
    0x139 = 'KERNEL_SECURITY_CHECK_FAILURE'; 0xD1 = 'DRIVER_IRQL_NOT_LESS_OR_EQUAL'; 0xEF = 'CRITICAL_PROCESS_DIED';
    0xC2 = 'BAD_POOL_CALLER'; 0xC5 = 'DRIVER_CORRUPTED_EXPOOL'; 0x4E = 'PFN_LIST_CORRUPT'
}

W ('checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
W '=== BugCheck 1001 events (System) ==='
$bc = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001} -ErrorAction SilentlyContinue | Where-Object { $_.ProviderName -match 'BugCheck|WER-SystemErrorReporting' } | Sort-Object TimeCreated)
W ('count=' + $bc.Count)
foreach ($e in $bc) {
    $m = ($e.Message -replace '\s+', ' ').Trim()
    W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | ' + $m.Substring(0, [math]::Min(260, $m.Length)))
}

W '=== Kernel-Power 41 / EventLog 6008 ==='
$kp = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=41,6008} -ErrorAction SilentlyContinue | Sort-Object TimeCreated)
W ('count=' + $kp.Count)
foreach ($e in $kp) {
    $m = ($e.Message -replace '\s+', ' ').Trim()
    W ('  ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' id=' + $e.Id + ' | ' + $m.Substring(0, [math]::Min(180, $m.Length)))
}

W '=== Minidump headers ==='
$files = @(Get-ChildItem -LiteralPath 'C:\Windows\Minidump' -Filter '*.dmp' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime)
W ('files=' + $files.Count)
foreach ($f in $files) {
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
        $nm = $names[[int]$bcc]
        if (-not $nm) { $nm = '?' }
        W ('  ' + $f.Name + ' | ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | size=' + $f.Length + ' | sig=' + $sig + ' val=' + $val + ' | bugcheck=0x' + $bcc.ToString('X8') + ' (' + $nm + ')')
        W ('      p1=0x' + $p1.ToString('X') + ' p2=0x' + $p2.ToString('X') + ' p3=0x' + $p3.ToString('X') + ' p4=0x' + $p4.ToString('X'))
    } catch { W ('  ' + $f.Name + ' | parse error: ' + $_.Exception.Message) }
}

W '=== LiveKernelReports / MEMORY.DMP / WER ==='
foreach ($p in @('C:\Windows\LiveKernelReports', 'C:\Windows\MEMORY.DMP', 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive')) {
    if (Test-Path -LiteralPath $p) {
        $it = Get-Item -LiteralPath $p -ErrorAction SilentlyContinue
        if ($it.PSIsContainer) {
            $fs = @(Get-ChildItem -LiteralPath $p -Recurse -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 20)
            W ('  ' + $p + ' | files=' + @(Get-ChildItem -LiteralPath $p -Recurse -File -ErrorAction SilentlyContinue).Count)
            foreach ($f in $fs) { W ('    ' + $f.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $f.Length + ' | ' + $f.FullName) }
        } else {
            W ('  ' + $p + ' | ' + $it.Length + ' bytes | ' + $it.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss'))
        }
    } else { W ('  ' + $p + ' | NOT FOUND') }
}

$outPath = Join-Path $OutDir 'minidumps_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
