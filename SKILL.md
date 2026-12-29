---
name: pc-gaming-audit
description: Universal read-only audit and staged optimization of a Windows gaming PC (processes, startup, services, tasks, event logs, SMART/disks, power, GPU/display, Karing/zapret, direct routing for installed game launchers such as Steam and Battle.net). Use when the user asks for a full PC audit, full diagnostics, gaming optimization, stutter/1% low analysis, Windows event log review, Karing/zapret check, "Steam/Battle.net direct without TUN", or "check my PC settings".
---

# Universal PC Audit & Gaming Optimization (Windows)

Respond in the user's language. Keep the chat report compact and factual; keep raw data in files.

## 0. Core rules

1. **Stage 1 is read-only.** By default, change nothing: no registry, services, scheduled tasks, power settings, network adapters, configs, or files outside `_pc_audit/`. Write all raw output to `_pc_audit/` (JSON/TXT/CSV). Do not dump huge logs/dumps into chat.
2. **Stage 2 only with explicit permission.** Start changes only if the user explicitly says "optimize / fix / do stage 2 / you may change things". If the request is only "check / audit / diagnose", stop after the stage 1 report and ask whether to proceed.
3. **Backup before every change.** Export registry keys, service/task lists, Karing/zapret configs, adapter/route/DNS state to `_pc_audit/backup_YYYYMMDD/`. Provide a clear rollback. Test rollback/dry-run before applying.
4. **Do not touch protected or critical things.** Do not close or change apps the user marked protected. Do not modify anti-cheat software, game files (especially while a game is running), personal documents, or messengers. Karing and zapret are critical: never disable/restart them during a game session and do not break working scenarios.
5. **Do not guess.** If data is absent, access is denied, or a value is not readable from Windows (BIOS, FCLK, Resizable BAR, "Startup impact", etc.) — write `UNVERIFIED`, not an invented value.
6. **Verify facts, not expectations.** After every change, verify actual state (config, adapters, routes, ports, API, logs). If a change gives no measurable benefit or breaks something — roll it back.
7. **Universal by design.** Never assume a specific game, GPU vendor, laptop/desktop, drive layout, Karing version, port, or task name. Detect them. Skip modules that do not apply.

### Privileges and confirmations (important)

Check elevation at the start:

```powershell
$elevated = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Write-Output "elevated=$elevated"
```

- **If elevated = True:** after the user approves Stage 2, you may execute the approved actions directly, still making backups and checking results. Destructive/irreversible actions (file deletion, BIOS/firmware, GPU OC/undervolt, monitor settings) still require a separate explicit confirmation for that item.
- **If elevated = False:** never silently elevate and never chain admin actions. The read-only audit can continue, but some data will be `UNVERIFIED` (SMART, Secure Boot, some services/tasks/event logs). For **every** action that needs administrator rights (HKLM registry, services, scheduled tasks, drivers, Program Files, firewall, network adapters, SMART, changing Karing's task/service), **ask the user to confirm that specific action first**, explain exactly what will change, and only then launch it through UAC one action at a time (`Start-Process powershell -Verb RunAs ...`). If the user declines — skip it and mark `NOT APPLIED`.
- If any game, launcher, or anti-cheat is running, do only read-only checks; do not change network or game files.

### PowerShell 5.1 technical rules

- Write `.ps1` files in ASCII only; if Russian/non-ASCII text is needed in code, save as UTF-8 **with BOM** or use Unicode escapes (`\u0418` in regex). Otherwise PowerShell 5.1 reads it as ANSI and corrupts strings.
- Write output files as UTF-8 without BOM (`New-Object System.Text.UTF8Encoding($false)`).
- `$ErrorActionPreference = 'Stop'` turns native stderr into exceptions. Guard `Get-Process` before `taskkill`; run it via `cmd.exe /c 'taskkill /F /IM name.exe /T >nul 2>&1'`.
- Never use `Start-Process -Wait` for Karing/GUI apps: `-Wait` waits for the whole descendant tree and may hang even after the script finished. Start without `-Wait` and poll processes/port/fresh config file.
- For admin: run from an already elevated shell or use `Start-Process powershell -Verb RunAs` from an elevated context without `-Wait`, then monitor the log file. Do not block on a GUI process.
- PowerShell 5.1 `Invoke-RestMethod` may mis-decode Cyrillic in Karing API responses; compare ASCII parts or decode UTF-8 explicitly.

## 1. Start: profile and scope

At the start, establish (from the user's message or one compact question):

- **Games and priorities.** If the user did not list them, run `audit_apps.ps1` first, show detected games/launchers, and ask the user to confirm which are priorities. Do not hardcode any titles.
- **Protected apps.** If the user names them, obey. If not, do not close/disable anything that was not explicitly approved; Stage 2 should list candidates for approval.
- **Is Stage 2 allowed**, and which categories (network/Karing/zapret, startup/services, utilities, hardware).
- **Karing/zapret presence** — detect automatically; do not assume. If absent, skip their steps entirely.

Create the audit folder and save the profile:

```powershell
$audit = Join-Path (Get-Location) '_pc_audit'
New-Item -ItemType Directory -Path $audit -Force | Out-Null
# profile.json: detected_games, user_priorities, protected_apps, stage2_allowed, karing_present, zapret_present
```

## 2. Stage 1 — full audit (read-only)

Run the scripts if present (adjust path if the skill is installed globally):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/collect_audit.ps1 -OutDir .\_pc_audit
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/audit_apps.ps1 -OutDir .\_pc_audit
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/audit_events.ps1 -OutDir .\_pc_audit
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/audit_minidumps.ps1 -OutDir .\_pc_audit
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/audit_whea.ps1 -OutDir .\_pc_audit
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/karing_inspect.ps1 -OutDir .\_pc_audit
powershell -NoProfile -ExecutionPolicy Bypass -File .agents/skills/pc-gaming-audit/scripts/audit_disks.ps1 -OutDir .\_pc_audit
```

If a script is missing, use the equivalent commands from `references/01-audit-commands.md`. Cover all modules:

**M1. System, hardware, power, security.**
OS build, CPU (vendor/model), motherboard, BIOS version/date, GPU(s) and driver, RAM modules/speed, disks/volumes, pagefile, active power scheme and key settings (`powercfg /q`), Game Mode, HAGS, VBS/HVCI, Secure Boot, network adapters/IP/DNS/routes. Distinguish desktop vs laptop (`Win32_Battery`, `Win32_ComputerSystem.PCSystemType`), detect dGPU/iGPU if laptop. BIOS-only settings (XMP/EXPO, FCLK 1:1, Resizable BAR, CPPC/PBO, AGESA) are usually not readable from Windows — `UNVERIFIED` unless confirmed.

**M2. Processes.**
Sample 6–10 seconds using CPU-time delta: CPU %, Working Set/Private, IO read/write, path, company, signature. Separate audit artifacts (the agent, PowerShell, Task Manager) from real background load. Flag games/anti-cheat if running.

**M3. Startup, tasks, services, drivers.**
Run/RunOnce (HKLM, HKCU, WOW6432Node), Startup folders, `StartupApproved` (byte 02/06 = enabled, 03/07 = disabled), non-Microsoft scheduled tasks with triggers/actions/run level, third-party services and kernel drivers. Look for duplicates, promo tasks, heavy addon/build managers, unused VPN/sandboxes, low-level drivers.
About "Startup impact": Task Manager does not store a numeric score in the registry; it computes it from boot telemetry, and `StartupApproved` stores only an on/off flag. Many entries show "Not measured". Report actual state and mark the numeric impact `UNVERIFIED`; never invent numbers.

**M4. Network filters: Karing, zapret, other VPN/TUN.**
If Karing is not installed — record "Karing: not installed" and skip Karing-specific steps. If zapret is not installed — record it and skip zapret steps. If both exist, inspect processes, services, drivers, command lines, ports, TCP/UDP connections, TUN adapters, default route, DNS, system proxy, config folders, and recent log/event errors. For Karing read `karing_setting.json`, `service.json` (secret/control_port), `service_core.json` (inbounds/rules/final), `karing_routing_group.json`, `karing_subscribe_use.json`. For zapret read service `zapret`, `winws2.exe`, WinDivert, `ImagePath` length, `--wf-raw-filter`, exclusion lists. Also check other TUN/VPN products (WARP, WireGuard, OpenVPN, Hyper-V) for routes/DNS. Change nothing.

**M5. Event logs.**
Coverage of System/Application; BugCheck 1001; Kernel-Power 41 / EventLog 6008; minidump/LiveKernel/WER (`audit_minidumps.ps1` parses bugcheck codes); System critical/error/warning grouped by provider+ID with dates; `disk 153`, `storahci 129`, `stornvme`, `WHEA-Logger` (CPER parsed by `audit_whea.ps1`), `nvlddmkm`/Display 4101, DNS-Client 1014, Service Control Manager 7023, Kernel-PnP 219, Firewall 2042, DistributedCOM 10016, Schannel, Application Error/Hang. Separate old noise from fresh events correlated with user symptoms; give times/IDs.

**M6. Disks and SMART.**
`Get-PhysicalDisk`, `Get-StorageReliabilityCounter`, `MSStorageDriver_FailurePredictData` (attributes 5, 197, 198, 199, 194, etc.). For an HDD with growing `disk 153`/`storahci 129` and attribute 199 (UDMA CRC) — check SATA cable/port; after cable replacement compare attr 199 before/after a read-only test (4 GB or 10 minutes) and confirm delta 0 and no new errors. For NVMe/SSD — health/wear/temp. Never write to disks.

**M7. GPU, hardware health, tuning.**
WHEA/TDR/nvlddmkm for 180 days; vendor-appropriate monitoring (NVIDIA `nvidia-smi`; AMD/Intel via driver/CIM/vendor tool — do not assume NVIDIA); Afterburner/RTSS profiles if present (fan curve, OC/undervolt); safety of memory overclock/undervolt. Any change only with consent; after change run a 10–15 minute VRAM stress test and check logs. Never copy values from another PC.

**M8. Displays.**
Models, resolution/refresh rate, HDR/ACM, G-Sync/FreeSync, scaling, connection. Calibration only on request; any settings from an example are examples, not universal values.

**M9. Installed programs and games (auto-detect).**
Run `audit_apps.ps1`. It reports launchers, game libraries (Steam/Epic/GOG/Ubisoft/Xbox), game folders on fixed drives, registry-uninstall programs, and Start Menu shortcuts. Do not rely on a hardcoded game list. Use the output to:
- list detected launchers and game candidates;
- confirm with the user which games are priorities and which apps are protected;
- check where games are installed (NVMe/SSD vs HDD) and flag HDD installs;
- check launcher/shortcut targets exist (fix broken shortcuts only in Stage 2, with backup).
If detection misses a platform, inspect its standard config or ask the user for the path; mark unverified entries `UNVERIFIED`.

**M10. Network path, region, game connectivity.**
For each priority game present: check whether it is affected by a TUN/default route, whether it uses the system proxy, and which route its connections take. In TUN mode even direct rules depend on the TUN adapter; stopping/restarting Karing can drop game sockets. Karing API `/connections` shows `chains`/`rule` for apps using the proxy. WoW/Battle.net specifics (Config.wtf portal, Battle.net LastLoginRegion, buffered logs flushed on exit) apply only if those games are installed; otherwise check the installed game's own config/logs generically. Search launcher logs for `Proxies detected`, `Disconnected`, socket errors.

**M11. Performance baseline.**
LatencyMon presence/reports; if absent — `UNVERIFIED`, recommend a 10–15 minute in-game run (drivers/processes/CPU, highest interrupt latency, DPC/ISR, hard pagefaults). 1% low: PresentMon/CapFrameX or HWiNFO CSV + frame-time math (worst 1% / 0.1%). Do not change power/boost/drivers blindly without a baseline.

**M12. Clutter and cleanup (report only).**
Sizes of old dumps (`LiveKernelReports`, `Minidump`, `MEMORY.DMP`), `SoftwareDistribution\Download`, Temp older than 7 days, Recycle Bin, duplicates/broken shortcuts, free space. Report only; deletion is separate, itemized, to the Recycle Bin (user empties it), irreversible deletion only after separate confirmation.

## 3. Stage 1 report

Save `_pc_audit/report.md`; keep chat compact:

1. **Summary:** 2–4 sentences about the PC state and main risks.
2. **Entity table:**

| Name | Type (proc/svc/task/net) | Purpose | Load/risk | Status (keep/protect/review/disable-candidate) |
|---|---|---|---|---|

3. **"Needs attention"** — up to 10 items, high to low, with facts (event time/ID, numbers).
4. **Plan P0–P3:** what to change, why, how to verify, how to roll back. P0 — baseline and protection of critical items (Karing/zapret/anti-cheat); P1 — startup/background/network/GPU; P2 — DPC/ISR, power, storage; P3 — validation and rollback of anything ineffective.
5. **"What I checked"** — list modules/files/events.
6. **`UNVERIFIED`** — what could not be checked and why.

Never dump raw JSON/CSV/logs into chat. Show a short excerpt only if requested.

## 4. Stage 2 — fixes (only after explicit permission)

Back up first:

- `reg export` of Run/RunOnce/StartupApproved, service keys (zapret, IObit, WARP, MapsBroker, etc.), `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`;
- CSV of all services/drivers, XML of relevant tasks, full copies of Karing and zapret configs, adapters/routes/DNS, `state_before.txt`;
- rollback script + dry-run verification. For Karing use the bundled scripts or the pattern from the reference project.

Order:

1. **Network:** Karing TUN → system proxy + DIRECT rules (section 5), then zapret exclusions. This is the main step for "Steam/Battle.net direct without TUN" when those apps exist.
2. **Startup/services:** disable only confirmed `disable-candidate` items (heavy addon managers, promo tasks, stale duplicates, unused VPN/sandboxes/low-level drivers). Never uninstall; never touch anti-cheat, Karing, zapret, GPU/audio/network, or protected apps. Export keys/tasks first. See `references/03-stage2-fixes.md` for criteria and examples.
3. **Shortcuts/icons/MapsBroker/clutter:** fix broken shortcuts (replacement with backup); disable MapsBroker only if it causes SCM 7023 (with backup); cleanup only to Recycle Bin and itemized.
4. **Hardware:** HDD cable when attr199/disk153 grows with a read test; GPU fans/OC/undervolt only on request, with profile backup and stress test; verify memory OC safety; monitor only on request.
5. **Validation:** repeat the same measurement/check. Roll back any change without benefit. Write `_pc_audit/stage2_report.md` with the rollback command.

## 5. Karing + zapret (conditional; skip if not installed)

**Gate:** run `karing_inspect.ps1` first. If Karing config/processes are not found, record "Karing: not installed" and skip 5.1–5.3. Run 5.4 only if zapret is detected (service `zapret`, process `winws2.exe`, or zapret folder). If neither is present, skip the whole section. Never install these products.

### 5.1. Find config and mode

Search `karing_setting.json` in `%APPDATA%\karing\karing`, `%APPDATA%\Karing\karing`, `%LOCALAPPDATA%\karing\karing`, `%ProgramData%\karing\karing`. Record:

- process `karing.exe`/`karingService.exe`, scheduled task `Karing Autorun` (or similar), `C:\Program Files\Karing\karing.exe --launch_startup`;
- `karing_setting.json`: `tun.enable`, `tun.ipv4_address` (e.g. 10.20.0.1), `tun.hijack_dns`, `proxy.host` 127.0.0.1, `proxy.mixed_port` (e.g. 3067), `proxy.control_port` (e.g. 3057), `proxy.auto_set_system_proxy`;
- `service.json`: `control_port`, `secret`, `core_path`, `log_path`;
- `service_core.json` (generated): inbounds (`mixed:*` vs `tun:tun_in`), `route.rules`, `route.final`;
- `karing_routing_group.json`: `items[groupid=custom].groups`;
- `karing_subscribe_use.json`: `diversion_group` mapping to `direct/direct_out` or `currentSelected`;
- API: `http://127.0.0.1:<control_port>/connections` with `Authorization: Bearer <secret>`.

**Why TUN is a problem for games.** In TUN mode Karing routes all IPv4 through `tun_in` (DNS e.g. 10.20.0.2), so even `direct_out` depends on TUN. Stopping/restarting Karing breaks game sockets (`error 10054`, `Realm connection disconnected`), and VPN endpoint failures cause DNS storms. In system-proxy mode, games that ignore the system proxy go direct; apps that use it (e.g. Steam, possibly Battle.net) need DIRECT rules.

### 5.2. Switch TUN → system proxy

Script: `scripts/karing_switch_proxy.ps1` (requires elevated PowerShell; makes a backup, patches `karing_setting.json`, restarts Karing, verifies, rolls back on failure). If it reports the system already in proxy mode, only verify.

Manual order:

1. Close games/launchers. Do not switch network while a game is running.
2. Stop Karing: `Get-Process karing,karingService` → `cmd.exe /c 'taskkill /F /IM karing.exe /T >nul 2>&1'` and same for `karingService.exe`; wait for processes and TUN adapter to disappear.
3. Set `tun.enable=false` in `karing_setting.json` (preserve other keys; ensure `proxy.auto_set_system_proxy=true`). Prefer a textual replace inside the `"tun"` block to avoid reformatting; write UTF-8 no BOM; validate with `ConvertFrom-Json`.
4. Start Karing: `Start-ScheduledTask` for the detected Karing task, or `Start-Process 'C:\Program Files\Karing\karing.exe' -ArgumentList '--launch_startup'` **without `-Wait`**.
5. Wait up to 60 s: processes exist, mixed port listens, `service_core.json` is fresh (mtime after start).
6. Verify: no `"type":"tun"`/`tun_in` in `service_core.json`; no TUN adapter; default route via a physical NIC; DNS via router/DHCP; `ProxyEnable=1`, `ProxyServer=127.0.0.1:<mixed_port>`; ports listening; `curl` through proxy and direct returns HTTP 204; API responds.
7. On failure: stop Karing, restore `karing_setting.json` from backup, delete `service_core.json`, start Karing, verify.

### 5.3. DIRECT rules (for installed/requested apps)

Script: `scripts/karing_add_direct.ps1`. Default is dry-run. `-Apply` writes (Karing must be stopped); `-Apply -Restart` stops Karing, writes, starts and verifies; backup is automatic. By default `-Apps Auto` detects installed Steam, Battle.net, HoYoverse and zapret (for YouTube) and adds only those groups (plus loopback). Override with `-Apps Steam,BattleNet,HoYo,YouTube,Loopback` or `-Apps All`.

Edit only while Karing is stopped. Structure: in `karing_routing_group.json` add/replace groups in `items[groupid=custom].groups` **before** proxy rules (after Discord if present); in `karing_subscribe_use.json` add each group to `diversion_group` with `diversion_groupid:"custom"`, `diversion_name:"<name>"`, `server_groupid:"direct"`, `server_name:"direct_out"`, `dns_servers:[]`. Generated rules appear as `<name>[Свой вариант]` with `outbound=direct_out`.

Group contents used by the script (only added when the app is detected or requested):

- **Local loopback (TgWsProxy)** — `localhost`, `127.0.0.0/8` (keeps local proxies off the tunnel).
- **WoW / Battle.net DIRECT** — domains `battle.net, battlenet.com.cn, blizzard.com, blizzardgames.cn, blizzard.net, blzstatic.net, hstatic.net, bnetcdn.com`; processes `Wow.exe, WowClassic.exe, WowVoiceProxy.exe, Battle.net.exe, Battle.net Launcher.exe, BlizzardBrowser.exe, BlizzardError.exe, Agent.exe`.
- **HoYoverse DIRECT** — domains `hoyoverse.com, hoyolab.com, mihoyo.com, miyoushe.com, yuanshen.com, genshin.com, hk4e.com, hkrpg.com, nap.com`; processes `GenshinImpact.exe, YuanShen.exe, StarRail.exe, ZenlessZoneZero.exe, useless_sys_global.exe, HoYoPlay.exe, HYP.exe, HYPHelper.exe, HYUpdater.exe`.
- **YouTube via zapret DIRECT** — YouTube/Google-video domains (`youtube.com, youtu.be, youtube-nocookie.com, youtubekids.com, youtube.googleapis.com, youtubei.googleapis.com, youtubeembeddedplayer.googleapis.com, youtube-ui.l.google.com, wide-youtube.l.google.com, yt-video-upload.l.google.com, ytimg.com, ytimg.l.google.com, yt3.ggpht.com, yt4.ggpht.com, yt3.googleusercontent.com, googlevideo.com, jnn-pa.googleapis.com, play.google.com, fonts.googleapis.com, www.gstatic.com, google.ru`), placed before the Google rule.
- **Steam DIRECT** — domains `steampowered.com, steamcommunity.com, steamstatic.com, steamcontent.com, steamusercontent.com, steamgames.com, steam-chat.com, steamserver.net, steamcdn-a.akamaihd.net, steamstore-a.akamaihd.net, steamvideo-a.akamaihd.net, steamuserimages-a.akamaihd.net, steamcommunity-a.akamaihd.net, valvesoftware.com, valve.net, s.team`; processes `steam.exe, steamwebhelper.exe, steamservice.exe, steamerrorreporter.exe, steamerrorreporter64.exe, gameoverlayui.exe, streaming_client.exe`.

Verify after start: rules `*DIRECT[...]` have `outbound=direct_out`; `tun_in` absent; API `/connections` shows installed target apps (Steam/Battle.net) with `chains=direct_out`; games that ignore the system proxy (e.g. Wow.exe) simply do not appear in `/connections`; `curl` through the proxy to `https://api.steampowered.com/ISteamWebAPIUtil/GetServerInfo/v1/` returns 200 if Steam is present.

### 5.4. zapret (only if installed)

Find service `zapret`, process `winws2.exe`, WinDivert driver, config folder. Back up configs/lists. Check:

- service `ImagePath` is not hitting the Windows command-line length limit (a project example: shortened 4044 → 3213 chars);
- `--wf-raw-filter="(ifIdx == <Ethernet> or ifIdx == <Wi-Fi>)"` so WinDivert handles only physical adapters, not TUN/loopback (take ifIndex from `Get-NetAdapter`);
- `lists\ipset-exclude-user.txt`: add `127.0.0.0/8`, `127.0.0.1/32`, Karing TUN subnet (e.g. `10.20.0.0/30`), and the Karing VPN endpoint IP;
- `lists\list-exclude-user.txt`: add Battle.net/Blizzard/HoYoverse domains if those games are installed, so direct game traffic bypasses DPI evasion;
- remove suspicious placeholder `GameFilter TCP/UDP` port 12 rules if present; keep Discord/YouTube rules;
- restart the service, verify Running + WinDivert; never disable during a game; test one variable at a time.

In system-proxy mode Karing serves proxied apps and zapret handles direct traffic. Ensure the Karing VPN endpoint IP is excluded from zapret to avoid loops; check Karing logs for DNS/VPN endpoint errors.

### 5.5. Common pitfalls

- Editing Karing configs while it runs gets overwritten — stop → edit → start → check `service_core.json`.
- `service_core.json` must be fresh (mtime after start), otherwise verification lies.
- With `$ErrorActionPreference='Stop'`, `taskkill` fails on "process not found" — guard with `Get-Process`, redirect stderr via `cmd /c ... >nul 2>&1`.
- `Start-Process -Verb RunAs -Wait` can hang on the Karing process tree — do not use `-Wait`; monitor the log/port.
- Task names may be localized or different — find tasks by `TaskName/TaskPath -match 'karing'`.
- Karing `/connections` Cyrillic may be mojibake in PowerShell 5.1 — rely on `chains=direct_out` and ASCII rule prefix.
- `lookup failed for test.strelkavpn.com: NXDOMAIN` in Karing log is a normal subscription check; `operation was canceled`/`connectex ... refused` to the VPN endpoint is a real node problem.
- Battle.net Launcher may use the system proxy (log: `Proxies detected ... 127.0.0.1:3067`), so it needs the DIRECT rule; Wow.exe does not use the system proxy. If Battle.net must work with Karing fully closed, add its domains to system-proxy bypass — not verified in the reference project; mark `UNVERIFIED` until tested.

## 6. Finish

Before the final answer, check:

- all raw files are in `_pc_audit/`; JSON/CSV parse and are non-empty;
- Stage 1 changed nothing; Stage 2 has backups and rollback;
- the report has "What I checked" and `UNVERIFIED` items;
- no huge logs/dumps in chat;
- for Karing/zapret (if present): TUN adapter, routes, DNS, system proxy, ports, `service_core.json`, `/connections`, curl; for disks: attr199/disk153; for events: time correlation;
- if Stage 2 ran without admin, every elevated action was individually confirmed (or marked `NOT APPLIED`).

Final message format: **Summary → Findings → What I changed (if Stage 2) → What I checked → Risks/rollback**. Short, factual, with links to files.

## 7. Skill files

- `references/01-audit-commands.md` — commands and interpretation for modules M1–M12: events, SMART, GPU, displays, games, baseline.
- `references/02-karing-zapret.md` — detailed Karing/zapret: config structure, switching, rules, verification, rollback, pitfalls.
- `references/03-stage2-fixes.md` — fix patterns and safety rules (startup, services, shortcuts, cleanup, HDD, Afterburner/OC, power, monitor).
- `references/04-report-template.md` — stage 1/2 report templates and wording.
- `scripts/collect_audit.ps1` — system/processes/startup/tasks/services/Karing/zapret/events collector.
- `scripts/audit_apps.ps1` — installed launchers, games (Steam/Epic/GOG/Ubisoft/Xbox/game folders), programs, shortcuts.
- `scripts/audit_events.ps1` — deep event log analysis (BSOD, WHEA, disk153, DCOM, Application).
- `scripts/audit_minidumps.ps1` — dump/WER listing and minidump bugcheck parsing.
- `scripts/audit_whea.ps1` — WHEA-Logger CPER parser and nvlddmkm events.
- `scripts/audit_disks.ps1` — SMART/disks/events; `-ReadTestDrive E:` for read-only test with attr199.
- `scripts/karing_inspect.ps1` — read-only Karing inspection and live connections.
- `scripts/karing_common.ps1`, `karing_backup.ps1`, `karing_switch_proxy.ps1`, `karing_add_direct.ps1` — backup / TUN→proxy / conditional DIRECT rules with verification and rollback.
