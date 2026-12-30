# Contributing

Thanks for considering a contribution. Issues and pull requests are welcome.

## Ground rules

- **Stage 1 stays read-only.** Audit scripts must not change the system; they only write to `_pc_audit/`.
- **Universal by design.** Do not hardcode game titles, launchers, GPU vendors, drive layouts, or VPN/proxy products. Detect them and skip missing modules.
- **No invented values.** If something cannot be checked, report `UNVERIFIED` with the reason.
- **Plain language.** User-facing reports and instructions should be understandable to a complete beginner; explain technical terms.
- **Privacy.** Never post personal data, usernames, IP addresses, tokens, or full personal event logs in issues. Use short excerpts and replace sensitive values.

## PowerShell 5.1 rules

- `.ps1` files must be ASCII-only; use Unicode escapes (`\u0418`) for non-ASCII regex/text.
- Write output files as UTF-8 without BOM; use invariant culture for CSV numbers.
- Test with Windows PowerShell 5.1 (`powershell.exe`), not only PowerShell 7.
- Keep scripts read-only unless the script is explicitly a Stage 2 action with backup/rollback and an explicit `-Apply`/`-Install` switch.

## Pull requests

1. Describe what changed and why.
2. Mention which scripts/skills you tested on Windows, and whether you ran elevated or normal.
3. Do not commit `_pc_audit/` output, backups, driver installers, downloaded tools, or personal logs.
4. Keep docs in sync: `SKILL.md`, `references/`, `README.md`, `README.ru.md`.

## Reporting bugs

Use the issue templates. Include the Windows build, PowerShell version, command/step, and a small sanitized excerpt of the output.
