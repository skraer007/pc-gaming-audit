# pc-gaming-audit

**English** | [Русский](README.ru.md)

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Platform: Windows 10/11](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D4)](https://www.microsoft.com/windows)
[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)](https://learn.microsoft.com/powershell/)
[![Latest release](https://img.shields.io/github/v/release/skraer007/pc-gaming-audit)](https://github.com/skraer007/pc-gaming-audit/releases/latest)
[![GitHub stars](https://img.shields.io/github/stars/skraer007/pc-gaming-audit?style=social)](https://github.com/skraer007/pc-gaming-audit/stargazers)

A universal ZCode skill (plus PowerShell scripts) for **auditing and optimizing a Windows gaming PC** — any hardware, any games, any launchers.

Two-stage workflow with final tests at the end and an evidence-first order:

1. **Stage 1 — read-only audit.** Detects hardware, installed games/apps, startup, services, tasks, event logs (24h/7d/30d freshness), WER `ReportQueue`/`ReportArchive`, LiveKernelEvent/AppCrash, minidumps, crashes, SMART/disk health, drivers, network, and optional Karing/zapret. Produces a compact report and a risk-ranked plan. Changes nothing.
2. **Stage 2 — approved fixes.** Runs only after explicit user permission, backs up everything to `_pc_audit/backup_YYYYMMDD/`, verifies each change, and provides rollback. Driver updates are staged safely: the installer is downloaded from an official vendor page into `_pc_audit/drivers/` with simple instructions; the user installs it manually and reboots, or the AI runs a silent install only with explicit approval (some installers still pop up a window). Rollback via Device Manager is explained.
3. **Final tests (at the end).** After the base is prepared, the skill downloads HWiNFO (temperatures/clocks/fans), PresentMon (average FPS, 1% low, stutters) and LatencyMon (driver/system delays) into `_pc_audit/tools/`, gives simple click-by-click instructions, and then analyzes the user's logs (`hwinfo.csv`, `presentmon.csv`, `latencymon.txt`). True click-to-screen input lag is not measured by these tools — it is reported as `UNVERIFIED`; LatencyMon is only a delay proxy.

The skill explains everything in **plain beginner-friendly language**: no assumed knowledge of PowerShell, drivers, BIOS, or registries; technical words are explained in everyday words, and the user gets exact click-by-click steps.

At the start the skill asks whether to begin with **health/errors diagnostics** (recommended) or with the **optimization/performance** audit — but the mandatory read-only health gate (events/WER/dumps/crashes/SMART/drivers) always runs before any cleanup or fix. Fixes are ordered by evidence: critical health & drivers → network → performance → cosmetics → cleanup last. WER/dump evidence is archived before anything is cleaned, and the Recycle Bin's pre-existing contents are listed before any cleanup (never "empty the bin").

No game titles, launchers, GPU vendors, drive layouts, or VPN/proxy tools are assumed. If a supported optional tool is not installed, its steps are skipped.

## Quick start (put the skill into a ZCode project)

Create a project folder, e.g. `C:\PC-Audit`, and place the repo at `.agents\skills\pc-gaming-audit` inside it.

### Option 1 — Git is installed

PowerShell:

```powershell
$proj = "$env:USERPROFILE\PC-Audit"
New-Item -ItemType Directory -Path "$proj\.agents\skills" -Force | Out-Null
git clone https://github.com/skraer007/pc-gaming-audit.git "$proj\.agents\skills\pc-gaming-audit"

# should print True
Test-Path "$proj\.agents\skills\pc-gaming-audit\SKILL.md"
```

Update later:

```powershell
git -C "$env:USERPROFILE\PC-Audit\.agents\skills\pc-gaming-audit" pull
```

### Option 2 — Git is not installed (download ZIP with PowerShell)

```powershell
$proj = "$env:USERPROFILE\PC-Audit"
$zip  = "$env:TEMP\pc-gaming-audit.zip"
$tmp  = "$env:TEMP\pc-gaming-audit-extract"

New-Item -ItemType Directory -Path "$proj\.agents\skills" -Force | Out-Null
Invoke-WebRequest 'https://github.com/skraer007/pc-gaming-audit/archive/refs/heads/main.zip' -OutFile $zip
Expand-Archive $zip $tmp -Force
if (Test-Path "$proj\.agents\skills\pc-gaming-audit") {
    Write-Host "Folder already exists - remove or rename it first, then repeat 'Move-Item'."
} else {
    Move-Item "$tmp\pc-gaming-audit-main" "$proj\.agents\skills\pc-gaming-audit"
}

# should print True
Test-Path "$proj\.agents\skills\pc-gaming-audit\SKILL.md"
```

Or manually: GitHub → **Code → Download ZIP** → extract → make sure the final path is
`<project>\.agents\skills\pc-gaming-audit\SKILL.md` (not a double `pc-gaming-audit\pc-gaming-audit` nesting).

### Option 3 — skill for all projects on the PC

Put the folder in `%USERPROFILE%\.agents\skills\pc-gaming-audit` instead of a project's `.agents\skills`.

### Open in ZCode

Open the **project folder** (`C:\PC-Audit`, the parent of `.agents`) in ZCode — not the `pc-gaming-audit` folder itself. Start a new chat. If the skill is not detected, restart ZCode and verify the `SKILL.md` path.

## Starter prompt (universal)

Paste into a new ZCode chat:

```text
Use the pc-gaming-audit skill.

Start with a read-only audit. First detect my hardware and installed games/apps and show me the lists.
Ask me whether to start with errors/health diagnostics (recommended) or with the optimization/performance audit.
Do not assume which launchers, games, VPN/proxy tools, or network utilities I have — detect what is actually installed and skip any missing modules.
Always collect the health evidence (events, WER/dumps, crashes, SMART, drivers) before any cleanup or fix.
For driver updates: download the installer to a folder and explain how to install it and restart; do not install silently without my explicit approval.
Do the HWiNFO/PresentMon/LatencyMon tests at the end, after the base is prepared: download the tools, give me simple instructions, then analyze the logs.
Explain everything in simple words for a complete beginner — I may not know what PowerShell, drivers, or BIOS are.
Protected apps: <list apps you do not want closed or changed, or "none">.
Stage 2: <"not allowed yet — show me the plan first" or "allowed after I approve the plan">.
If any game or launcher is running, do read-only checks only.
After each large stage, save progress to _pc_audit/progress.md and tell me to run /compact.

Reply in <your language>.
```

Русский вариант:

```text
Используй скилл pc-gaming-audit.

Начни с аудита в режиме только чтения: железо и установленные игры/программы определи сам и покажи списки.
Спроси меня, с чего начать: с разбора ошибок/здоровья (рекомендую) или с оптимизации/производительности.
Не предполагай заранее, какие у меня лаунчеры, игры, VPN/прокси-инструменты или сетевые утилиты установлены — определи это сам и пропускай отсутствующие модули.
Сначала обязательно собери данные о здоровье (события, WER/дампы, краши, SMART) — и только потом что-либо чисти или исправляй.
Защищённые приложения: <перечисли, что нельзя закрывать и менять, или «нет»>.
Этап 2: <«пока нельзя — сначала покажи план» или «можно после согласования плана»>.
Если сейчас запущена игра или лаунчер — выполняй только чтение.
После каждого крупного этапа сохраняй прогресс в _pc_audit/progress.md и напоминай мне выполнить /compact.

Отвечай на русском.
```

### Administrator rights

- Run ZCode **as administrator** if you want approved Stage 2 actions to run without separate UAC prompts (backups are still made).
- Run ZCode normally if you prefer maximum control: the skill must ask you to confirm **every** action that needs administrator rights and launch it via UAC one at a time. Some audit data (SMART, Secure Boot, etc.) will be `UNVERIFIED`.
- Karing/zapret scripts refuse to restart while games/launchers/anti-cheats are running unless you explicitly accept the risk.

### Context and `/compact`

Raw logs stay in `_pc_audit/`. After each large stage the skill writes a compact `_pc_audit/progress.md` (stage, findings, decisions, backups, next step) and asks you to run **`/compact`** — this keeps the chat context small. After compaction or in a new chat, the skill resumes from `progress.md` and the reports.

## What it checks

- **Hardware:** desktop/laptop, CPU vendor/model/cores, board/BIOS, RAM modules/speed, GPU(s)/drivers/vendors, physical disks and media types, drive mapping, displays, network adapters, power/battery.
- **Installed software and games:** launchers, Steam/Epic/GOG/Ubisoft/Riot/EA game folders, XboxGames, publisher uninstall entries, Start Menu shortcuts. Any game (Valorant, Apex, Dota, single-player, etc.) without hardcoded lists; each game shows its detection source.
- **Windows state:** processes (scalar CPU deltas, audit-process flag), startup (Run/RunOnce/StartupApproved), scheduled tasks, services/drivers (registry fallback for very long ImagePath), power plan, HAGS/VBS/HVCI, Secure Boot, network routes/DNS/proxy.
- **Drivers:** problem devices (driver not installed / device errors; disabled devices are review-only), GPU driver version/date, key third-party drivers, generic/old-driver flags, official vendor pages; safe staged update helper (`prepare_driver_update.ps1`) downloads to `_pc_audit/drivers/`, checks signature/hash, writes plain install instructions, and installs only with `-Install` (optional silent with explicit approval).
- **Events and health:** 24h/7d/30d freshness windows, stale/noise classification, recurring top, BSOD bugchecks, Kernel-Power, minidumps, WER `ReportQueue`/`ReportArchive` LiveKernelEvent/AppCrash/BEX64, USBXHCI-Operational ID 50, disk 153 / storahci 129, WHEA CPER parser, nvlddmkm/TDR, DNS-Client, SCM/Firewall/DCOM/Application errors, SMART attributes (NVMe not-supported vs access-denied), optional read-only attr199 test; WER `Report.wer` evidence archived before cleanup.
- **Final tests (at the end):** `prepare_test_tools.ps1` downloads HWiNFO portable, PresentMon and LatencyMon installer into `_pc_audit/tools/` with a signature/hash manifest and beginner instructions; the user plays 10–15 minutes and saves logs; `analyze_hwinfo_log.ps1`, `analyze_presentmon_log.ps1`, `analyze_latencymon_log.ps1` produce temperatures/clocks, average FPS/1% low/stutters, and DPC/ISR driver-delay summaries. True click-to-screen input lag stays `UNVERIFIED`.
- **Optional Karing/zapret:** only when installed. Inspect TUN vs system proxy, optionally switch Karing to system proxy (`-NoStart` to combine with rules and restart once), add generic DIRECT rules for user-selected apps/games (or optional presets), verify via `service_core.json` and `/connections`; `audit_zapret.ps1` read-only checks (ImagePath, raw filter, exclusions, endpoint coverage) and `zapret_apply.ps1` with backup/rollback/guard. Running games/launchers/anti-cheats block restarts.

## Repository structure

```text
pc-gaming-audit/
├── SKILL.md                     # main skill / prompt
├── README.md                    # English quick start
├── README.ru.md                 # Russian quick start
├── CONTRIBUTING.md              # contribution rules
├── CHANGELOG.md                 # release history
├── LICENSE                      # MIT
├── .github/ISSUE_TEMPLATE/      # bug report / feature request templates
├── references/
│   ├── 01-audit-commands.md     # commands and interpretation
│   ├── 02-karing-zapret.md      # Karing/zapret guide + generic direct rules
│   ├── 03-stage2-fixes.md       # fix patterns and safety rules
│   └── 04-report-template.md    # report templates
└── scripts/
    ├── collect_audit.ps1        # system/processes/startup/tasks/services/events
    ├── audit_hardware.ps1       # compact vendor-neutral hardware summary
    ├── audit_apps.ps1           # launchers, games, programs, shortcuts
    ├── audit_events.ps1         # event log audit: 24h/7d/30d, fresh/stale, noise, recurring
    ├── audit_minidumps.ps1      # bugchecks, WER queue/archive LiveKernelEvent, timeline
    ├── audit_crashes.ps1        # Application Error/Hang, WER AppCrash/BEX64, CrashDumps
    ├── audit_whea.ps1           # WHEA CPER parser + nvlddmkm events
    ├── audit_disks.ps1          # SMART/disks/events + optional read test
    ├── audit_drivers.ps1        # problem devices, GPU/key drivers, old/generic flags, official pages
    ├── prepare_driver_update.ps1 # download driver to _pc_audit/drivers/, instructions, optional -Install/-Silent
    ├── prepare_test_tools.ps1   # download HWiNFO/PresentMon/LatencyMon + beginner test instructions
    ├── analyze_hwinfo_log.ps1   # HWiNFO CSV: temps/clocks/power/fans/throttling
    ├── analyze_presentmon_log.ps1 # PresentMon CSV: avg FPS, 1% low, 0.1% low, stutters
    ├── analyze_latencymon_log.ps1 # LatencyMon report: DPC/ISR/interrupt latency, pagefaults, drivers
    ├── verify_report.ps1        # self-check: report IPs/versions must exist in raw audit files
    ├── audit_zapret.ps1         # read-only zapret inspection + conflicts
    ├── zapret_apply.ps1         # zapret list/ImagePath changes with backup/rollback/guard
    ├── karing_inspect.ps1       # read-only Karing inspection
    ├── karing_common.ps1        # shared Karing helpers + running-app guard
    ├── karing_backup.ps1        # Karing/proxy/state backup
    ├── karing_switch_proxy.ps1  # TUN → system proxy (-NoStart, guard, backup/rollback)
    └── karing_add_direct.ps1    # generic DIRECT rules (+ optional presets, guard)
```

## Requirements and limits

- Windows 10/11, PowerShell 5.1+ (built-in).
- No installation of Karing/zapret/games is performed.
- BIOS-level settings (XMP/EXPO, FCLK, Resizable BAR, PBO/CPPC, AGESA) are usually not readable from Windows and are reported as `UNVERIFIED`.
- Without admin rights some audit data and most Stage 2 actions require per-action user confirmation.
- Raw data is written to `_pc_audit/`; the chat report stays compact. Run `/compact` when the skill asks after a large stage.
- Cleanup never happens before evidence collection/archiving; the pre-existing Recycle Bin contents are listed before any cleanup.
- Driver updates: only official vendor sources; default is download-to-folder + manual install; silent install only with explicit approval and may still show a window; never update BIOS silently.
- Final test tools are downloaded, not executed automatically; the user runs them. HWiNFO/PresentMon/LatencyMon do not measure true click-to-screen input lag.

## License

MIT — see [LICENSE](LICENSE).
