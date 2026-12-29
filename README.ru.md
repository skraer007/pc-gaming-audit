# pc-gaming-audit

[English](README.md) | **Русский**

Универсальный ZCode-скилл (плюс PowerShell-скрипты) для **аудита и оптимизации игрового ПК на Windows** — любое железо, любые игры, любые лаунчеры.

Двухэтапный процесс:

1. **Этап 1 — аудит только для чтения.** Определяет железо, установленные игры и программы, автозапуск, службы, задачи, журналы событий, SMART/состояние дисков, сеть, а также Karing/zapret при их наличии. Формирует компактный отчёт и приоритизированный план. Ничего не меняет.
2. **Этап 2 — исправления после согласования.** Выполняется только после явного разрешения пользователя, сохраняет бэкапы в `_pc_audit/backup_YYYYMMDD/`, проверяет каждое изменение и даёт откат.

Никакие игры, вендоры GPU, раскладка дисков или VPN-инструменты не предполагаются заранее. Если Karing/zapret не установлены — их шаги пропускаются.

## Быстрый старт (положить скилл в проект ZCode)

Создайте папку проекта, например `C:\PC-Audit`, и разместите репозиторий в `.agents\skills\pc-gaming-audit` внутри неё.

### Вариант 1 — Git установлен

PowerShell:

```powershell
$proj = "$env:USERPROFILE\PC-Audit"
New-Item -ItemType Directory -Path "$proj\.agents\skills" -Force | Out-Null
git clone https://github.com/skraer007/pc-gaming-audit.git "$proj\.agents\skills\pc-gaming-audit"

# должно вывести True
Test-Path "$proj\.agents\skills\pc-gaming-audit\SKILL.md"
```

Обновление позже:

```powershell
git -C "$env:USERPROFILE\PC-Audit\.agents\skills\pc-gaming-audit" pull
```

### Вариант 2 — Git не установлен (скачать ZIP через PowerShell)

```powershell
$proj = "$env:USERPROFILE\PC-Audit"
$zip  = "$env:TEMP\pc-gaming-audit.zip"
$tmp  = "$env:TEMP\pc-gaming-audit-extract"

New-Item -ItemType Directory -Path "$proj\.agents\skills" -Force | Out-Null
Invoke-WebRequest 'https://github.com/skraer007/pc-gaming-audit/archive/refs/heads/main.zip' -OutFile $zip
Expand-Archive $zip $tmp -Force
if (Test-Path "$proj\.agents\skills\pc-gaming-audit") {
    Write-Host "Папка уже существует — удалите или переименуйте её, затем повторите Move-Item."
} else {
    Move-Item "$tmp\pc-gaming-audit-main" "$proj\.agents\skills\pc-gaming-audit"
}

# должно вывести True
Test-Path "$proj\.agents\skills\pc-gaming-audit\SKILL.md"
```

Вручную: GitHub → **Code → Download ZIP** → распаковать → убедиться, что итоговый путь —
`<проект>\.agents\skills\pc-gaming-audit\SKILL.md` (без двойной вложенности `pc-gaming-audit\pc-gaming-audit`).

### Вариант 3 — скилл для всех проектов на ПК

Положите папку в `%USERPROFILE%\.agents\skills\pc-gaming-audit` вместо `.agents\skills` проекта.

### Открыть в ZCode

Откройте в ZCode **папку проекта** (`C:\PC-Audit`, родителя `.agents`), а не саму папку `pc-gaming-audit`. Начните новый чат. Если скилл не обнаружен — перезапустите ZCode и проверьте путь к `SKILL.md`.

## Стартовый промт (универсальный)

Вставьте в новый чат ZCode:

```text
Используй скилл pc-gaming-audit.

Сначала сделай полный аудит в режиме только чтения: железо и установленные игры/программы определи сам и покажи списки.
Не предполагай, что у меня есть Steam, Battle.net, Karing или zapret — проверь, что реально установлено, и пропускай отсутствующие модули.
Защищённые приложения: <перечисли, что нельзя закрывать и менять, или «нет»>.
Этап 2: <«пока нельзя — сначала покажи план» или «можно после согласования плана»>.
Если сейчас запущена игра или лаунчер — выполняй только чтение.

Отвечай на русском.
```

English version:

```text
Use the pc-gaming-audit skill.

First run a full read-only audit: detect my hardware and installed games/apps yourself and show me the lists.
Do not assume I have Steam, Battle.net, Karing, or zapret — check what is actually installed and skip any missing modules.
Protected apps: <list apps you do not want closed or changed, or "none">.
Stage 2: <"not allowed yet — show me the plan first" or "allowed after I approve the plan">.
If any game or launcher is running, do read-only checks only.

Reply in <your language>.
```

### Права администратора

- Запустите ZCode **от имени администратора**, если хотите, чтобы разрешённые действия этапа 2 выполнялись без отдельного подтверждения UAC (бэкапы всё равно делаются).
- Запускайте ZCode обычно, если хотите максимальный контроль: скилл обязан спрашивать подтверждение на **каждое** действие, требующее прав администратора, и запускать его через UAC по одному. Часть данных аудита (SMART, Secure Boot и т.п.) будет помечена `UNVERIFIED`.

## Что проверяется

- **Железо:** ПК/ноутбук, вендор/модель/ядра CPU, плата/BIOS, модули RAM/частота, GPU (вендор/драйвер/режим), физические диски и типы носителей, привязка томов, мониторы, сетевые адаптеры, питание/батарея.
- **Установленные программы и игры:** лаунчеры, библиотеки Steam/Epic/GOG/Ubisoft/Riot/EA, папки игр, `XboxGames`, записи реестра об установке, ярлыки Start Menu. Любые игры (Valorant, Apex, Dota, одиночные и т.д.) без захардкоженных списков.
- **Состояние Windows:** процессы, автозапуск (Run/RunOnce/StartupApproved), задачи планировщика, службы/драйверы, схема питания, HAGS/VBS/HVCI, Secure Boot, маршруты/DNS/прокси.
- **События и здоровье:** BSOD bugcheck, Kernel-Power, disk 153 / storahci 129, разбор WHEA CPER, nvlddmkm/TDR, DNS-Client, ошибки SCM/Firewall/DCOM/Application, SMART-атрибуты, опциональный read-only тест attr199.
- **Baseline производительности:** рекомендации по LatencyMon / PresentMon / HWiNFO, расчёт 1% low по временам кадров.
- **Опционально Karing/zapret:** только если установлены. Проверка TUN vs системный прокси, опциональное переключение Karing в системный прокси, универсальные DIRECT-правила для выбранных пользователем приложений/игр (или опциональные пресеты), проверка через `service_core.json` и `/connections`; проверка фильтров/исключений zapret.

## Структура репозитория

```text
pc-gaming-audit/
├── SKILL.md                     # основной скилл / промт
├── README.md                    # English quick start
├── README.ru.md                 # русский quick start (этот файл)
├── LICENSE                      # MIT
├── references/
│   ├── 01-audit-commands.md     # команды и интерпретация
│   ├── 02-karing-zapret.md      # Karing/zapret + универсальные DIRECT-правила
│   ├── 03-stage2-fixes.md       # паттерны исправлений и безопасность
│   └── 04-report-template.md    # шаблоны отчётов
└── scripts/
    ├── collect_audit.ps1        # система/процессы/автозапуск/задачи/службы/события
    ├── audit_hardware.ps1       # сводка железа без привязки к вендору
    ├── audit_apps.ps1           # лаунчеры, игры, программы, ярлыки
    ├── audit_events.ps1         # глубокий разбор журналов событий
    ├── audit_minidumps.ps1      # дампы/WER + разбор bugcheck
    ├── audit_whea.ps1           # разбор WHEA CPER + nvlddmkm
    ├── audit_disks.ps1          # SMART/диски/события + опциональный read-test
    ├── karing_inspect.ps1       # read-only осмотр Karing
    ├── karing_common.ps1        # общие функции Karing
    ├── karing_backup.ps1        # бэкап Karing/прокси/состояния
    ├── karing_switch_proxy.ps1  # TUN → системный прокси с бэкапом/откатом
    └── karing_add_direct.ps1    # универсальные DIRECT-правила (+ опциональные пресеты)
```

## Требования и ограничения

- Windows 10/11, PowerShell 5.1+ (встроенный).
- Установка Karing/zapret/игр не выполняется.
- Параметры BIOS (XMP/EXPO, FCLK, Resizable BAR, PBO/CPPC, AGESA) обычно не читаются из Windows и помечаются `UNVERIFIED`.
- Без прав администратора часть данных аудита и большинство действий этапа 2 требуют подтверждения пользователя на каждое действие.
- Сырые данные пишутся в `_pc_audit/`; отчёт в чате остаётся компактным.

## Лицензия

MIT — см. [LICENSE](LICENSE).
