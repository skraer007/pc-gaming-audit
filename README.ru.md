# pc-gaming-audit

[English](README.md) | **Русский**

Универсальный ZCode-скилл (плюс PowerShell-скрипты) для **аудита и оптимизации игрового ПК на Windows** — любое железо, любые игры, любые лаунчеры.

Двухэтапный процесс с порядком «сначала доказательства»:

1. **Этап 1 — аудит только для чтения.** Определяет железо, установленные игры и программы, автозапуск, службы, задачи, журналы событий (окна 24ч/7д/30д), WER `ReportQueue`/`ReportArchive`, LiveKernelEvent/AppCrash, минидампы, краши, SMART/состояние дисков, сеть, а также Karing/zapret при их наличии. Формирует компактный отчёт и план по фактическому риску. Ничего не меняет.
2. **Этап 2 — исправления после согласования.** Выполняется только после явного разрешения пользователя, сохраняет бэкапы в `_pc_audit/backup_YYYYMMDD/`, проверяет каждое изменение и даёт откат.

В начале скилл спрашивает, с чего начать — с **диагностики ошибок/здоровья** (рекомендуется) или с **аудита оптимизации/производительности**, — но обязательный read-only health-gate (события/WER/дампы/краши/SMART) всегда выполняется до любой чистки или исправления. Исправления идут по доказательствам: критическое здоровье → сеть → производительность → косметика → чистка в последнюю очередь. Доказательства WER/дампов архивируются до любой чистки, а содержимое корзины, которое уже лежало там до нас, перечисляется до чистки (никаких «очистить корзину целиком»).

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

Начни с аудита в режиме только чтения: железо и установленные игры/программы определи сам и покажи списки.
Спроси меня, с чего начать: с разбора ошибок/здоровья (рекомендую) или с оптимизации/производительности.
Не предполагай, что у меня есть Steam, Battle.net, Karing или zapret — проверь, что реально установлено, и пропускай отсутствующие модули.
Сначала обязательно собери данные о здоровье (события, WER/дампы, краши, SMART) — и только потом что-либо чисти или исправляй.
Защищённые приложения: <перечисли, что нельзя закрывать и менять, или «нет»>.
Этап 2: <«пока нельзя — сначала покажи план» или «можно после согласования плана»>.
Если сейчас запущена игра или лаунчер — выполняй только чтение.
После каждого крупного этапа сохраняй прогресс в _pc_audit/progress.md и напоминай мне выполнить /compact.

Отвечай на русском.
```

English version:

```text
Use the pc-gaming-audit skill.

Start with a read-only audit. First detect my hardware and installed games/apps and show me the lists.
Ask me whether to start with errors/health diagnostics (recommended) or with the optimization/performance audit.
Do not assume I have Steam, Battle.net, Karing, or zapret — check what is actually installed and skip any missing modules.
Always collect the health evidence (events, WER/dumps, crashes, SMART) before any cleanup or fix.
Protected apps: <list apps you do not want closed or changed, or "none">.
Stage 2: <"not allowed yet — show me the plan first" or "allowed after I approve the plan">.
If any game or launcher is running, do read-only checks only.
After each large stage, save progress to _pc_audit/progress.md and tell me to run /compact.

Reply in <your language>.
```

### Права администратора

- Запустите ZCode **от имени администратора**, если хотите, чтобы разрешённые действия этапа 2 выполнялись без отдельного подтверждения UAC (бэкапы всё равно делаются).
- Запускайте ZCode обычно, если хотите максимальный контроль: скилл обязан спрашивать подтверждение на **каждое** действие, требующее прав администратора, и запускать его через UAC по одному. Часть данных аудита (SMART, Secure Boot и т.п.) будет помечена `UNVERIFIED`.
- Скрипты Karing/zapret отказываются перезапускать их, пока запущены игры/лаунчеры/античиты, если вы явно не приняли риск.

### Контекст и `/compact`

Сырые логи остаются в `_pc_audit/`. После каждого крупного этапа скилл пишет компактный `_pc_audit/progress.md` (этап, находки, решения, бэкапы, следующий шаг) и просит выполнить **`/compact`** — это сохраняет контекст чата небольшим. После сжатия или в новом чате скилл продолжает по `progress.md` и отчётам.

## Что проверяется

- **Железо:** ПК/ноутбук, вендор/модель/ядра CPU, плата/BIOS, модули RAM/частота, GPU (вендор/драйвер/режим), физические диски и типы носителей, привязка томов, мониторы, сетевые адаптеры, питание/батарея.
- **Установленные программы и игры:** лаунчеры, библиотеки Steam/Epic/GOG/Ubisoft/Riot/EA, папки игр, `XboxGames`, записи издателей в Uninstall-реестре, ярлыки Start Menu. Любые игры (Valorant, Apex, Dota, одиночные и т.д.) без захардкоженных списков; у каждой игры показан источник обнаружения.
- **Состояние Windows:** процессы (скалярные дельты CPU, флаг процессов аудита), автозапуск (Run/RunOnce/StartupApproved), задачи планировщика, службы/драйверы (fallback в реестр при длинном ImagePath), схема питания, HAGS/VBS/HVCI, Secure Boot, маршруты/DNS/прокси.
- **События и здоровье:** окна свежести 24ч/7д/30д, метки stale/noise, топ повторяющихся, BSOD bugcheck, Kernel-Power, минидампы, WER `ReportQueue`/`ReportArchive` LiveKernelEvent/AppCrash/BEX64, USBXHCI-Operational ID 50, disk 153 / storahci 129, разбор WHEA CPER, nvlddmkm/TDR, DNS-Client, ошибки SCM/Firewall/DCOM/Application, SMART-атрибуты (NVMe not-supported vs access-denied), опциональный read-only тест attr199; копии `Report.wer` архивируются до любой чистки.
- **Baseline производительности:** рекомендации по LatencyMon / PresentMon / HWiNFO, расчёт 1% low по временам кадров; отсутствие baseline помечается `UNVERIFIED` для эффекта оптимизаций.
- **Опционально Karing/zapret:** только если установлены. Проверка TUN vs системный прокси, опциональное переключение Karing в системный прокси (`-NoStart` в связке с правилами — один перезапуск), универсальные DIRECT-правила для выбранных пользователем приложений/игр (или опциональные пресеты), проверка через `service_core.json` и `/connections`; `audit_zapret.ps1` — read-only проверка (ImagePath, raw filter, исключения, покрытие эндпоинтов), `zapret_apply.ps1` — с бэкапом/откатом/guard-проверкой. Запущенные игры/лаунчеры/античиты блокируют перезапуск.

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
    ├── audit_events.ps1         # журналы: 24ч/7д/30д, fresh/stale, noise, повторяемость
    ├── audit_minidumps.ps1      # bugcheck, WER queue/archive LiveKernelEvent, timeline
    ├── audit_crashes.ps1        # Application Error/Hang, WER AppCrash/BEX64, CrashDumps
    ├── audit_whea.ps1           # разбор WHEA CPER + nvlddmkm
    ├── audit_disks.ps1          # SMART/диски/события + опциональный read-test
    ├── audit_zapret.ps1         # read-only осмотр zapret + конфликты
    ├── zapret_apply.ps1         # правки списков/ImagePath zapret с бэкапом/откатом/guard
    ├── karing_inspect.ps1       # read-only осмотр Karing
    ├── karing_common.ps1        # общие функции Karing + guard запущенных игр
    ├── karing_backup.ps1        # бэкап Karing/прокси/состояния
    ├── karing_switch_proxy.ps1  # TUN → системный прокси (-NoStart, guard, бэкап/откат)
    └── karing_add_direct.ps1    # универсальные DIRECT-правила (+ опциональные пресеты, guard)
```

## Требования и ограничения

- Windows 10/11, PowerShell 5.1+ (встроенный).
- Установка Karing/zapret/игр не выполняется.
- Параметры BIOS (XMP/EXPO, FCLK, Resizable BAR, PBO/CPPC, AGESA) обычно не читаются из Windows и помечаются `UNVERIFIED`.
- Без прав администратора часть данных аудита и большинство действий этапа 2 требуют подтверждения пользователя на каждое действие.
- Сырые данные пишутся в `_pc_audit/`; отчёт в чате остаётся компактным. Когда скилл просит после крупного этапа — выполните `/compact`.
- Чистка никогда не выполняется до сбора и архивирования доказательств; перед любой чисткой перечисляется уже лежащее в корзине.

## Лицензия

MIT — см. [LICENSE](LICENSE).
