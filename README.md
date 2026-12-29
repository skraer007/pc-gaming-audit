# pc-gaming-audit

**English** | [Русский](README.ru.md)

A universal ZCode skill (plus PowerShell scripts) for **auditing and optimizing a Windows gaming PC** — any hardware, any games, any launchers.

Two-stage workflow:

1. **Stage 1 — read-only audit.** Detects hardware, installed games/apps, startup, services, tasks, event logs, SMART/disk health, network, and optional Karing/zapret. Produces a compact report and a prioritized plan. Changes nothing.
2. **Stage 2 — approved fixes.** Runs only after explicit user permission, backs up everything to `_pc_audit/backup_YYYYMMDD/`, verifies each change, and provides rollback.

No game titles, GPU vendors, drive layouts, or VPN tools are assumed. If Karing/zapret are not installed, their steps are skipped.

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

First run a full read-only audit: detect my hardware and installed games/apps yourself and show me the lists.
Do not assume I have Steam, Battle.net, Karing, or zapret — check what is actually installed and skip any missing modules.
Protected apps: <list apps you do not want closed or changed, or "none">.
Stage 2: <"not allowed yet — show me the plan first" or "allowed after I approve the plan">.
If any game or launcher is running, do read-only checks only.

Reply in <your language>.
```

Русский вариант:

```text
Используй скилл pc-gaming-audit.

Сначала сделай полный аудит в режиме только чтения: железо и установленные игры/программы определи сам и покажи списки.
Не предполагай, что у меня есть Steam, Battle.net, Karing или zapret — проверь, что реально установлено, и пропускай отсутствующие модули.
Защищённые приложения: <перечисли, что нельзя закрывать и менять, или «нет»>.
Этап 2: <«пока нельзя — сначала покажи план» или «можно после согласования плана»>.
Если сейчас запущена игра или лаунчер — выполняй только чтение.

Отвечай на русском.
```

### Administrator rights

- Run ZCode **as administrator** if you want approved Stage 2 actions to run without separate UAC prompts (backups are still made).
- Run ZCode normally if you prefer maximum control: the skill must ask you to confirm **every** action that needs administrator rights and launch it via UAC one at a time. Some audit data (SMART, Secure Boot, etc.) will be `UNVERIFIED`.

## What it checks

- **Hardware:** desktop/laptop, CPU vendor/model/cores, board/BIOS, RAM modules/speed, GPU(s)/drivers/vendors, physical disks and media types, drive mapping, displays, network adapters, power/battery.
- **Installed software and games:** launchers, Steam/Epic/GOG/Ubisoft/Riot/EA game folders, XboxGames, registry uninstall entries, Start Menu shortcuts. Any game (Valorant, Apex, Dota, single-player, etc.) without hardcoded lists.
- **Windows state:** processes, startup (Run/RunOnce/StartupApproved), scheduled tasks, services/drivers, power plan, HAGS/VBS/HVCI, Secure Boot, network routes/DNS/proxy.
- **Events and health:** BSOD bugchecks, Kernel-Power, disk 153 / storahci 129, WHEA CPER parser, nvlddmkm/TDR, DNS-Client, SCM/Firewall/DCOM/Application errors, SMART attributes, optional read-only attr199 test.
- **Performance baseline:** LatencyMon / PresentMon / HWiNFO guidance, 1% low frame-time math.
- **Optional Karing/zapret:** only when installed. Inspect TUN vs system proxy, optionally switch Karing to system proxy, add generic DIRECT rules for user-selected apps/games (or optional presets), verify via `service_core.json` and `/connections`; zapret filter/exclusion checks.

## Repository structure

```text
pc-gaming-audit/
├── SKILL.md                     # main skill / prompt
├── README.md                    # English quick start
├── README.ru.md                 # Russian quick start
├── LICENSE                      # MIT
├── references/
│   ├── 01-audit-commands.md     # commands and interpretation
│   ├── 02-karing-zapret.md      # Karing/zapret guide + generic direct rules
│   ├── 03-stage2-fixes.md       # fix patterns and safety rules
│   └── 04-report-template.md    # report templates
└── scripts/
    ├── collect_audit.ps1        # system/processes/startup/tasks/services/events
    ├── audit_hardware.ps1       # compact vendor-neutral hardware summary
    ├── audit_apps.ps1           # launchers, games, programs, shortcuts
    ├── audit_events.ps1         # deep event log analysis
    ├── audit_minidumps.ps1      # dumps/WER + bugcheck parsing
    ├── audit_whea.ps1           # WHEA CPER parser + nvlddmkm events
    ├── audit_disks.ps1          # SMART/disks/events + optional read test
    ├── karing_inspect.ps1       # read-only Karing inspection
    ├── karing_common.ps1        # shared Karing helpers
    ├── karing_backup.ps1        # Karing/proxy/state backup
    ├── karing_switch_proxy.ps1  # TUN → system proxy with backup/rollback
    └── karing_add_direct.ps1    # generic DIRECT rules (+ optional presets)
```

## Requirements and limits

- Windows 10/11, PowerShell 5.1+ (built-in).
- No installation of Karing/zapret/games is performed.
- BIOS-level settings (XMP/EXPO, FCLK, Resizable BAR, PBO/CPPC, AGESA) are usually not readable from Windows and are reported as `UNVERIFIED`.
- Without admin rights some audit data and most Stage 2 actions require per-action user confirmation.
- Raw data is written to `_pc_audit/`; the chat report stays compact.

## License

MIT — see [LICENSE](LICENSE).
