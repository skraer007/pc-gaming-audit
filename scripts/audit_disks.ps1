param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [string]$ReadTestDrive = '',
    [int]$ReadTestGB = 4,
    [string]$Since = ''
)
# Read-only disk/SMART audit. Optional -ReadTestDrive performs a read-only scan
# and compares SMART attribute 199 (UDMA CRC) before/after.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

function Get-SmartMap {
    $map = @{}
    try {
        $data = Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictData -ErrorAction Stop
        foreach ($d in @($data)) {
            $b = $d.VendorSpecific
            if (-not $b -or $b.Length -lt 362) { continue }
            $attrs = @{}
            for ($i = 0; $i -lt 30; $i++) {
                $o = 2 + $i * 12
                if ($o + 12 -gt $b.Length) { break }
                $aid = [int]$b[$o]
                if ($aid -eq 0) { continue }
                $raw = [BitConverter]::ToUInt64(([byte[]]@($b[$o+5], $b[$o+6], $b[$o+7], $b[$o+8], $b[$o+9], $b[$o+10], 0, 0)), 0)
                $attrs[$aid] = @{ Raw = $raw; Val = [int]$b[$o+3]; Worst = [int]$b[$o+4] }
            }
            $map[[string]$d.InstanceName] = $attrs
        }
    } catch { W ('SMART read error: ' + $_.Exception.Message) }
    return $map
}

W ('checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
W ('elevated=' + $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))

W '=== physical disks ==='
foreach ($d in @(Get-PhysicalDisk)) {
    W ('  DeviceId=' + $d.DeviceId + ' | ' + $d.FriendlyName + ' | media=' + $d.MediaType + ' | bus=' + $d.BusType + ' | sizeGB=' + [math]::Round($d.Size/1GB,1) + ' | health=' + $d.HealthStatus + ' | op=' + $d.OperationalStatus + ' | fw=' + $d.FirmwareVersion)
    $c = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
    if ($c) {
        W ('    reliability: wear=' + $c.Wear + ' temp=' + $c.Temperature + ' powerOnHours=' + $c.PowerOnHours + ' readErrorsTotal=' + $c.ReadErrorsTotal + ' readErrorsUncorrected=' + $c.ReadErrorsUncorrected + ' writeErrorsTotal=' + $c.WriteErrorsTotal + ' writeErrorsUncorrected=' + $c.WriteErrorsUncorrected)
    }
}

W '=== drive mapping ==='
foreach ($d in @(Get-CimInstance Win32_DiskDrive)) {
    W ('  Index=' + $d.Index + ' | ' + $d.Model + ' | ' + $d.InterfaceType + ' | sizeGB=' + [math]::Round([double]$d.Size/1GB,1) + ' | PNP=' + $d.PNPDeviceID)
}
foreach ($l in @(Get-CimInstance Win32_LogicalDisk)) {
    W ('  ' + $l.DeviceID + ' | ' + $l.VolumeName + ' | sizeGB=' + [math]::Round([double]$l.Size/1GB,1) + ' | freeGB=' + [math]::Round([double]$l.FreeSpace/1GB,1) + ' | ' + $l.FileSystem)
}

W '=== SMART attributes (WMI FailurePredictData) ==='
$smart = Get-SmartMap
if ($smart.Keys.Count -eq 0) { W '  none / access denied (run elevated) - UNVERIFIED' }
foreach ($inst in $smart.Keys) {
    W ('  [' + $inst + ']')
    foreach ($k in @(5, 9, 12, 194, 196, 197, 198, 199)) {
        if ($smart[$inst].ContainsKey($k)) {
            $a = $smart[$inst][$k]
            W ('    attr' + $k + ' raw=' + $a.Raw + ' val=' + $a.Val + ' worst=' + $a.Worst)
        }
    }
}

W '=== storage/event summary ==='
$sinceDt = $null
if ($Since) { try { $sinceDt = [datetime]::Parse($Since) } catch { } }
$sys = @(Get-WinEvent -FilterHashtable @{LogName='System'} -ErrorAction SilentlyContinue)
if ($sinceDt) { $sys = @($sys | Where-Object { $_.TimeCreated -ge $sinceDt }) }
$d153 = @($sys | Where-Object { $_.ProviderName -eq 'disk' -and $_.Id -eq 153 })
$s129 = @($sys | Where-Object { $_.ProviderName -eq 'storahci' -and $_.Id -eq 129 })
$whea = @($sys | Where-Object { $_.ProviderName -match 'WHEA-Logger' })
$tdr = @($sys | Where-Object { ($_.ProviderName -match 'nvlddmkm') -or ($_.Id -eq 4101) })
W ('  disk153_total=' + $d153.Count + ' storahci129_total=' + $s129.Count + ' whea_total=' + $whea.Count + ' nvlddmkm_or_4101_total=' + $tdr.Count)
if ($sinceDt) { W ('  window_since=' + $sinceDt.ToString('yyyy-MM-dd HH:mm:ss')) }
if ($d153.Count -gt 0) {
    $byDay = $d153 | Group-Object { $_.TimeCreated.ToString('yyyy-MM-dd') } | Sort-Object Name
    foreach ($g in $byDay) { W ('  disk153 ' + $g.Name + ': ' + $g.Count) }
    foreach ($e in @($d153 | Sort-Object TimeCreated | Select-Object -Last 5)) {
        $m = ($e.Message -replace '\s+', ' ')
        W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $m.Substring(0, [math]::Min(180, $m.Length)))
    }
}
if ($s129.Count -gt 0) {
    foreach ($e in @($s129 | Sort-Object TimeCreated | Select-Object -Last 5)) {
        $m = ($e.Message -replace '\s+', ' ')
        W ('    storahci129 ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + $m.Substring(0, [math]::Min(180, $m.Length)))
    }
}
if ($whea.Count -gt 0) {
    foreach ($e in @($whea | Sort-Object TimeCreated | Select-Object -Last 5)) {
        W ('    whea ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' id=' + $e.Id + ' | ' + (($e.Message -replace '\s+', ' ')).Substring(0, [math]::Min(160, ($e.Message -replace '\s+', ' ').Length)))
    }
}

if ($ReadTestDrive) {
    W ('=== read-only test ' + $ReadTestDrive + ' limitGB=' + $ReadTestGB + ' ===')
    $drive = $ReadTestDrive.TrimEnd('\') + '\'
    if (-not (Test-Path -LiteralPath $drive)) { W ('  drive not found: ' + $drive) }
    else {
        $before = Get-SmartMap
        $flatBefore = @{}
        foreach ($inst in $before.Keys) { if ($before[$inst].ContainsKey(199)) { $flatBefore[$inst] = $before[$inst][199].Raw } }
        $tStart = Get-Date
        $limit = [int64]$ReadTestGB * 1GB
        $buf = New-Object 'byte[]' (1MB)
        $total = [int64]0
        $filesCnt = 0
        $files = @(Get-ChildItem -LiteralPath $drive -Recurse -File -ErrorAction SilentlyContinue | Sort-Object Length -Descending | Select-Object -First 60)
        foreach ($f in $files) {
            if ($total -ge $limit) { break }
            if ($f.Length -eq 0) { continue }
            try {
                $fs = [System.IO.File]::Open($f.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
                try {
                    while ($total -lt $limit) {
                        $n = $fs.Read($buf, 0, $buf.Length)
                        if ($n -le 0) { break }
                        $total += $n
                    }
                } finally { $fs.Close() }
                $filesCnt++
            } catch { }
        }
        $elapsed = ((Get-Date) - $tStart).TotalSeconds
        W ('  readMB=' + [math]::Round($total/1MB,1) + ' files=' + $filesCnt + ' seconds=' + [math]::Round($elapsed,1) + ' speedMBps=' + $(if ($elapsed -gt 0) { [math]::Round(($total/1MB)/$elapsed,1) } else { 0 }))
        $after = Get-SmartMap
        foreach ($inst in $after.Keys) {
            if ($after[$inst].ContainsKey(199)) {
                $raw199 = $after[$inst][199].Raw
                $delta = ''
                if ($flatBefore.ContainsKey($inst)) { $delta = ' delta=' + ($raw199 - $flatBefore[$inst]) }
                W ('  attr199 ' + $inst + ' raw=' + $raw199 + $delta)
            }
        }
        $new153 = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$tStart} -ErrorAction SilentlyContinue | Where-Object { ($_.ProviderName -eq 'disk' -and $_.Id -eq 153) -or ($_.ProviderName -eq 'storahci' -and $_.Id -eq 129) -or ($_.ProviderName -match 'WHEA-Logger') })
        W ('  new_storage_or_whea_events_during_test=' + $new153.Count)
    }
}

$outPath = Join-Path $OutDir 'disks_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
