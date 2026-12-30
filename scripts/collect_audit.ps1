param(
    [string]$OutDir = (Join-Path (Get-Location) "_pc_audit")
)
$ErrorActionPreference = "SilentlyContinue"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# Invariant culture makes numbers in CSV/JSON use a dot decimal separator (ru-RU would emit commas).
[System.Threading.Thread]::CurrentThread.CurrentCulture = [System.Globalization.CultureInfo]::InvariantCulture
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir | Out-Null }
$log = Join-Path $OutDir "collect_errors.log"
if (Test-Path $log) { Remove-Item -LiteralPath $log -Force }
function LogErr([string]$where, $err) {
    Add-Content -LiteralPath $log -Value ("[" + (Get-Date -Format "s") + "] " + $where + ": " + $err) -Encoding UTF8
}
function Write-Json($obj, [string]$name) {
    $path = Join-Path $OutDir $name
    $json = $obj | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText($path, $json, (New-Object System.Text.UTF8Encoding($false)))
}
function Write-Text([string]$text, [string]$name) {
    [IO.File]::WriteAllText((Join-Path $OutDir $name), $text, (New-Object System.Text.UTF8Encoding($false)))
}

$metaCache = @{}
function Get-ExeMeta([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) { return $null }
    $p = $path.Trim().Trim('"')
    $key = $p.ToLowerInvariant()
    if ($metaCache.ContainsKey($key)) { return $metaCache[$key] }
    $m = [ordered]@{
        Exists = $false; Company = ""; Product = ""; Description = ""; FileVersion = "";
        OriginalFilename = ""; Signature = ""; Signer = ""
    }
    if ($p -match '^[a-zA-Z]:\\') {
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            $m.Exists = $true
            try {
                $vi = [Diagnostics.FileVersionInfo]::GetVersionInfo($p)
                $m.Company = $vi.CompanyName
                $m.Product = $vi.ProductName
                $m.Description = $vi.FileDescription
                $m.FileVersion = $vi.FileVersion
                $m.OriginalFilename = $vi.OriginalFilename
            } catch { LogErr "FileVersionInfo $p" $_ }
            try {
                $sig = Get-AuthenticodeSignature -LiteralPath $p
                $m.Signature = [string]$sig.Status
                if ($sig.SignerCertificate) {
                    if ($sig.SignerCertificate.Subject -match 'CN=([^,]+)') { $m.Signer = $Matches[1] }
                    else { $m.Signer = $sig.SignerCertificate.Subject }
                }
            } catch { LogErr "Signature $p" $_ }
        }
    }
    $obj = [pscustomobject]$m
    $metaCache[$key] = $obj
    return $obj
}

function Get-ServiceRegInfo([string]$name) {
    $key = 'HKLM:\SYSTEM\CurrentControlSet\Services\' + $name
    if (-not (Test-Path -LiteralPath $key)) { return $null }
    $p = Get-ItemProperty -LiteralPath $key -ErrorAction SilentlyContinue
    if (-not $p) { return $null }
    $ip = ''
    if ($p.PSObject.Properties['ImagePath']) { $ip = [string]$p.ImagePath }
    $st = $null
    if ($p.PSObject.Properties['Start']) { $st = $p.Start }
    $ds = 0
    if ($p.PSObject.Properties['DelayedAutoStart']) { $ds = [int]$p.DelayedAutoStart }
    $sm = ''
    if ($null -ne $st) {
        switch ([int]$st) {
            0 { $sm = 'Boot' }
            1 { $sm = 'System' }
            2 { $sm = 'Auto' }
            3 { $sm = 'Manual' }
            4 { $sm = 'Disabled' }
            default { $sm = 'Unknown(' + $st + ')' }
        }
    }
    return [pscustomobject]@{ ImagePath = $ip; StartMode = $sm; DelayedAutoStart = [bool]$ds; Key = $key }
}

function Resolve-ExePath([string]$cmd) {
    if ([string]::IsNullOrWhiteSpace($cmd)) { return "" }
    $c = [Environment]::ExpandEnvironmentVariables($cmd.Trim())
    if ($c.StartsWith('"')) {
        $end = $c.IndexOf('"', 1)
        if ($end -gt 0) { return $c.Substring(1, $end - 1) }
    }
    $m = [regex]::Match($c, '^(.+?\.(exe|com|bat|cmd|vbs|js))(\s|$)', 'IgnoreCase')
    if ($m.Success) { return $m.Groups[1].Value.Trim('"') }
    return ($c -split '\s+')[0].Trim('"')
}

# ---------------- SYSTEM ----------------
try {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $mb = Get-CimInstance Win32_BaseBoard | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS | Select-Object -First 1
    $gpus = Get-CimInstance Win32_VideoController
    $mem = Get-CimInstance Win32_PhysicalMemory
    $cv = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion"
    $dg = Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard
    $gameBar = Get-ItemProperty "HKCU:\Software\Microsoft\GameBar"
    $gfx = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers"
    $hvci = Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity"
    $powerScheme = (& powercfg.exe /getactivescheme | Out-String).Trim()
    $powerList = (& powercfg.exe /list | Out-String).Trim()
    $pfSet = @(Get-CimInstance Win32_PageFileSetting | Select-Object Name, InitialSize, MaximumSize)
    $pfUse = @(Get-CimInstance Win32_PageFileUsage | Select-Object Name, AllocatedBaseSize, CurrentUsage, PeakUsage, TempPageFile)
    $disks = Get-PhysicalDisk | ForEach-Object {
        [pscustomobject]@{
            FriendlyName = $_.FriendlyName; MediaType = [string]$_.MediaType; BusType = [string]$_.BusType;
            SizeGB = [math]::Round($_.Size / 1GB, 1); Health = [string]$_.HealthStatus;
            OperationalStatus = [string]$_.OperationalStatus; Firmware = $_.FirmwareVersion
        }
    }
    $vols = Get-Volume | Where-Object { $_.DriveLetter } | ForEach-Object {
        [pscustomobject]@{
            Drive = [string]$_.DriveLetter; FS = $_.FileSystemType; SizeGB = [math]::Round($_.Size / 1GB, 1);
            FreeGB = [math]::Round($_.SizeRemaining / 1GB, 1); Label = $_.FileSystemLabel
        }
    }
    $adapters = Get-NetAdapter | ForEach-Object {
        [pscustomobject]@{
            Name = $_.Name; InterfaceDescription = $_.InterfaceDescription; Status = [string]$_.Status;
            LinkSpeed = [string]$_.LinkSpeed; MacAddress = $_.MacAddress; ifIndex = $_.ifIndex;
            DriverVersion = [string]$_.DriverVersion; DriverProvider = $_.DriverProvider;
            PnpDeviceID = $_.PnpDeviceID
        }
    }
    $ipaddr = Get-NetIPAddress -AddressFamily IPv4 | Select-Object InterfaceAlias, IPAddress, PrefixLength, AddressState
    $dns = Get-DnsClientServerAddress -AddressFamily IPv4 | Select-Object InterfaceAlias, ServerAddresses
    $routes = Get-NetRoute -AddressFamily IPv4 -DestinationPrefix "0.0.0.0/0" | Select-Object InterfaceAlias, NextHop, RouteMetric, InterfaceMetric
    $secureBoot = $null
    try { $secureBoot = Confirm-SecureBootUEFI } catch { $secureBoot = "UNVERIFIED: " + $_.Exception.Message }
    $sys = [ordered]@{
        CollectedAt = (Get-Date).ToString("s")
        User = [Environment]::UserName
        ComputerName = $env:COMPUTERNAME
        OS = [ordered]@{
            Caption = $os.Caption; Version = $os.Version; Build = $os.BuildNumber; UBR = $cv.UBR;
            DisplayVersion = $cv.DisplayVersion; Architecture = $os.OSArchitecture; InstallDate = $os.InstallDate;
            LastBoot = $os.LastBootUpTime; UptimeHours = [math]::Round(((Get-Date) - $os.LastBootUpTime).TotalHours, 2)
        }
        ComputerSystem = [ordered]@{
            Manufacturer = $cs.Manufacturer; Model = $cs.Model; TotalRAM_GB = [math]::Round($cs.TotalPhysicalMemory / 1GB, 1);
            HypervisorPresent = $cs.HypervisorPresent
        }
        CPU = [ordered]@{
            Name = $cpu.Name; Cores = $cpu.NumberOfCores; Threads = $cpu.NumberOfLogicalProcessors;
            MaxClockMHz = $cpu.MaxClockSpeed; CurrentClockMHz = $cpu.CurrentClockSpeed; Socket = $cpu.SocketDesignation
        }
        Motherboard = [ordered]@{ Manufacturer = $mb.Manufacturer; Product = $mb.Product; Version = $mb.Version }
        BIOS = [ordered]@{ Manufacturer = $bios.Manufacturer; Version = $bios.SMBIOSBIOSVersion; ReleaseDate = $bios.ReleaseDate }
        GPU = @($gpus | ForEach-Object {
            [ordered]@{
                Name = $_.Name; DriverVersion = $_.DriverVersion; DriverDate = $_.DriverDate;
                VideoProcessor = $_.VideoProcessor; PNPDeviceID = $_.PNPDeviceID;
                CurrentResolution = ("{0}x{1}" -f $_.CurrentHorizontalResolution, $_.CurrentVerticalResolution);
                CurrentRefreshRate = $_.CurrentRefreshRate
            }
        })
        MemoryModules = @($mem | ForEach-Object {
            [ordered]@{
                Slot = $_.DeviceLocator; CapacityGB = [math]::Round($_.Capacity / 1GB, 1);
                SpeedMHz = $_.Speed; ConfiguredMHz = $_.ConfiguredClockSpeed;
                Manufacturer = $_.Manufacturer; PartNumber = ($_.PartNumber -replace '\s+$', '')
            }
        })
        PowerScheme = $powerScheme
        PowerSchemes = $powerList
        GameMode = [ordered]@{
            AutoGameModeEnabled = $gameBar.AutoGameModeEnabled; AllowAutoGameMode = $gameBar.AllowAutoGameMode
        }
        Graphics = [ordered]@{
            HwSchMode = $gfx.HwSchMode; HwSchModeMeaning = $(if ($gfx.HwSchMode -eq 2) { "enabled" } elseif ($gfx.HwSchMode -eq 1) { "disabled" } else { "UNVERIFIED" })
        }
        DeviceGuard = [ordered]@{
            VBSStatus = $dg.VirtualizationBasedSecurityStatus
            VBSStatusMeaning = $(if ($dg.VirtualizationBasedSecurityStatus -eq 2) { "running" } elseif ($dg.VirtualizationBasedSecurityStatus -eq 1) { "configured-not-running" } elseif ($dg.VirtualizationBasedSecurityStatus -eq 0) { "off" } else { "UNVERIFIED" })
            SecurityServicesRunning = $dg.SecurityServicesRunning
            SecurityServicesConfigured = $dg.SecurityServicesConfigured
            HVCIMemoryIntegrityEnabled = $hvci.Enabled
        }
        SecureBoot = $secureBoot
        PageFileSettings = $pfSet
        PageFileUsage = $pfUse
        Disks = @($disks)
        Volumes = @($vols)
        NetworkAdapters = @($adapters)
        IPAddresses = @($ipaddr)
        DNS = @($dns)
        DefaultRoutes = @($routes)
    }
    Write-Json $sys "system.json"
} catch { LogErr "SYSTEM" $_ }

# ---------------- PROCESSES ----------------
try {
    $logical = (Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
    if (-not $logical) { $logical = [Environment]::ProcessorCount }
    $t0 = Get-Date
    # Snapshot CPU times as scalars: Process objects read .CPU live, so comparing two objects gives a zero delta.
    $c0 = @{}
    foreach ($p in Get-Process) {
        try { if ($null -ne $p.CPU) { $c0[[int]$p.Id] = [double]$p.CPU } } catch { }
    }
    $w0 = @{}
    foreach ($w in Get-CimInstance Win32_Process) { $w0[[int]$w.ProcessId] = $w }
    $selfPids = New-Object 'System.Collections.Generic.HashSet[int]'
    $curPid = [int]$PID
    for ($i = 0; $i -lt 8 -and $curPid -gt 0; $i++) {
        if (-not $selfPids.Add($curPid)) { break }
        $wp = $w0[$curPid]
        if (-not $wp) { break }
        $pname = [string]$wp.Name
        if ($pname -match '(?i)^(explorer|services|wininit|svchost|System|Idle|Registry)\.?exe?$') { break }
        $curPid = [int]$wp.ParentProcessId
    }
    Start-Sleep -Seconds 6
    $t1 = Get-Date
    $elapsed = ($t1 - $t0).TotalSeconds
    $c1 = @{}
    $p1 = @{}
    foreach ($p in Get-Process) {
        $p1[$p.Id] = $p
        try { if ($null -ne $p.CPU) { $c1[[int]$p.Id] = [double]$p.CPU } } catch { }
    }
    $w1 = @{}
    foreach ($w in Get-CimInstance Win32_Process) { $w1[[int]$w.ProcessId] = $w }
    $rows = New-Object System.Collections.ArrayList
    foreach ($pidKey in $p1.Keys) {
        $p = $p1[$pidKey]
        $w = $w1[$pidKey]
        $prevW = $w0[$pidKey]
        $path = ""
        if ($w -and $w.ExecutablePath) { $path = $w.ExecutablePath }
        elseif ($p.Path) { $path = $p.Path }
        $cpuPct = 0.0
        $ik = [int]$pidKey
        if ($c0.ContainsKey($ik) -and $c1.ContainsKey($ik)) {
            $dcpu = $c1[$ik] - $c0[$ik]
            if ($dcpu -gt 0) { $cpuPct = ($dcpu / $elapsed / $logical) * 100.0 }
        }
        $rBps = 0.0; $wBps = 0.0; $rTot = 0.0; $wTot = 0.0
        if ($w) {
            $rTot = [double]$w.ReadTransferCount / 1MB
            $wTot = [double]$w.WriteTransferCount / 1MB
            if ($prevW) {
                $rBps = ([double]$w.ReadTransferCount - [double]$prevW.ReadTransferCount) / 1MB / $elapsed
                $wBps = ([double]$w.WriteTransferCount - [double]$prevW.WriteTransferCount) / 1MB / $elapsed
                if ($rBps -lt 0) { $rBps = 0 }
                if ($wBps -lt 0) { $wBps = 0 }
            }
        }
        $meta = Get-ExeMeta $path
        $row = [pscustomobject]@{
            Name = $p.ProcessName; PID = $p.Id; ParentPID = $(if ($w) { $w.ParentProcessId } else { $null });
            IsAuditProcess = $selfPids.Contains($ik);
            CPUPercent = [math]::Round($cpuPct, 2);
            WorkingSetMB = [math]::Round($p.WorkingSet64 / 1MB, 1);
            PrivateMB = [math]::Round($p.PrivateMemorySize64 / 1MB, 1);
            IOReadMBps = [math]::Round($rBps, 3); IOWriteMBps = [math]::Round($wBps, 3);
            ReadTotalMB = [math]::Round($rTot, 1); WriteTotalMB = [math]::Round($wTot, 1);
            Handles = $p.HandleCount; Threads = $p.Threads.Count;
            StartTime = $(if ($p.StartTime) { $p.StartTime.ToString("s") } else { "" });
            Path = $path;
            Company = $(if ($meta) { $meta.Company } else { "" });
            Product = $(if ($meta) { $meta.Product } else { "" });
            Description = $(if ($meta) { $meta.Description } else { "" });
            FileVersion = $(if ($meta) { $meta.FileVersion } else { "" });
            Signature = $(if ($meta) { $meta.Signature } else { "" });
            Signer = $(if ($meta) { $meta.Signer } else { "" })
        }
        [void]$rows.Add($row)
    }
    $csvPath = Join-Path $OutDir "processes.csv"
    $rows | Sort-Object CPUPercent -Descending | Export-Csv -NoTypeInformation -Encoding UTF8 -LiteralPath $csvPath
    Write-Json ([ordered]@{ SampledAt = $t1.ToString("s"); ElapsedSeconds = [math]::Round($elapsed, 2); LogicalProcessors = $logical; ProcessCount = $rows.Count; SelfProcessIds = @($selfPids); Note = "Rows with IsAuditProcess=true are the audit/PowerShell process chain; exclude them when ranking real background load." }) "processes_meta.json"
} catch { LogErr "PROCESSES" $_ }

# ---------------- AUTOSTART ----------------
try {
    $items = New-Object System.Collections.ArrayList
    $runKeys = @(
        @{ Hive = "HKLM"; Path = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run"; Approved = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"; Source = "Run" },
        @{ Hive = "HKLM"; Path = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\RunOnce"; Approved = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\RunOnce"; Source = "RunOnce" },
        @{ Hive = "HKLM"; Path = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"; Approved = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32"; Source = "Run32" },
        @{ Hive = "HKLM"; Path = "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\RunOnce"; Approved = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32"; Source = "RunOnce32" },
        @{ Hive = "HKCU"; Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Run"; Approved = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"; Source = "Run" },
        @{ Hive = "HKCU"; Path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\RunOnce"; Approved = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\RunOnce"; Source = "RunOnce" },
        @{ Hive = "HKCU"; Path = "HKCU:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run"; Approved = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run32"; Source = "Run32" }
    )
    foreach ($rk in $runKeys) {
        if (-not (Test-Path -LiteralPath $rk.Path)) { continue }
        $appr = @{}
        if (Test-Path -LiteralPath $rk.Approved) {
            $ap = Get-ItemProperty -LiteralPath $rk.Approved
            foreach ($prop in $ap.PSObject.Properties) {
                if ($prop.Name -match '^PS') { continue }
                $bytes = $prop.Value
                $state = "enabled"
                if ($bytes -is [byte[]] -and $bytes.Length -gt 0) {
                    if ($bytes[0] -in 3, 7) { $state = "disabled" }
                    elseif ($bytes[0] -in 2, 6) { $state = "enabled" }
                    else { $state = "enabled?(" + $bytes[0] + ")" }
                }
                $appr[$prop.Name] = $state
            }
        }
        $props = Get-ItemProperty -LiteralPath $rk.Path
        foreach ($prop in $props.PSObject.Properties) {
            if ($prop.Name -match '^PS') { continue }
            $cmd = [string]$prop.Value
            $exe = Resolve-ExePath $cmd
            $meta = Get-ExeMeta $exe
            $enabled = $(if ($appr.ContainsKey($prop.Name)) { $appr[$prop.Name] } else { "not-in-StartupApproved" })
            [void]$items.Add([pscustomobject]@{
                Source = "registry:" + $rk.Hive + "\" + $rk.Source; Name = $prop.Name; Command = $cmd; Exe = $exe;
                Enabled = $enabled; Hive = $rk.Hive;
                Company = $(if ($meta) { $meta.Company } else { "" }); Product = $(if ($meta) { $meta.Product } else { "" });
                Description = $(if ($meta) { $meta.Description } else { "" }); Signature = $(if ($meta) { $meta.Signature } else { "" });
                Signer = $(if ($meta) { $meta.Signer } else { "" }); ExeExists = $(if ($meta) { $meta.Exists } else { $false })
            })
        }
    }
    $startupDirs = @(
        @{ Scope = "User"; Dir = [Environment]::GetFolderPath("Startup"); Approved = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder" },
        @{ Scope = "Common"; Dir = [Environment]::GetFolderPath("CommonStartup"); Approved = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder" }
    )
    $wsh = New-Object -ComObject WScript.Shell
    foreach ($sd in $startupDirs) {
        if (-not (Test-Path -LiteralPath $sd.Dir)) { continue }
        $appr = @{}
        if (Test-Path -LiteralPath $sd.Approved) {
            $ap = Get-ItemProperty -LiteralPath $sd.Approved
            foreach ($prop in $ap.PSObject.Properties) {
                if ($prop.Name -match '^PS') { continue }
                $bytes = $prop.Value
                $state = "enabled"
                if ($bytes -is [byte[]] -and $bytes.Length -gt 0) {
                    if ($bytes[0] -in 3, 7) { $state = "disabled" } else { $state = "enabled" }
                }
                $appr[$prop.Name] = $state
            }
        }
        foreach ($f in Get-ChildItem -LiteralPath $sd.Dir -Force) {
            if ($f.Name -eq "desktop.ini") { continue }
            $target = $f.FullName; $argsText = ""
            if ($f.Extension -ieq ".lnk") {
                try { $sc = $wsh.CreateShortcut($f.FullName); $target = $sc.TargetPath; $argsText = $sc.Arguments } catch {}
            }
            $cmd = ($target + " " + $argsText).Trim()
            $exe = Resolve-ExePath $cmd
            $meta = Get-ExeMeta $exe
            $enabled = $(if ($appr.ContainsKey($f.Name)) { $appr[$f.Name] } else { "not-in-StartupApproved" })
            [void]$items.Add([pscustomobject]@{
                Source = "startup-folder:" + $sd.Scope; Name = $f.Name; Command = $cmd; Exe = $exe;
                Enabled = $enabled; Hive = $sd.Scope;
                Company = $(if ($meta) { $meta.Company } else { "" }); Product = $(if ($meta) { $meta.Product } else { "" });
                Description = $(if ($meta) { $meta.Description } else { "" }); Signature = $(if ($meta) { $meta.Signature } else { "" });
                Signer = $(if ($meta) { $meta.Signer } else { "" }); ExeExists = $(if ($meta) { $meta.Exists } else { $false })
            })
        }
    }
    $wmiStartup = @(Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location, User)
    Write-Json ([ordered]@{ CollectedAt = (Get-Date).ToString("s"); Items = @($items); Win32_StartupCommand = $wmiStartup }) "autostart.json"
} catch { LogErr "AUTOSTART" $_ }

# ---------------- SCHEDULED TASKS ----------------
try {
    $taskRows = New-Object System.Collections.ArrayList
    $allTasks = Get-ScheduledTask
    foreach ($t in $allTasks) {
        $isMicrosoftPath = ($t.TaskPath -like "\Microsoft\*")
        $isMicrosoftAuthor = ([string]$t.Author -match 'Microsoft')
        if ($isMicrosoftPath -and $isMicrosoftAuthor) { continue }
        $info = $null
        try { $info = Get-ScheduledTaskInfo -TaskName $t.TaskName -TaskPath $t.TaskPath } catch {}
        $acts = @($t.Actions | ForEach-Object {
            $exe = $_.Execute; $arg = $_.Arguments
            if ($_.PSObject.Properties.Name -contains "ClassId" -and $_.ClassId) { $exe = "COM:" + $_.ClassId }
            (($exe + " " + $arg).Trim())
        })
        $trigs = @($t.Triggers | ForEach-Object {
            $cls = $_.CimClass.CimClassName
            $en = $_.Enabled
            $sb = $_.StartBoundary
            if ($cls -eq "MSFT_TaskLogonTrigger") { $cls += "(" + $_.UserId + ")" }
            if ($cls -eq "MSFT_TaskBootTrigger") { $cls += "(boot)" }
            ($cls + " enabled=" + $en + " start=" + $sb)
        })
        $exePaths = @()
        foreach ($a in $t.Actions) {
            if ($a.PSObject.Properties.Name -contains "Execute" -and $a.Execute) {
                $exePaths += (Resolve-ExePath ([Environment]::ExpandEnvironmentVariables([string]$a.Execute + " " + [string]$a.Arguments)))
            }
        }
        $meta = $null
        if ($exePaths.Count -gt 0) { $meta = Get-ExeMeta $exePaths[0] }
        [void]$taskRows.Add([pscustomobject]@{
            TaskPath = $t.TaskPath; TaskName = $t.TaskName; State = [string]$t.State; Author = $t.Author;
            Description = $t.Description; RunLevel = [string]$t.Principal.RunLevel; UserId = $t.Principal.UserId;
            Actions = ($acts -join " || "); Triggers = ($trigs -join " || ");
            LastRunTime = $(if ($info) { $info.LastRunTime } else { $null });
            LastTaskResult = $(if ($info) { $info.LastTaskResult } else { $null });
            NextRunTime = $(if ($info) { $info.NextRunTime } else { $null });
            NumberOfMissedRuns = $(if ($info) { $info.NumberOfMissedRuns } else { $null });
            Exe = ($exePaths -join " || ");
            Company = $(if ($meta) { $meta.Company } else { "" });
            Product = $(if ($meta) { $meta.Product } else { "" });
            FileDescription = $(if ($meta) { $meta.Description } else { "" });
            Signature = $(if ($meta) { $meta.Signature } else { "" });
            Signer = $(if ($meta) { $meta.Signer } else { "" })
        })
    }
    Write-Json ([ordered]@{ CollectedAt = (Get-Date).ToString("s"); Count = $taskRows.Count; Tasks = @($taskRows | Sort-Object TaskPath, TaskName) }) "tasks.json"
} catch { LogErr "TASKS" $_ }

# ---------------- SERVICES + DRIVERS ----------------
try {
    $svcRows = New-Object System.Collections.ArrayList
    $services = Get-CimInstance Win32_Service
    foreach ($s in $services) {
        $pn = [string]$s.PathName
        $startMode = [string]$s.StartMode
        $regFb = $false
        if ([string]::IsNullOrWhiteSpace($pn) -or $startMode -eq 'Unknown' -or [string]::IsNullOrWhiteSpace($startMode)) {
            $fb = Get-ServiceRegInfo ([string]$s.Name)
            if ($fb) {
                if ([string]::IsNullOrWhiteSpace($pn) -and $fb.ImagePath) { $pn = $fb.ImagePath; $regFb = $true }
                if (($startMode -eq 'Unknown' -or [string]::IsNullOrWhiteSpace($startMode)) -and $fb.StartMode) { $startMode = $fb.StartMode; $regFb = $true }
            }
        }
        if ($pn -match '(?i)^"?[a-z]:\\windows\\(system32|syswow64)\\') { continue }
        $exe = Resolve-ExePath $pn
        $meta = Get-ExeMeta $exe
        $pathLen = $pn.Length
        $pathWarn = ''
        if ($pathLen -gt 3000) { $pathWarn = 'WARN: ImagePath length > 3000 (' + $pathLen + ')' }
        [void]$svcRows.Add([pscustomobject]@{
            Name = $s.Name; DisplayName = $s.DisplayName; State = $s.State; StartMode = $startMode;
            StartName = $s.StartName; PathName = $pn; Description = $s.Description; DelayedAutoStart = $s.DelayedAutoStart;
            Exe = $exe; Company = $(if ($meta) { $meta.Company } else { "" }); Product = $(if ($meta) { $meta.Product } else { "" });
            FileDescription = $(if ($meta) { $meta.Description } else { "" }); FileVersion = $(if ($meta) { $meta.FileVersion } else { "" });
            Signature = $(if ($meta) { $meta.Signature } else { "" }); Signer = $(if ($meta) { $meta.Signer } else { "" });
            ExeExists = $(if ($meta) { $meta.Exists } else { $false });
            RegistryFallback = $regFb; ImagePathLength = $pathLen; ImagePathWarning = $pathWarn
        })
    }
    $drvRows = New-Object System.Collections.ArrayList
    foreach ($d in Get-CimInstance Win32_SystemDriver) {
        $pn = [string]$d.PathName
        $path = $pn
        if ($path -and ($path -notmatch '^[a-zA-Z]:\\')) { $path = Join-Path $env:SystemRoot ("System32\drivers\" + $path) }
        $meta = Get-ExeMeta $path
        $isMs = ($meta -and ($meta.Company -match 'Microsoft' -or $meta.Signer -match 'Microsoft'))
        if ($isMs) { continue }
        [void]$drvRows.Add([pscustomobject]@{
            Name = $d.Name; DisplayName = $d.DisplayName; State = $d.State; StartMode = $d.StartMode;
            PathName = $pn; ResolvedPath = $path; Description = $d.Description;
            Company = $(if ($meta) { $meta.Company } else { "" }); Product = $(if ($meta) { $meta.Product } else { "" });
            FileDescription = $(if ($meta) { $meta.Description } else { "" }); FileVersion = $(if ($meta) { $meta.FileVersion } else { "" });
            Signature = $(if ($meta) { $meta.Signature } else { "" }); Signer = $(if ($meta) { $meta.Signer } else { "" });
            ExeExists = $(if ($meta) { $meta.Exists } else { $false })
        })
    }
    Write-Json ([ordered]@{ CollectedAt = (Get-Date).ToString("s"); Services = @($svcRows | Sort-Object State, Name); ThirdPartyDrivers = @($drvRows | Sort-Object State, Name) }) "services.json"
} catch { LogErr "SERVICES" $_ }

# ---------------- KARING / ZAPRET / NETWORK ----------------
try {
    $matchRegex = '(?i)karing|zapret|winws|windivert|wintun|sing-box|singbox|mihomo|clash|xray|v2ray|tun2socks|GoodbyeDPI|spoofdpi|byedpi'
    $procs = @(Get-CimInstance Win32_Process | Where-Object {
        ($_.Name -match $matchRegex) -or ($_.ExecutablePath -match $matchRegex) -or ($_.CommandLine -match $matchRegex)
    } | ForEach-Object {
        $meta = Get-ExeMeta $_.ExecutablePath
        [pscustomobject]@{
            Name = $_.Name; PID = $_.ProcessId; ParentPID = $_.ParentProcessId; Path = $_.ExecutablePath;
            CommandLine = $_.CommandLine; CreationDate = $_.CreationDate;
            Company = $(if ($meta) { $meta.Company } else { "" }); Product = $(if ($meta) { $meta.Product } else { "" });
            Description = $(if ($meta) { $meta.Description } else { "" }); Signature = $(if ($meta) { $meta.Signature } else { "" });
            Signer = $(if ($meta) { $meta.Signer } else { "" })
        }
    })
    $svcs = @(Get-CimInstance Win32_Service | Where-Object { ($_.Name -match $matchRegex) -or ($_.DisplayName -match $matchRegex) -or ($_.PathName -match $matchRegex) } | ForEach-Object {
        $pn = [string]$_.PathName
        $sm = [string]$_.StartMode
        $regFb = $false
        if ([string]::IsNullOrWhiteSpace($pn) -or $sm -eq 'Unknown') {
            $fb = Get-ServiceRegInfo ([string]$_.Name)
            if ($fb) {
                if ([string]::IsNullOrWhiteSpace($pn) -and $fb.ImagePath) { $pn = $fb.ImagePath; $regFb = $true }
                if (($sm -eq 'Unknown' -or [string]::IsNullOrWhiteSpace($sm)) -and $fb.StartMode) { $sm = $fb.StartMode; $regFb = $true }
            }
        }
        [pscustomobject]@{
            Name = $_.Name; DisplayName = $_.DisplayName; State = $_.State; StartMode = $sm; PathName = $pn;
            Description = $_.Description; ProcessId = $_.ProcessId; ImagePathLength = $pn.Length;
            RegistryFallback = $regFb
        }
    })
    $drvs = @(Get-CimInstance Win32_SystemDriver | Where-Object { ($_.Name -match $matchRegex) -or ($_.DisplayName -match $matchRegex) -or ($_.PathName -match $matchRegex) } | Select-Object Name, DisplayName, State, StartMode, PathName, Description)
    # Also look for known driver names that are not branded in name
    $drvExtra = @(Get-CimInstance Win32_SystemDriver | Where-Object { $_.Name -match '(?i)windivert|wintun|tun|proxifier|netfilter|ndisrd|vpn|wireguard|openvpn' } | Select-Object Name, DisplayName, State, StartMode, PathName, Description)
    $pids = @($procs | ForEach-Object { $_.PID })
    $tcp = @()
    if ($pids.Count -gt 0) {
        $tcp = @(Get-NetTCPConnection | Where-Object { $_.OwningProcess -in $pids } | Select-Object LocalAddress, LocalPort, RemoteAddress, RemotePort, State, OwningProcess)
    }
    $udp = @()
    if ($pids.Count -gt 0) {
        $udp = @(Get-NetUDPEndpoint | Where-Object { $_.OwningProcess -in $pids } | Select-Object LocalAddress, LocalPort, OwningProcess)
    }
    $adapters = @(Get-NetAdapter | ForEach-Object {
        [pscustomobject]@{
            Name = $_.Name; InterfaceDescription = $_.InterfaceDescription; Status = [string]$_.Status;
            ifIndex = $_.ifIndex; LinkSpeed = [string]$_.LinkSpeed; MacAddress = $_.MacAddress;
            DriverVersion = [string]$_.DriverVersion; DriverProvider = $_.DriverProvider
        }
    })
    $ifIndexes = @($adapters | ForEach-Object { $_.ifIndex })
    $ips = @(Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceIndex -in $ifIndexes } | Select-Object InterfaceAlias, InterfaceIndex, IPAddress, PrefixLength, AddressState)
    $dns = @(Get-DnsClientServerAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceIndex -in $ifIndexes } | Select-Object InterfaceAlias, InterfaceIndex, ServerAddresses)
    # Listening ports across all processes, for conflict review
    $listen = @(Get-NetTCPConnection -State Listen | Select-Object LocalAddress, LocalPort, OwningProcess | Sort-Object LocalPort)
    # Recent relevant event log entries
    $since = (Get-Date).AddHours(-72)
    $evtLines = New-Object System.Collections.ArrayList
    foreach ($logName in @("System", "Application")) {
        try {
            $evts = Get-WinEvent -FilterHashtable @{ LogName = $logName; Level = 1, 2, 3; StartTime = $since } -ErrorAction SilentlyContinue
            foreach ($e in $evts) {
                $msg = [string]$e.Message
                if ($msg -match $matchRegex -or $e.ProviderName -match $matchRegex -or $e.ProviderName -match '(?i)^(disk|storahci|stornvme|volmgr|Ntfs|partmgr|Display|nvlddmkm|Microsoft-Windows-WHEA-Logger|Microsoft-Windows-StorPort|Netwtw\d*|Microsoft-Windows-NDIS|Microsoft-Windows-Dhcp-Client|Microsoft-Windows-DNS-Client)$' -or $msg -match '(?i)nvlddmkm|WHEA|disk|nvme|stornvme|Kernel-Power|ndis|rt640|Realtek|tcpip|Dhcp|DNS Client|WinDivert|Event ID 41|Event ID 117|Event ID 153') {
                    if ($evtLines.Count -lt 300) {
                        [void]$evtLines.Add(("{0} | {1} | {2} | {3} | {4}" -f $e.TimeCreated.ToString("s"), $logName, $e.LevelDisplayName, $e.ProviderName, (($msg -replace '\s+', ' ').Substring(0, [Math]::Min(500, ($msg -replace '\s+', ' ').Length)))))
                    }
                }
            }
        } catch { LogErr "EVENTLOG $logName" $_ }
    }
    $configDirs = @()
    foreach ($cand in @("$env:APPDATA\Karing", "$env:LOCALAPPDATA\Karing", "$env:ProgramData\Karing", "$env:APPDATA\zapret", "$env:LOCALAPPDATA\zapret", "C:\Program Files\Karing", "C:\Program Files (x86)\Karing", "C:\zapret", "C:\Program Files\zapret", "C:\Program Files (x86)\zapret")) {
        if (Test-Path -LiteralPath $cand) {
            $files = @(Get-ChildItem -LiteralPath $cand -Force -ErrorAction SilentlyContinue | Select-Object -First 40 Name, Length, LastWriteTime)
            $configDirs += [pscustomobject]@{ Path = $cand; Entries = $files }
        }
    }
    $out = [ordered]@{
        CollectedAt = (Get-Date).ToString("s")
        Processes = $procs
        Services = $svcs
        Drivers = $drvs
        ExtraDrivers = $drvExtra
        TCP = $tcp
        UDP = $udp
        NetworkAdapters = $adapters
        IPAddresses = $ips
        DNS = $dns
        ListeningPorts = $listen
        ConfigDirs = $configDirs
        RelevantEvents = @($evtLines)
    }
    Write-Json $out "karing_zapret.json"
    Write-Text ($evtLines -join "`r`n") "eventlog.txt"
} catch { LogErr "KARING_ZAPRET" $_ }

# ---------------- LATENCYMON ----------------
try {
    $lmLines = New-Object System.Collections.ArrayList
    [void]$lmLines.Add("CheckedAt: " + (Get-Date).ToString("s"))
    $candidates = @("C:\Program Files\LatencyMon", "C:\Program Files (x86)\LatencyMon", "C:\Program Files\Resplendence\LatencyMon", "C:\Program Files (x86)\Resplendence\LatencyMon", "C:\Program Files\LatencyMon64")
    $found = $false
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) {
            $found = $true
            [void]$lmLines.Add("FOUND: " + $c)
            $exes = @(Get-ChildItem -LiteralPath $c -Recurse -Include "LatencyMon.exe","LatMon.exe","*.exe" -ErrorAction SilentlyContinue | Select-Object -First 20)
            foreach ($ex in $exes) {
                $meta = Get-ExeMeta $ex.FullName
                [void]$lmLines.Add(("EXE: {0} | Company={1} | Product={2} | Version={3} | Description={4}" -f $ex.FullName, $meta.Company, $meta.Product, $meta.FileVersion, $meta.Description))
            }
            $rep = @(Get-ChildItem -LiteralPath $c -Recurse -Include "*.txt","*.csv","*.htm","*.html","*.json","*.xml" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 30)
            foreach ($r in $rep) { [void]$lmLines.Add(("REPORT: {0} | {1} bytes | {2}" -f $r.FullName, $r.Length, $r.LastWriteTime.ToString("s"))) }
            $entries = @(Get-ChildItem -LiteralPath $c -Force -ErrorAction SilentlyContinue | Select-Object Name, Length, LastWriteTime)
            [void]$lmLines.Add("TOP-LEVEL:")
            foreach ($e in $entries) { [void]$lmLines.Add(("  {0} | {1} | {2}" -f $e.Name, $e.Length, $e.LastWriteTime.ToString("s"))) }
            break
        }
    }
    if (-not $found) { [void]$lmLines.Add("NOT FOUND in standard locations. UNVERIFIED") }
    $lmProcs = @(Get-Process | Where-Object { $_.ProcessName -match '(?i)latencymon|latmon' })
    [void]$lmLines.Add("RUNNING: " + (($lmProcs | ForEach-Object { $_.ProcessName + ":" + $_.Id }) -join ", "))
    Write-Text ($lmLines -join "`r`n") "latencymon.txt"
} catch { LogErr "LATENCYMON" $_ }

# ---------------- DONE ----------------
Write-Text ("Collector finished at " + (Get-Date).ToString("s")) "collection_done.txt"
