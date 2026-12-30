# Stage 2: fix patterns and safety rules

All actions only after explicit user approval and after a backup. The examples below come from the reference project; apply the *criteria* to the detected system, not the exact names/values, unless the same product/config is found.

Fix order is risk-ranked by the Stage 1 evidence: critical health/BSOD/live-dump/crash/storage/driver → network (only if Karing/zapret/VPN is installed and evidenced) → startup/services/power/GPU → cosmetics → cleanup last. Never start with cleanup or network "quick wins" while fresh crash/dump/SMART evidence is unresolved. If a performance change has no baseline, record `UNVERIFIED` effect and get the user's decision.

## 1. Backup and rollback

Folder: `_pc_audit/backup_YYYYMMDD/`.

Contents:
- `registry/*.reg` — export of `Run`, `RunOnce`, `StartupApproved` (HKLM/HKCU, WOW6432Node), service keys (`zapret`, `IObitUnSvr`, `CloudflareWARP`, `MapsBroker`, etc.);
- `services/all_services.csv`, `all_drivers.csv`, `services_snapshot.txt`;
- `tasks/all_tasks.csv`, XML of relevant tasks;
- `configs/Karing/`, `configs/zapret/` — full copies of configs/lists;
- `network_adapters.txt`, `network_routes.txt`, `network_addresses.txt`;
- `state_before.txt`.

In the reference project, `restore_backup_20261228.ps1` + `.cmd` stopped Karing/zapret/WARP, imported registry, restored zapret lists and Karing configs, re-enabled IObit tasks, started Karing/zapret, returned WARP/IObit to Auto. Dry-run was verified. For another PC, build an equivalent rollback and test it before applying changes.

## 1.1 Driver updates (safe staging)

Use `audit_drivers.ps1` (read-only; part of the health gate). Update only when there is evidence: problem device (`CM_PROB_FAILED_INSTALL`/`FAILED_POST_START`/`DRIVER_FAILED_LOAD`), generic GPU driver, fresh crash/event tied to a driver (`nvlddmkm`/TDR, NDIS/network, storage, USB, Kernel-PnP), or the user explicitly asks. Old date alone is not proof of a fault; disabled devices (`CM_PROB_DISABLED`, e.g. HPET) are review-only — do not auto-enable.

Safe workflow:
1. Find the exact official download URL for the model + Windows version (GPU vendor page, motherboard/PC support page, Windows Update optional driver updates). Never use driver-booster/unknown sites. Show the user the link and what will be downloaded.
2. Download to a folder (default; nothing executed):
   ```powershell
   & "$S\scripts\prepare_driver_update.ps1" -OutDir $audit -Name "<driver>" -Url "<official URL>" -Device "<device>" -Provider "<vendor>"
   ```
   Output folder `_pc_audit\drivers\<timestamp>_<name>\` contains the installer, `README_INSTALL.txt` (simple steps, rollback, SHA256, signature) and metadata. The script checks the Authenticode signature and warns if the host is not in the built-in official list.
3. Offer the user two options in simple words:
   - **Manual (recommended):** open the folder, double-click the file, click Next/Install, restart the PC; the screen may blink during a graphics driver update.
   - **Silent (optional):** only if the vendor supports it and the user explicitly agrees: `-Install -Silent -SilentArgs "<vendor args>"` from elevated PowerShell. Some installers still show a window or require a choice — finish it manually. Show the command to the user before running; never install silently without explicit approval for that driver. Never update BIOS/firmware silently.
4. `-Install` requires admin, saves `drivers_before_<timestamp>.csv` to `_pc_audit\backup_YYYYMMDD\`, supports `-CreateRestorePoint`, waits up to `-TimeoutMinutes` (default 20), records exit code and reboot-pending state in `install_log.txt`. If the installer is still open at timeout, the user finishes it manually.
5. After reboot, run `audit_drivers.ps1` again and compare the version in `drivers_audit.txt`. If no benefit or new errors appear — roll back.
6. Rollback: Device Manager → device → Properties → Driver → Roll back driver (if available), or reinstall the previous version; restart.

Never install several driver updates at once. One or two reboots are expected; warn the user to save work first.

## 2. Startup and services

Criteria:
- **disable-candidate:** heavy addon/build managers (unless protected), promo tasks, stale duplicates, unused VPN/sandbox/low-level drivers;
- **keep/protect:** anti-cheat, Karing, zapret, Steam, GPU/audio/network, protected apps, RTSS/Afterburner if used.

Reference-project examples:
- **U.GG:** `HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run` value `electron.app.U.GG` set to disabled (`03 00 00 00 ...`); the Run value itself kept.
- **IObit:** tasks `IObit AS2026Sale`, `FLSML2026Sale`, `WT2026Sale`, `XM2026Sale`, `Uninstaller_SkipUac_*` → Disabled; service `IObitUnSvr` → Stopped/Disabled. Not uninstalled.
- **Discord:** removed `Discord` value from `HKLM\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run`; the HKCU value stayed disabled.
- **Cloudflare WARP:** removed `CloudflareWARP` from `HKLM\...\Run`; services `CloudflareWARP`/`CloudflareWARPUpdater` stopped and set to Manual; processes stopped.
- **MapsBroker:** failed at startup (SCM 7023) in the project; disabled with backup `MapsBroker_service.reg`; rollback = import key and set Automatic (Delayed).

Review-only (do not touch without confirmation): low-level vendor drivers, phone integration (Lenovo/Motorola), USB-over-IP, leftover Qualcomm services, sandbox services from AI apps, OneDrive, peripheral software, Wallpaper Engine, local Telegram proxy.

General rule: never uninstall software in Stage 2; disabling a service/task/startup entry is reversible and already significant. If the user wants uninstall — separate explicit approval.

## 3. Shortcuts, icons, paths

- Check every game/launcher shortcut target exists. In the project the public `World of Warcraft.lnk` pointed to an outdated launcher and produced `BLZBNTAGT00000AF0` (agent error 2800). The old shortcut was moved to backup, and `Battle.net.lnk` was created pointing to `Battle.net Launcher.exe` with the correct working directory and icon.
- Similar fixes: ADB AppControl shortcut path corrected to the real exe found on disk.
- Rebuild the icon cache only if the user reports stale/broken icons (stop Explorer, remove icon cache, restart Explorer). Back up shortcuts first.

## 4. Cleanup (last stage; evidence first)

**Do not clean before diagnosis.** WER `ReportQueue`/`ReportArchive`, `LiveKernelReports`, `Minidump`, `CrashDumps` are evidence: run `audit_minidumps.ps1`/`audit_crashes.ps1` first (`audit_minidumps.ps1` archives `Report.wer` copies into `_pc_audit/wer_evidence/`). A cleaned WER queue can hide the main crash/LiveKernel root cause.

**Recycle Bin may already contain the user's files.** Before any cleanup, enumerate what is already in the Recycle Bin and report it. Never recommend "empty the Recycle Bin" or clean it entirely; the user may have personal zip/exe files there. Delete only named items after itemized confirmation; prefer the Recycle Bin or a quarantine folder `_pc_audit/quarantine/` (copy first, then delete) so evidence can still be inspected. Irreversible deletion only with a separate confirmation after showing the exact list. Never touch personal documents/messengers. Do not clean game addon data the user relies on (e.g. TSM).

Reference project candidates after evidence was parsed (via `SHFileOperation`, to Recycle Bin, not permanent):
- old `LiveKernelReports\ResourceTimeout-*.dmp` (~1.7 GB);
- old `C:\Windows\Minidump\*.dmp` after parsing bugcheck;
- `C:\Windows\SoftwareDistribution\Download`;
- `C:\Windows\Temp` and `%LOCALAPPDATA%\Temp` older than 7 days;
- other clutter (~1.89 GB total).

## 5. HDD and SMART (cable/port)

Reference project: WD10EZEX (E:, disk 1), attr199 (UDMA CRC) = 41818, `disk 153` = 2743, `storahci 129` = 2. SATA cable replaced; after a 4 GB read-only test attr199 delta 0; a 10-minute read test read 100.85 GB with no new `disk 153`/`storahci 129`/WHEA.

Procedure for another PC:
1. Count `disk 153`/`storahci 129` by date/disk and record attr199.
2. If attr199/153 grows — replace the SATA cable (prefer the same known-good port; try another port if the port/controller is suspected), check seating.
3. After replacement run a read-only test (`audit_disks.ps1 -ReadTestDrive E: -ReadTestGB 4` or 10 minutes), compare attr199 before/after (delta 0) and check for new events.
4. Do not move games to HDD; check where detected games are installed (SSD/NVMe vs HDD).
5. Do not declare "cable fixed" from one test without attr199/event comparison.

## 6. GPU: Afterburner, fans, tuning

- First read the profile: `C:\Program Files (x86)\MSI Afterburner\Profiles\VEN_10DE...cfg`, `MSIAfterburner.cfg` (fan curve, `CoreClkBoost`, `MemClkBoost`, limits, V/F curve). Back up the profile.
- **Fan curve:** change only on request (e.g. noise). Close Afterburner/RTSS, edit/save profile, start, verify RPM/temps. The project's curve `45:30, 55:36, 65:44, 74:52, 82:68, 90:100` is an example for a specific GPU — never copy blindly.
- **Memory OC (MemClkBoost):** frequency offset only, no voltage increase in the reference project. Verify no WHEA/TDR/nvlddmkm in 180 days, `nvidia-smi` clean, run a 10–15 minute VRAM stress test (OCCT VRAM/Memtest_vulkan), no artifacts. Any error/artifact = rollback.
- **Core OC/undervolt:** do not change without explicit request; validate stability and temperatures; rollback profile on failure.
- **Power plan:** the project used "Ultimate Performance" with min CPU 100%, boost Aggressive, EPP 10, parking off, PCIe ASPM off, USB suspend off. This favors responsiveness at the cost of idle temperature; change only after baseline (compare with Balanced min 5–10%). Do not tweak blindly.

## 7. Monitor (example only)

Reference project Redmi G Pro 27Q 2560×1440@180: Standard/Native, Custom R46/G46/B57, Brightness 70, Contrast 47, Gamma 2.2, Saturation 46, Dark scene boost 50, Local dimming Low, Sharpness 50, Response Fast, HDR Auto, FreeSync On. Another monitor/model will need different values. HDR/ACM and G-Sync/FreeSync should be checked as facts; calibration only on request, one change at a time.

## 8. Post-fix verification

- Network: `karing_inspect.ps1` / `service_core.json` / `/connections` — target apps `direct_out`, TUN absent, DNS/route/proxy correct, curl 204/200.
- Startup: re-read Run/StartupApproved/tasks/services — disabled items do not start after reboot; anti-cheat/Karing/zapret intact.
- Disks: attr199 delta 0, no new `disk 153`/`storahci 129`/WHEA.
- GPU: no new WHEA/TDR; stress test passed; temps/RPM normal.
- Drivers: re-run `audit_drivers.ps1` after reboot — version changed as expected, no new problem devices; otherwise roll back.
- Final tests (at the end, after the base is ready): `prepare_test_tools.ps1` downloads HWiNFO/PresentMon/LatencyMon into `_pc_audit\tools\`; the user runs one test at a time for 10–15 minutes and saves logs to `_pc_audit\logs\`; then `analyze_hwinfo_log.ps1`, `analyze_presentmon_log.ps1`, `analyze_latencymon_log.ps1` produce compact analyses. True input lag is `UNVERIFIED` (no dedicated measurement); compare only identical scenarios.
- Result: `_pc_audit/stage2_report.md` + rollback command + `UNVERIFIED` list; explain results in plain beginner-friendly language.
