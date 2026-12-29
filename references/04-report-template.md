# Report templates

## Stage 1 — `_pc_audit/report.md`

```markdown
# PC Audit — Stage 1 (read-only)

Checked: <date>. <OS build>, <CPU>, <board>, <BIOS date>, <RAM>, <GPU + driver>, <displays>.
Detected games/launchers: <from audit_apps>. Audit ran <with/without> admin rights; the system was not changed;
all raw data is in `_pc_audit/`.

Snapshot: <N> processes, total <X>% CPU (audit itself: ...). Top RAM: ... Top IO: ...
Active third-party services: ...

| Name | Type (proc/svc/task/net) | Purpose | Load/risk | Status (keep/protect/review/disable-candidate) |
|---|---|---|---|---|

**Why "Startup impact" is missing.** Task Manager does not store the numeric score in the registry: it is computed
from boot telemetry, and `StartupApproved` stores only an on/off flag. Many entries show "Not measured"; the numeric
impact is `UNVERIFIED`.

## Needs attention

1. **<Topic>. Fact:** <numbers/time/ID>. **Risk:** ... **Action:** ...
2. ...

## Plan P0–P3

- **P0. Baseline.** <LatencyMon 10–15 min + 1% low>.
- **P0. Protect critical items.** Karing/zapret/anti-cheat; check whether games depend on TUN.
- **P1. Startup and background.** <specific disable-candidates>.
- **P1. Network/GPU/games.** <specific>.
- **P2. DPC/ISR, power, storage.** <specific>.
- **P3. Validation.** Repeat the same measurement; roll back anything ineffective.

## What I checked

- M1 system/power/security: ...
- M2 processes: ...
- M3 startup/tasks/services: ...
- M4 Karing/zapret/network filters: ...
- M5 event logs: ...
- M6 disks/SMART: ...
- M7 GPU/Afterburner: ...
- M8 displays: ...
- M9 installed programs and games: ...
- M10 network/route: ...
- M11 baseline (LatencyMon/PresentMon): ...
- M12 clutter/cleanup: ...

## UNVERIFIED

- <parameter> — <why it could not be checked>.
```

## Stage 2 — `_pc_audit/stage2_report.md`

```markdown
# Stage 2 — Change Report

Date: <date>. Backup: `_pc_audit/backup_YYYYMMDD/`. Rollback: <command/script>.

## Changes

### Network (Karing/zapret)
- Karing: TUN → system proxy; before/after (tun.enable, adapters, routes, DNS, proxy, ports).
- Rules: <selected groups> → direct_out; verification via `/connections`.
- zapret: <ImagePath/filters/exclusions>; service Running.

### Startup and services
- <entity>: <what changed> (backup: ...).

### Other
- <shortcuts/icons/MapsBroker/cleanup/HDD/GPU>.

## Verification

- <commands/files, results: 204/200, direct_out, attr199 delta 0, no new errors, etc.>

## Backup and rollback

- Backup: ...
- Rollback: ...
- Dry-run verified: yes/no.

## Unverified / risks

- ...
```

## Final chat message

```markdown
**Summary:** <1–2 sentences: PC state and main point>.

**Findings:**
- <3–7 facts: event IDs, numbers, times, files>.
- ...

**What I changed (Stage 2):** <if any>
- ...

**What I checked:**
- <network/rules/ports/curl/API; logs; disks; ...>

**Risks/rollback:**
- Backup: `_pc_audit/backup_...`; rollback: <command>.
- `UNVERIFIED`: ...
```

## Tone and limits

- Short, factual, no fluff and no invented values.
- Every claim comes from command/file output; otherwise `UNVERIFIED`.
- Never paste raw logs/JSON/CSV in chat; if needed, show a 3–10 line excerpt.
- Do not promise "100% gain"; state what changes, how it will be verified, and how to roll back.
- If the user has no Stage 2 permission, explicitly say the system was not changed.
