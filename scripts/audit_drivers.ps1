param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Read-only driver inventory: problem devices, GPU/display driver, key device drivers,
# old/generic drivers for review, and official vendor support pages.
# It does NOT download or install anything.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

$isAdmin = $false
try { $isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { }

function Get-VendorUrl([string]$text) {
    $t = ([string]$text).ToLowerInvariant()
    if ($t -match 'nvidia') { return 'https://www.nvidia.com/en-us/drivers/' }
    if ($t -match 'advanced micro devices|\bamd\b') { return 'https://www.amd.com/en/support/download/drivers.html' }
    if ($t -match 'intel') { return 'https://www.intel.com/content/www/us/en/download-center/home.html' }
    if ($t -match 'realtek') { return 'https://www.realtek.com/Download/List?cate_id=583' }
    return ''
}

function Get-BoardSupportUrl([string]$mfr) {
    $t = ([string]$mfr).ToLowerInvariant()
    if ($t -match 'micro-star|\bmsi\b') { return 'https://www.msi.com/support' }
    if ($t -match 'asus|asustek') { return 'https://www.asus.com/support/' }
    if ($t -match 'gigabyte') { return 'https://www.gigabyte.com/Support' }
    if ($t -match 'asrock') { return 'https://www.asrock.com/support/index.asp' }
    if ($t -match 'lenovo') { return 'https://pcsupport.lenovo.com/' }
    if ($t -match 'hewlett|hp inc|\bhp\b') { return 'https://support.hp.com/' }
    if ($t -match 'dell') { return 'https://www.dell.com/support/home/' }
    if ($t -match 'acer') { return 'https://www.acer.com/us-en/support' }
    if ($t -match 'asus') { return 'https://www.asus.com/support/' }
    return ''
}

function Convert-ToDate($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [datetime]) { return $v }
    $s = [string]$v
    if (-not $s) { return $null }
    try { return [Management.ManagementDateTimeConverter]::ToDateTime($s) } catch { }
    try { return [datetime]::Parse($s, [Globalization.CultureInfo]::InvariantCulture) } catch { }
    return $null
}

$now = Get-Date
W ('checked_at=' + $now.ToString('yyyy-MM-dd HH:mm:ss') + ' | elevated=' + $isAdmin)

$board = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
$cs = Get-CimInstance Win32_ComputerSystem | Select-Object -First 1
$boardMfr = ''
$boardModel = ''
if ($board) { $boardMfr = [string]$board.Manufacturer; $boardModel = [string]$board.Product }
$biosDate = ''
if ($bios) {
    $bd = Convert-ToDate $bios.ReleaseDate
    if ($bd) { $biosDate = $bd.ToString('yyyy-MM-dd') }
}
W ('board=' + $boardMfr + ' ' + $boardModel + ' | bios=' + [string]$bios.SMBIOSBIOSVersion + ' | bios_date=' + $biosDate)
W ('pc=' + [string]$cs.Manufacturer + ' ' + [string]$cs.Model)

# PnP problem map (InstanceId -> Problem string)
$probMap = @{}
$problemList = New-Object 'System.Collections.Generic.List[object]'
try {
    foreach ($d in @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue)) {
        $st = [string]$d.Status
        $pr = [string]$d.Problem
        if ($st -ne 'OK' -or ($pr -and $pr -ne 'CM_PROB_NONE')) {
            if ($d.InstanceId) { $probMap[[string]$d.InstanceId] = $pr }
            $problemList.Add([pscustomobject]@{
                Status = $st; Problem = $pr; Class = [string]$d.Class;
                Name = [string]$d.FriendlyName; Id = [string]$d.InstanceId
            })
        }
    }
} catch { }

W ''
W '=== PROBLEM DEVICES (Status != OK or Problem != NONE) ==='
W ('count=' + $problemList.Count)
foreach ($p in $problemList) {
    $note = ''
    if ($p.Problem -eq 'CM_PROB_DISABLED') { $note = ' | disabled (may be intentional - review, do not auto-enable)' }
    elseif ($p.Problem -eq 'CM_PROB_FAILED_INSTALL') { $note = ' | driver not installed - update needed' }
    elseif ($p.Problem -eq 'CM_PROB_FAILED_POST_START' -or $p.Problem -eq 'CM_PROB_DRIVER_FAILED_LOAD') { $note = ' | device/driver error - update or rollback needed' }
    elseif ($p.Problem -eq 'CM_PROB_NEED_RESTART') { $note = ' | restart needed' }
    W ('  ' + $p.Class + ' | ' + $p.Name + ' | status=' + $p.Status + ' | problem=' + $p.Problem + $note)
    W ('      id=' + $p.Id)
}

# GPU summary
$gpuRows = New-Object 'System.Collections.Generic.List[string]'
$gpuVendorUrl = ''
$genericGpu = 0
try {
    foreach ($g in @(Get-CimInstance Win32_VideoController | Where-Object { $_.Name })) {
        $gd = Convert-ToDate $g.DriverDate
        $age = ''
        if ($gd) { $age = [string]([int]($now - $gd).TotalDays) }
        $url = Get-VendorUrl ([string]$g.AdapterCompatibility + ' ' + [string]$g.Name)
        $gpuVendorUrl = $url
        $flag = ''
        if ([string]$g.Name -match '(?i)Microsoft Basic') { $flag = ' | GENERIC_DRIVER - install vendor driver'; $genericGpu++ }
        $line = '  ' + [string]$g.Name + ' | vendor=' + [string]$g.AdapterCompatibility + ' | driver=' + [string]$g.DriverVersion + ' | date=' + $(if ($gd) { $gd.ToString('yyyy-MM-dd') } else { 'UNVERIFIED' }) + ' | age_days=' + $age + $flag
        $gpuRows.Add($line)
        if ($url) { $gpuRows.Add('      vendor_page=' + $url) }
    }
} catch { }

W ''
W '=== GPU / DISPLAY DRIVERS ==='
if ($gpuRows.Count -eq 0) { W '  UNVERIFIED (Win32_VideoController returned no adapters)' }
foreach ($l in $gpuRows) { W $l }

# Key-class driver inventory
$keyClasses = @('DISPLAY', 'NET', 'MEDIA', 'HDC', 'SCSIADAPTER', 'USB', 'BLUETOOTH', 'SYSTEM', 'SECURITYDEVICES', 'BATTERY', 'HIDCLASS', 'KEYBOARD', 'MOUSE', 'MONITOR', 'FIRMWARE')
$rows = New-Object 'System.Collections.Generic.List[object]'
try {
    foreach ($d in @(Get-CimInstance Win32_PnPSignedDriver | Where-Object { $_.DeviceName -and $_.DriverVersion })) {
        $cls = ([string]$d.DeviceClass).ToUpperInvariant()
        $prov = [string]$d.DriverProviderName
        $isMs = ($prov -match '(?i)^Microsoft')
        $pnpid = [string]$d.DeviceID
        $hasProblem = ($pnpid -and $probMap.ContainsKey($pnpid) -and $probMap[$pnpid] -ne 'CM_PROB_DISABLED' -and $probMap[$pnpid] -ne 'CM_PROB_NONE')
        if ($keyClasses -notcontains $cls -and $isMs) { continue }
        if ($isMs -and -not $hasProblem) { continue }
        $dd = Convert-ToDate $d.DriverDate
        $age = -1
        if ($dd) { $age = [int]($now - $dd).TotalDays }
        $flag = ''
        if ($hasProblem) { $flag = 'PROBLEM' }
        elseif ($age -gt 1095) { $flag = 'OLD_REVIEW' }
        $rows.Add([pscustomobject]@{
            Class = $cls; DeviceName = [string]$d.DeviceName; DriverVersion = [string]$d.DriverVersion;
            DriverDate = $(if ($dd) { $dd.ToString('yyyy-MM-dd') } else { '' }); AgeDays = $age;
            Provider = $prov; Manufacturer = [string]$d.Manufacturer; InfName = [string]$d.InfName;
            IsSigned = [string]$d.IsSigned; Problem = $(if ($pnpid -and $probMap.ContainsKey($pnpid)) { [string]$probMap[$pnpid] } else { '' });
            Flag = $flag
        })
    }
} catch { }

$rowsCsv = @($rows | Sort-Object Class, DeviceName, DriverVersion -Unique)
try {
    $csvPath = Join-Path $OutDir 'drivers.csv'
    $rowsCsv | Select-Object Class, DeviceName, DriverVersion, DriverDate, AgeDays, Provider, Manufacturer, InfName, IsSigned, Problem, Flag |
        Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8
} catch { }

W ''
W '=== KEY DRIVERS (Display / Network / Audio / Chipset / Storage / USB / Bluetooth / System) ==='
W ('rows=' + $rowsCsv.Count)
$shown = 0
foreach ($r in @($rowsCsv | Sort-Object Class, DeviceName)) {
    $tag = ''
    if ($r.Flag) { $tag = '[' + $r.Flag + '] ' }
    W ('  ' + $tag + $r.Class + ' | ' + $r.DeviceName + ' | ver=' + $r.DriverVersion + ' | date=' + $r.DriverDate + ' | age_days=' + $r.AgeDays + ' | provider=' + $r.Provider)
    $shown++
}

W ''
W '=== OLD DRIVERS FOR REVIEW (age > 3 years; age alone is not a fault) ==='
W ('count=' + @($rowsCsv | Where-Object { $_.Flag -eq 'OLD_REVIEW' }).Count)
foreach ($r in @($rowsCsv | Where-Object { $_.Flag -eq 'OLD_REVIEW' } | Sort-Object AgeDays -Descending | Select-Object -First 20)) {
    W ('  ' + $r.Class + ' | ' + $r.DeviceName + ' | ver=' + $r.DriverVersion + ' | date=' + $r.DriverDate + ' | age_days=' + $r.AgeDays + ' | provider=' + $r.Provider)
}

W ''
W '=== WHERE TO GET DRIVERS (official pages only; never use driver-booster sites) ==='
$boardUrl = Get-BoardSupportUrl $boardMfr
$csUrl = Get-BoardSupportUrl ([string]$cs.Manufacturer)
if ($gpuVendorUrl) { W ('  GPU: ' + $gpuVendorUrl) }
if ($boardUrl) { W ('  Motherboard/chipset/audio/LAN: ' + $boardUrl + ' (' + $boardMfr + ' ' + $boardModel + ')') }
elseif ($csUrl) { W ('  PC vendor support: ' + $csUrl + ' (' + [string]$cs.Manufacturer + ' ' + [string]$cs.Model + ')') }
else { W '  Motherboard/PC vendor page: UNVERIFIED (vendor not recognized; open the vendor support site for ' + $boardMfr + ' ' + $boardModel + ')' }
W '  NVIDIA / AMD / Intel GPU drivers: use the GPU vendor page above (or the vendor app if already installed).'
W '  Windows Update can also offer driver updates (Settings > Windows Update > Optional updates).'

W ''
W '=== HOW TO DECIDE ==='
$must = @($problemList | Where-Object { $_.Problem -eq 'CM_PROB_FAILED_INSTALL' -or $_.Problem -eq 'CM_PROB_FAILED_POST_START' -or $_.Problem -eq 'CM_PROB_DRIVER_FAILED_LOAD' -or $_.Problem -eq 'CM_PROB_NEED_RESTART' })
W ('  device_problems=' + $problemList.Count + ' | must_fix_candidates=' + $must.Count + ' | generic_gpu=' + $genericGpu)
W '  Priority: problems/errors and generic GPU driver first; then drivers tied to fresh crashes/events (nvlddmkm/TDR, NDIS/network, storage, USB).'
W '  Old date alone is not a reason to update a working driver. Do not update BIOS or chipset blindly.'
W '  Download to _pc_audit/drivers/ with prepare_driver_update.ps1, then install manually or silent only after user approval.'
W '  Save your work and expect one reboot; graphics driver install may make the screen blink for a few seconds (normal).'

$outPath = Join-Path $OutDir 'drivers_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
