# Shared helpers for Karing scripts. Keep this file ASCII-only (PowerShell 5.1).

function Find-KaringDir {
    param([string]$Hint = '')
    $cands = @()
    if ($Hint) { $cands += $Hint }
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

function Get-KaringTask {
    $t = Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
        $_.TaskName -match '(?i)karing' -or $_.TaskPath -match '(?i)karing'
    } | Select-Object -First 1
    return $t
}

function Get-KaringExePath {
    $p = Get-Process -Name karing -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p -and $p.Path -and (Test-Path -LiteralPath $p.Path)) { return $p.Path }
    $t = Get-KaringTask
    if ($t) {
        foreach ($a in @($t.Actions)) {
            $ex = [string]$a.Execute
            if ($ex) { $ex = $ex.Trim('"') }
            if ($ex -and (Test-Path -LiteralPath $ex)) { return $ex }
        }
    }
    foreach ($c in @('C:\Program Files\Karing\karing.exe', 'C:\Program Files (x86)\Karing\karing.exe')) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    return ''
}

function Stop-KaringProcess {
    foreach ($t in @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskName -match '(?i)karing' -or $_.TaskPath -match '(?i)karing' })) {
        try { Stop-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction SilentlyContinue } catch { }
    }
    if (Get-Process -Name karing -ErrorAction SilentlyContinue) {
        cmd.exe /c 'taskkill /F /IM karing.exe /T >nul 2>&1'
    }
    if (Get-Process -Name karingService -ErrorAction SilentlyContinue) {
        cmd.exe /c 'taskkill /F /IM karingService.exe /T >nul 2>&1'
    }
    for ($i = 0; $i -lt 20; $i++) {
        $kp = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
        if ($kp.Count -eq 0) { break }
        Start-Sleep -Milliseconds 500
    }
    return @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue).Count
}

function Get-RunningGuardedApps {
    param([string[]]$ExtraNames = @())
    # Returns running games/launchers/anti-cheats that should block Karing restarts.
    $names = @(
        'steam.exe','steamwebhelper.exe','steamservice.exe',
        'battle.net.exe','battle.net launcher.exe','epicgameslauncher.exe',
        'riotclientservices.exe','riotclientux.exe','riotclientuxrender.exe','riot client.exe',
        'eadesktop.exe','origin.exe','ubisoftconnect.exe','upc.exe','galaxyclient.exe','hoyoplay.exe',
        'vgc.exe','vgtray.exe','easyanticheat.exe','easyanticheat_eos.exe','beservice.exe','beservice_x64.exe',
        'xhunter1.exe','mhyprot2.exe','mhyprot3.exe','sguard64.exe','sguardsvc64.exe',
        'overwatch.exe','valorant.exe','valorant-win64-shipping.exe','league of legends.exe','leagueclient.exe',
        'leagueclientux.exe','genshinimpact.exe','yuanshen.exe','starrail.exe','zenlesszonezero.exe',
        'cs2.exe','dota2.exe','r5apex.exe','fortniteclient-win64-shipping.exe','gta5.exe','rdr2.exe',
        'eldenring.exe','cyberpunk2077.exe','wow.exe','wowclassic.exe'
    )
    foreach ($x in @($ExtraNames)) {
        if ($x) { $names += ([string]$x).Trim().ToLowerInvariant() }
    }
    $result = New-Object 'System.Collections.Generic.List[object]'
    $seen = @{}
    foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
        $nm = ([string]$p.Name).ToLowerInvariant()
        $ex = [string]$p.ExecutablePath
        $kind = ''
        if ($names -contains $nm) { $kind = 'game/launcher/anticheat' }
        elseif ($ex -and ($ex -notmatch '(?i)wallpaper_engine|wallpaper64\.exe|wallpaper32\.exe') -and ($ex -match '(?i)\\(steamapps\\common|epic games|gog games|riot games|xboxgames|ea games|ubisoft|hoyoplay\\games|rockstar games|games)\\|\\xboxgames\\')) { $kind = 'game/library path' }
        if (-not $kind) { continue }
        $pidKey = [string]$p.ProcessId
        if ($seen.ContainsKey($pidKey)) { continue }
        $seen[$pidKey] = $true
        $result.Add([pscustomobject]@{ Name = [string]$p.Name; PID = [int]$p.ProcessId; Kind = $kind; Path = $ex })
    }
    return $result
}

function Format-GuardedApps {
    param($Items)
    return (@($Items | Group-Object Name | ForEach-Object { if ($_.Count -gt 1) { $_.Name + ' x' + $_.Count } else { $_.Name } }) -join ', ')
}

function Start-KaringApp {
    param([string]$ExePath = '', [string]$TaskName = '', [string]$TaskPath = '')
    $task = $null
    if ($TaskName) {
        $task = Get-ScheduledTask -TaskName $TaskName -TaskPath $TaskPath -ErrorAction SilentlyContinue
    }
    if (-not $task) { $task = Get-KaringTask }
    if ($task) {
        Start-ScheduledTask -TaskName $task.TaskName -TaskPath $task.TaskPath -ErrorAction Stop
        return ('task:' + $task.TaskPath + $task.TaskName)
    }
    if (-not $ExePath) { $ExePath = Get-KaringExePath }
    if (-not $ExePath) { throw 'Karing exe not found and scheduled task not found' }
    Start-Process -FilePath $ExePath -ArgumentList '--launch_startup' -WorkingDirectory (Split-Path -Parent $ExePath)
    return ('exe:' + $ExePath)
}

function Backup-Karing {
    param(
        [Parameter(Mandatory=$true)][string]$KaringDir,
        [string]$OutRoot = (Join-Path (Get-Location) '_pc_audit')
    )
    $day = Get-Date -Format 'yyyyMMdd'
    $stamp = Get-Date -Format 'HHmmss'
    $bk = Join-Path (Join-Path $OutRoot ('backup_' + $day)) ('karing_' + $stamp)
    New-Item -ItemType Directory -Path $bk -Force | Out-Null
    $files = @(
        'karing_setting.json', 'service.json', 'service_core.json',
        'karing_routing_group.json', 'karing_subscribe_use.json',
        'karing_subscribe.json', 'remote_config.json', 'notice.json',
        'service_core.log', 'app.log'
    )
    foreach ($f in $files) {
        $src = Join-Path $KaringDir $f
        if (Test-Path -LiteralPath $src) {
            Copy-Item -LiteralPath $src -Destination (Join-Path $bk $f) -Force
        }
    }
    $reg = Join-Path $bk 'proxy_internet_settings.reg'
    & reg.exe export 'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings' $reg /y 2>$null | Out-Null

    $st = New-Object 'System.Collections.Generic.List[string]'
    $st.Add('backup_at=' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    $st.Add('karing_dir=' + $KaringDir)
    $st.Add('--- processes ---')
    foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match '(?i)karing' })) {
        $st.Add('pid=' + $p.ProcessId + ' parent=' + $p.ParentProcessId + ' name=' + $p.Name + ' path=' + $p.ExecutablePath)
    }
    $st.Add('--- adapters ---')
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue)) {
        $st.Add($a.Name + ' | ' + $a.InterfaceDescription + ' | ' + $a.Status + ' | ifIndex=' + $a.ifIndex)
    }
    $st.Add('--- routes ---')
    foreach ($r in @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)) {
        $st.Add('ifIndex=' + $r.InterfaceIndex + ' next=' + $r.NextHop + ' metric=' + $r.RouteMetric)
    }
    $st.Add('--- dns ---')
    foreach ($d in @(Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses.Count -gt 0 })) {
        $st.Add($d.InterfaceAlias + ' | ' + ($d.ServerAddresses -join ','))
    }
    $st.Add('--- system proxy ---')
    $p = Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    $st.Add('ProxyEnable=' + $p.ProxyEnable + ' ProxyServer=' + $p.ProxyServer + ' ProxyOverride=' + $p.ProxyOverride + ' AutoConfigURL=' + $p.AutoConfigURL)
    $st.Add('--- task ---')
    $t = Get-KaringTask
    if ($t) { $st.Add($t.TaskPath + $t.TaskName + ' | state=' + $t.State) }
    [IO.File]::WriteAllText((Join-Path $bk 'state_before.txt'), ($st -join "`r`n"), (New-Object System.Text.UTF8Encoding($false)))
    return $bk
}
