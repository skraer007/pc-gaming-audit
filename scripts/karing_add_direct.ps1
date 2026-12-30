param(
    [string]$KaringDir = '',
    [string]$Apps = 'Auto',
    [string]$AppName = '',
    [string[]]$Domains = @(),
    [string[]]$Processes = @(),
    [switch]$Apply,
    [switch]$AllowRunning,
    [switch]$Restart,
    [switch]$AllowRunningApps,
    [string[]]$GuardProcesses = @()
)
# Adds DIRECT routing groups to Karing.
# Generic: use -AppName "Valorant" -Processes "VALORANT-Win64-Shipping.exe" -Domains "riotgames.com"
# (or -Apps None to skip built-in presets). Optional presets: Loopback, Steam, BattleNet, HoYo, YouTube.
# -Apps Auto detects installed presets and adds only those.
# Default is a dry run. With -Apply it writes configs and makes a backup first.
# Karing must be stopped while applying (otherwise it may overwrite the files).
$Domains = @($Domains | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$Processes = @($Processes | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$GuardProcesses = @($GuardProcesses | ForEach-Object { ([string]$_ -split '[,;]') } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'karing_common.ps1')

$dir = Find-KaringDir -Hint $KaringDir
if (-not $dir) { throw 'Karing config dir not found.' }
$rgPath = Join-Path $dir 'karing_routing_group.json'
$suPath = Join-Path $dir 'karing_subscribe_use.json'
$corePath = Join-Path $dir 'service_core.json'
foreach ($p in @($rgPath, $suPath)) {
    if (-not (Test-Path -LiteralPath $p)) { throw ('Required file not found: ' + $p) }
}

$kp = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
if ($Apply -and $kp.Count -gt 0 -and -not $AllowRunning -and -not $Restart) {
    throw 'Karing is running. Stop Karing first, or use -Restart to stop/edit/start automatically.'
}

$utf8 = New-Object System.Text.UTF8Encoding($false)
$rg = [IO.File]::ReadAllText($rgPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
$su = [IO.File]::ReadAllText($suPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
$custom = @($rg.items) | Where-Object { $_.groupid -eq 'custom' } | Select-Object -First 1
if (-not $custom) { throw 'custom routing group item not found in karing_routing_group.json' }

$directTag = 'direct_out'
if (Test-Path -LiteralPath $corePath) {
    try {
        $core = [IO.File]::ReadAllText($corePath, [Text.Encoding]::UTF8) | ConvertFrom-Json
        foreach ($ob in @($core.outbounds)) {
            if (([string]$ob.type -eq 'direct') -and $ob.tag) { $directTag = [string]$ob.tag; break }
        }
    } catch { }
}

$allGroups = @(
    [pscustomobject][ordered]@{
        groupid = 'custom'
        name = 'Local loopback'
        type = ''
        or = $true
        domain_suffix = @('localhost')
        ip_cidr = @('127.0.0.0/8')
    },
    [pscustomobject][ordered]@{
        groupid = 'custom'
        name = 'WoW / Battle.net DIRECT'
        type = ''
        or = $true
        domain_suffix = @(
            'battle.net','battlenet.com.cn','blizzard.com','blizzardgames.cn','blizzard.net','blzstatic.net','hstatic.net','bnetcdn.com'
        )
        process_name = @(
            'Wow.exe','WowClassic.exe','WowVoiceProxy.exe','Battle.net.exe','Battle.net Launcher.exe','BlizzardBrowser.exe','BlizzardError.exe','Agent.exe'
        )
    },
    [pscustomobject][ordered]@{
        groupid = 'custom'
        name = 'HoYoverse DIRECT'
        type = ''
        or = $true
        domain_suffix = @(
            'hoyoverse.com','hoyolab.com','mihoyo.com','miyoushe.com','yuanshen.com','genshin.com','hk4e.com','hkrpg.com','nap.com'
        )
        process_name = @(
            'GenshinImpact.exe','YuanShen.exe','StarRail.exe','ZenlessZoneZero.exe','useless_sys_global.exe','HoYoPlay.exe','HYP.exe','HYPHelper.exe','HYUpdater.exe'
        )
    },
    [pscustomobject][ordered]@{
        groupid = 'custom'
        name = 'YouTube via zapret DIRECT'
        type = ''
        or = $true
        domain_suffix = @(
            'youtube.com','youtu.be','youtube-nocookie.com','youtubekids.com','youtube.googleapis.com','youtubei.googleapis.com',
            'youtubeembeddedplayer.googleapis.com','youtube-ui.l.google.com','wide-youtube.l.google.com','yt-video-upload.l.google.com',
            'ytimg.com','ytimg.l.google.com','yt3.ggpht.com','yt4.ggpht.com','yt3.googleusercontent.com','googlevideo.com',
            'jnn-pa.googleapis.com','play.google.com','fonts.googleapis.com','www.gstatic.com','google.ru'
        )
    },
    [pscustomobject][ordered]@{
        groupid = 'custom'
        name = 'Steam DIRECT'
        type = ''
        or = $true
        domain_suffix = @(
            'steampowered.com','steamcommunity.com','steamstatic.com','steamcontent.com','steamusercontent.com',
            'steamgames.com','steam-chat.com','steamserver.net','steamcdn-a.akamaihd.net','steamstore-a.akamaihd.net',
            'steamvideo-a.akamaihd.net','steamuserimages-a.akamaihd.net','steamcommunity-a.akamaihd.net',
            'valvesoftware.com','valve.net','s.team'
        )
        process_name = @(
            'steam.exe','steamwebhelper.exe','steamservice.exe','steamerrorreporter.exe','steamerrorreporter64.exe',
            'gameoverlayui.exe','streaming_client.exe'
        )
    }
)

$customGroupName = ''
if ($AppName) {
    $dClean = @($Domains | Where-Object { $_ -and ([string]$_).Trim() })
    $pClean = @($Processes | Where-Object { $_ -and ([string]$_).Trim() })
    if ($dClean.Count -eq 0 -and $pClean.Count -eq 0) {
        throw 'With -AppName, pass at least -Domains or -Processes.'
    }
    $customGroupName = $AppName.Trim()
    if ($customGroupName -notmatch '(?i)DIRECT$') { $customGroupName = $customGroupName + ' DIRECT' }
    $cg = [pscustomobject][ordered]@{
        groupid = 'custom'
        name = $customGroupName
        type = ''
        or = $true
        domain_suffix = $dClean
        process_name = $pClean
    }
    $allGroups = @($allGroups) + $cg
}

function Test-UninstallMatch([string]$pattern) {
    foreach ($root in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if ($p -and ([string]$p.DisplayName -match $pattern)) { return $true }
        }
    }
    return $false
}
function Test-ZapretInstalled {
    if (Get-Service -Name zapret -ErrorAction SilentlyContinue) { return $true }
    if (Get-Process -Name winws, winws2 -ErrorAction SilentlyContinue) { return $true }
    foreach ($c in @('C:\Zapret2', 'C:\Program Files\zapret', 'C:\Program Files (x86)\zapret')) {
        if (Test-Path -LiteralPath $c) { return $true }
    }
    return $false
}

$tokens = @($Apps -split '[,;\s]+' | Where-Object { $_ } | ForEach-Object { $_.Trim().ToLowerInvariant() })
$auto = ($tokens.Count -eq 0) -or ($tokens -contains 'auto')
$want = @{}
if ($customGroupName) { $want['custom'] = $true }
if ($tokens -contains 'all') {
    $want['steam'] = $true; $want['battlenet'] = $true; $want['hoyo'] = $true; $want['youtube'] = $true; $want['loopback'] = $true
}
foreach ($t in $tokens) {
    switch ($t) {
        'steam' { $want['steam'] = $true }
        'battlenet' { $want['battlenet'] = $true }
        'battle.net' { $want['battlenet'] = $true }
        'hoyo' { $want['hoyo'] = $true }
        'hoyoverse' { $want['hoyo'] = $true }
        'youtube' { $want['youtube'] = $true }
        'loopback' { $want['loopback'] = $true }
    }
}
if ($auto) {
    $want['loopback'] = $true
    if ((Get-Process -Name steam -ErrorAction SilentlyContinue) -or ((Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath) -or (Test-Path -LiteralPath 'C:\Program Files (x86)\Steam\steam.exe') -or (Test-Path -LiteralPath 'C:\Program Files\Steam\steam.exe')) { $want['steam'] = $true }
    if ((Get-Process -Name 'Battle.net', 'Battle.net Launcher' -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath 'C:\Program Files (x86)\Battle.net\Battle.net Launcher.exe') -or (Test-Path -LiteralPath 'C:\Program Files\Battle.net\Battle.net Launcher.exe') -or (Test-UninstallMatch '(?i)^Battle\.net')) { $want['battlenet'] = $true }
    if ((Get-Process -Name 'HoYoPlay', 'GenshinImpact', 'StarRail', 'ZenlessZoneZero' -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath 'C:\Program Files\HoYoPlay\launcher.exe') -or (Test-UninstallMatch '(?i)HoYo|Genshin|Honkai|Zenless|miHoYo|COGNOSPHERE')) { $want['hoyo'] = $true }
    if (Test-ZapretInstalled) { $want['youtube'] = $true }
}
$selectedGroups = @()
$skippedNames = @()
foreach ($g in $allGroups) {
    $key = ''
    if ($customGroupName -and ([string]$g.name -eq $customGroupName)) {
        $key = 'custom'
    } else {
        switch -Wildcard ([string]$g.name) {
            'Local loopback*' { $key = 'loopback' }
            'WoW / Battle.net*' { $key = 'battlenet' }
            'HoYoverse*' { $key = 'hoyo' }
            'YouTube*' { $key = 'youtube' }
            'Steam*' { $key = 'steam' }
        }
    }
    if ($key -and $want[$key]) { $selectedGroups += $g } else { $skippedNames += [string]$g.name }
}

Write-Output ('apps_mode=' + $Apps + ' custom=' + $customGroupName + ' selected=' + (($selectedGroups | ForEach-Object { $_.name }) -join ' | ') + ' skipped=' + ($skippedNames -join ' | '))
if ($selectedGroups.Count -eq 0) {
    Write-Output 'No direct groups selected/detected; nothing to change.'
    exit 0
}

$groups = New-Object System.Collections.ArrayList
foreach ($g in @($custom.groups)) { [void]$groups.Add($g) }
foreach ($ng in $selectedGroups) {
    for ($i = $groups.Count - 1; $i -ge 0; $i--) {
        $gn = [string]$groups[$i].name
        if ($gn -eq [string]$ng.name) { $groups.RemoveAt($i); continue }
        if (([string]$ng.name -eq 'Local loopback') -and ($gn -match '^Local loopback')) { $groups.RemoveAt($i) }
    }
}
$discordIdx = -1
for ($i = 0; $i -lt $groups.Count; $i++) {
    if ([string]$groups[$i].name -match '^Discord') { $discordIdx = $i; break }
}
$insertAt = $discordIdx + 1
if ($insertAt -lt 0) { $insertAt = 0 }
for ($n = 0; $n -lt $selectedGroups.Count; $n++) {
    $groups.Insert($insertAt + $n, $selectedGroups[$n])
}
$custom.groups = $groups.ToArray()

$diversion = New-Object System.Collections.ArrayList
foreach ($d in @($su.diversion_group)) { [void]$diversion.Add($d) }
foreach ($ng in $selectedGroups) {
    for ($i = $diversion.Count - 1; $i -ge 0; $i--) {
        $dn = [string]$diversion[$i].diversion_name
        if ($dn -eq [string]$ng.name) { $diversion.RemoveAt($i); continue }
        if (([string]$ng.name -eq 'Local loopback') -and ($dn -match '^Local loopback')) { $diversion.RemoveAt($i) }
    }
    [void]$diversion.Add([pscustomobject][ordered]@{
        diversion_groupid = 'custom'
        diversion_name = [string]$ng.name
        server_groupid = 'direct'
        server_name = $directTag
        dns_servers = @()
    })
}
$su.diversion_group = $diversion.ToArray()

$rgJson = $rg | ConvertTo-Json -Depth 20
$suJson = $su | ConvertTo-Json -Depth 20
$null = $rgJson | ConvertFrom-Json
$null = $suJson | ConvertFrom-Json

Write-Output ('karing_dir=' + $dir)
Write-Output ('direct_tag=' + $directTag)
Write-Output ('custom_groups=' + @($custom.groups).Count + ' | ' + ((@($custom.groups) | ForEach-Object { $_.name }) -join ' | '))
Write-Output ('diversion_entries=' + @($su.diversion_group).Count + ' | ' + ((@($su.diversion_group) | ForEach-Object { $_.diversion_name + '->' + $_.server_name }) -join ' | '))

if (-not $Apply) {
    Write-Output 'DRY RUN: nothing written. Re-run with -Apply after stopping Karing.'
    exit 0
}

if (-not $AllowRunningApps) {
    $guarded = @(Get-RunningGuardedApps -ExtraNames $GuardProcesses)
    if ($guarded.Count -gt 0) {
        throw ('Games/launchers/anti-cheats are running: ' + (Format-GuardedApps $guarded) + '. Close them first, or pass -AllowRunningApps if you accept dropping their connections.')
    }
}

$bk = Backup-Karing -KaringDir $dir -OutRoot (Join-Path (Get-Location) '_pc_audit')
Write-Output ('backup=' + $bk)
if ($Restart -and $kp.Count -gt 0) {
    $remain = Stop-KaringProcess
    Write-Output ('stopped_karing, remaining=' + $remain)
}
[IO.File]::WriteAllText($rgPath, $rgJson, $utf8)
[IO.File]::WriteAllText($suPath, $suJson, $utf8)
Write-Output ('WROTE: ' + $rgPath)
Write-Output ('WROTE: ' + $suPath)

if (-not $Restart) {
    Write-Output 'Karing was not started. Start it and verify service_core.json and /connections.'
    exit 0
}

$t0 = Get-Date
$startedVia = Start-KaringApp
Write-Output ('started_via=' + $startedVia)
$setting = [IO.File]::ReadAllText((Join-Path $dir 'karing_setting.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
$mixedPort = 3067
if ($setting.proxy -and $setting.proxy.mixed_port) { $mixedPort = [int]$setting.proxy.mixed_port }
$ready = $false
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Milliseconds 1000
    $procs = @(Get-Process -Name karing, karingService -ErrorAction SilentlyContinue)
    $listen = @(Get-NetTCPConnection -LocalPort $mixedPort -State Listen -ErrorAction SilentlyContinue)
    $ci = Get-Item -LiteralPath $corePath -ErrorAction SilentlyContinue
    if ($procs.Count -gt 0 -and $listen.Count -gt 0 -and $ci -and $ci.LastWriteTime -gt $t0.AddSeconds(-2)) { $ready = $true; break }
}
Start-Sleep -Seconds 3
Write-Output ('wait_ready=' + $ready)
$setting2 = [IO.File]::ReadAllText((Join-Path $dir 'karing_setting.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
Write-Output ('setting: tun.enable=' + $setting2.tun.enable + ' auto_set_system_proxy=' + $setting2.proxy.auto_set_system_proxy)
$coreRaw = [IO.File]::ReadAllText($corePath, [Text.Encoding]::UTF8)
Write-Output ('service_core: has_tun_inbound=' + [bool]($coreRaw -match '"type"\s*:\s*"tun"') + ' ; mentions_tun_in=' + [bool]($coreRaw -match 'tun_in'))
$core2 = $coreRaw | ConvertFrom-Json
foreach ($ng in @($selectedGroups)) {
    $hit = @($core2.route.rules | Where-Object { ([string]$_.outbound -eq $directTag) -and ([string]$_._name -like ([string]$ng.name + '*')) } | Select-Object -First 1)
    if ($hit.Count -gt 0) { Write-Output ('rule OK: ' + $ng.name + ' -> ' + $directTag + ' (' + [string]$hit[0]._name + ')') }
    else { Write-Output ('rule MISSING: ' + $ng.name) }
}
$cfg = [IO.File]::ReadAllText((Join-Path $dir 'karing_setting.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
if ($cfg.tun.enable -eq $true) { Write-Output 'WARNING: tun.enable is still true; direct rules will apply inside TUN' }
