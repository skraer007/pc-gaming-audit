# Changelog

## v1.0.0 — 2026-12-30

First public release of the universal Windows gaming PC audit and safe optimization skill.

### Workflow
- Strict evidence-first order: Stage 0 inventory/profile → Stage 1A mandatory read-only health gate → Stage 1B full audit → report/plan/approval → Stage 2 fixes in risk order → final verification → final tests at the end.
- User chooses the route at start: health & errors first (recommended), optimization/performance first, or full read-only audit; the read-only health gate always runs before any cleanup or fix.
- Cleanup is always last; WER/Report.wer evidence is archived before cleanup; pre-existing Recycle Bin contents are listed before any cleanup (never "empty the bin").
- Context hygiene: `_pc_audit/progress.md` after each large stage, `/compact` reminders.
- Beginner-friendly plain-language communication rule.
- Universal by design: no hardcoded games, launchers, GPU vendors, drive layouts, or VPN/proxy products in prompts.

### Audit scripts (Windows PowerShell 5.1, read-only)
- `collect_audit.ps1` — system/processes/startup/tasks/services/Karing/zapret/events; scalar CPU deltas, audit-process flag, invariant CSV, service registry fallback for long ImagePath.
- `audit_hardware.ps1`, `audit_apps.ps1` — vendor-neutral hardware summary; launchers/games/programs/shortcuts detection with sources and broken-shortcut flags.
- `audit_events.ps1` — 24h/7d/30d freshness windows, FRESH/RECENT/STALE, NOISE classification, recurring top, USBXHCI ID 50, disk/storage/WHEA detail.
- `audit_minidumps.ps1` — BugCheck/Kernel-Power, minidump headers (0x1000007E normalized), WER ReportQueue/ReportArchive LiveKernelEvent/AppCrash parsing, USBXHCI correlation, ±N-minute timeline, `wer_evidence/` archive.
- `audit_crashes.ps1` — Application Error/Hang (RU/EN), WER AppCrash/BEX64, CrashDumps aggregation.
- `audit_whea.ps1` — WHEA CPER parser (BCD timestamp, section type GUID) and nvlddmkm events.
- `audit_disks.ps1` — disks/reliability/SMART (not_supported vs access_denied), bounded storage event query, optional read-only attr199 test.
- `audit_drivers.ps1` — problem devices, GPU driver, key third-party drivers, old/generic flags, official vendor pages.
- `audit_zapret.ps1` — read-only zapret inspection (ImagePath, raw filter, exclusions, WinDivert, Karing endpoint coverage, CAPI2 513).

### Safe fixes and helpers
- `prepare_driver_update.ps1` — downloads an official driver installer to `_pc_audit/drivers/`, checks signature/hash, writes plain `README_INSTALL.txt`; installs only with explicit `-Install` (optional `-Silent`), backup, reboot/rollback notes.
- `zapret_apply.ps1` — backup/rollback, running-app guard, list/ImagePath changes, restart/verify.
- `karing_common.ps1`, `karing_backup.ps1`, `karing_inspect.ps1`, `karing_switch_proxy.ps1`, `karing_add_direct.ps1` — Karing inspection, TUN → system proxy (`-NoStart`), generic DIRECT rules, running-app guard, log filtering, verification/rollback.

### Final tests (at the end)
- `prepare_test_tools.ps1` — downloads HWiNFO portable, PresentMon and LatencyMon installer into `_pc_audit/tools/` with manifest (URL/SHA256/signature) and beginner instructions; runs nothing.
- `analyze_hwinfo_log.ps1` — temperatures/clocks/power/fans/throttle flags from HWiNFO CSV.
- `analyze_presentmon_log.ps1` — average FPS, 1% low, 0.1% low, median/worst frame, stutters, dropped frames.
- `analyze_latencymon_log.ps1` — interrupt-to-process latency, highest ISR/DPC, hard pagefaults, mentioned drivers.
- True click-to-screen input lag is reported as `UNVERIFIED`; LatencyMon is a driver/system-delay proxy.

### Quality
- `verify_report.ps1` — self-check that IPv4 addresses and 4-part versions in reports exist in raw audit files.
- Synthetic and real read-only tests of all scripts; dry-run tests for Karing/zapret and driver download; no system changes made during tests.
