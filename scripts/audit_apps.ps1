param(
    [string]$OutDir = (Join-Path (Get-Location) '_pc_audit')
)
# Read-only: detects installed game launchers, game libraries (Steam/Epic/GOG/Xbox)
# and enumerates installed programs from the Windows uninstall registry keys.
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$driveInfo = @{}
$physicalDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
foreach ($part in @(Get-Partition -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
    $disk = $part | Get-Disk -ErrorAction SilentlyContinue
    if ($disk) {
        $letter = ([string]$part.DriveLetter).TrimEnd(':')
        $pd = $physicalDisks | Where-Object { [int]$_.DeviceId -eq [int]$disk.Number } | Select-Object -First 1
        $media = ''
        $bus = [string]$disk.BusType
        if ($pd) {
            if ($pd.MediaType) { $media = [string]$pd.MediaType }
            if ($pd.BusType) { $bus = [string]$pd.BusType }
        }
        if (-not $media) { $media = [string]$disk.MediaType }
        if ($media) { $driveInfo[$letter] = ($media + '/' + $bus) } else { $driveInfo[$letter] = $bus }
    }
}
function Get-DriveKind([string]$path) {
    if (-not $path) { return '' }
    $m = [regex]::Match($path, '^([A-Za-z]):')
    if (-not $m.Success) { return '' }
    $letter = $m.Groups[1].Value.ToUpperInvariant()
    if ($driveInfo.ContainsKey($letter)) { return $driveInfo[$letter] }
    return 'UNKNOWN'
}

function Get-RegistryPrograms {
    $list = New-Object 'System.Collections.Generic.List[object]'
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($key in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            if (-not $p.DisplayName) { continue }
            if ($p.SystemComponent -eq 1) { continue }
            $loc = [string]$p.InstallLocation
            $sizeMB = $null
            if ($p.EstimatedSize) { try { $sizeMB = [math]::Round([double]$p.EstimatedSize / 1024.0, 1) } catch { } }
            $list.Add([pscustomobject]@{
                Name = [string]$p.DisplayName
                Version = [string]$p.DisplayVersion
                Publisher = [string]$p.Publisher
                InstallLocation = $loc
                InstallDate = [string]$p.InstallDate
                SizeMB = $sizeMB
                Drive = Get-DriveKind $loc
                Uninstall = [string]$p.UninstallString
                RegistryKey = [string]$key.PSPath
            })
        }
    }
    return @($list | Sort-Object Name)
}

$games = New-Object 'System.Collections.Generic.List[object]'
$launchers = New-Object 'System.Collections.Generic.List[object]'
$programs = Get-RegistryPrograms

# Launchers
$launcherCandidates = @(
    @{ Name = 'Steam'; Path = 'C:\Program Files (x86)\Steam\steam.exe' },
    @{ Name = 'Steam'; Path = 'C:\Program Files\Steam\steam.exe' },
    @{ Name = 'Epic Games Launcher'; Path = 'C:\Program Files\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe' },
    @{ Name = 'Epic Games Launcher'; Path = 'C:\Program Files\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe' },
    @{ Name = 'Epic Games Launcher'; Path = 'C:\Program Files (x86)\Epic Games\Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe' },
    @{ Name = 'Epic Games Launcher'; Path = 'C:\Program Files (x86)\Epic Games\Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe' },
    @{ Name = 'Battle.net'; Path = 'C:\Program Files (x86)\Battle.net\Battle.net Launcher.exe' },
    @{ Name = 'Battle.net'; Path = 'C:\Program Files\Battle.net\Battle.net Launcher.exe' },
    @{ Name = 'EA app'; Path = 'C:\Program Files\Electronic Arts\EA Desktop\EA Desktop\EADesktop.exe' },
    @{ Name = 'Origin'; Path = 'C:\Program Files (x86)\Origin\Origin.exe' },
    @{ Name = 'Ubisoft Connect'; Path = 'C:\Program Files (x86)\Ubisoft\Ubisoft Game Launcher\UbisoftConnect.exe' },
    @{ Name = 'GOG Galaxy'; Path = 'C:\Program Files (x86)\GOG Galaxy\GalaxyClient.exe' },
    @{ Name = 'HoYoPlay'; Path = 'C:\Program Files\HoYoPlay\launcher.exe' },
    @{ Name = 'Riot Client'; Path = 'C:\Riot Games\Riot Client\RiotClientServices.exe' },
    @{ Name = 'Riot Client'; Path = 'C:\Program Files\Riot Games\Riot Client\RiotClientServices.exe' }
)
$seenLauncherPaths = @{}
foreach ($c in $launcherCandidates) {
    if (Test-Path -LiteralPath $c.Path) {
        $key = $c.Path.ToLowerInvariant()
        if (-not $seenLauncherPaths.ContainsKey($key)) {
            $seenLauncherPaths[$key] = $true
            $launchers.Add([pscustomobject]@{ Name = $c.Name; Path = $c.Path; Drive = Get-DriveKind $c.Path })
        }
    }
}
# Custom install locations from the uninstall registry (e.g. Epic/Launcher in a non-default drive/folder)
foreach ($prg in $programs) {
    $loc = [string]$prg.InstallLocation
    if (-not $loc -or -not (Test-Path -LiteralPath $loc)) { continue }
    $extra = @()
    if ($prg.Name -match '(?i)^Epic Games Launcher$') {
        $extra = @((Join-Path $loc 'Launcher\Portal\Binaries\Win64\EpicGamesLauncher.exe'), (Join-Path $loc 'Launcher\Portal\Binaries\Win32\EpicGamesLauncher.exe'))
    } elseif ($prg.Name -match '(?i)^Battle\.net$|Blizzard Battle\.net') {
        $extra = @((Join-Path $loc 'Battle.net Launcher.exe'))
    } elseif ($prg.Name -match '(?i)^Ubisoft Connect$') {
        $extra = @((Join-Path $loc 'UbisoftConnect.exe'))
    }
    foreach ($ex in $extra) {
        if ($ex -and (Test-Path -LiteralPath $ex)) {
            $key = $ex.ToLowerInvariant()
            if (-not $seenLauncherPaths.ContainsKey($key)) {
                $seenLauncherPaths[$key] = $true
                $launchers.Add([pscustomobject]@{ Name = $prg.Name; Path = $ex; Drive = Get-DriveKind $ex })
            }
        }
    }
}
foreach ($p in @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match '(?i)^(steam\.exe|epicgameslauncher\.exe|battle\.net( launcher)?\.exe|eadesktop\.exe|origin\.exe|ubisoftconnect\.exe|galaxyclient\.exe|riotclientservices\.exe)$' -or (($_.Name -match '(?i)^launcher\.exe$') -and ([string]$_.ExecutablePath -match '(?i)HoYoPlay')) })) {
    $ex = [string]$p.ExecutablePath
    if ($ex -and (Test-Path -LiteralPath $ex)) {
        $key = $ex.ToLowerInvariant()
        if (-not $seenLauncherPaths.ContainsKey($key)) {
            $seenLauncherPaths[$key] = $true
            $launchers.Add([pscustomobject]@{ Name = ([string]$p.Name + ' (running)'); Path = $ex; Drive = Get-DriveKind $ex })
        }
    }
}

# Steam libraries
$steamPath = $null
try { $steamPath = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath } catch { }
if ($steamPath) {
    $steamPath = ([string]$steamPath) -replace '/', '\'
    $libs = New-Object 'System.Collections.Generic.List[string]'
    $libs.Add($steamPath)
    $vdf = Join-Path $steamPath 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $vdf) {
        $rawVdf = [IO.File]::ReadAllText($vdf, [Text.Encoding]::UTF8)
        foreach ($m in [regex]::Matches($rawVdf, '"path"\s+"([^"]+)"')) {
            $lp = $m.Groups[1].Value -replace '\\\\', '\'
            if ($lp -and (Test-Path -LiteralPath $lp)) { $libs.Add($lp) }
        }
    }
    $seenSteamLibs = @{}
    foreach ($lib in @($libs)) {
        $libKey = $lib.ToLowerInvariant()
        if ($seenSteamLibs.ContainsKey($libKey)) { continue }
        $seenSteamLibs[$libKey] = $true
        $sa = Join-Path $lib 'steamapps'
        foreach ($mf in @(Get-ChildItem -LiteralPath $sa -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue)) {
            $txt = [IO.File]::ReadAllText($mf.FullName, [Text.Encoding]::UTF8)
            $appid = ''; $name = ''; $installdir = ''; $size = $null
            $m = [regex]::Match($txt, '"appid"\s+"(\d+)"'); if ($m.Success) { $appid = $m.Groups[1].Value }
            $m = [regex]::Match($txt, '"name"\s+"([^"]*)"'); if ($m.Success) { $name = $m.Groups[1].Value }
            $m = [regex]::Match($txt, '"installdir"\s+"([^"]*)"'); if ($m.Success) { $installdir = $m.Groups[1].Value }
            $m = [regex]::Match($txt, '"SizeOnDisk"\s+"(\d+)"'); if ($m.Success) { try { $size = [math]::Round([double]$m.Groups[1].Value / 1MB, 1) } catch { } }
            if ($name -match '(?i)^(Steamworks Common Redistributables|Proton|Steam Linux Runtime)') { continue }
            $installPath = ''
            if ($installdir) { $installPath = Join-Path (Join-Path $sa 'common') $installdir }
            $games.Add([pscustomobject]@{
                Source = 'Steam'; Name = $name; AppId = $appid; InstallLocation = $installPath
                SizeMB = $size; Drive = Get-DriveKind $installPath; Manifest = $mf.FullName
            })
        }
    }
}

# Epic manifests
$epicDir = 'C:\ProgramData\Epic\EpicGamesLauncher\Data\Manifests'
if (Test-Path -LiteralPath $epicDir) {
    foreach ($f in @(Get-ChildItem -LiteralPath $epicDir -Filter '*.item' -ErrorAction SilentlyContinue)) {
        try {
            $j = [IO.File]::ReadAllText($f.FullName, [Text.Encoding]::UTF8) | ConvertFrom-Json
            $nm = [string]$j.DisplayName
            if (-not $nm) { $nm = [string]$j.AppName }
            $loc = [string]$j.InstallLocation
            $size = $null
            if ($j.InstalledSize) { try { $size = [math]::Round([double]$j.InstalledSize / 1MB, 1) } catch { } }
            if ($nm) {
                $games.Add([pscustomobject]@{
                    Source = 'Epic'; Name = $nm; AppId = [string]$j.AppName; InstallLocation = $loc
                    SizeMB = $size; Drive = Get-DriveKind $loc; Manifest = $f.FullName
                })
            }
        } catch { }
    }
}

# GOG
foreach ($root in @('HKLM:\SOFTWARE\WOW6432Node\GOG.com\Games', 'HKLM:\SOFTWARE\GOG.com\Games', 'HKCU:\Software\GOG.com\Games')) {
    if (-not (Test-Path -LiteralPath $root)) { continue }
    foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $nm = [string]$p.gameName
        $loc = [string]$p.path
        if ($nm) {
            $games.Add([pscustomobject]@{
                Source = 'GOG'; Name = $nm; AppId = [string]$p.gameID; InstallLocation = $loc
                SizeMB = $null; Drive = Get-DriveKind $loc; Manifest = [string]$k.PSPath
            })
        }
    }
}

# Ubisoft
$ubiRoot = 'HKLM:\SOFTWARE\WOW6432Node\Ubisoft\Launcher\Installs'
if (Test-Path -LiteralPath $ubiRoot) {
    foreach ($k in @(Get-ChildItem -LiteralPath $ubiRoot -ErrorAction SilentlyContinue)) {
        $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
        if (-not $p) { continue }
        $loc = [string]$p.InstallDir
        if ($loc) {
            $nm = Split-Path -Leaf $loc
            $games.Add([pscustomobject]@{
                Source = 'Ubisoft'; Name = $nm; AppId = [string]$k.PSChildName; InstallLocation = $loc
                SizeMB = $null; Drive = Get-DriveKind $loc; Manifest = [string]$k.PSPath
            })
        }
    }
}

# Xbox / Microsoft Store games folder
if (Test-Path -LiteralPath 'C:\XboxGames') {
    foreach ($d in @(Get-ChildItem -LiteralPath 'C:\XboxGames' -Directory -ErrorAction SilentlyContinue)) {
        $games.Add([pscustomobject]@{
            Source = 'XboxGames'; Name = $d.Name; AppId = ''; InstallLocation = $d.FullName
            SizeMB = $null; Drive = Get-DriveKind $d.FullName; Manifest = ''
        })
    }
}

# Games from uninstall registry entries of game publishers (e.g. Blizzard/EA/Rockstar titles
# installed outside launcher manifest folders, like Overwatch in Program Files).
$publisherGameRegex = '(?i)^(Blizzard Entertainment|Electronic Arts|Rockstar Games|Ubisoft|Square Enix|Bethesda Softworks|CD Projekt|2K Games|SEGA|BANDAI NAMCO|CAPCOM|Paradox Interactive|THQ Nordic|Warner Bros)'
$excludeGameName = '(?i)redistributable|directx|vcredist|\.net |launcher|battle\.net|EA app|Origin|Ubisoft Connect|Rockstar Games Launcher|GOG Galaxy|Steam|anti-cheat|easy anti|battleye|vanguard|punkbuster|overwolf|editor|SDK|toolkit|benchmark|mod manager'
foreach ($prg in $programs) {
    $pub = [string]$prg.Publisher
    $loc = [string]$prg.InstallLocation
    $nm = [string]$prg.Name
    if (-not $pub -or ($pub -notmatch $publisherGameRegex)) { continue }
    if (-not $nm -or ($nm -match $excludeGameName)) { continue }
    if (-not $loc -or -not (Test-Path -LiteralPath $loc)) { continue }
    $games.Add([pscustomobject]@{
        Source = 'Uninstall registry'; Name = $nm; AppId = ''; InstallLocation = $loc
        SizeMB = $prg.SizeMB; Drive = Get-DriveKind $loc; Manifest = $prg.RegistryKey
    })
}

# Generic game folders on fixed drives (covers launchers without manifests, e.g. Battle.net/HoYoPlay)
$gameFolders = New-Object 'System.Collections.Generic.List[object]'
$seenGameFolders = @{}
function Add-GameFolder([string]$path) {
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return }
    $key = $path.ToLowerInvariant().TrimEnd('\')
    if ($seenGameFolders.ContainsKey($key)) { return }
    $seenGameFolders[$key] = $true
    $exes = @(Get-ChildItem -LiteralPath $path -Filter '*.exe' -File -Depth 1 -ErrorAction SilentlyContinue | Select-Object -First 8 | ForEach-Object { $_.Name })
    $markers = @()
    foreach ($mk in @('.build.info', '_retail_', 'Data', 'Content', 'Game')) {
        if (Test-Path -LiteralPath (Join-Path $path $mk)) { $markers += $mk }
    }
    $gameFolders.Add([pscustomobject]@{
        Path = $path
        Name = (Split-Path -Leaf $path)
        Drive = Get-DriveKind $path
        ExeSample = ($exes -join ', ')
        Markers = ($markers -join ', ')
    })
}
$gameRoots = New-Object 'System.Collections.Generic.List[string]'
foreach ($vol in @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and [string]$_.DriveType -eq 'Fixed' })) {
    $drv = ([string]$vol.DriveLetter) + ':\'
    foreach ($sub in @('Games', 'Game', 'XboxGames', 'Riot Games', 'Epic Games', 'GOG Games', 'EA Games', 'Ubisoft')) {
        $cand = Join-Path $drv $sub
        if (Test-Path -LiteralPath $cand) { $gameRoots.Add($cand) }
    }
    $steamCommon = Join-Path $drv 'SteamLibrary\steamapps\common'
    if (Test-Path -LiteralPath $steamCommon) { $gameRoots.Add($steamCommon) }
}
foreach ($root in @($gameRoots | Select-Object -Unique)) {
    Add-GameFolder $root
    foreach ($d in @(Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue)) {
        Add-GameFolder $d.FullName
    }
}

# Start Menu shortcuts (helps identify launchers/games missing from registry)
$shortcuts = New-Object 'System.Collections.Generic.List[object]'
try {
    $sh = New-Object -ComObject WScript.Shell
    $menuRoots = @(
        (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'),
        (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs')
    )
    foreach ($mr in $menuRoots) {
        if (-not (Test-Path -LiteralPath $mr)) { continue }
        foreach ($lnk in @(Get-ChildItem -LiteralPath $mr -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue)) {
            try {
                $sc = $sh.CreateShortcut($lnk.FullName)
                if ($sc.TargetPath) {
                    $shortcuts.Add([pscustomobject]@{ Name = $lnk.BaseName; Target = $sc.TargetPath; Exists = (Test-Path -LiteralPath $sc.TargetPath); Drive = Get-DriveKind $sc.TargetPath })
                }
            } catch { }
        }
    }
} catch { }

$seenGameKeys = @{}
$gamesDedup = New-Object 'System.Collections.Generic.List[object]'
foreach ($g in $games) {
    $gk = (([string]$g.Name).ToLowerInvariant() + '|' + ([string]$g.InstallLocation).ToLowerInvariant().TrimEnd('\'))
    if ($seenGameKeys.ContainsKey($gk)) { continue }
    $seenGameKeys[$gk] = $true
    $gamesDedup.Add($g)
}
$games = $gamesDedup

$result = [pscustomobject]@{
    CollectedAt = (Get-Date).ToString('s')
    Launchers = @($launchers | Sort-Object Name, Path)
    Games = @($games | Sort-Object Source, Name)
    GameFolders = @($gameFolders | Sort-Object Path)
    InstalledPrograms = $programs
    StartMenuShortcuts = @($shortcuts | Sort-Object Name)
}

$json = $result | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText((Join-Path $OutDir 'apps_games.json'), $json, (New-Object System.Text.UTF8Encoding($false)))

$out = New-Object 'System.Collections.Generic.List[string]'
function W([string]$s) { $out.Add($s) }
W ('checked_at=' + $result.CollectedAt)
W ('launchers=' + $result.Launchers.Count + ' games=' + $result.Games.Count + ' game_folders=' + $result.GameFolders.Count + ' installed_programs=' + $result.InstalledPrograms.Count + ' start_menu_shortcuts=' + $result.StartMenuShortcuts.Count)
W ''
W '=== Launchers ==='
foreach ($l in $result.Launchers) { W ('  ' + $l.Name + ' | ' + $l.Path + ' | drive=' + $l.Drive) }
W ''
W '=== Games (Steam/Epic/GOG/Ubisoft/XboxGames/Uninstall registry) ==='
foreach ($g in $result.Games) {
    W ('  [' + $g.Source + '] ' + $g.Name + ' | ' + $g.InstallLocation + ' | drive=' + $g.Drive + ' | sizeMB=' + $g.SizeMB)
}
W ''
W ''
W '=== Game folders (fixed drives, heuristic) ==='
foreach ($g in $result.GameFolders) {
    W ('  ' + $g.Path + ' | drive=' + $g.Drive + ' | exes=' + $g.ExeSample + ' | markers=' + $g.Markers)
}
W ''
W '=== Installed programs (registry uninstall) ==='
foreach ($p in $result.InstalledPrograms) {
    W ('  ' + $p.Name + ' | ver=' + $p.Version + ' | pub=' + $p.Publisher + ' | loc=' + $p.InstallLocation + ' | sizeMB=' + $p.SizeMB)
}
W ''
W '=== Start Menu shortcuts ==='
foreach ($s in $result.StartMenuShortcuts) {
    W ('  ' + $s.Name + ' -> ' + $s.Target + ' | exists=' + $s.Exists + ' | drive=' + $s.Drive)
}

$txtPath = Join-Path $OutDir 'apps_games.txt'
Set-Content -LiteralPath $txtPath -Value $out -Encoding UTF8
Write-Output ('written ' + $txtPath + ' lines=' + $out.Count)
Write-Output ('summary: launchers=' + $result.Launchers.Count + ' games=' + $result.Games.Count + ' programs=' + $result.InstalledPrograms.Count)
