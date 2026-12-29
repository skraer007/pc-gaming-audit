# pc-gaming-audit

A universal ZCode skill (plus PowerShell scripts) for **auditing and optimizing a Windows gaming PC**.

It follows a strict two-stage workflow:

1. **Stage 1 — read-only audit.** Collects system/hardware, processes, startup, tasks, services, event logs, SMART/disk health, installed programs and games, network configuration, and (if installed) Karing/zapret state. Produces a compact report and a prioritized plan. Nothing is changed.
2. **Stage 2 — approved fixes.** Runs only after explicit user permission, makes backups first, verifies every change, and provides rollback.

The skill is intentionally **hardware- and game-agnostic**: it discovers the actual GPU/CPU/disks, installed launchers and games, and skips Karing/zapret steps entirely if those tools are not installed.

## Features

- **Read-only audit by default** with raw outputs saved to `_pc_audit/` and a compact Markdown report.
- **Auto-detects installed programs and games**:
  - Steam libraries (`libraryfolders.vdf`, `appmanifest_*.acf`), Epic manifests, GOG, Ubisoft, XboxGames;
  - game folders on fixed drives (e.g. `D:\Games`, `F:\Games`), useful for Battle.net/HoYoPlay libraries without manifests;
  - Windows uninstall registry entries and Start Menu shortcuts;
  - launchers (Steam, Epic, Battle.net, EA, Ubisoft, GOG Galaxy, HoYoPlay, Riot Client).
- **Hardware-agnostic diagnostics**: CPU/GPU vendor detection, desktop/laptop check, disk media type per drive (`SSD/NVMe`, `SSD/SATA`, `HDD/SATA`), power plan, HAGS/VBS/HVCI, displays.
- **Event log analysis**: BSOD bugchecks, Kernel-Power 41, disk 153 / storahci 129, WHEA CPER parser, nvlddmkm/Display 4101, DNS-Client 1014, SCM/Firewall/DCOM/Application errors.
- **SMART disk audit**: reliability counters, SMART attributes (5/197/198/199/194), optional read-only test comparing UDMA CRC (attr 199) before/after.
- **Conditional Karing/zapret module**:
  - if Karing is absent — skipped and recorded;
  - if zapret is absent — skipped and recorded;
  - if present: inspect TUN vs system proxy, optionally switch Karing from TUN to system proxy (`tun.enable=false`), add DIRECT routing rules for installed/requested apps (Steam, Battle.net/WoW, HoYoverse, YouTube via zapret), verify via `service_core.json` and `/connections`, back up and roll back;
  - zapret: physical-adapter filter, loopback/TUN/VPN-endpoint exclusions, game-domain exclusions.
- **Safety and privileges**:
  - if the agent runs **elevated**, approved Stage 2 actions may run directly with backups;
  - if **not elevated**, every admin-requiring action must be confirmed by the user and launched via UAC one action at a time; some data stays `UNVERIFIED` (SMART, Secure Boot, etc.);
  - no game-file edits during play, no anti-cheat interference, no uninstallations without separate approval.
- **Reporting**: stage 1 and stage 2 Markdown templates, "What I checked" and `UNVERIFIED` sections.
- **No hardcoded game titles or hardware values** in the workflow; examples from the reference project are clearly marked as examples.

## Requirements

- Windows 10/11, PowerShell 5.1+ (built-in).
- ZCode (or another agent that can read `SKILL.md` and run PowerShell).
- Administrator rights are optional for Stage 1 (some checks will be `UNVERIFIED`), required for many Stage 2 actions and SMART.

## Install

### As a ZCode skill

Copy this folder to a project or user skills directory:

```text
<project>\.agents\skills\pc-gaming-audit\
# or
%USERPROFILE%\.agents\skills\pc-gaming-audit\
```

Then ask ZCode, for example:

> Use the `pc-gaming-audit` skill. Run a full audit, then optimize for gaming. Keep Steam and Battle.net direct without TUN if Karing is installed. Do not touch <protected apps>.

### As a plain prompt

Paste the contents of `SKILL.md` into the chat and describe your profile (games/priorities, protected apps, whether Stage 2 is allowed). The scripts in `scripts/` are optional helpers; without them the agent can use the commands in `references/01-audit-commands.md`.

## Usage tips

In the first message, tell the agent:

- your games and priorities (or say "detect installed games and show me");
- which apps are protected (must not be closed/changed);
- whether Stage 2 is allowed or audit-only;
- whether a game/launcher is running (during play: read-only only).

The skill replies in the user's language. It writes raw data to `_pc_audit/` and keeps the chat report compact.

## Repository structure

```text
pc-gaming-audit/
├── SKILL.md                     # main skill / prompt
├── README.md                    # this file
├── README.ru.md                 # Russian usage notes
├── LICENSE                      # added when publishing
├── references/
│   ├── 01-audit-commands.md     # commands and interpretation (M1–M12)
│   ├── 02-karing-zapret.md      # Karing/zapret detailed guide
│   ├── 03-stage2-fixes.md       # fix patterns and safety
│   └── 04-report-template.md    # report templates
└── scripts/
    ├── collect_audit.ps1        # system/processes/startup/tasks/services/events
    ├── audit_apps.ps1           # launchers, games, installed programs, shortcuts
    ├── audit_events.ps1         # deep event log analysis
    ├── audit_minidumps.ps1      # dumps/WER + bugcheck parsing
    ├── audit_whea.ps1           # WHEA CPER parser + nvlddmkm events
    ├── audit_disks.ps1          # SMART/disks/events + optional read test
    ├── karing_inspect.ps1       # read-only Karing inspection
    ├── karing_common.ps1        # shared Karing helpers
    ├── karing_backup.ps1        # Karing/proxy/state backup
    ├── karing_switch_proxy.ps1  # TUN → system proxy with backup/rollback
    └── karing_add_direct.ps1    # conditional DIRECT rules (auto-detect apps)
```

## Important limitations

- Read-only checks may be limited without administrator rights: SMART attributes, Secure Boot, some services/tasks and event logs will be marked `UNVERIFIED`.
- BIOS-level settings (XMP/EXPO, FCLK, Resizable BAR, PBO/CPPC, AGESA) are usually not readable from Windows and are reported as `UNVERIFIED`.
- Karing versions/config layouts and task names differ; the skill discovers paths/ports/tasks dynamically. Some launcher behaviors (e.g. Battle.net using the system proxy) are environment-dependent and verified only when actually observed.
- The scripts never install, uninstall, or modify game files. Stage 2 only acts on explicit approval.

## License

MIT — see [LICENSE](LICENSE).
