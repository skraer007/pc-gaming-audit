param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [int]$Days = 180
)
# Read-only: parses WHEA-Logger CPER records and lists nvlddmkm events.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

function HexToBytes([string]$h) {
    $h = ($h -replace '[^0-9A-Fa-f]', '')
    if ($h.Length % 2 -ne 0) { $h = '0' + $h }
    $b = New-Object 'byte[]' ($h.Length / 2)
    for ($i = 0; $i -lt $b.Length; $i++) { $b[$i] = [Convert]::ToByte($h.Substring($i * 2, 2), 16) }
    return $b
}
function U32([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt32($b, $o) }
function U16([byte[]]$b, [int]$o) { return [BitConverter]::ToUInt16($b, $o) }
function Bcd([byte]$x) { return [int]((($x >> 4) * 10) + ($x -band 0x0F)) }
function GuidAt([byte[]]$b, [int]$o) {
    $g = New-Object 'byte[]' 16
    [Array]::Copy($b, $o, $g, 0, 16)
    return ([Guid]::new($g)).ToString()
}

$known = @{
    '9876ccad-47b4-4bdb-b65e-16f193c4f3db' = 'Processor Generic'
    'e429faf1-3cb7-11d4-bca7-0080c73c8881' = 'IA32/X64 Processor (MCE)'
    'dc3ea0b0-a144-4797-b95b-53fa242b6e1d' = 'IA32/X64 Processor'
    'a5bc1114-6f64-4ede-b863-3e83ed7c83b1' = 'Memory Error'
    'd995e954-bbc1-430f-ad91-b44dcb3c6f35' = 'PCI Express'
    '81212a96-09ed-4996-9471-8d729c8e69ed' = 'Firmware Error'
    '61ec04fc-48e6-dad5-9758-c525712159ba' = 'Platform Memory'
}

W ('checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$since = (Get-Date).AddDays(-$Days)
$ev = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$since} -ErrorAction SilentlyContinue |
    Where-Object { $_.ProviderName -match 'WHEA-Logger|nvlddmkm' } | Sort-Object TimeCreated)
W ('events_last_' + $Days + '_days=' + $ev.Count)
foreach ($e in $ev) {
    W ('=== ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $e.ProviderName + ' | id=' + $e.Id + ' | level=' + $e.LevelDisplayName + ' ===')
    if ($e.ProviderName -match 'WHEA') {
        $xml = [xml]$e.ToXml()
        $rd = $xml.Event.EventData.Data | Where-Object { $_.Name -eq 'RawData' }
        $hex = $rd.'#text'
        if (-not $hex) { W '  no RawData'; continue }
        $b = HexToBytes $hex
        if ($b.Length -lt 128) { W ('  raw too short=' + $b.Length); continue }
        W ('  raw_bytes=' + $b.Length + ' sig=' + [System.Text.Encoding]::ASCII.GetString($b, 0, 4) + ' rev=0x' + (U16 $b 4).ToString('X4') + ' secCount=' + (U16 $b 10) + ' severity=' + (U32 $b 12))
        $tsText = 'UNVERIFIED'
        try {
            $sec = Bcd $b[24]; $min = Bcd $b[25]; $hr = Bcd $b[26]
            $day = Bcd $b[28]; $mo = Bcd $b[29]; $yr = Bcd $b[30]; $cen = Bcd $b[31]
            if ($yr -lt 100) { $yr = $cen * 100 + $yr }
            if ($hr -le 23 -and $min -le 59 -and $sec -le 59 -and $day -ge 1 -and $day -le 31 -and $mo -ge 1 -and $mo -le 12 -and $yr -ge 2000 -and $yr -le 2100) {
                $tsText = [datetime]::new($yr, $mo, $day, $hr, $min, $sec).ToString('yyyy-MM-dd HH:mm:ss')
            }
        } catch { }
        W ('  timestamp=' + $tsText + ' (CPER BCD)')
        W ('  platformGuid=' + (GuidAt $b 32) + ' creatorGuid=' + (GuidAt $b 48))
        $sc = (U16 $b 10)
        for ($s = 0; $s -lt $sc; $s++) {
            $o = 128 + $s * 72
            if ($o + 72 -gt $b.Length) { break }
            $so = U32 $b $o
            $sl = U32 $b ($o + 4)
            $g = (GuidAt $b ($o + 16)).ToLower()
            $nm = $known[$g]
            if (-not $nm) { $nm = 'unknown' }
            W ('  section ' + $s + ': offset=0x' + $so.ToString('X') + ' len=' + $sl + ' type=' + $g + ' [' + $nm + '] sev=' + (U32 $b ($o + 12)))
            if ($so + 16 -le $b.Length) {
                $take = [math]::Min(64, $b.Length - $so)
                W ('    payload first ' + $take + ': ' + (([BitConverter]::ToString($b, $so, $take)) -replace '-', ' '))
            }
        }
    } else {
        $m = ($e.Message -replace '\s+', ' ').Trim()
        W ('  ' + $m.Substring(0, [math]::Min(260, $m.Length)))
    }
}
$outPath = Join-Path $OutDir 'whea_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
