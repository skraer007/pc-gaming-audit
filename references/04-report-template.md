# Report templates

## Stage 1 — `_pc_audit/report.md`

```markdown
# PC Audit — Stage 1 (read-only)

Checked: <date>. <OS build>, <CPU>, <board>, <BIOS date>, <RAM>, <GPU + driver>, <displays>.
Route chosen: <health-first / optimization-first / full>.
Detected games/launchers: <from audit_apps, with detection source; none hardcoded>.
Audit ran <with/without> admin rights; the system was not changed; all raw data is in `_pc_audit/`.

Snapshot: <N> processes, total <X>% CPU (excluding rows with IsAuditProcess=true: ...). Top RAM: ... Top IO: ...
Active third-party services: ...

## Fresh vs stale (24h / 7d / 30d)

| Window | System err/crit | System warn | Application err/crit | Application warn |
|---|---|---|---|---|
| 24h | ... | ... | ... | ... |
| 7d | ... | ... | ... | ... |
| 30d | ... | ... | ... | ... |

Top fresh & recurring (noise excluded, count >= 3): <provider/id/count/last>.
Noise classified separately: DCOM 10016, Firewall 2042, .NET 1022.
STALE groups (no events >= 14 days) are listed only as history, not as current problems.

## Dump / WER timeline and correlations

- Minidumps: <name/bugcheck/date>.
- LiveKernelEvent: <code 0x144=USBXHCI / 0x15e=NDIS etc., count, first..last, intervals>.
- USBXHCI-Operational ID 50: <count, device PNP, correlation +/-2 min>.
- AppCrash/BEX64: <exe / module / exception code / count>.
- Timeline anchors: <TPM/USB/NDIS/Wi-Fi/amd/nvlddmkm events around dumps>.
- WER evidence archived: `_pc_audit/wer_evidence/` (Report.wer copies).

## Drivers (from `audit_drivers.ps1`)

- Problem devices: <none / names + problem code; disabled devices = review only>.
- GPU driver: <name, version, date, age; generic Microsoft Basic Display Adapter = needs vendor driver>.
- Key third-party drivers: <count; notable old >3 years or problem rows>.
- Update candidates tied to evidence: <driver + reason (device error / fresh crash / TDM / user request)>.
- Latest-version comparison: <official page checked on date / UNVERIFIED (offline)>.

| Name | Type (proc/svc/task/net) | Purpose | Load/risk | Status (keep/protect/review/disable-candidate) |
|---|---|---|---|---|

**Why "Startup impact" is missing.** Task Manager does not store the numeric score in the registry: it is computed
from boot telemetry, and `StartupApproved` stores only an on/off flag. Many entries show "Not measured"; the numeric
impact is `UNVERIFIED`.

## Needs attention

1. **<Topic>. Fact:** <numbers/time/ID, freshness tag>. **Risk:** ... **Action:** ...
2. ...

## Plan P0–P3 (ranked by evidence freshness/severity)

- **P0. Critical health / drivers / protection.** <fresh kernel/live-dump/crash/SMART/WHEA items; problem devices or generic GPU driver>; protect Karing/zapret/anti-cheat; baseline decision (<optional baseline before changes / tests only at the end -> effect UNVERIFIED>).
- **P1. Network/DPC/GPU/games.** <only if evidenced; Karing/zapret only if installed; driver updates with evidence>.
- **P2. Startup/services/power/storage.** <specific disable-candidates; no uninstall>.
- **P3. Cosmetics/cleanup + validation + final tests.** <shortcuts/icons; itemized cleanup only after evidence archived; final HWiNFO/PresentMon/LatencyMon tests at the end; roll back ineffective changes>.

Cleanup is never P0/P1. Recycle Bin pre-existing contents: <count/notable items — list before any cleanup>.

## What I checked

- M1 system/power/security: ...
- M2 processes: ...
- M3 startup/tasks/services: ...
- M4 Karing/zapret/network filters: ...
- M5 event logs / crashes / WER / dumps: ...
- M6 disks/SMART: ...
- M7 GPU/Afterburner: ...
- M8 displays: ...
- M9 installed programs and games: ...
- M10 network/route: ...
- M10.1 drivers: <problem devices, GPU driver, key third-party drivers, old/generic flags>.
- M11 final tests (HWiNFO/PresentMon/LatencyMon): <planned at the end / existing baseline / absent -> UNVERIFIED; true input lag UNVERIFIED>.
- M12 clutter/cleanup (report only): <Recycle Bin pre-existing contents listed>.

## Context state

- `_pc_audit/progress.md`: stage, decisions, backups, next step; ask user to run `/compact` after this report.
- Fact check: run `verify_report.ps1 -OutDir _pc_audit`; `report_check.txt` must not be `REVIEW` (copy IPs/versions/counts verbatim from raw files).

## UNVERIFIED

- <parameter> — <why it could not be checked>.
```

## Stage 2 — `_pc_audit/stage2_report.md`

```markdown
# Stage 2 — Change Report

Date: <date>. Backup: `_pc_audit/backup_YYYYMMDD/`. Rollback: <command/script>.

## Changes (in risk order)

### Critical health / hardware / drivers
- <BSOD/live dump/crash/SMART/HDD cable/driver: what changed, evidence before/after>.
- Driver updates: <driver + official URL + downloaded to `_pc_audit/drivers/...`; manual or approved silent; signature; exit code; reboot; version verified after restart; rollback command>.
- <if none: "no critical health fixes were needed">.

### Network (Karing/zapret; only if installed)
- Karing: TUN → system proxy (`-NoStart` + direct rules = one restart); before/after (tun.enable, adapters, routes, DNS, proxy, ports).
- Rules: <selected groups> → direct_out; verification via `/connections`; guards observed (games closed).
- zapret: <ImagePath/filters/exclusions>; service Running; winws2 CommandLine/curl check.

### Startup and services
- <entity>: <what changed> (backup: ...).

### Performance / GPU
- <power plan/GPU/Afterburner/startup; baseline comparison or UNVERIFIED>.

### Cosmetics and cleanup (last)
- <shortcuts/icons/MapsBroker; itemized cleanup only; pre-existing Recycle Bin contents listed; WER evidence archived>.

## Verification

- <commands/files, results: 204/200, direct_out, attr199 delta 0, no new errors, etc.>

## Backup and rollback

- Backup: ...
- Rollback: ...
- Dry-run verified: yes/no.

## Unverified / risks

- ...
```

## Final tests — `_pc_audit/final_tests.md` (at the end)

```markdown
# Final tests (HWiNFO / PresentMon / LatencyMon)

Date: <date>. Tools: `_pc_audit/tools/` (manifest: `tools_manifest.txt`).
Game/scene: <priority game, location, settings, duration; same scenario for comparison>.
Logs: `_pc_audit/logs/hwinfo.csv`, `presentmon.csv`, `latencymon.txt`.

## Results in plain words

- Temperatures (HWiNFO): CPU max <X> °C, GPU max <Y> °C, hotspot <Z> °C; clocks/fans: ...
- Smoothness (PresentMon): average <X> FPS, 1% low <Y> FPS, 0.1% low <Z> FPS, stutters <N> (<P>%).
- Driver/system delays (LatencyMon): highest DPC <X> us, highest ISR <Y> us, hard pagefaults <N>; drivers: ...
- True input lag (mouse click to screen): `UNVERIFIED` — these tools do not measure it directly.
- Flags: <overheating / high driver delay / stutters or none>.
- Next step: <none / driver or cooling check with evidence / repeat test>.
```

## Final chat message

```markdown
**Summary (in simple words):** <1–2 sentences: is the PC okay, what is the main point>.

**Findings:**
- <3–7 facts: event IDs, numbers, times, files>.
- ...

**What I changed (Stage 2):** <if any>
- <driver downloaded to folder / installed and rebooted / setting changed; rollback>.

**What I checked:**
- <network/rules/ports/curl/API; logs; disks; drivers; final test logs>.

**Final test results (if run):**
- <temperatures, average FPS / 1% low, DPC/ISR in plain words>.

**Risks/rollback:**
- Backup: `_pc_audit/backup_...`; rollback: <command>.
- `UNVERIFIED`: ...
```

## Tone and limits

- Short, factual, no fluff and no invented values.
- Every claim comes from command/file output; otherwise `UNVERIFIED`. Copy IPs, versions, dates, counts and IDs verbatim from raw files — never retype from memory; run `verify_report.ps1` before delivery.
- **Beginner-friendly:** explain technical words in everyday language, give click-by-click steps when the user must act, never paste command output or unexplained English jargon; start with the simple meaning for the user.
- Never paste raw logs/JSON/CSV in chat; if needed, show a 3–10 line excerpt.
- Do not promise "100% gain"; state what changes, how it will be verified, and how to roll back.
- If the user has no Stage 2 permission, explicitly say the system was not changed.
- Driver updates: default = download to `_pc_audit/drivers/` + manual instructions + restart; silent install only with explicit approval; true input lag is `UNVERIFIED` unless measured by a dedicated method.
- After each large stage, update `_pc_audit/progress.md` and ask the user to run `/compact`; after compaction read `progress.md` + reports first.

