# Stage 1: commands and interpretation (read-only)

Save everything to `_pc_audit/`. Never paste raw JSON/CSV/logs into chat — only summaries.
If a command is unavailable or access is denied, write `UNVERIFIED` and the reason.

**Order:** Stage 0 `audit_hardware.ps1` + `audit_apps.ps1` → show detected games/launchers → ask user route (health-first vs optimization-first/full), priorities, protected apps, Stage 2 permission → run the mandatory **health gate first** (`audit_events`, `audit_minidumps`, `audit_crashes`, `audit_whea`, `audit_disks`, `audit_drivers`) → report/plan → only then optimization audit (`collect_audit`, Karing/zapret). Heavy tests (HWiNFO/PresentMon/LatencyMon) are downloaded and run at the very end, after fixes, unless the user explicitly wants a before/after baseline. Never clean files/WER/dumps or fix network before the health gate evidence is parsed and archived. Update `_pc_audit/progress.md` and ask the user to run `/compact` after each large stage. Answer in plain beginner-friendly language (see SKILL.md "Plain-language communication").

## 0. Artifacts

| File | Contents |
|---|---|
| `system.json` | OS, CPU, board, BIOS, GPU, RAM, disks, volumes, power, Game Mode, HAGS, VBS/HVCI, Secure Boot, adapters, IP, DNS, routes (compact PageFile fields) |
| `hardware_summary.txt` | compact vendor-neutral hardware summary from `audit_hardware.ps1` |
| `processes.csv` | process snapshot: scalar CPU% delta, RAM, IO, path, signature, `IsAuditProcess` flag; numbers in invariant (dot) format |
| `processes_meta.json` | sample window, logical CPUs, `SelfProcessIds` (exclude `IsAuditProcess=true` from background ranking) |
| `autostart.json` | Run/RunOnce, StartupApproved, Startup folders, Win32_StartupCommand |
| `tasks.json` | non-Microsoft tasks: triggers, actions, run level, last result |
| `services.json` | third-party services and kernel drivers; `RegistryFallback`, `ImagePathLength`, `ImagePathWarning` for long ImagePath |
| `karing_zapret.json` | Karing/zapret/VPN processes, services (with registry fallback), drivers, ports, connections, config dirs, related events |
| `apps_games.json/.txt` | launchers, game libraries, game folders, publisher uninstall games, installed programs, Start Menu shortcuts; `Source` shown |
| `events_audit.txt` | 24h/7d/30d windows, freshness (`FRESH`/`RECENT`/`STALE`), `NOISE`, top fresh&recurring, USBXHCI-Operational ID 50, disk153/storahci129/WHEA, DCOM, SCM, Firewall, Application |
| `disks_audit.txt` | physical disks, reliability, SMART attributes (not_supported vs access_denied), bounded-window events, optional read test |
| `minidumps_audit.txt` | BugCheck/Kernel-Power, minidump headers (0x1000007E normalized), WER ReportQueue/Archive LiveKernelEvent + AppCrash, USBXHCI ID 50 correlation, ±N-min timeline |
| `crashes_audit.txt` | Application Error 1000 / Hang 1002, WER AppCrash/BEX64, CrashDumps |
| `whea_audit.txt` | WHEA-Logger CPER sections/types/severity, nvlddmkm |
| `zapret_audit.txt` | zapret service ImagePath/flags, WinDivert, exclusion lists, Karing TUN/endpoint coverage, events |
| `karing_inspect.txt` | Karing mode, configs, rules, routes/DNS/proxy, API `/connections` |
| `wer_evidence/` | archived copies of `Report.wer` from WER ReportQueue/ReportArchive (before any cleanup) |
| `drivers_audit.txt` / `drivers.csv` | problem devices, GPU driver, key third-party drivers, old/generic flags, official vendor pages |
| `latencymon.txt` | LatencyMon presence/reports (or NOT FOUND) |
| `drivers/` | staged driver installers: `<timestamp>_<name>/<installer>`, `README_INSTALL.txt`, `install_log.txt`; created only by `prepare_driver_update.ps1` |
| `tools/` | HWiNFO portable, PresentMon, LatencyMon installer, `README_HOW_TO_RUN.txt`, `tools_manifest.txt` (URLs/SHA256/signatures) |
| `logs/` | user test logs: `hwinfo.csv`, `presentmon.csv`, `latencymon.txt` (or `.html`); optional `logs/before/` |
| `hwinfo_analysis.txt`, `presentmon_analysis.txt`, `latencymon_analysis.txt` | compact analyses from the final-test scripts |
| `report.md` | compact stage 1 report |
| `report_check.txt` | self-check output from `verify_report.ps1`: IPv4/4-part versions in reports that are missing from raw audit files |
| `progress.md` | stage/state for `/compact` and resuming (update after each large stage) |

## 1. M1 — system, hardware, power, security

```powershell
Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber,OSArchitecture,InstallDate,LastBootUpTime
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' | Select-Object DisplayVersion,UBR
Get-CimInstance Win32_Processor | Select-Object Name,Manufacturer,NumberOfCores,NumberOfLogicalProcessors,MaxClockSpeed,CurrentClockSpeed
Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product,Version
Get-CimInstance Win32_BIOS | Select-Object Manufacturer,SMBIOSBIOSVersion,ReleaseDate
Get-CimInstance Win32_VideoController | Select-Object Name,AdapterCompatibility,DriverVersion,DriverDate,CurrentHorizontalResolution,CurrentVerticalResolution,CurrentRefreshRate
Get-CimInstance Win32_PhysicalMemory | Select-Object DeviceLocator,Capacity,Speed,ConfiguredClockSpeed,Manufacturer,PartNumber
Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer,Model,PCSystemType,TotalPhysicalMemory
Get-CimInstance Win32_Battery | Select-Object Name,BatteryStatus,EstimatedChargeRemaining
Get-PhysicalDisk | Select-Object DeviceId,FriendlyName,MediaType,BusType,Size,HealthStatus,OperationalStatus,FirmwareVersion
Get-Volume | Where-Object DriveLetter | Select-Object DriveLetter,FileSystemType,Size,SizeRemaining
powercfg /getactivescheme
powercfg /list
powercfg /q   # save full output; parse key settings
Get-CimInstance Win32_PageFileSetting; Get-CimInstance Win32_PageFileUsage
```

Registry/security:

```powershell
Get-ItemProperty 'HKCU:\Software\Microsoft\GameBar' | Select-Object AutoGameModeEnabled,AllowAutoGameMode
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' | Select-Object HwSchMode
Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard |
  Select-Object VirtualizationBasedSecurityStatus,SecurityServicesRunning,SecurityServicesConfigured
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\HypervisorEnforcedCodeIntegrity' | Select-Object Enabled
try { Confirm-SecureBootUEFI } catch { 'UNVERIFIED: ' + $_.Exception.Message }
Get-NetAdapter | Select-Object Name,InterfaceDescription,Status,ifIndex,LinkSpeed,DriverVersion,DriverProvider
Get-NetIPAddress -AddressFamily IPv4 | Select-Object InterfaceAlias,IPAddress,PrefixLength,AddressState
Get-DnsClientServerAddress -AddressFamily IPv4 | Select-Object InterfaceAlias,ServerAddresses
Get-NetRoute -DestinationPrefix '0.0.0.0/0' | Select-Object InterfaceAlias,NextHop,RouteMetric,InterfaceMetric
Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' |
  Select-Object ProxyEnable,ProxyServer,ProxyOverride,AutoConfigURL
```

In `powercfg /q` look at: `PROCTHROTTLEMIN/MAX`, `PERFBOOSTMODE`, `PERFBOOSTPOL`, `PERFEPP`, `CPMINCORES/CPMAXCORES`, `LATENCYHINT`, cooling policy, PCIe ASPM, USB selective suspend, sleep/hibernate/disk idle. Explain trade-offs: min CPU 100% = responsiveness at the cost of idle temps; boost aggressive/EPP 10 is normal for gaming; parking off is useful for games; change only after baseline.

`HwSchMode`: 2 = HAGS on, 1 = off. `VirtualizationBasedSecurityStatus`: 2 = running, 1 = configured-not-running, 0 = off. `PCSystemType`: 2 = mobile/laptop, 1 = desktop. BIOS-only parameters (XMP/EXPO, FCLK 1:1, Resizable BAR/Above 4G, CPPC/PBO, AGESA) are usually not readable from Windows — `UNVERIFIED`; give recommendations but do not claim facts.

## 2. M2 — processes

Take scalar CPU-time snapshots at t0/t1 (store `[double]$p.CPU`, not Process objects — `.CPU` is live and comparing two objects yields 0) plus `Win32_Process` IO, as in `collect_audit.ps1`. For each process: Name, PID, ParentPID, `IsAuditProcess`, CPUPercent (delta / elapsed / logicalCPU * 100), WorkingSetMB, PrivateMB, IORead/Write MB/s, Handles, Threads, Path, Company, Product, Description, FileVersion, Signature, Signer. CSV numbers use invariant culture (dot decimals).

Interpretation:
- exclude rows with `IsAuditProcess=true` from "background load" (the audit/PowerShell process chain is listed in `processes_meta.json`);
- mark games/anti-cheat `protect`;
- unsigned processes or processes in Temp/Downloads — `review`, check path and identity;
- heavy background apps (addon managers, browsers, launchers) — `disable-candidate` only if not protected.

## 3. M3 — startup, tasks, services

Sources:
- `HKLM/HKCU\Software\Microsoft\Windows\CurrentVersion\Run` and `RunOnce`;
- `HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run`/`RunOnce`;
- `StartupApproved\Run`, `Run32`, `RunOnce`, `StartupFolder` (HKCU/HKLM) — byte 02/06 = enabled, 03/07 = disabled;
- user and Common Startup folders;
- `Get-ScheduledTask` (non-Microsoft), `Get-ScheduledTaskInfo` (LastRunTime/LastTaskResult), XML of relevant tasks;
- `Get-CimInstance Win32_Service` (non-system paths) and `Win32_SystemDriver` (non-Microsoft). If `PathName` is empty or `StartMode=Unknown` (long ImagePath, e.g. zapret), fall back to `HKLM\SYSTEM\CurrentControlSet\Services\<Name>` registry values `ImagePath`/`Start`/`DelayedAutoStart`; warn when `ImagePathLength > 3000`.

Classification:
- `keep` — Steam, GPU/audio/network, needed games;
- `protect` — anti-cheat software (HoYoProtect, Proteus/AAErrorPort, BattlEye, zksvc, etc.), Karing, zapret, RTCore64/Afterburner if used;
- `review` — peripherals software, OneDrive, phone integration, USB-over-IP, sandbox services;
- `disable-candidate` — heavy addon/build managers (unless protected), promo tasks, stale duplicates, unused VPN/sandbox/low-level drivers.

About "Startup impact": Task Manager does not store the score in the registry; `StartupApproved` is only an on/off flag; numeric impact = `UNVERIFIED`. Do not invent "high/low impact" without measurement.

## 4. M4 — Karing/zapret/other network filters

```powershell
Get-CimInstance Win32_Process | Where-Object { $_.Name -match '(?i)karing|zapret|winws|windivert|sing-box' } |
  Select-Object Name,ProcessId,ParentProcessId,ExecutablePath,CommandLine
Get-CimInstance Win32_Service | Where-Object { $_.Name -match '(?i)zapret' -or $_.PathName -match '(?i)zapret|winws' } |
  Select-Object Name,State,StartMode,PathName
Get-CimInstance Win32_SystemDriver | Where-Object { $_.Name -match '(?i)windivert|wintun|tun' } |
  Select-Object Name,State,StartMode,PathName
Get-NetTCPConnection | Where-Object { $_.State -eq 'Listen' -or $_.RemotePort -in 443,80 } | Sort-Object State,LocalPort
Get-NetAdapter | Select-Object Name,InterfaceDescription,Status,ifIndex
Get-NetRoute -DestinationPrefix '0.0.0.0/0'
Get-DnsClientServerAddress -AddressFamily IPv4
```

Folders: `%APPDATA%\karing\karing`, `%LOCALAPPDATA%\karing`, `%ProgramData%\karing`, `C:\Program Files\Karing`; for zapret — `C:\Zapret2`, `C:\Program Files\zapret`, `%APPDATA%\zapret`, etc. If a product is not installed, record that and skip its steps. Detailed Karing/zapret work — in `02-karing-zapret.md`; use `scripts/karing_inspect.ps1`.

## 5. M5 — event logs

```powershell
Get-WinEvent -LogName System -Oldest -MaxEvents 1
Get-WinEvent -LogName System -MaxEvents 1
Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001} | Where-Object { $_.ProviderName -match 'BugCheck|WER-SystemErrorReporting' }
Get-WinEvent -FilterHashtable @{LogName='System'; Id=41,6008}
Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2}
Get-WinEvent -FilterHashtable @{LogName='System'; Level=3}
Get-WinEvent -FilterHashtable @{LogName='Application'; Level=1,2,3}
```

What to look for:

| Provider / ID | Meaning | Action |
|---|---|---|
| `BugCheck` 1001, `Kernel-Power` 41, `EventLog` 6008 | blue screens / unexpected shutdowns | list dates, parse bugcheck code from minidump; correlate with drivers/hardware |
| `disk` 153 | I/O operation retried | count by date/disk; growth + attr199 = SATA cable/port |
| `storahci` 129 | device reset/return | same; check SATA cable, port, driver |
| `stornvme` | NVMe errors | NVMe health, temperature, firmware |
| `WHEA-Logger` 3/17/18/19 | hardware error (corrected/uncorrected) | parse CPER raw data; check PCIe/RAM/CPU |
| `nvlddmkm`, `Display` 4101 | GPU driver TDR | check OC/power/temp, driver version |
| `Microsoft-Windows-DNS-Client` 1014 | DNS timeout | correlate with VPN/Karing/network, DNS servers |
| `Service Control Manager` 7023 | service failed at start | identify the service (e.g. MapsBroker) |
| `Kernel-PnP` 219 | driver failed to load | check HID/USB peripherals |
| `Windows Firewall` 2042 | access denied at boot | check rules/service, often noise |
| `DistributedCOM` 10016 | DCOM access denied | inspect CLSID/APPID; usually noise unless it breaks an app |
| `Application Error`/`Application Hang`/WER | app crashes | group by exe/dates; look for correlation |

Use bounded windows (`StartTime`, default last 30 days) and report 24h/7d/30d counts; group by `ProviderName + Id`, show count, first/last time, fresh/stale tag, noise tag (DCOM 10016, Firewall 2042, .NET 1022), sample message (trim to ~200 chars). Top fresh & recurring (count >=3) should exclude stale/noise. `audit_events.ps1` reads `Microsoft-Windows-USB-USBXHCI-Operational` Event ID 50; `audit_minidumps.ps1` parses WER `ReportQueue` + `ReportArchive` `Report.wer` (UTF-16LE) for `LiveKernelEvent` codes (0x144=USBXHCI, 0x15e=NDIS, etc.), AppCrash/BEX64, bugcheck variants (0x1000007E → 0x7E class), minidump headers, and builds a ±2-minute timeline/correlation; `audit_crashes.ps1` aggregates Application Error 1000/Hang 1002 and CrashDumps. For user symptoms (disconnect, freeze, BSOD), correlate the timeline with Karing/launcher/game logs. Archive WER `Report.wer` (`_pc_audit/wer_evidence/`) before any cleanup; never clean `ReportQueue`/`LiveKernelReports`/`Minidump` before parsing.

Game logs: many games buffer logs and flush on exit; read after exit. Look for socket errors, disconnect/reconnect, proxy switching. Launcher logs: `Disconnected`, `ERROR_NETWORK_MODULE_SOCKET_CLOSED`, `Proxies detected`.

## 6. M6 — disks and SMART

Run `scripts/audit_disks.ps1` (elevated for SMART). Key points:
- `Get-PhysicalDisk | Get-StorageReliabilityCounter`: Health, Wear, Temperature, PowerOnHours, Read/WriteErrorsTotal/Uncorrected;
- `MSStorageDriver_FailurePredictData`: attributes 5 (Reallocated), 9 (PowerOnHours), 12, 194 (Temperature), 196, 197 (Pending), 198 (Uncorrectable), 199 (UDMA CRC);
- `audit_disks.ps1` distinguishes `not_supported` (common for NVMe WMI SMART) from `access_denied`; for NVMe rely on `Get-StorageReliabilityCounter` and mark SMART attributes `UNVERIFIED`. Event queries are bounded by `StartTime` (default 30 days) and provider filter, not the whole System log;
- HDD: attr199 (UDMA CRC) counts cable/port errors. If growing along with `disk 153`/`storahci 129`: replace SATA cable, check seating, try the same or another port; after replacement run a read-only test (4 GB or 10 min), compare attr199 before/after (delta must be 0) and confirm no new `disk 153`/`storahci 129`/WHEA;
- NVMe/SSD: health/wear/temp, free space; do not move games to HDD.

Never run write tests on disks; read-only test only with user consent.

## 7. M7 — GPU, Afterburner, tuning

```powershell
# NVIDIA only (skip/alternative for AMD/Intel)
nvidia-smi --query-gpu=name,clocks.gr,clocks.mem,power.draw,power.limit,temperature.gpu,fan.speed --format=csv,noheader,nounits
# last 180 days: WHEA-Logger, nvlddmkm, Display 4101
Get-WinEvent -FilterHashtable @{LogName='System'; StartTime=(Get-Date).AddDays(-180)} |
  Where-Object { $_.ProviderName -match 'WHEA-Logger|nvlddmkm' -or $_.Id -eq 4101 }
```

For AMD/Intel use `Get-CimInstance Win32_VideoController`, vendor software/registry (values vary — `UNVERIFIED` if not confirmed). Afterburner/RTSS:
- profiles `C:\Program Files (x86)\MSI Afterburner\Profiles\*.cfg`, `MSIAfterburner.cfg`;
- read fan curve (temp:speed pairs), OC/undervolt (`CoreClkBoost`, `MemClkBoost`, limits, V/F curve); do not change without backup;
- safety: MemClkBoost is a frequency offset without voltage increase; after change run a 10–15 minute VRAM stress test (OCCT VRAM/Memtest_vulkan); artifacts/errors/`WHEA`/TDR = rollback;
- fans: change only on request (e.g. noise), close Afterburner/RTSS, save profile, verify RPM/temps;
- values from another PC (e.g. 45:30, 55:36, 65:44, 74:52, 82:68, 90:100) are examples, never copy blindly.

## 8. M8 — displays

```powershell
Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID
Get-CimInstance Win32_DesktopMonitor | Select-Object Name,ScreenWidth,ScreenHeight
Get-CimInstance Win32_VideoController | Select-Object Name,CurrentHorizontalResolution,CurrentVerticalResolution,CurrentRefreshRate
Get-ItemProperty 'HKCU:\Control Panel\Desktop\PerMonitorSettings\*' | Select-Object DpiValue
# HDR/ACM: GraphicsDrivers/Configuration registry, DisplayConfig API (see display_check.ps1 pattern)
```

Check: all monitors active, native resolution/refresh, G-Sync/FreeSync, HDR/ACM as expected, primary monitor is the gaming one. Calibration only on request; any settings from an example are examples, not universal.

## 9. M9 — installed programs and games (auto-detect)

Run `scripts/audit_apps.ps1` (and `scripts/audit_hardware.ps1` for the hardware summary). It reads:
- registry uninstall keys (HKLM 64/32, HKCU): DisplayName, version, publisher, install location, size;
- launchers: Steam, Epic (Program Files and Program Files (x86), Win64 and Win32 paths; plus uninstall registry InstallLocation), Battle.net, EA app/Origin, Ubisoft Connect, GOG Galaxy, HoYoPlay, Riot Client (paths + running processes);
- Steam libraries via `libraryfolders.vdf` and `appmanifest_*.acf` (appid, name, path, size);
- Epic manifests (`C:\ProgramData\Epic\EpicGamesLauncher\Data\Manifests\*.item`);
- GOG and Ubisoft registry install keys;
- `C:\XboxGames`;
- games from uninstall registry entries of game publishers (Blizzard/EA/Rockstar/etc., excluding launchers/anti-cheat/redistributables) — catches titles outside launcher manifest folders (e.g. Overwatch in Program Files (x86));
- generic game folders on fixed drives (`<drive>:\Games`, `Game`, `XboxGames`, `Riot Games`, `Epic Games`, `GOG Games`, `EA Games`, `Ubisoft`, `SteamLibrary\steamapps\common`) — lists subfolders, sample exes, markers (`.build.info`, `_retail_`, `Data`, `Content`, `Game`);
- Start Menu shortcuts with targets/existence. Each game entry includes `Source` (detection source).

Use the output to build the game/launcher list, check SSD vs HDD placement, and find broken shortcuts. If a platform is missing, inspect its own config or ask the user; mark unknown paths `UNVERIFIED`. Do not hardcode game names.

## 10. M10 — network path, region, game connectivity

- Check whether priority games are affected by a TUN/default route; in TUN mode even direct-outbound traffic depends on TUN.
- Karing API `/connections`: search for game/launcher processes; `chains` should be `direct_out` for apps you routed direct; apps ignoring the system proxy will not appear.
- Ping: `ping -n 10 <game IP>`; under TUN, ICMP may be answered locally (<1 ms) — verify the actual adapter/route.
- Launcher logs: `Proxies detected`, `Disconnected`, socket errors. Game logs: after exit.
- For disconnects: correlate time with Karing `service_core.log` (VPN endpoint/DNS errors), launcher logs, and System events; look for NIC/WHEA errors separately.

## 10.1 Drivers and device state

```powershell
& "$S\scripts\audit_drivers.ps1" -OutDir $audit
```

Read `drivers_audit.txt`:
- **Problem devices:** `Status != OK` or `ConfigManagerErrorCode != 0` (`CM_PROB_DISABLED` = disabled, often intentional — review only; `CM_PROB_FAILED_INSTALL`/`FAILED_POST_START`/`DRIVER_FAILED_LOAD` = real error).
- **GPU/display:** name, vendor, driver version, driver date, age; generic `Microsoft Basic Display Adapter` = install the vendor driver.
- **Key third-party drivers:** non-Microsoft drivers in Display/Net/Media/HDC/SCSIAdapter/USB/Bluetooth/System/SecurityDevices; old (>3 years) is `review-old`, not automatically a fault.
- **Official pages:** GPU vendor, motherboard/PC support page (MSI/ASUS/Gigabyte/ASRock/Lenovo/HP/Dell/Acer) — use only official sources, never driver-booster sites.
- Latest-version comparison is not available offline: the AI may check the official page with web search when a driver update is proposed; otherwise mark the comparison `UNVERIFIED`.
- Update only on evidence (device error, generic GPU driver, fresh crash/event tied to a driver). Stage via `prepare_driver_update.ps1` (see `03-stage2-fixes.md`).

## 11. M11 — final tests: HWiNFO / PresentMon / LatencyMon (at the end)

- **When:** after the base fixes/cleanup are done (final stage), not at the start. Optional baseline: if the user wants proof of improvement, run the same test before performance changes and save logs to `_pc_audit\logs\before\`.
- **Tools:** `prepare_test_tools.ps1 -OutDir $audit` downloads HWiNFO portable (zip), PresentMon (GitHub release), LatencyMon installer into `_pc_audit\tools\`, creates `_pc_audit\logs\` and writes `tools\README_HOW_TO_RUN.txt` + `tools_manifest.txt` (URLs/SHA256/signatures). It runs nothing.
- **HWiNFO:** Sensors-only → Start → Start logging → save `_pc_audit\logs\hwinfo.csv` → play 10–15 min → Stop logging. Analyzer: `analyze_hwinfo_log.ps1` (temperatures, clocks, power, fans, throttling flags). Column layout varies by version; matching is by header names.
- **PresentMon:** start game → choose game → Capture/Start → play 10–15 min → stop → save `_pc_audit\logs\presentmon.csv`. Analyzer: `analyze_presentmon_log.ps1` (`msBetweenPresents`/`FrameTime`: avg FPS, 1% low, 0.1% low, median/worst frame, stutters >2× median, dropped).
- **LatencyMon:** install from `_pc_audit\tools\latencymon\LatencyMon.exe`, run as admin → Start → play/use PC 10–15 min → Stop → File > Save Report → `_pc_audit\logs\latencymon.txt` (or `.html`). Analyzer: `analyze_latencymon_log.ps1` (interrupt-to-process latency, highest ISR/DPC routine time, hard pagefaults, mentioned drivers).
- **Input lag honesty:** true mouse-click-to-screen latency is not measured by these programs; LatencyMon is a driver/system-delay proxy, PresentMon shows frame pacing/smoothness. Mark true input lag `UNVERIFIED` unless measured by a dedicated method.
- Do not judge "better/worse" without identical scenarios (same game/scene/settings/duration); compare before/after only if a baseline was saved.

## 12. M12 — clutter and cleanup (report only)

Measure: `C:\Windows\LiveKernelReports`, `C:\Windows\Minidump`, `C:\Windows\MEMORY.DMP`, `C:\Windows\SoftwareDistribution\Download`, `%LOCALAPPDATA%\Temp`, `C:\Windows\Temp` (>7 days), Recycle Bin, old installers, duplicates in Downloads. Report only: this is not a cleanup step. Archive WER `Report.wer` copies (`audit_minidumps.ps1`) and list the pre-existing contents of the Recycle Bin before any cleanup. Deletion is itemized, named, and confirmed; use the Recycle Bin or `_pc_audit/quarantine/` — never empty the whole Recycle Bin; irreversible deletion needs separate confirmation after showing the list. Do not touch personal documents/messengers.
