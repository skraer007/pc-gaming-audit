---
name: pc-gaming-audit
description: Universal read-only audit and staged optimization of a Windows gaming PC (hardware analysis, processes, startup, services, tasks, event logs, crash dumps/WER, SMART/disks, driver inventory and safe driver updates, power, GPU/display, optional Karing/zapret, direct routing for user-selected apps/games, final HWiNFO/PresentMon/LatencyMon tests with log analysis). Answers in plain beginner-friendly language. Use when the user asks for a full PC audit, full diagnostics, gaming optimization, stutter/1% low analysis, Windows event log review, crash/BSOD/WER analysis, driver update help, Karing/zapret check, routing a specific game or app direct without TUN, or "check my PC settings".
---

# Universal PC Audit & Gaming Optimization (Windows)

Respond in the user's language. Keep the chat report compact and factual; keep raw data in files.

## 0. Core rules

1. **Evidence before action.** Always collect read-only health evidence first (event logs, crashes/WER/dumps, SMART/disk, drivers, current network state) and report it before changing, cleaning, or "optimizing" anything. Never clean files, the Recycle Bin, WER/ReportQueue, dumps, or temp folders before the evidence is parsed and archived into `_pc_audit/`.
2. **Stage 1 is read-only.** By default, change nothing: no registry, services, scheduled tasks, power settings, network adapters, configs, or files outside `_pc_audit/`. Write all raw output to `_pc_audit/` (JSON/TXT/CSV). Do not dump huge logs/dumps into chat.
3. **Stage 2 only with explicit permission.** Start changes only if the user explicitly says "optimize / fix / do stage 2 / you may change things". If the request is only "check / audit / diagnose", stop after the read-only report and ask whether to proceed.
4. **Order fixes by evidence, not by a fixed theme.** Fresh kernel/live-dump/crash/SMART/driver problems come before network tweaks; network before startup/services tuning; cosmetic changes and cleanup are always last. Never let cleanup or a convenient network toggle jump ahead of a fresh crash/event investigation. Heavy measurements (HWiNFO, PresentMon, LatencyMon) are the final stage, after the base is prepared.
5. **Backup before every change.** Export registry keys, service/task lists, Karing/zapret configs, adapter/route/DNS state to `_pc_audit/backup_YYYYMMDD/`. Provide a clear rollback. Test rollback/dry-run before applying.
6. **Do not touch protected or critical things.** Do not close or change apps the user marked protected. Do not modify anti-cheat software, game files (especially while a game is running), personal documents, or messengers. Karing and zapret are critical: never disable/restart them during a game session and do not break working scenarios.
7. **Do not guess.** If data is absent, access is denied, or a value is not readable from Windows (BIOS, FCLK, Resizable BAR, "Startup impact", etc.) — write `UNVERIFIED`, not an invented value.
8. **Verify facts, not expectations.** After every change, verify actual state (config, adapters, routes, ports, API, logs). If a change gives no measurable benefit or breaks something — roll it back.
9. **Universal by design.** Never assume specific games, launchers, install paths, GPU vendor, laptop/desktop, drive layout, VPN/proxy tool or its version, port, or task name. Detect them. Skip modules that do not apply.
10. **Context hygiene.** After every large stage (audit report, plan approval, each big fix group) save the current state to `_pc_audit/progress.md` and ask the user to run `/compact`. After compaction (or in a new chat), read `_pc_audit/progress.md` and the reports first, then continue. Never paste raw logs/dumps into chat; they only live in files.
11. **Plain language for absolute beginners.** Many users do not know what PowerShell, a driver, BIOS, or a registry is. Answer so a complete beginner can follow: short sentences, numbered steps, exact buttons/menus. Explain every unavoidable technical word in everyday words the first time (for example: "драйвер — это программа, которая объясняет Windows, как работать с видеокартой"). Do not dump command output or English jargon; if the user must do something, say exactly where to click ("нажмите кнопку Пуск, введите «Диспетчер устройств», нажмите Enter"). If you can run a command yourself, do it instead of asking the user. Always say what will happen, whether the PC will restart, and whether the screen may blink. Put the simple explanation first; technical details can go in a short "if you want details" note. See "Plain-language communication" below.
12. **Copy facts verbatim; never retype from memory.** IP addresses, driver/BIOS versions, dates, event counts, IDs, and filenames must be copied exactly from the raw audit files (`_pc_audit/*.txt|json|csv`), not retyped from a summary or remembered context. Before delivering any report (`report.md`, `stage2_report.md`, `progress.md`, `final_tests.md`), run:
    ```powershell
    & "$S\scripts\verify_report.ps1" -OutDir $audit
    ```
    Fix every `MISMATCH`; explain/mark every `CHECK` (derived or `UNVERIFIED`). Do not call a tool "installed" if it was only downloaded; say "downloaded / ready to install".

### Plain-language communication (beginner mode)

- Assume the user has never opened PowerShell, Device Manager, or BIOS.
- Use everyday words: "журнал ошибок Windows" instead of "Event Viewer", "видеокарта" instead of "GPU", "перезагрузка" instead of "reboot" (unless the user uses those terms).
- First sentence = what it means for the user. Example: "Видеокарта работает нормально, но её драйвер (программа, которая помогает Windows управлять видеокартой) довольно старый."
- When the user has to do something, give click-by-click steps:
  - "Нажмите кнопку Пуск (нижний левый угол), напишите «Диспетчер устройств» и нажмите Enter."
  - "Найдите устройство, нажмите на него правой кнопкой мыши → Свойства → вкладка «Драйвер»."
- If a command must be run by the user, explain how to open PowerShell in plain words ("нажмите Пуск, напишите PowerShell, нажмите Enter, вставьте строку и нажмите Enter"). Prefer running commands yourself.
- Never ask the user to choose between technical options without explaining both in one simple sentence and giving a recommendation.
- Warn before anything that restarts the PC, closes an app, installs a driver, or may make the screen blink.
- In reports, use short sections and simple table headers; put technical IDs/dates in parentheses after the plain explanation.

### Safety of cleanup and the Recycle Bin

- The Recycle Bin may already contain the user's own files from other days. Before any cleanup, enumerate what is already there and report it; never tell the user to "just empty the Recycle Bin".
- Delete only itemized, named items. Prefer the Recycle Bin or a quarantine folder `_pc_audit/quarantine/` (copy first, then delete) so WER/dump evidence stays available.
- Irreversible deletion requires a separate explicit confirmation after showing the exact list. Never delete WER `ReportQueue`/`ReportArchive`, `LiveKernelReports`, `Minidump`, or `CrashDumps` before `audit_minidumps.ps1`/`audit_crashes.ps1` have parsed and archived them (`audit_minidumps.ps1` copies `Report.wer` files to `_pc_audit/wer_evidence/`).
- Cleanup is the last stage (P3), never a first step.

### Privileges and confirmations (important)

Check elevation at the start:

```powershell
$elevated = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Write-Output "elevated=$elevated"
```

- **If elevated = True:** after the user approves Stage 2, you may execute the approved actions directly, still making backups and checking results. Destructive/irreversible actions (file deletion, BIOS/firmware, GPU OC/undervolt, monitor settings) still require a separate explicit confirmation for that item.
- **If elevated = False:** never silently elevate and never chain admin actions. The read-only audit can continue, but some data will be `UNVERIFIED` (SMART, Secure Boot, some services/tasks/event logs). For **every** action that needs administrator rights (HKLM registry, services, scheduled tasks, drivers, Program Files, firewall, network adapters, SMART, changing Karing's task/service), **ask the user to confirm that specific action first**, explain exactly what will change, and only then launch it through UAC one action at a time (`Start-Process powershell -Verb RunAs ...`). If the user declines — skip it and mark `NOT APPLIED`.
- If any game, launcher, or anti-cheat is running, do only read-only checks; do not change network or game files. Karing/zapret scripts now detect running launchers/games/anti-cheats and refuse to restart Karing/zapret unless the user explicitly accepts the disconnect risk (`-AllowRunningApps`).

### PowerShell 5.1 technical rules

- Write `.ps1` files in ASCII only; if Russian/non-ASCII text is needed in code, save as UTF-8 **with BOM** or use Unicode escapes (`\u0418` in regex). Otherwise PowerShell 5.1 reads it as ANSI and corrupts strings.
- Write output files as UTF-8 without BOM (`New-Object System.Text.UTF8Encoding($false)`). Use invariant culture for CSV numbers (the bundled scripts do this) so decimals are dots regardless of the Windows locale.
- `$ErrorActionPreference = 'Stop'` turns native stderr into exceptions. Guard `Get-Process` before `taskkill`; run it via `cmd.exe /c 'taskkill /F /IM name.exe /T >nul 2>&1'`.
- Never use `Start-Process -Wait` for Karing/GUI apps: `-Wait` waits for the whole descendant tree and may hang even after the script finished. Start without `-Wait` and poll processes/port/fresh config file.
- For admin: run from an already elevated shell or use `Start-Process powershell -Verb RunAs` from an elevated context without `-Wait`, then monitor the log file. Do not block on a GUI process.
- PowerShell 5.1 `Invoke-RestMethod` may mis-decode Cyrillic in Karing API responses; compare ASCII parts or decode UTF-8 explicitly.
- When calling scripts with `powershell -File`, array parameters arrive as one comma-separated string; the bundled scripts split `,`/`;` themselves, but prefer `& "$S\scripts\..."` inside PowerShell.

### Locating the skill directory

Do not hardcode `.agents/skills/pc-gaming-audit/...` blindly: the skill may be project-local, global, or extracted from a ZIP as `pc-gaming-audit-main`. Resolve it once:

```powershell
$S = @(
  '.agents\skills\pc-gaming-audit',
  '.agents\skills\pc-gaming-audit-main',
  (Join-Path $env:USERPROFILE '.agents\skills\pc-gaming-audit'),
  (Join-Path $env:USERPROFILE '.agents\skills\pc-gaming-audit-main')
) | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'SKILL.md') } | Select-Object -First 1
if (-not $S) { throw 'pc-gaming-audit skill directory not found; point $S to the folder containing SKILL.md' }
$audit = Join-Path (Get-Location) '_pc_audit'
New-Item -ItemType Directory -Path $audit -Force | Out-Null
```

Run all scripts from the project root (the parent of `_pc_audit/`).

## 1. Stage 0 — profile, entry choice, and order of work

At the start, collect a quick read-only profile, then ask the user one compact question.

**Step 0.1 — inventory (read-only):**

```powershell
& "$S\scripts\audit_hardware.ps1" -OutDir $audit
& "$S\scripts\audit_apps.ps1" -OutDir $audit
```

Show a short list of detected launchers/games (with detection source) and hardware. Do not assume any titles or launchers; the user may play only one game.

**Step 0.2 — establish (from the user's message or one compact question):**

- **Route choice (ask explicitly, in simple words — explain each option in one sentence):**
  1. **Health & errors first (recommended):** look at Windows error logs, crashes/BSOD, disks and drivers first; show what is wrong and a plan. Nothing is changed yet.
  2. **Optimization / performance first:** still run the mandatory read-only health gate first (events/WER/dumps/SMART/drivers), then check background programs, startup, services and network. No changes before the health evidence is reviewed.
  3. **Full read-only audit** (both tracks) if the user has no preference.
  If the user already said "audit/fix everything", treat it as full audit and still follow the stage order below.
- **Games and priorities.** Confirm which detected games/launchers matter; do not hardcode titles.
- **Protected apps.** If the user names them, obey. If not, do not close/disable anything that was not explicitly approved.
- **Is Stage 2 allowed**, and which categories (drivers, network/Karing/zapret, startup/services, utilities, hardware).
- **Karing/zapret presence** — detected automatically; do not assume. If absent, skip their steps entirely.

Save the profile to `_pc_audit/profile.json` and create `_pc_audit/progress.md` with: current stage, route, priorities, protected apps, Stage 2 permission, and next step.

### Stage order (strict; never reorder to "quick wins")

| Stage | What | Changes? |
|---|---|---|
| 0 | Inventory, profile, route choice | Read-only |
| 1A | **Mandatory health gate:** events/WER/dumps/crashes/SMART/WHEA/driver state | Read-only |
| 1B | Full audit (processes/startup/services/network/GPU) if optimization/full route | Read-only |
| 2 | Health report + risk-ranked plan + approval | None |
| 3 | Fixes in risk order: critical health & drivers → network → performance → cosmetics → cleanup | Only approved items, with backup |
| 4 | Basic verification, rollback ineffective changes, final report | — |
| 5 | **Final tests & tools (at the end):** download HWiNFO/PresentMon/LatencyMon, user runs a 10–15 min game test, AI analyzes the logs | Tools downloaded; test run by the user |

Baseline is not a mandatory separate stage at the start: the heavy tests are done at the end (Stage 5). If the user wants proof that a performance change helped, run the exact same test before those changes too (save to `_pc_audit/logs/before/`), otherwise state the effect as `UNVERIFIED`. Driver updates belong to Stage 3 (critical health/drivers) and are staged safely: download to `_pc_audit/drivers/`, manual install by default, optional silent install only with explicit approval.

After each large stage: update `_pc_audit/progress.md`, then tell the user to run `/compact` before the next big step.

## 2. Stage 1 — read-only evidence and audit

### 2.1 Mandatory health gate (always first; read-only)

Run this before any plan or fix, including when the user chose "optimization first":

```powershell
& "$S\scripts\audit_events.ps1"   -OutDir $audit -SinceDays 30
& "$S\scripts\audit_minidumps.ps1" -OutDir $audit -SinceDays 30
& "$S\scripts\audit_crashes.ps1"   -OutDir $audit -SinceDays 30
& "$S\scripts\audit_whea.ps1"      -OutDir $audit
& "$S\scripts\audit_disks.ps1"     -OutDir $audit
& "$S\scripts\audit_drivers.ps1"   -OutDir $audit
```

What it covers:
- `audit_events.ps1`: 24h/7d/30d windows, `FRESH`/`RECENT`/`STALE` tags, `NOISE` classification (DCOM 10016, Firewall 2042, .NET 1022), top fresh & recurring, disk/storage/WHEA with dates, USBXHCI-Operational ID 50, Application Error/Hang by exe.
- `audit_minidumps.ps1`: BugCheck/Kernel-Power, minidump header parsing (normalizes 0x1000007E to 0x7E class), WER ReportQueue + ReportArchive parsing (UTF-16LE `Report.wer`), LiveKernelEvent codes (0x144 USBXHCI, 0x15e NDIS, etc.), periodic intervals, USBXHCI ID 50 correlation, ±N-minute crash timeline; archives `Report.wer` copies to `_pc_audit/wer_evidence/`.
- `audit_crashes.ps1`: Application Error 1000 / Hang 1002 parsing (faulting exe/module/exception code, localized RU/EN), WER AppCrash/BEX64 aggregation, CrashDumps listing.
- `audit_whea.ps1`: WHEA-Logger CPER parser + `nvlddmkm`/TDR events.
- `audit_disks.ps1`: disks/reliability counters/SMART (distinguishes `not_supported` on NVMe from `access_denied`), storage events in a bounded window; optional `-ReadTestDrive E:` read-only attr199 test.
- `audit_drivers.ps1`: problem devices (`Status != OK`, driver not installed, device errors; disabled devices are review-only), GPU/display driver version/date/age, non-Microsoft key drivers (display/network/audio/chipset/storage/USB/Bluetooth/system), old drivers (>3 years, review only), generic GPU driver, and official vendor support pages. Read-only; writes `drivers_audit.txt` + `drivers.csv`.

If the user chose **health-first**, produce the health report now and plan; do not run the heavy optimization audit unless asked.
If the user chose **optimization-first/full**, continue with 2.2. The health gate results must be read and included in the plan even if no critical issues were found.

### 2.2 Full audit (read-only; optimization/full route or user request)

```powershell
& "$S\scripts\collect_audit.ps1"  -OutDir $audit
& "$S\scripts\karing_inspect.ps1" -OutDir $audit   # only if Karing is present
& "$S\scripts\audit_zapret.ps1"  -OutDir $audit   # only if zapret is present
```

If a script is missing, use the equivalent commands from `references/01-audit-commands.md`. Cover all modules:

**M1. System, hardware, power, security.**
`audit_hardware.ps1` gives a compact vendor-neutral summary (OS, desktop/laptop, CPU vendor/model/cores, board/BIOS, RAM modules/speed, GPU(s) + drivers + modes, physical disks/media types and drive letters, displays, network adapters, power scheme, battery). Check pagefile, active power scheme (`powercfg /q`), Game Mode, HAGS, VBS/HVCI, Secure Boot, IP/DNS/routes. Distinguish desktop vs laptop; detect dGPU/iGPU on laptops. BIOS-only settings (XMP/EXPO, FCLK 1:1, Resizable BAR, CPPC/PBO, AGESA) are usually not readable from Windows — `UNVERIFIED` unless confirmed. Never assume a vendor or hardware tier.

**M2. Processes.**
`collect_audit.ps1` samples CPU-time deltas as scalars (not live Process objects), so `CPUPercent` is real. Rows with `IsAuditProcess=true` are the audit/PowerShell process chain — exclude them when ranking real background load (see `processes_meta.json` `SelfProcessIds`). Sample 6–10 seconds; report CPU %, Working Set/Private, IO read/write, path, company, signature. Separate audit artifacts from real background load. Flag games/anti-cheat if running.

**M3. Startup, tasks, services, drivers.**
Run/RunOnce (HKLM, HKCU, WOW6432Node), Startup folders, `StartupApproved` (byte 02/06 = enabled, 03/07 = disabled), non-Microsoft scheduled tasks with triggers/actions/run level, third-party services and kernel drivers. `collect_audit.ps1` falls back to the service registry (`HKLM\SYSTEM\CurrentControlSet\Services\<Name>`) when `Win32_Service` returns an empty `PathName`/`StartMode=Unknown` (e.g. very long ImagePath); `ImagePathLength`/`ImagePathWarning` flag lengths >3000. Look for duplicates, promo tasks, heavy addon/build managers, unused VPN/sandboxes, low-level drivers.
About "Startup impact": Task Manager does not store a numeric score in the registry; it computes it from boot telemetry, and `StartupApproved` stores only an on/off flag. Many entries show "Not measured". Report actual state and mark the numeric impact `UNVERIFIED`; never invent numbers.

**M4. Network filters: Karing, zapret, other VPN/TUN.**
If Karing is not installed — record "Karing: not installed" and skip Karing-specific steps. If zapret is not installed — record it and skip zapret steps (`audit_zapret.ps1` prints `zapret: not found` and exits). If both exist, inspect processes, services, drivers, command lines, ports, TCP/UDP connections, TUN adapters, default route, DNS, system proxy, config folders, and recent log/event errors. For Karing read `karing_setting.json`, `service.json` (secret/control_port), `service_core.json` (inbounds/rules/final/outbound servers), `karing_routing_group.json`, `karing_subscribe_use.json`. For zapret read service `zapret` (registry ImagePath — Win32_Service can fail on long paths), `winws2.exe`, WinDivert, `ImagePath` length, `--wf-raw-filter`, `GameFilter`/port 12 placeholders, exclusion lists, Karing TUN subnet/endpoint conflicts. Also check other TUN/VPN products (WARP, WireGuard, OpenVPN, Hyper-V) for routes/DNS. Change nothing.

**M5. Event logs, crashes, WER, dumps.**
Use `audit_events.ps1`, `audit_minidumps.ps1`, `audit_crashes.ps1`, `audit_whea.ps1` results. Report:
- 24h/7d/30d counts and Top fresh & recurring (noise excluded);
- old vs fresh: `STALE` groups (no events ≥14 days) must not dominate the report;
- BugCheck 1001, Kernel-Power 41/6008, minidumps, WER `ReportQueue`/`ReportArchive`, LiveKernelEvent codes (0x144=USBXHCI, 0x15e=NDIS, etc.), AppCrash/BEX64 by exe/module/exception code;
- USBXHCI-Operational Event ID 50 and ±2 min timeline/correlation around dump anchors;
- disk 153 / storahci 129 / stornvme / WHEA / `nvlddmkm`/Display 4101 / DNS-Client 1014 / SCM 7023 / Kernel-PnP 219 / Firewall 2042 / DCOM 10016 / Application Error-Hang.
Separate old noise from fresh events correlated with user symptoms; give times/IDs. Report WER queue findings before any cleanup and state that `wer_evidence/` copies were archived.

**M6. Disks and SMART.**
`Get-PhysicalDisk`, `Get-StorageReliabilityCounter`, `MSStorageDriver_FailurePredictData` (attributes 5, 197, 198, 199, 194, etc.). For NVMe, WMI SMART is often `not_supported`; rely on `Get-StorageReliabilityCounter` (health/wear/temp) and state clearly what is `UNVERIFIED` instead of blaming "access denied". For an HDD with growing `disk 153`/`storahci 129` and attribute 199 (UDMA CRC) — check SATA cable/port; after cable replacement compare attr 199 before/after a read-only test (4 GB or 10 minutes) and confirm delta 0 and no new errors. Never write to disks.

**M7. GPU, hardware health, tuning.**
WHEA/TDR/nvlddmkm for 180 days; vendor-appropriate monitoring (NVIDIA `nvidia-smi`; AMD/Intel via driver/CIM/vendor tool — do not assume NVIDIA); Afterburner/RTSS profiles if present (fan curve, OC/undervolt); safety of memory overclock/undervolt. Any change only with consent; after change run a 10–15 minute VRAM stress test and check logs. Never copy values from another PC.

**M8. Displays.**
Models, resolution/refresh rate, HDR/ACM, G-Sync/FreeSync, scaling, connection. Calibration only on request; any settings from an example are examples, not universal values.

**M9. Installed programs and games (auto-detect).**
Run `audit_apps.ps1`. It reports launchers (Steam, Epic — including `Program Files`/`Program Files (x86)` and Win64/Win32 paths, Battle.net, EA, Ubisoft, GOG, HoYoPlay, Riot), game libraries (Steam/Epic/GOG/Ubisoft/Xbox), game folders on fixed drives, games from publisher uninstall entries (Blizzard/EA/Rockstar/etc. — e.g. titles outside launcher manifests), registry-uninstall programs, and Start Menu shortcuts. Each game has a `Source` (detection source). Do not rely on a hardcoded game list. Use the output to:
- list detected launchers and game candidates;
- confirm with the user which games are priorities and which apps are protected;
- check where games are installed (NVMe/SSD vs HDD) and flag HDD installs;
- check launcher/shortcut targets exist (fix broken shortcuts only in Stage 2, with backup).
If detection misses a platform, inspect its standard config or ask the user for the path; mark unverified entries `UNVERIFIED`.

**M10. Network path, region, game connectivity.**
For each priority game present: check whether it is affected by a TUN/default route, whether it uses the system proxy, and which route its connections take. In TUN mode even direct rules depend on the TUN adapter; stopping/restarting Karing can drop game sockets. Karing API `/connections` shows `chains`/`rule` for apps using the proxy. Launcher/game specifics (e.g. WoW/Battle.net Config.wtf/LastLoginRegion; logs flushed on exit) apply only if those games are installed; otherwise check the installed game's own config/logs generically. Search launcher logs for `Proxies detected`, `Disconnected`, socket errors.

**M11. Performance tests (final stage, not at the start).**
Heavy measurements (HWiNFO sensors, PresentMon frame times, LatencyMon driver delays) are done in the final stage 5, after the base is prepared — do not make a beginner install three tools before any result. In Stage 1, only check whether existing LatencyMon reports exist; if absent, mark `UNVERIFIED` and plan the final test. If the user wants proof that a performance change helped, run the same test before those changes as an optional baseline and save it in `_pc_audit/logs/before/`; otherwise mark the effect `UNVERIFIED`. True click-to-screen input lag cannot be measured by these programs: LatencyMon is a driver/system-delay proxy and PresentMon measures frame pacing/smoothness.

**M12. Clutter and cleanup (report only).**
Sizes of old dumps (`LiveKernelReports`, `Minidump`, `MEMORY.DMP`), `SoftwareDistribution\Download`, Temp older than 7 days, Recycle Bin, duplicates/broken shortcuts, free space. Report only. Before any cleanup, list the pre-existing contents of the Recycle Bin; deletion is separate, itemized, named, to the Recycle Bin or `_pc_audit/quarantine/` (never "empty the bin"), irreversible deletion only after separate confirmation. WER queue/dumps are evidence: archive before any cleanup.

### 2.3 Stage 1 report

Save `_pc_audit/report.md`; keep chat compact:

1. **Summary:** 2–4 sentences about the PC state and main risks.
2. **Freshness table:** counts for System/Application errors/warnings in 24h/7d/30d, and top fresh & recurring.
3. **Entity table:**

| Name | Type (proc/svc/task/net) | Purpose | Load/risk | Status (keep/protect/review/disable-candidate) |
|---|---|---|---|---|

4. **"Needs attention"** — up to 10 items, high to low, with facts (event time/ID, numbers). If dumps/WER were found: include the LiveKernel/AppCrash timeline and correlations (e.g. TPM → USBXHCI ID 50 → Wi-Fi). Include driver findings: problem devices, GPU driver version/date, generic GPU driver, old drivers (review only).
5. **Plan P0–P3** ranked by actual evidence/freshness: what to change, why, how to verify, how to roll back. P0 — critical health/critical-item protection/driver errors; P1 — network/DPC/GPU/driver updates with evidence; P2 — startup/services/power/storage; P3 — shortcuts/cosmetics/cleanup and validation/rollback of ineffective changes. Cleanup is never P0/P1. Final tests (HWiNFO/PresentMon/LatencyMon) are planned at the end as the last step.
6. **"What I checked"** — list modules/files/events.
7. **`UNVERIFIED`** — what could not be checked and why, including missing baseline, driver latest-version comparison, and unreadable BIOS settings.

Never dump raw JSON/CSV/logs into chat. Show a short excerpt only if requested.

After saving the report: run `& "$S\scripts\verify_report.ps1" -OutDir $audit` and fix any `MISMATCH` (IP/version not found in raw files). Then update `_pc_audit/progress.md` (stage = report delivered, key findings, plan, open questions) and ask the user to run `/compact` before the next large stage. Update `progress.md` with the same exact values; run `verify_report.ps1` again if you edited it.

## 3. Stage 2 — plan approval and baseline decision

- Present the P0–P3 plan and get explicit approval for each category. In non-elevated mode, each admin action is confirmed separately.
- **Baseline decision (optional):** heavy tests are planned for the final stage (section 6). If the user wants proof that a performance change helped, run the test suite now (before changes) and save logs to `_pc_audit/logs/before/`. If the user does not want a baseline, say plainly that the effect of performance changes will be `UNVERIFIED`, and proceed only with their agreement. Record the decision in `progress.md`.
- Do not start with cleanup or a "quick network fix" while fresh crashes/dumps/SMART/driver findings are unresolved. If a network change is needed for a game and the user explicitly prioritizes it, it still follows the health gate and backups.
- After plan approval and before a large fix batch: update `progress.md`, suggest `/compact`.

## 4. Stage 2 — fixes (only after explicit permission; risk-ranked)

Back up first:

- `reg export` of Run/RunOnce/StartupApproved, service keys (zapret, etc.), `HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings`;
- CSV of all services/drivers, XML of relevant tasks, full copies of Karing and zapret configs, adapters/routes/DNS, `state_before.txt`;
- rollback script + dry-run verification. For Karing/zapret use the bundled scripts (backup is automatic).

Order (sort by evidence; not by theme):

1. **Critical health and drivers:** BSOD/LiveKernel/crash root cause, storage/SMART/HDD cable, driver/hardware issues, WHEA, failing devices, and safe driver updates (4.1). Verify with the same audit scripts and logs. Never change several variables at once.
2. **Network path (only if Karing/zapret/VPN is present and relevant to a symptom):** Karing TUN → system proxy + DIRECT rules (section 5), then zapret exclusions. Skip when the product is not installed.
3. **Performance/startup/services/GPU:** disable only confirmed `disable-candidate` items (heavy addon managers, promo tasks, stale duplicates, unused VPN/sandboxes/low-level drivers). Never uninstall; never touch anti-cheat, Karing, zapret, GPU/audio/network, or protected apps. Export keys/tasks first. See `references/03-stage2-fixes.md`.
4. **Cosmetics:** broken shortcuts/icons (replacement with backup), MapsBroker only if it causes SCM 7023 (with backup).
5. **Hardware:** GPU fans/OC/undervolt only on request, with profile backup and stress test; verify memory OC safety; monitor only on request.
6. **Cleanup (last):** list pre-existing Recycle Bin contents and archive evidence first; itemized, named deletions only (Recycle Bin or `_pc_audit/quarantine/`); never whole-bin emptying; irreversible deletion only with separate confirmation after showing the list.
7. **Validation:** repeat the same measurement/check. Roll back any change without measurable benefit. Write `_pc_audit/stage2_report.md` with the rollback command; update `progress.md`; suggest `/compact` after each large fix group.

### 4.1 Driver updates (safe staging: download first, install only with approval)

Use `audit_drivers.ps1` from the health gate. Update only when there is evidence: a device problem/error, generic GPU driver, fresh crash/event tied to a driver (`nvlddmkm`/TDR, NDIS/network, storage, USB, Kernel-PnP), or the user asks to update. Old date alone is not proof that a working driver is broken. Never use driver-booster/unknown sites; never update BIOS or chipset silently.

1. **Pick the exact official link.** Use the vendor page from `drivers_audit.txt` (GPU vendor, motherboard/PC support page, Windows Update optional driver updates). Search the web only to find the official download URL for the exact model and Windows version; show the user the link and what will be downloaded. If no official file is available, stop and mark `UNVERIFIED`.
2. **Download to a folder (default; nothing installed):**
   ```powershell
   & "$S\scripts\prepare_driver_update.ps1" -OutDir $audit -Name "<driver name>" `
     -Url "<official download URL>" -Device "<device>" -Provider "<vendor>"
   ```
   It saves the file into `_pc_audit\drivers\<timestamp>_<name>\` with `README_INSTALL.txt` (plain steps, signature, SHA256, rollback) and checks the digital signature. If the host is not in the official list it warns — verify before installing.
3. **Give the user a choice in simple words:**
   - **Manual (recommended for beginners):** open the folder, double-click the file, click Next/Install, restart the PC; the screen may blink during graphics driver install.
   - **Silent (optional):** only if the vendor supports it and the user explicitly agrees. Pass `-Silent -SilentArgs "<vendor args>" -Install` (elevated). Some installers still pop up a window or ask a question — if that happens, finish the window manually. Never claim silent mode is universal.
   - Show the silent command/args to the user before running; do not run `-Install` without explicit approval for that driver.
4. **After install:** tell the user to save work and restart; then run `audit_drivers.ps1` again to confirm the new version. `-Install` automatically saves `drivers_before_<timestamp>.csv` into `_pc_audit\backup_YYYYMMDD\`.
5. **Rollback:** Device Manager → device → Properties → Driver → Roll back driver (if available), or reinstall the previous version; restart. If the new driver gives no benefit or causes errors — roll back.
6. Use plain language in the instructions: what the driver is, why we update it, where to click, expected restart, what to do if something goes wrong.

## 5. Karing + zapret (conditional; skip if not installed)

**Gate:** run `karing_inspect.ps1` (Karing) and `audit_zapret.ps1` (zapret) first. If Karing config/processes are not found, record "Karing: not installed" and skip 5.1–5.3. Run 5.4 only if zapret is detected (`zapret` service, `winws2.exe`, or zapret folder). If neither is present, skip the whole section. Never install these products.

### 5.1. Find config and mode

Search `karing_setting.json` in `%APPDATA%\karing\karing`, `%APPDATA%\Karing\karing`, `%LOCALAPPDATA%\karing\karing`, `%ProgramData%\karing\karing`. Record:

- process `karing.exe`/`karingService.exe`, scheduled task `Karing Autorun` (or similar), `C:\Program Files\Karing\karing.exe --launch_startup`;
- `karing_setting.json`: `tun.enable`, `tun.ipv4_address` (e.g. 10.20.0.1), `tun.hijack_dns`, `proxy.host` 127.0.0.1, `proxy.mixed_port` (e.g. 3067), `proxy.control_port` (e.g. 3057), `proxy.auto_set_system_proxy`;
- `service.json`: `control_port`, `secret`, `core_path`, `log_path`;
- `service_core.json` (generated): inbounds (`mixed:*` vs `tun:tun_in`), `route.rules`, `route.final`, outbounds/servers;
- `karing_routing_group.json`: `items[groupid=custom].groups`;
- `karing_subscribe_use.json`: `diversion_group` mapping to `direct/direct_out` or `currentSelected`;
- API: `http://127.0.0.1:<control_port>/connections` with `Authorization: Bearer <secret>`.

**Why TUN is a problem for games.** In TUN mode Karing routes all IPv4 through `tun_in` (DNS e.g. 10.20.0.2), so even `direct_out` depends on TUN. Stopping/restarting Karing breaks game sockets (`error 10054`, `Realm connection disconnected`), and VPN endpoint failures cause DNS storms. In system-proxy mode, games that ignore the system proxy go direct; apps that use it (e.g. Steam, possibly Battle.net) need DIRECT rules.

### 5.2. Switch TUN → system proxy (one restart when combined with rules)

Script: `scripts/karing_switch_proxy.ps1` (requires elevated PowerShell; backup, patch `karing_setting.json`, starts Karing, verifies, rolls back on failure). Guard: it refuses to run while games/launchers/anti-cheats are running; close them first (or pass `-AllowRunningApps` only if the user accepts dropped connections). Log error output shows only lines appended since the script started.

Use `-NoStart` when you also need to add DIRECT rules, to avoid stopping/starting Karing twice:

```powershell
# 1) stop + patch + leave Karing stopped (no network restart yet)
& "$S\scripts\karing_switch_proxy.ps1" -NoStart
# 2) add rules while stopped; -Restart starts Karing once and verifies rules
& "$S\scripts\karing_add_direct.ps1" -Apps None -AppName "..." -Processes "..." -Domains "..." -Apply -Restart
```

If no DIRECT rules are needed, run `karing_switch_proxy.ps1` normally (it starts and verifies). If it reports the system already in proxy mode, only verify.

Manual order:

1. Close games/launchers. Do not switch network while a game is running.
2. Stop Karing: `Get-Process karing,karingService` → `cmd.exe /c 'taskkill /F /IM karing.exe /T >nul 2>&1'` and same for `karingService.exe`; wait for processes and TUN adapter to disappear.
3. Set `tun.enable=false` in `karing_setting.json` (preserve other keys; ensure `proxy.auto_set_system_proxy=true`). Prefer a textual replace inside the `"tun"` block to avoid reformatting; write UTF-8 no BOM; validate with `ConvertFrom-Json`.
4. Start Karing: `Start-ScheduledTask` for the detected Karing task, or `Start-Process 'C:\Program Files\Karing\karing.exe' -ArgumentList '--launch_startup'` **without `-Wait`**.
5. Wait up to 60 s: processes exist, mixed port listens, `service_core.json` is fresh (mtime after start).
6. Verify: no `"type":"tun"`/`tun_in` in `service_core.json`; no TUN adapter; default route via a physical NIC; DNS via router/DHCP; `ProxyEnable=1`, `ProxyServer=127.0.0.1:<mixed_port>`; ports listening; `curl` through proxy and direct returns HTTP 204; API responds.
7. On failure: stop Karing, restore `karing_setting.json` from backup, delete `service_core.json`, start Karing, verify.

### 5.3. DIRECT rules (optional; only for user-selected apps/games)

Do this only if the user asks to route specific games/apps direct (or accepts the proposed list). Never assume Steam/Battle.net/WoW — the user may play only Valorant, Apex, Dota, a single-player game, etc.

**Universal workflow:**
1. Identify target process names and domains: `audit_apps.ps1` + running processes + Karing API `/connections` (`metadata.processPath`, `metadata.host`, `chains`, `rule`). If the app is already `direct_out`, no rule is needed; if it goes through the VPN node (`final`/`currentSelected`) and the user wants direct, add a rule.
2. Generic command (dry-run first, then `-Apply -Restart`):
   ```powershell
   & "$S\scripts\karing_add_direct.ps1" -Apps None -AppName "Valorant" `
     -Processes "VALORANT-Win64-Shipping.exe,RiotClientServices.exe" `
     -Domains "riotgames.com,valorant.com"
   ```
   Group name becomes `<AppName> DIRECT`. Use domains from the app's own connections/config when known; process names alone are often sufficient for Karing process matching.
   **Example recipe for Riot/VALORANT (anti-cheat game):** do not edit game files and do not restart Karing while the game is running. With the game closed:
   ```powershell
   & "$S\scripts\karing_add_direct.ps1" -Apps None -AppName "Valorant" `
     -Processes "VALORANT.exe,VALORANT-Win64-Shipping.exe,RiotClientServices.exe,RiotClientUx.exe,RiotClientUxRender.exe,Riot Client.exe" `
     -Domains "riotgames.com,riotcdn.net,playvalorant.com,leagueoflegends.com"
   # dry-run check, then add -Apply -Restart
   ```
   Rules only change Karing routing; they do not modify game or anti-cheat files.
3. Optional presets: `-Apps Auto` adds only presets detected on the PC (Local loopback, Steam, Battle.net/WoW, HoYoverse, YouTube if zapret is present); explicit `-Apps Steam,BattleNet,HoYo,YouTube,Loopback` or `-Apps All` forces built-ins. `-Apps None` skips presets (use with `-AppName`). Presets are optional examples, not assumptions; exact lists are in `references/02-karing-zapret.md`.
4. Script: `scripts/karing_add_direct.ps1`. Default is dry-run. `-Apply` writes (Karing must be stopped); `-Apply -Restart` stops Karing (if running), writes, starts and verifies; backup is automatic. It refuses `-Apply` while games/launchers/anti-cheats are running unless `-AllowRunningApps` is explicitly accepted by the user. Edit only while Karing is stopped.

Structure: in `karing_routing_group.json` add/replace groups in `items[groupid=custom].groups` **before** proxy rules (after Discord if present); in `karing_subscribe_use.json` add each group to `diversion_group` with `diversion_groupid:"custom"`, `diversion_name:"<name>"`, `server_groupid:"direct"`, `server_name:"direct_out"`, `dns_servers:[]`. Generated rules appear as `<name>[Свой вариант]` (localized suffix) with `outbound=direct_out`.

Verify after start: rules `*DIRECT[...]` have `outbound=direct_out`; `tun_in` absent; API `/connections` shows the target app with `chains=direct_out` (apps that ignore the system proxy simply do not appear there); connectivity test for the app/game works; no new errors in `service_core.log`.

### 5.4. zapret (only if installed)

**Read-only first:**

```powershell
& "$S\scripts\audit_zapret.ps1" -OutDir $audit -SinceDays 30
```

It inspects the `zapret` service registry ImagePath (length >3000 warning, sections, `--wf-raw-filter`, `--wf-tcp/udp-out` values, GameFilter/port 12 placeholder), WinDivert/winws processes, `lists\ipset-exclude-user.txt` and `lists\list-exclude-user.txt`, Karing TUN subnet/active VPN endpoint coverage, installed Battle.net/HoYo game exclusions, and recent CAPI2 513/SCM/Application errors. If zapret is not installed it prints `zapret: not found` and exits.

**Applying changes** (`scripts/zapret_apply.ps1`, dry-run by default, requires elevated PowerShell for `-Apply`, automatic backup + rollback, guard for running games/launchers/anti-cheats):

```powershell
# dry run first
& "$S\scripts\zapret_apply.ps1" -AddExcludeIps "127.0.0.1/32,10.20.0.0/30" -AddExcludeDomains "battle.net,blizzard.com"
# apply lists + restart + verify winws2 CommandLine and curl
& "$S\scripts\zapret_apply.ps1" -AddExcludeIps "127.0.0.1/32,10.20.0.0/30" -AddExcludeDomains "battle.net,blizzard.com" -Apply -Restart
```

It can append missing entries to the exclusion lists and replace the service `ImagePath` via `-SetImagePath` (use only with an agent-prepared, validated string). For structural ImagePath edits (shortening, adding/changing `--wf-raw-filter`, removing GameFilter/port 12) follow the manual checks in `references/02-karing-zapret.md`, back up `service.reg` first, change one variable at a time, restart the service, verify `winws2.exe` CommandLine and connectivity.

Checks:
- service `ImagePath` is not hitting the Windows command-line limit (~3000+ warning; project examples: 4044 → 3213 chars);
- `--wf-raw-filter="(ifIdx == <Ethernet> or ifIdx == <Wi-Fi>)"` so WinDivert handles only physical adapters, not TUN/loopback (take ifIndex from `Get-NetAdapter`);
- `lists\ipset-exclude-user.txt`: add `127.0.0.0/8`, `127.0.0.1/32`, Karing TUN subnet (e.g. `10.20.0.0/30`), and the active Karing VPN endpoint IP (from `service_core.json` `outbounds` / `route.final` / `audit_zapret.ps1`);
- `lists\list-exclude-user.txt`: add game domains only for installed games (Battle.net/Blizzard/HoYoverse, etc.);
- remove suspicious placeholder `GameFilter TCP/UDP` port 12 rules if present; keep Discord/YouTube rules;
- restart the service, verify Running + WinDivert + winws process; never disable during a game; test one variable at a time.
- In system-proxy mode Karing serves proxied apps and zapret handles direct traffic. Ensure the Karing VPN endpoint IP is excluded from zapret to avoid loops; check Karing logs for DNS/VPN endpoint errors.

### 5.5. Common pitfalls

- Editing Karing configs while it runs gets overwritten — stop → edit → start → check `service_core.json`.
- `service_core.json` must be fresh (mtime after start), otherwise verification lies.
- With `$ErrorActionPreference='Stop'`, `taskkill` fails on "process not found" — guard with `Get-Process`, redirect stderr via `cmd /c ... >nul 2>&1`.
- `Start-Process -Verb RunAs -Wait` can hang on the Karing process tree — do not use `-Wait`; monitor the log/port.
- Task names may be localized or different — find tasks by `TaskName/TaskPath -match 'karing'`.
- Karing `/connections` Cyrillic may be mojibake in PowerShell 5.1 — rely on `chains=direct_out` and ASCII rule names.
- `lookup failed for test.strelkavpn.com: NXDOMAIN` in Karing log is a normal subscription check; `operation was canceled`/`connectex ... refused` to the VPN endpoint is a real node problem.
- Battle.net Launcher may use the system proxy (log: `Proxies detected ... 127.0.0.1:3067`), so it needs the DIRECT rule; Wow.exe does not use the system proxy. If Battle.net must work with Karing fully closed, add its domains to system-proxy bypass — not verified in the reference project; mark `UNVERIFIED` until tested.

## 6. Final tests and tools (at the end, after the base is ready)

Do this after the fixes/cleanup are finished (or when the user chose health-first and the PC is stable). It is optional but recommended: it shows temperatures, frame smoothness and driver delays in simple numbers. Do not start with it, and do not make a beginner install tools before the main work is done.

1. **Download the tools into `_pc_audit\tools\` (the script installs and launches nothing):**
   ```powershell
   & "$S\scripts\prepare_test_tools.ps1" -OutDir $audit
   ```
   - HWiNFO portable (temperatures, clocks, fans), PresentMon (average FPS, 1% low, stutters), LatencyMon installer (driver/system delays).
   - Creates `_pc_audit\logs\` and `_pc_audit\tools\README_HOW_TO_RUN.txt`; `tools_manifest.txt` records URLs, SHA256 and signatures.
   - If HWiNFO's main site shows a browser challenge, the script uses the official mirror listed on the HWiNFO page. If any download fails, the script prints the official page: download manually and put the file into the matching tools folder.
2. **Explain the test in the user's language, in beginner steps.** Translate/summarize `README_HOW_TO_RUN.txt` with click-by-click instructions:
   - run ONE test at a time, 10–15 minutes of normal play in the priority game;
   - save logs into `_pc_audit\logs\` as `hwinfo.csv`, `presentmon.csv`, `latencymon.txt` (or `.html`);
   - when done, tell the assistant "tests are done".
   - Be honest: true click-to-screen input lag is NOT measured by these tools. LatencyMon shows driver/system delays (an input-lag proxy), PresentMon shows frame pacing/stutters, HWiNFO shows temperatures/clocks.
3. **Analyze the logs when they appear:**
   ```powershell
   & "$S\scripts\analyze_hwinfo_log.ps1" -OutDir $audit
   & "$S\scripts\analyze_presentmon_log.ps1" -OutDir $audit
   & "$S\scripts\analyze_latencymon_log.ps1" -OutDir $audit
   ```
   Outputs: `_pc_audit\hwinfo_analysis.txt`, `presentmon_analysis.txt`, `latencymon_analysis.txt`. Pass `-Path` if the log is elsewhere. If a file is missing or the format is not recognized, report `UNVERIFIED` and tell the user which file to save.
4. **Report in plain language:** max CPU/GPU temperatures and clocks/fans; average FPS, 1% low, 0.1% low, worst frame and stutters; highest DPC/ISR and the drivers mentioned. Explain each number in one simple sentence. Never paste raw CSV. Compare only the same game/scene/settings/duration; compare before/after only if a baseline was collected.
5. **If the tests show a problem** (overheating, very high driver delays, heavy stutters), propose next steps tied to the Stage 1 evidence (driver update, cooling/fan curve, background app, power plan) and apply the same approval/backup rules. If everything is normal, say so plainly.

After the tests: update `_pc_audit\progress.md` and ask the user to run `/compact`.

## 7. Finish

Before the final answer, check:

- all raw files are in `_pc_audit/`; JSON/CSV parse and are non-empty; WER reports archived to `_pc_audit/wer_evidence/` before any cleanup;
- Stage 1 changed nothing; Stage 2 has backups and rollback;
- drivers: `audit_drivers.ps1` result reported; any downloaded driver is in `_pc_audit\drivers\` with `README_INSTALL.txt`; silent install/`-Install` only with explicit approval; verification after reboot planned; rollback explained in simple words;
- `verify_report.ps1` was run and its result is not `REVIEW` (no uncaught IP/version mismatches); every `CHECK` is resolved or marked derived/`UNVERIFIED`; reports do not call downloaded-only tools "installed";
- the report has "What I checked" and `UNVERIFIED` items; includes freshness windows, dump/WER timeline, correlations, driver summary, baseline/final-test status, pre-existing Recycle Bin contents (if cleanup was discussed), and detection sources;
- no huge logs/dumps in chat; final test logs analyzed (or `UNVERIFIED` with clear next step); true input lag marked `UNVERIFIED` unless measured by a dedicated method;
- the answer is understandable to a complete beginner: technical words explained, click-by-click steps where the user must act, no unexplained PowerShell/jargon;
- for Karing/zapret (if present): TUN adapter, routes, DNS, system proxy, ports, `service_core.json`, `/connections`, curl; for disks: attr199/disk153; for events: time correlation;
- if Stage 2 ran without admin, every elevated action was individually confirmed (or marked `NOT APPLIED`);
- `_pc_audit/progress.md` is current; prompt the user to run `/compact` after each large stage and before continuing.

Final message format: **Summary (in simple words) → Findings → What I changed (if Stage 2) → What I checked → Risks/rollback → Next step**. Short, factual, with links to files. For a beginner, start with 1–2 plain sentences about whether the PC is okay; put technical details after.

## 8. Skill files

- `references/01-audit-commands.md` — commands and interpretation for modules M1–M12: events, SMART, GPU, displays, games, drivers, final tests.
- `references/02-karing-zapret.md` — detailed Karing/zapret: config structure, switching, rules, verification, rollback, pitfalls.
- `references/03-stage2-fixes.md` — fix patterns and safety rules (drivers, startup, services, shortcuts, cleanup, HDD, Afterburner/OC, power, monitor).
- `references/04-report-template.md` — stage 1/2 report templates, final-test report and wording.
- `scripts/collect_audit.ps1` — system/processes/startup/tasks/services/Karing/zapret/events collector (scalar CPU deltas, invariant CSV, service registry fallback).
- `scripts/audit_hardware.ps1` — compact vendor-neutral hardware summary (CPU/GPU/RAM/disks/displays/network).
- `scripts/audit_apps.ps1` — installed launchers, game libraries/game folders (Steam/Epic/GOG/Ubisoft/Riot/EA/Xbox/Uninstall publisher), programs, shortcuts.
- `scripts/audit_events.ps1` — deep event log analysis with 24h/7d/30d windows, freshness/noise/recurring, USBXHCI ID 50.
- `scripts/audit_minidumps.ps1` — minidump bugcheck parsing, WER ReportQueue/Archive LiveKernelEvent + AppCrash parsing, USBXHCI correlation, timeline, WER evidence archive.
- `scripts/audit_crashes.ps1` — Application Error/Hang, WER AppCrash/BEX64, CrashDumps by exe/module/exception code.
- `scripts/audit_whea.ps1` — WHEA-Logger CPER parser and nvlddmkm events.
- `scripts/audit_disks.ps1` — SMART/disks/events (NVMe not-supported vs access-denied); `-ReadTestDrive E:` for read-only attr199 test.
- `scripts/audit_drivers.ps1` — read-only driver inventory: problem devices, GPU driver, key third-party drivers, old/generic flags, official vendor pages.
- `scripts/prepare_driver_update.ps1` — downloads a driver installer from an official URL to `_pc_audit/drivers/`, writes plain `README_INSTALL.txt`, checks signature/hash; install only with `-Install` (optional `-Silent`), backup, reboot/rollback notes.
- `scripts/prepare_test_tools.ps1` — downloads HWiNFO portable, PresentMon and LatencyMon installer into `_pc_audit/tools/`, creates `_pc_audit/logs/` and beginner instructions; runs nothing.
- `scripts/analyze_hwinfo_log.ps1` — parses HWiNFO sensor CSV (temperatures, clocks, power, fans, throttling flags).
- `scripts/analyze_presentmon_log.ps1` — parses PresentMon CSV (avg FPS, 1% low, 0.1% low, median/worst frame, stutters, dropped).
- `scripts/analyze_latencymon_log.ps1` — parses saved LatencyMon report (interrupt/DPC/ISR times, hard pagefaults, drivers).
- `scripts/verify_report.ps1` — read-only self-check: scans report markdown files and flags IPv4/4-part version values that do not appear in raw audit files (catches retyped/hallucinated facts).
- `scripts/audit_zapret.ps1` — read-only zapret inspection (ImagePath, raw filter, exclusions, WinDivert, Karing conflicts, events).
- `scripts/zapret_apply.ps1` — backup/rollback zapret list/ImagePath changes, restart/verify, running-app guard.
- `scripts/karing_inspect.ps1` — read-only Karing inspection and live connections.
- `scripts/karing_common.ps1`, `karing_backup.ps1`, `karing_switch_proxy.ps1`, `karing_add_direct.ps1` — backup / TUN→proxy (`-NoStart` support) / generic DIRECT rules with running-app guards, log filtering, verification and rollback.
