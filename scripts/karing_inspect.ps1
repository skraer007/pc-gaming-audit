param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [string]$KaringDir = ''
)
# Read-only inspection of Karing (TUN vs system proxy, rules, live connections).
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }

function Find-KaringDir {
    $cands = @()
    if ($KaringDir) { $cands += $KaringDir }
    $cands += @(
        (Join-Path $env:APPDATA 'karing\karing'),
        (Join-Path $env:APPDATA 'Karing\karing'),
        (Join-Path $env:LOCALAPPDATA 'karing\karing'),
        (Join-Path $env:LOCALAPPDATA 'Karing\karing'),
        (Join-Path $env:ProgramData 'karing\karing')
    )
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath (Join-Path $c 'karing_setting.json'))) { return $c }
    }
    foreach ($c in $cands) {
        if ($c -and (Test-Path -LiteralPath $c)) { return $c }
    }
    return ''
}

function Read-Json([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { return $null }
}

function Count-Items($x) {
    return @($x | Where-Object { $null -ne $_ -and [string]$_ -ne '' }).Count
}

W ('checked_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$pr = New-Object Security.Principal.WindowsPrincipal($id)
W ('user=' + $id.Name + ' elevated=' + $pr.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))

$dir = Find-KaringDir
W ('karing_dir=' + $dir)
if (-not $dir) {
    W 'KARING CONFIG DIR NOT FOUND (UNVERIFIED)'
    $outPath = Join-Path $OutDir 'karing_inspect.txt'
    Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
    Get-Content -LiteralPath $outPath | ForEach-Object { Write-Output $_ }
    exit 0
}

W '--- files ---'
foreach ($f in @('karing_setting.json','service.json','service_core.json','karing_routing_group.json','karing_subscribe_use.json','karing_subscribe.json','service_core.log','app.log')) {
    $p = Join-Path $dir $f
    $it = Get-Item -LiteralPath $p -ErrorAction SilentlyContinue
    if ($it) { W ('  ' + $f + ' | ' + $it.Length + ' bytes | ' + $it.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')) }
    else { W ('  ' + $f + ' | MISSING') }
}

W '--- processes ---'
foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match '(?i)karing' })) {
    W ('  pid=' + $p.ProcessId + ' parent=' + $p.ParentProcessId + ' name=' + $p.Name + ' path=' + $p.ExecutablePath)
}
W '--- scheduled tasks ---'
foreach ($t in @(Get-ScheduledTask | Where-Object { $_.TaskName -match '(?i)karing' -or $_.TaskPath -match '(?i)karing' })) {
    $act = (@($t.Actions) | ForEach-Object { ([string]$_.Execute + ' ' + [string]$_.Arguments).Trim() }) -join ' ; '
    W ('  ' + $t.TaskPath + $t.TaskName + ' | state=' + $t.State + ' | runlevel=' + $t.Principal.RunLevel + ' | ' + $act)
}

$setting = Read-Json (Join-Path $dir 'karing_setting.json')
if ($setting) {
    W '--- karing_setting.json ---'
    W ('  tun.enable=' + $setting.tun.enable + ' stack=' + $setting.tun.stack + ' ipv4=' + $setting.tun.ipv4_address + ' mtu=' + $setting.tun.mtu)
    W ('  tun.auto_route=' + $setting.tun.auto_route + ' strict_route=' + $setting.tun.strict_route + ' hijack_dns=' + $setting.tun.hijack_dns + ' allow_bypass=' + $setting.tun.allow_bypass)
    W ('  proxy.host=' + $setting.proxy.host + ' mixed_port=' + $setting.proxy.mixed_port + ' mixed_direct_port=' + $setting.proxy.mixed_direct_port + ' mixed_forward_port=' + $setting.proxy.mixed_forword_port + ' control_port=' + $setting.proxy.control_port)
    W ('  proxy.auto_set_system_proxy=' + $setting.proxy.auto_set_system_proxy + ' bypass_system_proxy=' + $setting.proxy.bypass_system_proxy + ' disconnect_when_quit=' + $setting.proxy.disconnect_when_quit)
    W ('  auto_connect_after_launch=' + $setting.auto_connect_after_launch + ' auto_connect_at_boot=' + $setting.auto_connect_at_boot)
}

$svc = Read-Json (Join-Path $dir 'service.json')
$controlPort = 3057
$secret = ''
if ($svc) {
    if ($svc.control_port) { $controlPort = [int]$svc.control_port }
    $secret = [string]$svc.secret
    W '--- service.json ---'
    W ('  control_port=' + $controlPort + ' secret_present=' + ([bool]$secret) + ' base_dir=' + $svc.base_dir)
    W ('  core_path=' + $svc.core_path + ' log_path=' + $svc.log_path)
}

$corePath = Join-Path $dir 'service_core.json'
$core = Read-Json $corePath
if ($core) {
    W '--- service_core.json (generated) ---'
    $inbounds = @($core.inbounds)
    W ('  inbounds=' + (($inbounds | ForEach-Object { ([string]$_.type + ':' + [string]$_.tag) }) -join ', '))
    W ('  has_tun_inbound=' + [bool](@($inbounds | Where-Object { [string]$_.type -eq 'tun' -or [string]$_.tag -eq 'tun_in' }).Count))
    W ('  route.final=' + $core.route.final + ' rules=' + @($core.route.rules).Count)
    foreach ($r in @($core.route.rules)) {
        $nm = [string]$r._name
        if (-not $nm) { $nm = [string]$r.name }
        W ('    rule outbound=' + [string]$r.outbound + ' name=' + $nm)
    }
    $raw = [IO.File]::ReadAllText($corePath, [Text.Encoding]::UTF8)
    W ('  raw_has_type_tun=' + [bool]($raw -match '"type"\s*:\s*"tun"') + ' raw_has_tun_in=' + [bool]($raw -match 'tun_in'))
}

$rg = Read-Json (Join-Path $dir 'karing_routing_group.json')
if ($rg) {
    W '--- routing groups ---'
    foreach ($it in @($rg.items)) {
        if ([string]$it.groupid -ne 'custom') { continue }
        foreach ($g in @($it.groups)) {
            W ('  - ' + [string]$g.name + ' | domains=' + (Count-Items $g.domain_suffix) + ' proc=' + (Count-Items $g.process_name) + ' cidr=' + (Count-Items $g.ip_cidr))
        }
    }
}
$su = Read-Json (Join-Path $dir 'karing_subscribe_use.json')
if ($su) {
    W '--- diversion_group ---'
    foreach ($d in @($su.diversion_group)) {
        W ('  - ' + [string]$d.diversion_name + ' -> ' + [string]$d.server_groupid + '/' + [string]$d.server_name)
    }
}

W '--- network adapters ---'
foreach ($a in @(Get-NetAdapter)) {
    $ips = @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue | ForEach-Object { $_.IPAddress + '/' + $_.PrefixLength })
    W ('  ' + $a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status + ' | ifIndex=' + $a.ifIndex + ' | ip=' + ($ips -join ','))
}
W '--- default routes ---'
foreach ($r in @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)) {
    W ('  ifIndex=' + $r.InterfaceIndex + ' next=' + $r.NextHop + ' metric=' + $r.RouteMetric + ' ifMetric=' + $r.InterfaceMetric)
}
W '--- DNS (IPv4) ---'
foreach ($d in @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses.Count -gt 0 })) {
    W ('  ' + $d.InterfaceAlias + ' | ' + ($d.ServerAddresses -join ','))
}
W '--- system proxy registry ---'
$p = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
W ('  ProxyEnable=' + $p.ProxyEnable + ' ProxyServer=' + $p.ProxyServer + ' ProxyOverride=' + $p.ProxyOverride + ' AutoConfigURL=' + $p.AutoConfigURL)
W '--- listening ports (Karing-related) ---'
$ports = @(3057, 3065, 3066, 3067)
if ($setting -and $setting.proxy) {
    foreach ($v in @($setting.proxy.mixed_port, $setting.proxy.mixed_direct_port, $setting.proxy.mixed_forword_port, $setting.proxy.control_port, $controlPort)) {
        if ($v -and ($ports -notcontains [int]$v)) { $ports += [int]$v }
    }
}
foreach ($lp in @(Get-NetTCPConnection -State Listen | Where-Object { $ports -contains $_.LocalPort })) {
    $proc = Get-Process -Id $lp.OwningProcess -ErrorAction SilentlyContinue
    W ('  ' + $lp.LocalAddress + ':' + $lp.LocalPort + ' pid=' + $lp.OwningProcess + ' proc=' + $(if ($proc) { $proc.ProcessName } else { '' }))
}

if ($secret) {
    W '--- Karing API ---'
    $headers = @{ Authorization = 'Bearer ' + $secret }
    $base = 'http://127.0.0.1:' + $controlPort
    try {
        $cfgs = Invoke-RestMethod -Uri ($base + '/configs') -Headers $headers -TimeoutSec 5
        W ('  /configs ok | props=' + ((($cfgs.PSObject.Properties | ForEach-Object { $_.Name }) -join ',')))
    } catch { W ('  /configs error: ' + $_.Exception.Message) }
    try {
        $conns = Invoke-RestMethod -Uri ($base + '/connections') -Headers $headers -TimeoutSec 5
        $list = @($conns.connections)
        W ('  /connections total=' + $list.Count)
        $byChain = @{}
        foreach ($c in $list) {
            $ch = (@($c.chains) -join '>')
            if (-not $byChain.ContainsKey($ch)) { $byChain[$ch] = 0 }
            $byChain[$ch]++
        }
        foreach ($k in ($byChain.Keys | Sort-Object { $byChain[$_] } -Descending)) {
            W ('  chain ' + $k + ': ' + $byChain[$k] + ' connections')
        }
        $shown = 0
        foreach ($c in @($list | Select-Object -First 40)) {
            W ('    ' + [string]$c.metadata.processPath + ' -> ' + [string]$c.metadata.host + ' | chains=' + (@($c.chains) -join '>') + ' | rule=' + [string]$c.rule)
            $shown++
        }
        if ($list.Count -gt $shown) { W ('    ... ' + ($list.Count - $shown) + ' more connections') }
    } catch { W ('  /connections error: ' + $_.Exception.Message) }
}

W '--- service_core.log tail (errors) ---'
$klog = Join-Path $dir 'service_core.log'
if (Test-Path -LiteralPath $klog) {
    $tail = @(Get-Content -LiteralPath $klog -Tail 80 -ErrorAction SilentlyContinue)
    foreach ($l in @($tail | Where-Object { $_ -match '(?i)error|failed|fatal|panic|refused|timeout|lookup' } | Select-Object -Last 20)) {
        W ('  ' + $l.Substring(0, [math]::Min(240, $l.Length)))
    }
}

$outPath = Join-Path $OutDir 'karing_inspect.txt'
Set-Content -LiteralPath $outPath -Value $out -Encoding UTF8
Write-Output ('written ' + $outPath + ' lines=' + $out.Count)
Get-Content -LiteralPath $outPath | ForEach-Object { Write-Output $_ }
