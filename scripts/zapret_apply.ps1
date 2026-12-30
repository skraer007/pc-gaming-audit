param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit'),
    [string]$ServiceName = '',
    [string]$ZapretDir = '',
    [string[]]$AddExcludeIps = @(),
    [string[]]$AddExcludeDomains = @(),
    [string]$SetImagePath = '',
    [switch]$Apply,
    [switch]$Restart,
    [switch]$AllowRunningApps,
    [string[]]$GuardProcesses = @(),
    [string]$TestUrl = 'https://www.gstatic.com/generate_204'
)
# Applies safe zapret changes with backup and rollback:
#   -Appends to ipset-exclude-user.txt / list-exclude-user.txt
#   -Optionally replaces the service ImagePath (agent-prepared string)
#   -Optionally restarts the service and verifies winws process + curl
# Default is a dry run. Requires elevated PowerShell for -Apply.
$AddExcludeIps = @($AddExcludeIps | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$AddExcludeDomains = @($AddExcludeDomains | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$GuardProcesses = @($GuardProcesses | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
. (Join-Path $PSScriptRoot 'karing_common.ps1')

if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
$log = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $log.Add($s); Write-Output $s }
function Save-Log {
    $p = Join-Path $OutDir 'zapret_apply.txt'
    Set-Content -LiteralPath $p -Value $log -Encoding UTF8
}
function Test-Elevated {
    return (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Find-ZapretService([string]$hint) {
    if ($hint) { return $hint }
    $root = 'HKLM:\SYSTEM\CurrentControlSet\Services'
    $fallback = ''
    foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
        $kn = [string]$k.PSChildName
        if ($kn -match '(?i)^windivert') { continue }
        $prop = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
        $ip = ''
        if ($prop -and $prop.PSObject.Properties['ImagePath']) { $ip = [string]$prop.ImagePath }
        if ($kn -match '(?i)^zapret$') { return $kn }
        if ($ip -match '(?i)winws\d*\.exe') {
            if ($kn -match '(?i)zapret') { return $kn }
            if (-not $fallback) { $fallback = $kn }
        }
    }
    if ($fallback) { return $fallback }
    foreach ($n in @('zapret')) {
        if (Get-Service -Name $n -ErrorAction SilentlyContinue) { return $n }
    }
    return ''
}
function Find-FileUp([string]$root, [string]$name) {
    if (-not $root -or -not (Test-Path -LiteralPath $root)) { return '' }
    $f = @(Get-ChildItem -LiteralPath $root -Recurse -Filter $name -File -ErrorAction SilentlyContinue | Select-Object -First 1 | ForEach-Object { $_.FullName })
    if ($f.Count -gt 0) { return [string]$f[0] }
    return ''
}
function Add-ListEntries([string]$path, [string[]]$entries) {
    $existing = @()
    if (Test-Path -LiteralPath $path) { $existing = @(Get-Content -LiteralPath $path -Encoding UTF8 -ErrorAction SilentlyContinue | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ }) }
    $added = New-Object 'System.Collections.Generic.List[string]'
    $seen = @{}
    foreach ($e in $existing) { $seen[$e.ToLowerInvariant()] = $true }
    foreach ($e in @($entries)) {
        $t = ([string]$e).Trim()
        if (-not $t) { continue }
        if ($seen.ContainsKey($t.ToLowerInvariant())) { continue }
        $seen[$t.ToLowerInvariant()] = $true
        $added.Add($t)
    }
    if ($added.Count -eq 0) { return @() }
    $lines = New-Object 'System.Collections.Generic.List[string]'
    foreach ($e in $existing) { $lines.Add($e) }
    foreach ($e in $added) { $lines.Add($e) }
    [IO.File]::WriteAllText($path, (($lines -join "`r`n") + "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    return $added
}

$t0 = Get-Date
try {
    $isAdmin = Test-Elevated
    W ('=== zapret apply started ' + $t0.ToString('yyyy-MM-dd HH:mm:ss') + ' elevated=' + $isAdmin + ' apply=' + [bool]$Apply + ' ===')
    $svcName = Find-ZapretService $ServiceName
    if (-not $svcName) { throw 'zapret service not found (not installed?).' }
    $regKey = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $svcName
    if (-not (Test-Path -LiteralPath $regKey)) { throw ('Service registry key not found: ' + $regKey) }
    $regProps = Get-ItemProperty -LiteralPath $regKey -ErrorAction SilentlyContinue
    $imagePath = ''
    if ($regProps -and $regProps.PSObject.Properties['ImagePath']) { $imagePath = [string]$regProps.ImagePath }
    $exePath = ''
    $mExe = [regex]::Match($imagePath, '^\s*"([^"]+)"')
    if ($mExe.Success) { $exePath = $mExe.Groups[1].Value } else { $exePath = (($imagePath -split '\s+')[0]).Trim('"') }
    $exePath = [Environment]::ExpandEnvironmentVariables($exePath)
    $zdir = $ZapretDir
    if (-not $zdir -and $exePath -and (Test-Path -LiteralPath $exePath)) {
        $zdir = Split-Path -Parent $exePath
        $parentDir = Split-Path -Parent $zdir
        if ($parentDir -and (Test-Path -LiteralPath (Join-Path $parentDir 'lists'))) { $zdir = $parentDir }
    }
    if (-not $zdir) {
        foreach ($c in @('C:\Zapret2', 'C:\zapret', 'C:\Program Files\zapret', 'C:\Program Files (x86)\zapret')) {
            if (-not (Test-Path -LiteralPath $c)) { continue }
            $sub = @(Get-ChildItem -LiteralPath $c -Directory -ErrorAction SilentlyContinue | Where-Object { (Test-Path -LiteralPath (Join-Path $_.FullName 'winws2.exe')) -or (Test-Path -LiteralPath (Join-Path $_.FullName 'lists')) } | Select-Object -First 1)
            if ($sub.Count -gt 0) { $zdir = $sub[0].FullName } else { $zdir = $c }
            break
        }
    }
    $ipsetPath = Find-FileUp $zdir 'ipset-exclude-user.txt'
    $domainPath = Find-FileUp $zdir 'list-exclude-user.txt'
    $svc0 = Get-Service -Name $svcName -ErrorAction SilentlyContinue
    W ('service=' + $svcName + ' | state=' + $(if ($svc0) { [string]$svc0.Status } else { 'not found' }) + ' | imagepath_len=' + $imagePath.Length)
    W ('zapret_dir=' + $zdir)
    W ('ipset_list=' + $(if ($ipsetPath) { $ipsetPath } else { 'NOT FOUND' }))
    W ('domain_list=' + $(if ($domainPath) { $domainPath } else { 'NOT FOUND' }))

    $ipAdd = @($AddExcludeIps | Where-Object { $_ -and ([string]$_).Trim() })
    $domAdd = @($AddExcludeDomains | Where-Object { $_ -and ([string]$_).Trim() })
    if ($ipAdd.Count -gt 0 -and -not $ipsetPath) { throw 'ipset-exclude-user.txt not found; pass -ZapretDir or create the list first.' }
    if ($domAdd.Count -gt 0 -and -not $domainPath) { throw 'list-exclude-user.txt not found; pass -ZapretDir or create the list first.' }
    if ($SetImagePath -and $SetImagePath.Length -gt 3000) { W ('WARNING: new ImagePath length=' + $SetImagePath.Length + ' (>3000)') }
    W ('plan: add_ips=' + $ipAdd.Count + ' add_domains=' + $domAdd.Count + ' set_imagepath=' + [bool]$SetImagePath + ' restart=' + [bool]$Restart + ' test_url=' + $TestUrl)
    if (-not $Restart -and ($ipAdd.Count -gt 0 -or $domAdd.Count -gt 0 -or $SetImagePath)) { W 'NOTE: no -Restart; changes take effect only after the zapret service restarts.' }
    if ($ipAdd.Count -gt 0) { W ('  + ip: ' + ($ipAdd -join ', ')) }
    if ($domAdd.Count -gt 0) { W ('  + domain: ' + ($domAdd -join ', ')) }

    if (-not $Apply) {
        W 'DRY RUN: nothing changed. Re-run with -Apply (and -Restart if the service should be restarted).'
        W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=True dryRun=True ===')
        Save-Log
        exit 0
    }
    if (-not $isAdmin) { throw 'Run this script from an elevated PowerShell (UAC) for -Apply.' }
    if (-not $AllowRunningApps) {
        $guarded = @(Get-RunningGuardedApps -ExtraNames $GuardProcesses)
        if ($guarded.Count -gt 0) {
            W ('running games/launchers/anticheats: ' + (Format-GuardedApps $guarded))
            throw ('Games/launchers/anti-cheats are running: ' + (Format-GuardedApps $guarded) + '. Close them first, or pass -AllowRunningApps if you accept dropping their connections.')
        }
    } else { W 'WARNING: AllowRunningApps is set; game/launcher processes will not block changes.' }

    $day = Get-Date -Format 'yyyyMMdd'
    $stamp = Get-Date -Format 'HHmmss'
    $bk = Join-Path (Join-Path $OutDir ('backup_' + $day)) ('zapret_' + $stamp)
    New-Item -ItemType Directory -Path $bk -Force | Out-Null
    & reg.exe export ('HKLM\SYSTEM\CurrentControlSet\Services\' + $svcName) (Join-Path $bk 'service.reg') /y 2>$null | Out-Null
    if ($ipsetPath) { Copy-Item -LiteralPath $ipsetPath -Destination (Join-Path $bk 'ipset-exclude-user.txt') -Force }
    if ($domainPath) { Copy-Item -LiteralPath $domainPath -Destination (Join-Path $bk 'list-exclude-user.txt') -Force }
    [IO.File]::WriteAllText((Join-Path $bk 'imagepath_before.txt'), $imagePath, (New-Object System.Text.UTF8Encoding($false)))
    W ('backup=' + $bk)

    $changed = $false
    try {
        if ($ipAdd.Count -gt 0) {
            $a = @(Add-ListEntries $ipsetPath $ipAdd)
            W ('ipset added=' + $a.Count + ' | ' + ($a -join ', '))
            $changed = $true
        }
        if ($domAdd.Count -gt 0) {
            $a = @(Add-ListEntries $domainPath $domAdd)
            W ('domain added=' + $a.Count + ' | ' + ($a -join ', '))
            $changed = $true
        }
        if ($SetImagePath) {
            Set-ItemProperty -LiteralPath $regKey -Name 'ImagePath' -Value $SetImagePath -Type ExpandString
            $regAfter = Get-ItemProperty -LiteralPath $regKey -ErrorAction SilentlyContinue
            $check = ''
            if ($regAfter -and $regAfter.PSObject.Properties['ImagePath']) { $check = [string]$regAfter.ImagePath }
            if ($check -ne $SetImagePath) { throw 'ImagePath validation failed' }
            W ('WROTE ImagePath length=' + $check.Length)
            $changed = $true
        }
        if ($Restart) {
            W '--- restarting service ---'
            Restart-Service -Name $svcName -Force -ErrorAction Stop
        }
        if ($Restart -or $changed) {
            Start-Sleep -Seconds 4
            $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
            W ('service_state=' + $(if ($svc) { $svc.Status } else { 'not found' }))
            $procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)winws' })
            W ('winws_processes=' + $procs.Count)
            foreach ($p in $procs) {
                $cl = [string]$p.CommandLine
                W ('  pid=' + $p.ProcessId + ' | ' + $p.Name + ' | cmdlen=' + $cl.Length + ' | rawfilter=' + [bool]($cl -match '--wf-raw-filter') + ' | cmd=' + $cl.Substring(0, [math]::Min(240, $cl.Length)))
            }
            $drv = @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue | Where-Object { $_.Name -match '(?i)windivert' } | Select-Object -First 1)
            W ('windivert_driver=' + $(if ($drv) { $drv.Name + ':' + $drv.State } else { 'not found' }))
            if ($TestUrl) {
                $curl = 'C:\Windows\System32\curl.exe'
                if (Test-Path -LiteralPath $curl) {
                    $code = & $curl -s -o NUL -w '%{http_code}' --max-time 20 $TestUrl 2>&1
                    W ('curl_direct=' + $TestUrl + ' -> http_code=' + $code)
                } else { W 'curl.exe not found; connectivity test skipped' }
            }
            if (-not $svc -or ([string]$svc.Status -ne 'Running')) { throw ('service is not Running after restart (state=' + $(if ($svc) { $svc.Status } else { 'missing' }) + ')') }
        }
        W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=True ===')
        Save-Log
        exit 0
    } catch {
        W ('EXCEPTION: ' + $_.Exception.Message)
        W 'rolling back from backup'
        try {
            if (Test-Path -LiteralPath (Join-Path $bk 'service.reg')) { & reg.exe import (Join-Path $bk 'service.reg') 2>$null | Out-Null }
            if ($ipsetPath -and (Test-Path -LiteralPath (Join-Path $bk 'ipset-exclude-user.txt'))) { Copy-Item -LiteralPath (Join-Path $bk 'ipset-exclude-user.txt') -Destination $ipsetPath -Force }
            if ($domainPath -and (Test-Path -LiteralPath (Join-Path $bk 'list-exclude-user.txt'))) { Copy-Item -LiteralPath (Join-Path $bk 'list-exclude-user.txt') -Destination $domainPath -Force }
            try { Restart-Service -Name $svcName -Force -ErrorAction SilentlyContinue } catch { }
            W 'rollback done'
        } catch { W ('rollback failed: ' + $_.Exception.Message) }
        W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=False ===')
        Save-Log
        exit 1
    }
} catch {
    W ('EXCEPTION: ' + $_.Exception.Message)
    W ('=== finished ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ok=False ===')
    Save-Log
    exit 1
}
