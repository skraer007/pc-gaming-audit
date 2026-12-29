# pc-gaming-audit (RU)

Универсальный ZCode-скилл для аудита и оптимизации игрового ПК на Windows: любое железо, любые игры, любые лаунчеры. Привязки к Steam/Battle.net/WoW нет; Karing/zapret проверяются только если установлены.

1. **Этап 1 — только чтение:** железо, установленные игры/программы, процессы, автозапуск, задачи, службы, журналы событий, SMART/диски, сеть, при наличии — Karing/zapret. Всё в `_pc_audit/`, в чат — краткий отчёт.
2. **Этап 2 — только после явного разрешения:** бэкап в `_pc_audit/backup_YYYYMMDD/`, проверка и откат.

## Быстрый старт

Создайте папку проекта, например `C:\PC-Audit`, и положите репозиторий в `.agents\skills\pc-gaming-audit`.

### Если есть Git

```powershell
$proj = "$env:USERPROFILE\PC-Audit"
New-Item -ItemType Directory -Path "$proj\.agents\skills" -Force | Out-Null
git clone https://github.com/skraer007/pc-gaming-audit.git "$proj\.agents\skills\pc-gaming-audit"
Test-Path "$proj\.agents\skills\pc-gaming-audit\SKILL.md"   # True
```

Обновление: `git -C "$env:USERPROFILE\PC-Audit\.agents\skills\pc-gaming-audit" pull`.

### Если Git нет (скачать ZIP через PowerShell)

```powershell
$proj = "$env:USERPROFILE\PC-Audit"
$zip  = "$env:TEMP\pc-gaming-audit.zip"
$tmp  = "$env:TEMP\pc-gaming-audit-extract"

New-Item -ItemType Directory -Path "$proj\.agents\skills" -Force | Out-Null
Invoke-WebRequest 'https://github.com/skraer007/pc-gaming-audit/archive/refs/heads/main.zip' -OutFile $zip
Expand-Archive $zip $tmp -Force
if (Test-Path "$proj\.agents\skills\pc-gaming-audit") {
    Write-Host "Папка уже есть - удалите или переименуйте её и повторите Move-Item."
} else {
    Move-Item "$tmp\pc-gaming-audit-main" "$proj\.agents\skills\pc-gaming-audit"
}
Test-Path "$proj\.agents\skills\pc-gaming-audit\SKILL.md"   # True
```

Вручную: GitHub → **Code → Download ZIP** → распаковать так, чтобы было
`<проект>\.agents\skills\pc-gaming-audit\SKILL.md` (без двойной вложенности).

Можно поставить скилл глобально: `%USERPROFILE%\.agents\skills\pc-gaming-audit`.

Затем откройте в ZCode **папку проекта** (`C:\PC-Audit`, родителя `.agents`), а не саму `pc-gaming-audit`. Если скилл не виден — перезапустите ZCode.

## Стартовый промт

```text
Используй скилл pc-gaming-audit.

Сначала сделай полный аудит в режиме только чтения: железо и установленные игры/программы определи сам и покажи списки.
Не предполагай, что у меня есть Steam, Battle.net, Karing или zapret — проверь, что реально установлено, и пропускай отсутствующие модули.
Защищённые приложения: <перечисли, что нельзя закрывать и менять, или «нет»>.
Этап 2: <«пока нельзя — сначала покажи план» или «можно после согласования плана»>.
Если сейчас запущена игра или лаунчер — выполняй только чтение.

Отвечай на русском.
```

English prompt — в `README.md`.

## Права администратора

- Запуск ZCode **от администратора** → разрешённые действия этапа 2 выполняются без отдельного UAC-подтверждения каждого шага (бэкапы всё равно делаются).
- Обычный запуск → скилл обязан спрашивать подтверждение на **каждое** действие, требующее прав администратора, и запускать его через UAC по одному. Часть данных (SMART, Secure Boot и т.п.) будет `UNVERIFIED`.

## Структура

- `SKILL.md` — основной скилл/промт (англ., отвечает на языке пользователя)
- `references/` — команды аудита, Karing/zapret, этап 2, шаблоны отчётов
- `scripts/` — 12 PowerShell-скриптов (ASCII-only, PowerShell 5.1+), включая `audit_hardware.ps1`, `audit_apps.ps1`, универсальный `karing_add_direct.ps1` (`-AppName/-Domains/-Processes`)
- `README.md` — English quick start
