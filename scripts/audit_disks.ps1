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

$script:SmartStatus = 'ok'
$script:SmartError = ''
function Get-SmartMap {
    $map = @{}
    $script:SmartStatus = 'ok'
    $script:SmartError = ''
    try {
        $data = @(Get-CimInstance -Namespace root\wmi -ClassName MSStorageDriver_FailurePredictData -ErrorAction Stop)
        foreach ($d in $data) {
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
    } catch {
        $script:SmartError = $_.Exception.Message
        if ($script:SmartError -match '(?i)not supported|unsupported|not applicable|does not support|not implemented|invalid class|\u043d\u0435 \u043f\u043e\u0434\u0434\u0435\u0440\u0436\u0438\u0432\u0430\u0435\u0442\u0441\u044f') { $script:SmartStatus = 'not_supported' }
        elseif ($script:SmartError -match '(?i)access|denied|privilege|unauthorized|\u043e\u0442\u043a\u0430\u0437\u0430\u043d\u043e \u0432 \u0434\u043e\u0441\u0442\u0443\u043f\u0435') { $script:SmartStatus = 'access_denied' }
        else { $script:SmartStatus = 'error' }
    }
    return $map
}

W ('checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
$isAdmin = $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
W ('elevated=' + $isAdmin)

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
if ($smart.Keys.Count -eq 0) {
    W ('  WMI SMART status=' + $script:SmartStatus + $(if ($script:SmartError) { ' | error=' + $script:SmartError } else { '' }))
    if ($script:SmartStatus -eq 'not_supported') {
        W '  NVMe/unsupported device: WMI FailurePredictData is not applicable; use Get-StorageReliabilityCounter above - SMART attributes UNVERIFIED'
    } elseif ($script:SmartStatus -eq 'access_denied') {
        W '  access denied (run elevated) - UNVERIFIED'
    } elseif ($isAdmin) {
        W '  no SMART data returned by WMI (common for NVMe); storage reliability counters above are the available source - UNVERIFIED for SMART attributes'
    } else {
        W '  no SMART data returned (may need elevation or NVMe is not supported by WMI SMART) - UNVERIFIED'
    }
}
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
$sinceDt = (Get-Date).AddDays(-30)
if ($Since) { try { $sinceDt = [datetime]::Parse($Since) } catch { } }
$providers = @('disk','storahci','stornvme','volmgr','Ntfs','partmgr','Microsoft-Windows-WHEA-Logger','Microsoft-Windows-StorPort','Display','nvlddmkm')
$sys = @()
try {
    $sys = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$sinceDt; ProviderName=$providers} -ErrorAction Stop)
} catch {
    $sys = @(Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=$sinceDt} -ErrorAction SilentlyContinue | Where-Object { ($_.ProviderName -in $providers) -or ($_.ProviderName -match 'nvlddmkm|WHEA') })
}
$d153 = @($sys | Where-Object { $_.ProviderName -eq 'disk' -and $_.Id -eq 153 })
$s129 = @($sys | Where-Object { $_.ProviderName -eq 'storahci' -and $_.Id -eq 129 })
$whea = @($sys | Where-Object { $_.ProviderName -match 'WHEA-Logger' })
$tdr = @($sys | Where-Object { ($_.ProviderName -match 'nvlddmkm') -or ($_.Id -eq 4101) })
W ('  window_since=' + $sinceDt.ToString('yyyy-MM-dd HH:mm:ss'))
W ('  disk153_total=' + $d153.Count + ' storahci129_total=' + $s129.Count + ' whea_total=' + $whea.Count + ' nvlddmkm_or_4101_total=' + $tdr.Count)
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
