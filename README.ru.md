# pc-gaming-audit

[English](README.md) | **Русский**

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Platform: Windows 10/11](https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D4)](https://www.microsoft.com/windows)
[![PowerShell 5.1+](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE)](https://learn.microsoft.com/powershell/)
[![Latest release](https://img.shields.io/github/v/release/skraer007/pc-gaming-audit)](https://github.com/skraer007/pc-gaming-audit/releases/latest)
[![GitHub stars](https://img.shields.io/github/stars/skraer007/pc-gaming-audit?style=social)](https://github.com/skraer007/pc-gaming-audit/stargazers)

Универсальный ZCode-скилл (плюс PowerShell-скрипты) для **аудита и оптимизации игрового ПК на Windows** — любое железо, любые игры, любые лаунчеры.

Двухэтапный процесс с финальными тестами в конце и порядком «сначала доказательства»:

1. **Этап 1 — аудит только для чтения.** Определяет железо, установленные игры и программы, автозапуск, службы, задачи, журналы событий (окна 24ч/7д/30д), WER `ReportQueue`/`ReportArchive`, LiveKernelEvent/AppCrash, минидампы, краши, SMART/состояние дисков, драйверы, сеть, а также Karing/zapret при их наличии. Формирует компактный отчёт и план по фактическому риску. Ничего не меняет.
2. **Этап 2 — исправления после согласования.** Выполняется только после явного разрешения пользователя, сохраняет бэкапы в `_pc_audit/backup_YYYYMMDD/`, проверяет каждое изменение и даёт откат. Обновление драйверов делается безопасно: установщик скачивается с официальной страницы производителя в `_pc_audit/drivers/` и снабжается простой инструкцией; пользователь ставит его сам и перезагружает ПК, либо ИИ запускает тихую установку только по явному согласию (некоторые установщики всё равно показывают окно). Откат через «Диспетчер устройств» объясняется простыми словами.
3. **Финальные тесты (в конце).** После подготовки базы скилл скачивает HWiNFO (температуры/частоты/вентиляторы), PresentMon (средний FPS, 1% low, фризы) и LatencyMon (задержки драйверов/системы) в `_pc_audit/tools/`, даёт простые пошаговые инструкции, а затем анализирует логи пользователя (`hwinfo.csv`, `presentmon.csv`, `latencymon.txt`). Настоящий инпут-лаг «клик → экран» эти программы не измеряют — он помечается `UNVERIFIED`; LatencyMon показывает только задержки драйверов/системы.

Скилл объясняет всё **простым языком для чайников**: не предполагает знания PowerShell, драйверов, BIOS или реестра; технические слова поясняет бытовыми словами, а где нужно действие — даёт точные шаги «куда нажать».

В начале скилл спрашивает, с чего начать — с **диагностики ошибок/здоровья** (рекомендуется) или с **аудита оптимизации/производительности**, — но обязательный read-only health-gate (события/WER/дампы/краши/SMART/драйверы) всегда выполняется до любой чистки или исправления. Исправления идут по доказательствам: критическое здоровье и драйверы → сеть → производительность → косметика → чистка в последнюю очередь. Доказательства WER/дампов архивируются до любой чистки, а содержимое корзины, которое уже лежало там до нас, перечисляется до чистки (никаких «очистить корзину целиком»).

Никакие игры, лаунчеры, вендоры GPU, раскладка дисков или VPN/прокси-инструменты не предполагаются заранее. Если поддерживаемый опциональный инструмент не установлен — его шаги пропускаются.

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
Не предполагай заранее, какие у меня лаунчеры, игры, VPN/прокси-инструменты или сетевые утилиты установлены — определи это сам и пропускай отсутствующие модули.
Сначала обязательно собери данные о здоровье (события, WER/дампы, краши, SMART, драйверы) — и только потом что-либо чисти или исправляй.
Для драйверов: скачай установщик в папку и объясни, как установить и перезагрузиться; не ставь тихо без моего явного согласия.
Тесты HWiNFO/PresentMon/LatencyMon сделай в конце, когда база подготовлена: скачай программы, дай простую инструкцию, потом проанализируй логи.
Объясняй всё простыми словами для полного чайника — я могу не знать, что такое PowerShell, драйверы или BIOS.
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
Do not assume which launchers, games, VPN/proxy tools, or network utilities I have — detect what is actually installed and skip any missing modules.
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
- **Драйверы:** проблемные устройства (драйвер не установлен / ошибка устройства; отключённые — только на обзор), версия/дата драйвера видеокарты, ключевые сторонние драйверы, флаги «стандартный/старый», официальные страницы производителей; помощник `prepare_driver_update.ps1` скачивает установщик в `_pc_audit/drivers/`, проверяет подпись/хеш, пишет простую инструкцию, а устанавливает только с `-Install` (тихий режим — по явному согласию).
- **События и здоровье:** окна свежести 24ч/7д/30д, метки stale/noise, топ повторяющихся, BSOD bugcheck, Kernel-Power, минидампы, WER `ReportQueue`/`ReportArchive` LiveKernelEvent/AppCrash/BEX64, USBXHCI-Operational ID 50, disk 153 / storahci 129, разбор WHEA CPER, nvlddmkm/TDR, DNS-Client, ошибки SCM/Firewall/DCOM/Application, SMART-атрибуты (NVMe not-supported vs access-denied), опциональный read-only тест attr199; копии `Report.wer` архивируются до любой чистки.
- **Финальные тесты (в конце):** `prepare_test_tools.ps1` скачивает HWiNFO portable, PresentMon и установщик LatencyMon в `_pc_audit/tools/` с манифестом подписей/хешей и инструкцией для чайника; пользователь играет 10–15 минут и сохраняет логи; `analyze_hwinfo_log.ps1`, `analyze_presentmon_log.ps1`, `analyze_latencymon_log.ps1` дают сводку по температурам/частотам, среднему FPS/1% low/фризам и задержкам DPC/ISR. Настоящий инпут-лаг «клик → экран» остаётся `UNVERIFIED`.
- **Опционально Karing/zapret:** только если установлены. Проверка TUN vs системный прокси, опциональное переключение Karing в системный прокси (`-NoStart` в связке с правилами — один перезапуск), универсальные DIRECT-правила для выбранных пользователем приложений/игр (или опциональные пресеты), проверка через `service_core.json` и `/connections`; `audit_zapret.ps1` — read-only проверка (ImagePath, raw filter, исключения, покрытие эндпоинтов), `zapret_apply.ps1` — с бэкапом/откатом/guard-проверкой. Запущенные игры/лаунчеры/античиты блокируют перезапуск.

## Структура репозитория

```text
pc-gaming-audit/
├── SKILL.md                     # основной скилл / промт
├── README.md                    # English quick start
├── README.ru.md                 # русский quick start (этот файл)
├── CONTRIBUTING.md              # правила участия
├── CHANGELOG.md                 # история релизов
├── LICENSE                      # MIT
├── .github/ISSUE_TEMPLATE/      # шаблоны bug report / feature request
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
    ├── audit_drivers.ps1        # проблемные устройства, драйвер GPU/ключевые, флаги старых/стандартных
    ├── prepare_driver_update.ps1 # скачать драйвер в _pc_audit/drivers/, инструкция, опционально -Install/-Silent
    ├── prepare_test_tools.ps1   # скачать HWiNFO/PresentMon/LatencyMon + простая инструкция тестов
    ├── analyze_hwinfo_log.ps1   # HWiNFO CSV: температуры/частоты/питание/вентиляторы/троттлинг
    ├── analyze_presentmon_log.ps1 # PresentMon CSV: средний FPS, 1% low, 0.1% low, фризы
    ├── analyze_latencymon_log.ps1 # отчёт LatencyMon: DPC/ISR/латентность, pagefaults, драйверы
    ├── verify_report.ps1        # самопроверка: IP/версии в отчёте должны быть в сырых файлах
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
- Драйверы: только с официальных сайтов производителей; по умолчанию — скачивание в папку и установка вручную; тихая установка только по явному согласию и может всё равно показать окно; BIOS тихо не обновляется.
- Финальные тестовые программы скачиваются, но не запускаются автоматически — их запускает пользователь. HWiNFO/PresentMon/LatencyMon не измеряют настоящий инпут-лаг «клик → экран».

## Лицензия

MIT — см. [LICENSE](LICENSE).
