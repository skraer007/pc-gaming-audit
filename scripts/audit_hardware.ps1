param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Read-only hardware summary (vendor-neutral): CPU, GPU, RAM, disks, displays, network.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

W ('checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$os = Get-CimInstance Win32_OperatingSystem
$cs = Get-CimInstance Win32_ComputerSystem
$cv = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$board = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
$battery = @(Get-CimInstance Win32_Battery)
$pcType = [int]$cs.PCSystemType
$typeName = switch ($pcType) { 1 { 'Desktop' } 2 { 'Laptop/Mobile' } 3 { 'Workstation' } 4 { 'Server' } default { 'Unknown/' + $pcType } }
if ($battery.Count -gt 0 -and $pcType -eq 1) { $typeName += ' (battery present)' }

W '=== System ==='
W ('OS: ' + $os.Caption + ' | version=' + $os.Version + ' | build=' + $os.BuildNumber + '.' + $cv.UBR + ' | display=' + $cv.DisplayVersion + ' | arch=' + $os.OSArchitecture)
W ('Computer: ' + $cs.Manufacturer + ' ' + $cs.Model + ' | type=' + $typeName + ' | hypervisor=' + $cs.HypervisorPresent)
W ('Board: ' + $board.Manufacturer + ' ' + $board.Product + ' ' + $board.Version)
W ('BIOS: ' + $bios.Manufacturer + ' ' + $bios.SMBIOSBIOSVersion + ' | date=' + $bios.ReleaseDate)

W ''
W '=== CPU ==='
W ($cpu.Name + ' | vendor=' + $cpu.Manufacturer + ' | cores=' + $cpu.NumberOfCores + ' | threads=' + $cpu.NumberOfLogicalProcessors + ' | maxMHz=' + $cpu.MaxClockSpeed + ' | socket=' + $cpu.SocketDesignation)

W ''
W '=== Memory ==='
$totalGB = [math]::Round([double]$cs.TotalPhysicalMemory / 1GB, 1)
W ('Total: ' + $totalGB + ' GB')
foreach ($m in @(Get-CimInstance Win32_PhysicalMemory)) {
    W ('  ' + $m.DeviceLocator + ' | ' + [math]::Round([double]$m.Capacity / 1GB, 1) + ' GB | speed=' + $m.Speed + ' | configured=' + $m.ConfiguredClockSpeed + ' | ' + $m.Manufacturer + ' | ' + ([string]$m.PartNumber).Trim())
}

W ''
W '=== GPU ==='
foreach ($g in @(Get-CimInstance Win32_VideoController)) {
    W ('  ' + $g.Name + ' | vendor=' + $g.AdapterCompatibility + ' | driver=' + $g.DriverVersion + ' | date=' + $g.DriverDate + ' | mode=' + $g.CurrentHorizontalResolution + 'x' + $g.CurrentVerticalResolution + '@' + $g.CurrentRefreshRate + ' | pnp=' + $g.PNPDeviceID)
}

W ''
W '=== Storage ==='
$pd = @(Get-PhysicalDisk)
$disksByNumber = @{}
foreach ($d in @(Get-Disk)) { $disksByNumber[[int]$d.Number] = $d }
foreach ($d in $pd) {
    $bus = [string]$d.BusType
    $media = [string]$d.MediaType
    W ('  disk' + $d.DeviceId + ': ' + $d.FriendlyName + ' | media=' + $media + ' | bus=' + $bus + ' | sizeGB=' + [math]::Round([double]$d.Size / 1GB, 1) + ' | health=' + $d.HealthStatus + ' | op=' + $d.OperationalStatus + ' | fw=' + $d.FirmwareVersion)
}
foreach ($p in @(Get-Partition | Where-Object { $_.DriveLetter })) {
    $letter = [string]$p.DriveLetter
    $dk = $disksByNumber[[int]$p.DiskNumber]
    $pdObj = $pd | Where-Object { [int]$_.DeviceId -eq [int]$p.DiskNumber } | Select-Object -First 1
    $vol = Get-Volume -DriveLetter $letter -ErrorAction SilentlyContinue
    $diskName = ''
    if ($pdObj) { $diskName = $pdObj.FriendlyName + ' [' + $pdObj.MediaType + '/' + $pdObj.BusType + ']' }
    elseif ($dk) { $diskName = 'disk ' + $dk.Number }
    $volInfo = ''
    if ($vol) { $volInfo = 'sizeGB=' + [math]::Round([double]$vol.Size / 1GB, 1) + ' freeGB=' + [math]::Round([double]$vol.SizeRemaining / 1GB, 1) + ' fs=' + $vol.FileSystemType }
    W ('  ' + $letter + ': ' + $diskName + ' | ' + $volInfo)
}

W ''
W '=== Displays ==='
foreach ($m in @(Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID)) {
    $nm = (($m.UserFriendlyName | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join '')
    $mf = (($m.ManufacturerName | Where-Object { $_ -ne 0 } | ForEach-Object { [char]$_ }) -join '')
    W ('  ' + $nm + ' | mfr=' + $mf + ' | year=' + $m.YearOfManufacture + ' | active=' + $m.Active + ' | ' + $m.InstanceName)
}
foreach ($d in @(Get-CimInstance Win32_DesktopMonitor)) {
    W ('  desktopMonitor: ' + $d.Name + ' | ' + $d.ScreenWidth + 'x' + $d.ScreenHeight + ' | pnp=' + $d.PNPDeviceID)
}

W ''
W '=== Network adapters ==='
foreach ($a in @(Get-NetAdapter)) {
    $ips = @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress + '/' + $_.PrefixLength })
    W ('  ' + $a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status + ' | ifIndex=' + $a.ifIndex + ' | speed=' + $a.LinkSpeed + ' | ip=' + ($ips -join ',') + ' | driver=' + $a.DriverVersion + ' | provider=' + $a.DriverProvider)
}

W ''
W '=== Power / battery ==='
$scheme = (& powercfg.exe /getactivescheme 2>$null | Out-String).Trim()
W ('  active_scheme=' + $scheme)
foreach ($b in $battery) {
    W ('  battery: ' + $b.Name + ' | status=' + $b.BatteryStatus + ' | charge%=' + $b.EstimatedChargeRemaining)
}

$outPath = Join-Path $OutDir 'hardware_summary.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
