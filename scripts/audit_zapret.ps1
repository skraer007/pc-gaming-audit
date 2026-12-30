param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [int]$SinceDays = 30
)
# Read-only zapret audit: service ImagePath length/sections, --wf-raw-filter,
# GameFilter placeholder ports, WinDivert, user exclusion lists, Karing conflicts, recent events.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }
function Trim-Text([string]$s, [int]$n) {
    if (-not $s) { return '' }
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -gt $n) { return $s.Substring(0, $n) + '...' }
    return $s
}
function ConvertTo-UInt32Ip([string]$ip) {
    $b = [Net.IPAddress]::Parse($ip).GetAddressBytes()
    return ([uint64]$b[0] * 16777216 + [uint64]$b[1] * 65536 + [uint64]$b[2] * 256 + [uint64]$b[3])
}
function Test-ListCoversIp([string]$ip, [string[]]$entries) {
    if (-not $ip) { return $false }
    $ipU = ConvertTo-UInt32Ip $ip
    $all = [uint64]4294967295
    foreach ($e in @($entries)) {
        $t = ([string]$e).Trim()
        if (-not $t -or $t.StartsWith('#')) { continue }
        $m = [regex]::Match($t, '^(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})(?:/(\d{1,2}))?$')
        if (-not $m.Success) { continue }
        $net = ConvertTo-UInt32Ip $m.Groups[1].Value
        $p = 32
        if ($m.Groups[2].Success) { $p = [int]$m.Groups[2].Value }
        $hostBits = 32 - $p
        $mask = [uint64]($all - ([math]::Pow(2, $hostBits) - 1))
        if (($ipU -band $mask) -eq ($net -band $mask)) { return $true }
    }
    return $false
}
function Read-ListFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return @() }
    return @(Get-Content -LiteralPath $path -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
}
function Find-KaringConfigDirLocal {
    foreach ($c in @((Join-Path $env:APPDATA 'karing\karing'), (Join-Path $env:APPDATA 'Karing\karing'), (Join-Path $env:LOCALAPPDATA 'karing\karing'), (Join-Path $env:ProgramData 'karing\karing'))) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'karing_setting.json'))) { return $c }
    }
    return ''
}

$now = Get-Date
$since = $now.AddDays(-$SinceDays)
W ('checked_at=' + $now.ToString('yyyy-MM-dd HH:mm:ss') + ' | window_days=' + $SinceDays)

# --- locate zapret services from registry (works even when Win32_Service fails on long ImagePath) ---
$regRoot = 'HKLM:\SYSTEM\CurrentControlSet\Services'
$svcNames = New-Object 'System.Collections.Generic.List[string]'
foreach ($k in @(Get-ChildItem -LiteralPath $regRoot -ErrorAction SilentlyContinue)) {
    $kn = [string]$k.PSChildName
    if ($kn -match '(?i)^windivert') { continue }
    $prop = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
    $ip = ''
    if ($prop -and $prop.PSObject.Properties['ImagePath']) { $ip = [string]$prop.ImagePath }
    if ($kn -match '(?i)^zapret|winws' -or ($ip -match '(?i)winws\d*\.exe')) {
        if (-not $svcNames.Contains($kn)) { $svcNames.Add($kn) }
    }
}
if ($svcNames.Count -eq 0) {
    W 'FINDING: zapret_service=NOT_FOUND (zapret not installed or service not registered)'
    $outPath = Join-Path $OutDir 'zapret_audit.txt'
    Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
    Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
    Write-Output 'zapret: not found'
    exit 0
}
W '=== services ==='
$zapretDir = ''
$exePath = ''
$imagePath = ''
$svcName = ''
foreach ($sn in $svcNames) {
    $key = Join-Path $regRoot $sn
    $kp = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
    $ip = ''
    if ($kp -and $kp.PSObject.Properties['ImagePath']) { $ip = [string]$kp.ImagePath }
    $start = $null
    if ($kp -and $kp.PSObject.Properties['Start']) { $start = $kp.Start }
    $type = $null
    if ($kp -and $kp.PSObject.Properties['Type']) { $type = $kp.Type }
    $svc = Get-Service -Name $sn -ErrorAction SilentlyContinue
    $state = ''
    if ($svc) { $state = [string]$svc.Status }
    if ($sn -match '(?i)^zapret$' -or (-not $svcName -and ($ip -match '(?i)winws'))) { $svcName = $sn }
    W ('  name=' + $sn + ' | state=' + $state + ' | regStart=' + $start + ' | regType=' + $type + ' | ImagePathLength=' + $ip.Length)
    if ($ip.Length -gt 3000) { W ('  FINDING: imagepath_length=' + $ip.Length + ' WARN (>3000; Windows service config/backup APIs can fail)') }
    if ($ip.Length -gt 0) {
        W ('  imagepath_head=' + (Trim-Text $ip 260))
        $mExe = [regex]::Match($ip, '^\s*"([^"]+)"')
        if ($mExe.Success) { $exePath = $mExe.Groups[1].Value }
        else { $exePath = (($ip -split '\s+')[0]).Trim('"') }
        if ($sn -eq $svcName -or -not $imagePath) { $imagePath = $ip }
    }
}
if ($svcName) {
    $svcObj = Get-Service -Name $svcName -ErrorAction SilentlyContinue
    W ('selected_service=' + $svcName + ' | state=' + $(if ($svcObj) { $svcObj.Status } else { 'not found' }))
}
if ($exePath) {
    $exePath = [Environment]::ExpandEnvironmentVariables($exePath)
    W ('exe_path=' + $exePath + ' | exists=' + (Test-Path -LiteralPath $exePath))
    if (Test-Path -LiteralPath $exePath) {
        $zapretDir = Split-Path -Parent $exePath
        $parentDir = Split-Path -Parent $zapretDir
        if ($parentDir -and (Test-Path -LiteralPath (Join-Path $parentDir 'lists'))) { $zapretDir = $parentDir }
    }
}
if (-not $zapretDir) {
    foreach ($c in @('C:\Zapret2', 'C:\zapret', 'C:\Program Files\zapret', 'C:\Program Files (x86)\zapret')) {
        if (-not (Test-Path -LiteralPath $c)) { continue }
        $sub = @(Get-ChildItem -LiteralPath $c -Directory -ErrorAction SilentlyContinue | Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName 'winws2.exe')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'lists')) } | Select-Object -First 1)
        if ($sub.Count -gt 0) { $zapretDir = $sub[0].FullName } else { $zapretDir = $c }
        break
    }
}
W ('zapret_dir=' + $zapretDir)
W ('FINDING: service=' + $(if ($svcName) { $svcName } else { 'UNKNOWN' }) + ' present=yes')

# --- imagepath arguments ---
W ''
W '=== ImagePath checks ==='
$rawFilter = ''
$m = [regex]::Match($imagePath, '--wf-raw-filter(?:=|\s+)(?:"([^"]*)"|(\S+))')
if ($m.Success) { $rawFilter = $m.Groups[1].Value; if (-not $rawFilter) { $rawFilter = $m.Groups[2].Value } }
if ($rawFilter) {
    W ('wf_raw_filter=' + $rawFilter)
    $ifIdx = @()
    foreach ($mm in [regex]::Matches($rawFilter, 'ifIdx\s*==\s*(\d+)')) { $ifIdx += [int]$mm.Groups[1].Value }
    W ('wf_raw_filter_ifIndexes=' + (($ifIdx | Select-Object -Unique) -join ','))
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue)) {
        $mark = ''
        if ($ifIdx -contains [int]$a.ifIndex) { $mark = 'INCLUDED' } else { $mark = 'not-in-filter' }
        W ('  adapter ifIndex=' + $a.ifIndex + ' | ' + $a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status + ' | ' + $mark)
    }
} else {
    W 'wf_raw_filter=MISSING'
    W 'FINDING: wf_raw_filter=MISSING (WinDivert may intercept TUN/loopback/all adapters)'
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue)) {
        W ('  adapter ifIndex=' + $a.ifIndex + ' | ' + $a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status)
    }
}
foreach ($opt in @('--wf-tcp-out','--wf-udp-out','--wf-tcp-in','--wf-udp-in')) {
    $mm = [regex]::Match($imagePath, [regex]::Escape($opt) + '(?:=|\s+)(?:"([^"]*)"|(\S+))')
    if ($mm.Success) {
        $val = $mm.Groups[1].Value; if (-not $val) { $val = $mm.Groups[2].Value }
        W ('  ' + $opt + '=' + $val)
    }
}
$gameFilter = [bool]($imagePath -match '(?i)GameFilter') -or [bool]($imagePath -match '--wf-(?:tcp|udp)-(?:out|in)(?:=|\s+)(?:"[^"]*\b12\b[^"]*"|\S*\b12\b)')
$port12 = [bool]($imagePath -match '(?i)(?:^|[,\s]|")\s*12\s*(?:,|$|")')
if ($gameFilter -or $port12) {
    W 'FINDING: gamefilter_placeholder=YES (check GameFilter TCP/UDP port 12 tokens in ImagePath)'
} else {
    W 'gamefilter_placeholder=NO'
}
W ('imagepath_length=' + $imagePath.Length + $(if ($imagePath.Length -gt 3000) { ' WARN' } else { '' }))

# --- WinDivert / winws process ---
W ''
W '=== WinDivert / winws ==='
foreach ($d in @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)windivert|zapret|winws' })) {
    W ('  driver=' + $d.Name + ' | state=' + $d.State + ' | start=' + $d.StartMode + ' | path=' + $d.PathName)
}
foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)winws|zapret' })) {
    W ('  process=' + $p.Name + ' | pid=' + $p.ProcessId + ' | cmd=' + (Trim-Text ([string]$p.CommandLine) 500))
}

# --- exclusion lists ---
W ''
W '=== user exclusion lists ==='
$listsRoot = $zapretDir
$ipsetPath = ''
$domainPath = ''
if ($listsRoot) {
    $ipsetPath = @(Get-ChildItem -LiteralPath $listsRoot -Recurse -Filter 'ipset-exclude-user.txt' -File -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.FullName })
    if ($ipsetPath.Count -gt 0) { $ipsetPath = [string]$ipsetPath[0] } else { $ipsetPath = '' }
    $domainPath = @(Get-ChildItem -LiteralPath $listsRoot -Recurse -Filter 'list-exclude-user.txt' -File -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.FullName })
    if ($domainPath.Count -gt 0) { $domainPath = [string]$domainPath[0] } else { $domainPath = '' }
}
W ('ipset_exclude_user=' + $(if ($ipsetPath) { $ipsetPath } else { 'NOT FOUND' }))
$ipEntries = @()
if ($ipsetPath) {
    $ipEntries = Read-ListFile $ipsetPath
    W ('  entries=' + $ipEntries.Count)
    foreach ($e in @($ipEntries | Select-Object -First 40)) { W ('    ' + $e) }
    if ($ipEntries.Count -gt 40) { W ('    ... +' + ($ipEntries.Count - 40) + ' more') }
    if (Test-ListCoversIp '127.0.0.1' $ipEntries) { W '  loopback_covered=yes' }
    else { W 'FINDING: loopback_missing_from_ipset_exclude=YES'; W '  loopback_covered=no' }
}
W ('domain_exclude_user=' + $(if ($domainPath) { $domainPath } else { 'NOT FOUND' }))
$domainEntries = @()
if ($domainPath) {
    $domainEntries = Read-ListFile $domainPath
    W ('  entries=' + $domainEntries.Count)
    foreach ($e in @($domainEntries | Select-Object -First 40)) { W ('    ' + $e) }
    if ($domainEntries.Count -gt 40) { W ('    ... +' + ($domainEntries.Count - 40) + ' more') }
}

# TUN adapter addresses and Karing VPN endpoints
W ''
W '=== Karing interaction ==='
$karingDir = Find-KaringConfigDirLocal
$karingProcs = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
W ('karing_present=' + $(if ($karingDir -or $karingProcs.Count -gt 0) { 'yes' } else { 'no' }) + ' | processes=' + $karingProcs.Count)
$tunAddrs = @()
foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)karing|tun|wintun|sing-box|wireguard|warp' -or $_.InterfaceDescription -match '(?i)karing|wintun|sing-box|tap-windows|wireguard' })) {
    W ('  tun_adapter=' + $a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status + ' | ifIndex=' + $a.ifIndex)
    foreach ($ip in @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
        if ($ip.IPAddress -and $ip.IPAddress -notmatch '^169\.254\.') {
            $tunAddrs += $ip.IPAddress
            W ('    ip=' + $ip.IPAddress + '/' + $ip.PrefixLength)
        }
    }
}
if ($tunAddrs.Count -eq 0) { W '  tun_addresses=none' }
if ($ipsetPath) {
    foreach ($ip in @($tunAddrs | Select-Object -Unique)) {
        if (Test-ListCoversIp $ip $ipEntries) { W ('  tun_ip_covered=' + $ip + ' yes') }
        else { W ('  FINDING: tun_ip_not_covered=' + $ip + ' (add TUN subnet to ipset-exclude-user.txt)'); W ('  tun_ip_covered=' + $ip + ' no') }
    }
}
$vpnIps = @()
if ($karingDir) {
    $corePath = Join-Path $karingDir 'service_core.json'
    if (Test-Path -LiteralPath $corePath) {
        try {
            $coreRaw = [IO.File]::ReadAllText($corePath, [Text.Encoding]::UTF8)
            if ($coreRaw -match '"type"\s*:\s*"tun"') { W '  karing_core_has_tun_inbound=yes' } else { W '  karing_core_has_tun_inbound=no' }
            $coreObj = $coreRaw | ConvertFrom-Json
            $finalTag = [string]$coreObj.route.final
            $hitOut = @($coreObj.outbounds | Where-Object { [string]$_.tag -eq $finalTag } | Select-Object -First 1)
            if ($hitOut.Count -gt 0) {
                $hot = $hitOut[0]
                if ([string]$hot.type -match '(?i)^(direct|block|dns)$') {
                    W ('  karing_active_outbound=direct/block/dns')
                } else {
                    $srv = [string]$hot.server
                    if ($srv -match '^\d{1,3}(\.\d{1,3}){3}$') {
                        $vpnIps += $srv
                        W ('  karing_active_server=' + $srv)
                    } else {
                        W ('  karing_active_server=domain-or-empty (UNVERIFIED)')
                    }
                }
            } else {
                W '  karing_active_outbound=not-resolved-from-route.final (UNVERIFIED)'
            }
        } catch { W ('  karing core parse error: ' + $_.Exception.Message) }
    }
    $settingPath = Join-Path $karingDir 'karing_setting.json'
    if (Test-Path -LiteralPath $settingPath) {
        try {
            $ks = [IO.File]::ReadAllText($settingPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
            W ('  karing_tun_enable=' + $ks.tun.enable + ' | auto_set_system_proxy=' + $ks.proxy.auto_set_system_proxy)
        } catch { }
    }
}
$vpnIps = @($vpnIps | Select-Object -Unique)
if ($vpnIps.Count -gt 0) {
    W ('  karing_vpn_endpoint_ips=' + ($vpnIps -join ', '))
    if ($ipsetPath) {
        foreach ($ip in $vpnIps) {
            if (Test-ListCoversIp $ip $ipEntries) { W ('  vpn_endpoint_covered=' + $ip + ' yes') }
            else { W ('  FINDING: vpn_endpoint_not_covered=' + $ip + ' (add /32 to ipset-exclude-user.txt to avoid zapret loops)'); W ('  vpn_endpoint_covered=' + $ip + ' no') }
        }
    }
} else { W '  karing_vpn_endpoint_ips=none-found-or-domain-only (UNVERIFIED)' }

# optional game exclusions when those platforms are installed
$hasBattleNet = [bool]((Test-Path -LiteralPath 'C:\Program Files (x86)\Battle.net\Battle.net Launcher.exe') -or (Test-Path -LiteralPath 'C:\Program Files\Battle.net\Battle.net Launcher.exe') -or (Get-Process -Name 'Battle.net' -ErrorAction SilentlyContinue))
$hasHoYo = [bool]((Test-Path -LiteralPath 'C:\Program Files\HoYoPlay\launcher.exe') -or (Get-Process -Name HoYoPlay, GenshinImpact, StarRail, ZenlessZoneZero -ErrorAction SilentlyContinue))
if ($hasBattleNet) {
    $hit = @($domainEntries | Where-Object { $_ -match '(?i)battle\.net|blizzard\.com' })
    if ($hit.Count -gt 0) { W '  battlenet_domain_excluded=yes' } else { W '  FINDING: battlenet_installed_but_not_in_domain_exclude=YES' }
}
if ($hasHoYo) {
    $hit = @($domainEntries | Where-Object { $_ -match '(?i)hoyoverse\.com|mihoyo\.com' })
    if ($hit.Count -gt 0) { W '  hoyoverse_domain_excluded=yes' } else { W '  FINDING: hoyoverse_installed_but_not_in_domain_exclude=YES' }
}

# --- recent events ---
W ''
W ('=== recent errors (last ' + $SinceDays + 'd) ===')
$capEv = @(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=513; StartTime=$since} -ErrorAction SilentlyContinue | Where-Object { $_.Message -match '(?i)zapret|winws' })
W ('  CAPI2 513 mentioning zapret/winws=' + $capEv.Count)
foreach ($e in @($capEv | Sort-Object TimeCreated | Select-Object -Last 3)) { W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + (Trim-Text $e.Message 200)) }
$scm = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=7000,7009,7031,7034; StartTime=$since} -ErrorAction SilentlyContinue | Where-Object { $_.Message -match '(?i)zapret|winws' })
W ('  SCM service errors mentioning zapret/winws=' + $scm.Count)
foreach ($e in @($scm | Sort-Object TimeCreated | Select-Object -Last 5)) { W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | id=' + $e.Id + ' | ' + (Trim-Text $e.Message 200)) }
$zapp = @(Get-WinEvent -FilterHashtable @{LogName='Application'; Id=1000,1002; StartTime=$since} -ErrorAction SilentlyContinue | Where-Object { $_.Message -match '(?i)winws|zapret' })
W ('  Application Error/Hang mentioning zapret/winws=' + $zapp.Count)
foreach ($e in @($zapp | Sort-Object TimeCreated | Select-Object -Last 3)) { W ('    ' + $e.TimeCreated.ToString('yyyy-MM-dd HH:mm:ss') + ' | ' + (Trim-Text $e.Message 200)) }
W ''
W '=== summary ==='
W ('svc=' + $svcName + ' | dir=' + $zapretDir + ' | imagepath_len=' + $imagePath.Length + ' | raw_filter=' + $(if ($rawFilter) { 'present' } else { 'MISSING' }))

$outPath = Join-Path $OutDir 'zapret_audit.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
