param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [string]$KaringDir = '',
    [string]$BackupDir = '',
    [switch]$NoStart,
    [switch]$AllowRunningApps,
    [string[]]$GuardProcesses = @()
)
# Switches Karing from TUN mode to system-proxy mode (tun.enable=false).
# Requires an elevated PowerShell. Makes a backup and rolls back on failure.
$GuardProcesses = @($GuardProcesses | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'karing_common.ps1')

if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$logPath = Join-Path $OutDir 'karing_switch_proxy.txt'
$log = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $log.Add($s) }
function Save() { Set-Content -LiteralPath $logPath -Value $log -Encoding UTF8 }

$t0 = Get-Date
$changed = $false
$backupUsed = ''
try {
    $isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    W ('=== Karing TUN -> system proxy started ' + $t0.ToString('yyyy-MM-dd HH:mm:ss') + ' elevated=' + $isAdmin + ' ===')
    if (-not $isAdmin) { throw 'Run this script from an elevated PowerShell (UAC).' }

    $dir = Find-KaringDir -Hint $KaringDir
    if (-not $dir) { throw 'Karing config dir not found.' }
    $settingPath = Join-Path $dir 'karing_setting.json'
    $corePath = Join-Path $dir 'service_core.json'
    $klogPath = Join-Path $dir 'service_core.log'
    $logStart = 0
    if (Test-Path -LiteralPath $klogPath) { $logStart = (Get-Item -LiteralPath $klogPath).Length }
    W ('karing_dir=' + $dir)
    W ('service_core_log_start_offset=' + $logStart)

    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $raw = [IO.File]::ReadAllText($settingPath, [Text.Encoding]::UTF8)
    $j0 = $raw | ConvertFrom-Json
    $mixedPort = 3067
    if ($j0.proxy -and $j0.proxy.mixed_port) { $mixedPort = [int]$j0.proxy.mixed_port }
    W ('before: tun.enable=' + $j0.tun.enable + ' auto_set_system_proxy=' + $j0.proxy.auto_set_system_proxy + ' mixed_port=' + $mixedPort)

    if (($j0.tun.enable -ne $true) -and ($j0.proxy.auto_set_system_proxy -eq $true)) {
        W 'already in system-proxy mode (tun.enable=false, auto_set_system_proxy=true); nothing to change'
        $changed = $false
    } else {
        if (-not $AllowRunningApps) {
            $guarded = @(Get-RunningGuardedApps -ExtraNames $GuardProcesses)
            if ($guarded.Count -gt 0) {
                W ('running games/launchers/anticheats: ' + (Format-GuardedApps $guarded))
                throw ('Games/launchers/anti-cheats are running: ' + (Format-GuardedApps $guarded) + '. Close them first, or pass -AllowRunningApps if you accept dropping their connections.')
            }
        } else {
            W 'WARNING: AllowRunningApps is set; game/launcher processes will not block the switch.'
        }
        if ($BackupDir) {
            if (Test-Path -LiteralPath (Join-Path $BackupDir 'karing_setting.json')) { $backupUsed = $BackupDir }
            else { $backupUsed = Backup-Karing -KaringDir $dir -OutRoot $OutDir }
        } else {
            $backupUsed = Backup-Karing -KaringDir $dir -OutRoot $OutDir
        }
        W ('backup=' + $backupUsed)
        $changed = $true

        W '--- stopping Karing ---'
        $remain = Stop-KaringProcess
        W ('karing processes remaining=' + $remain)
        for ($i = 0; $i -lt 20; $i++) {
            $tunAd = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)karing' })
            if ($tunAd.Count -eq 0) { break }
            Start-Sleep -Milliseconds 500
        }
        $tunAd = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)karing' })
        W ('tun adapters after stop=' + $tunAd.Count)

        W '--- patching karing_setting.json ---'
        $newRaw = $raw
        if ($j0.tun.enable -eq $true) {
            $m = [regex]::Match($newRaw, '"tun"\s*:\s*\{')
            if ($m.Success) {
                $idx = $m.Index
                $segLen = [math]::Min(400, $newRaw.Length - $idx)
                $seg = $newRaw.Substring($idx, $segLen)
                $seg2 = [regex]::Replace($seg, '("enable"\s*:\s*)true', '${1}false', 1)
                if ($seg2 -ne $seg) {
                    $newRaw = $newRaw.Substring(0, $idx) + $seg2 + $newRaw.Substring($idx + $segLen)
                } else { throw 'tun.enable=true not found in tun block' }
            } else { throw 'tun block not found' }
        }
        if ($j0.proxy.auto_set_system_proxy -ne $true) {
            $m = [regex]::Match($newRaw, '"proxy"\s*:\s*\{')
            if ($m.Success) {
                $idx = $m.Index
                $segLen = [math]::Min(3000, $newRaw.Length - $idx)
                $seg = $newRaw.Substring($idx, $segLen)
                $seg2 = [regex]::Replace($seg, '("auto_set_system_proxy"\s*:\s*)false', '${1}true', 1)
                if ($seg2 -ne $seg) {
                    $newRaw = $newRaw.Substring(0, $idx) + $seg2 + $newRaw.Substring($idx + $segLen)
                } else { throw 'proxy.auto_set_system_proxy=false not found in proxy block' }
            } else { throw 'proxy block not found' }
        }
        [IO.File]::WriteAllText($settingPath, $newRaw, $utf8)
        $j1 = ([IO.File]::ReadAllText($settingPath, [Text.Encoding]::UTF8) | ConvertFrom-Json)
        W ('after patch: tun.enable=' + $j1.tun.enable + ' auto_set_system_proxy=' + $j1.proxy.auto_set_system_proxy)
        if (($j1.tun.enable -ne $false) -or ($j1.proxy.auto_set_system_proxy -ne $true)) { throw 'setting patch validation failed' }

        if ($NoStart) {
            W 'NoStart: skipping Karing start (add DIRECT rules, then run karing_add_direct.ps1 -Apply -Restart or start Karing manually)'
        } else {
            W '--- starting Karing ---'
            $exe = Get-KaringExePath
            $startedVia = Start-KaringApp -ExePath $exe
            W ('started_via=' + $startedVia)
        }
    }

    if ($NoStart) {
        $jn = ([IO.File]::ReadAllText($settingPath, [Text.Encoding]::UTF8) | ConvertFrom-Json)
        $kpNow = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
        W ('NoStart verification: tun.enable=' + $jn.tun.enable + ' auto_set_system_proxy=' + $jn.proxy.auto_set_system_proxy + ' karing_processes=' + $kpNow.Count)
        W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=True noStart=True ===')
        Save
        exit 0
    }

    $ok = $false
    if ($changed) {
        for ($i = 0; $i -lt 60; $i++) {
            Start-Sleep -Milliseconds 1000
            $kp = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
            $listen = @(Get-NetTCPConnection -LocalPort $mixedPort -State Listen -ErrorAction SilentlyContinue)
            $coreFresh = $false
            $coreItem = Get-Item -LiteralPath $corePath -ErrorAction SilentlyContinue
            if ($coreItem -and $coreItem.LastWriteTime -gt $t0.AddSeconds(-2)) { $coreFresh = $true }
            if ($kp.Count -gt 0 -and $listen.Count -gt 0 -and $coreFresh) { $ok = $true; break }
        }
        W ('start wait result ok=' + $ok + ' elapsed=' + [math]::Round(((Get-Date) - $t0).TotalSeconds, 1) + 's')
    } else {
        $kp = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
        $listen = @(Get-NetTCPConnection -LocalPort $mixedPort -State Listen -ErrorAction SilentlyContinue)
        $ok = ($kp.Count -gt 0 -and $listen.Count -gt 0 -and (Test-Path -LiteralPath $corePath))
        W ('already configured: karing_running=' + ($kp.Count -gt 0) + ' port_listening=' + ($listen.Count -gt 0) + ' core_exists=' + (Test-Path -LiteralPath $corePath))
    }
    Start-Sleep -Seconds 3

    W '--- verification ---'
    $j2 = ([IO.File]::ReadAllText($settingPath, [Text.Encoding]::UTF8) | ConvertFrom-Json)
    W ('setting: tun.enable=' + $j2.tun.enable + ' auto_set_system_proxy=' + $j2.proxy.auto_set_system_proxy + ' auto_connect_after_launch=' + $j2.auto_connect_after_launch + ' mixed_port=' + $j2.proxy.mixed_port)
    if (Test-Path -LiteralPath $corePath) {
        $coreRaw = [IO.File]::ReadAllText($corePath, [Text.Encoding]::UTF8)
        W ('service_core.json: has tun inbound=' + [bool]($coreRaw -match '"type"\s*:\s*"tun"') + ' ; mentions tun_in=' + [bool]($coreRaw -match 'tun_in') + ' ; size=' + (Get-Item -LiteralPath $corePath).Length)
    } else { W 'service_core.json: MISSING' }
    W '--- processes ---'
    foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match '(?i)karing' })) {
        W ('  pid=' + $p.ProcessId + ' parent=' + $p.ParentProcessId + ' name=' + $p.Name + ' path=' + $p.ExecutablePath)
    }
    W '--- adapters ---'
    $tunCount = 0
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue)) {
        W ('  ' + $a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status + ' | ifIndex=' + $a.ifIndex)
        if (($a.Name -match '(?i)karing') -or ($a.InterfaceDescription -match '(?i)wintun|sing-box|tap-windows')) { $tunCount++ }
    }
    W ('tun_adapters=' + $tunCount)
    W '--- default routes ---'
    foreach ($r in @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)) {
        W ('  ifIndex=' + $r.InterfaceIndex + ' next=' + $r.NextHop + ' metric=' + $r.RouteMetric + ' ifMetric=' + $r.InterfaceMetric)
    }
    W '--- dns ---'
    foreach ($d in @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses.Count -gt 0 })) {
        W ('  ' + $d.InterfaceAlias + ' | ' + ($d.ServerAddresses -join ','))
    }
    W '--- system proxy registry ---'
    $pr = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings'
    W ('  ProxyEnable=' + $pr.ProxyEnable + ' ProxyServer=' + $pr.ProxyServer + ' AutoConfigURL=' + $pr.AutoConfigURL + ' ProxyOverride=' + $pr.ProxyOverride)
    W '--- listening ports ---'
    $ports = @($mixedPort, 3057, 3065, 3066)
    if ($j2.proxy) { $ports += @([int]$j2.proxy.mixed_direct_port, [int]$j2.proxy.mixed_forword_port, [int]$j2.proxy.control_port) }
    foreach ($lp in @(Get-NetTCPConnection -State Listen -ErrorAction SilentlyContinue | Where-Object { $ports -contains $_.LocalPort })) {
        W ('  ' + $lp.LocalAddress + ':' + $lp.LocalPort + ' pid=' + $lp.OwningProcess)
    }
    W '--- curl tests ---'
    $curl = 'C:\Windows\System32\curl.exe'
    if (Test-Path -LiteralPath $curl) {
        $proxyAddr = 'http://127.0.0.1:' + $mixedPort
        $r1 = & $curl -s -o NUL -w '%{http_code}' -x $proxyAddr --max-time 20 'https://www.gstatic.com/generate_204' 2>&1
        $r2 = & $curl -s -o NUL -w '%{http_code}' --noproxy '*' --max-time 20 'https://www.gstatic.com/generate_204' 2>&1
        W ('  via proxy http_code=' + $r1)
        W ('  direct http_code=' + $r2)
    } else { W '  curl.exe not found' }
    W '--- Karing API connections ---'
    $svc = $null
    $svcPath = Join-Path $dir 'service.json'
    if (Test-Path -LiteralPath $svcPath) { $svc = ([IO.File]::ReadAllText($svcPath, [Text.Encoding]::UTF8) | ConvertFrom-Json) }
    if ($svc -and $svc.secret) {
        $cp = 3057
        if ($svc.control_port) { $cp = [int]$svc.control_port }
        $headers = @{ Authorization = 'Bearer ' + [string]$svc.secret }
        try {
            $conns = Invoke-RestMethod -Uri ('http://127.0.0.1:' + $cp + '/connections') -Headers $headers -TimeoutSec 5
            $list = @($conns.connections)
            W ('  total connections=' + $list.Count)
            $byChain = @{}
            foreach ($c in $list) {
                $ch = (@($c.chains) -join '>')
                if (-not $byChain.ContainsKey($ch)) { $byChain[$ch] = 0 }
                $byChain[$ch]++
            }
            foreach ($k in ($byChain.Keys | Sort-Object { $byChain[$_] } -Descending)) {
                W ('  chain ' + $k + ': ' + $byChain[$k] + ' connections')
            }
            foreach ($c in @($list | Select-Object -First 20)) {
                W ('    ' + [string]$c.metadata.processPath + ' -> ' + [string]$c.metadata.host + ' | chains=' + (@($c.chains) -join '>') + ' | rule=' + [string]$c.rule)
            }
        } catch { W ('  api error: ' + $_.Exception.Message) }
    }
    W '--- karing log (new lines since script start) ---'
    if (Test-Path -LiteralPath $klogPath) {
        $newText = ''
        try {
            $fs = [IO.File]::Open($klogPath, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
            try {
                if ($logStart -gt 0 -and $fs.Length -ge $logStart) { [void]$fs.Seek($logStart, [IO.SeekOrigin]::Begin) }
                $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)
                $newText = $sr.ReadToEnd()
                $sr.Close()
            } finally { $fs.Close() }
        } catch { W ('  log read error: ' + $_.Exception.Message) }
        $lines = @($newText -split "`r?`n" | Where-Object { $_ })
        $errs = @($lines | Where-Object { $_ -match '(?i)error|failed|fatal|panic|refused|timeout' })
        W ('  new_lines=' + $lines.Count + ' | error_like=' + $errs.Count + ' | offset=' + $logStart)
        foreach ($l in @($errs | Select-Object -Last 15)) {
            W ('  ' + $l.Substring(0, [math]::Min(220, $l.Length)))
        }
    } else { W '  service_core.log not found' }

    if (-not $ok) {
        if (-not $changed) {
            W '!!! setting is already proxy mode, but Karing is not running/listening; no rollback needed'
            Save
            exit 2
        }
        W '!!! start verification failed, rolling back karing_setting.json'
        Stop-KaringProcess | Out-Null
        Start-Sleep -Seconds 1
        Copy-Item -LiteralPath (Join-Path $backupUsed 'karing_setting.json') -Destination $settingPath -Force
        Remove-Item -LiteralPath $corePath -Force -ErrorAction SilentlyContinue
        $exe = Get-KaringExePath
        Start-KaringApp -ExePath $exe | Out-Null
        W 'rollback: original setting restored and Karing restarted'
        W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=False ===')
        Save
        exit 1
    }
    W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=True ===')
    Save
    exit 0
} catch {
    W ('EXCEPTION: ' + $_.Exception.Message)
    W ('at line: ' + $_.InvocationInfo.ScriptLineNumber)
    if ($changed -and $backupUsed) {
        try {
            W 'rolling back after exception'
            Stop-KaringProcess | Out-Null
            Start-Sleep -Seconds 1
            Copy-Item -LiteralPath (Join-Path $backupUsed 'karing_setting.json') -Destination (Join-Path (Find-KaringDir -Hint $KaringDir) 'karing_setting.json') -Force
            Remove-Item -LiteralPath (Join-Path (Find-KaringDir -Hint $KaringDir) 'service_core.json') -Force -ErrorAction SilentlyContinue
            Start-KaringApp -ExePath (Get-KaringExePath) | Out-Null
            W 'rollback done'
        } catch { W ('rollback failed: ' + $_.Exception.Message) }
    }
    Save
    exit 1
}
