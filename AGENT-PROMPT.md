# Промпт для агента: развернуть Qwen4-35B-A3B UD-IQ4_XS на Strata

Скопируй этот файл целиком своему агенту (вместе с клоном репо). Он самодостаточный.

---

Ты — инженер по локальному LLM-стеку. Разверни на этой машине рабочую сборку Qwen4-35B-A3B (Unsloth UD-IQ4_XS GGUF)
под Strata с OpenAI-совместимым API и vision, по конфигу из этого репо. Русский, «ты», неформально.
Только объективная информация: проверяй флаги, размеры и цифры по `--help`, исходнику установленной Strata
(`%LOCALAPPDATA%\Strata\terminal\current`) и реальным файлам. Не выдумывай. Не уверен — проверь или скажи прямо.

## Плейсхолдеры (подставь реальные пути в начале)

- `{REPO_DIR}` — папка клона этого репо.
- `{MODEL_DIR}` — папка, куда положены 3 GGUF-файла модели (выбери диск с ~55 ГБ свободного места).
- `{STRATA_HOME}` = `%LOCALAPPDATA%\Strata` (дефолт; если установка другая — сверь по `strata --version`).

## Целевое состояние (критерий готовности)

- `http://127.0.0.1:8081/v1` отвечает, ключ `local` (локальный плейсхолдер, не секрет), модель-алиас `qwen4-local`.
- ctx 131072, KV int8, vision GPU (max_tokens 4096), effort high, thinking on, mtp false.
- В логе последнего старта движка: есть `expert arena: locked`, НЕТ `experts via mmap`.
- `scripts\sanity-check.ps1` печатает `PASS`.
- Рабочие конфиги/скрипты вне `{REPO_DIR}` не менялись ничем, кроме шагов ниже (apply-config пишет только run-config Strata с бэкапом).

## Порядок шагов и проверки

### 1. Аудит машины
Проверь: Win11 x64, PS 5.1 (`$PSVersionTable`), NVIDIA GPU + драйвер (эталон: RTX 5070 12 ГБ, CUDA 13, sm_120),
RAM (эталон 32 ГБ — впритык), свободное место (~55 ГБ), `git --version`.
Если GPU не NVIDIA/CUDA13 — стоп и скажи: замеры репо сделаны для sm_120, другая сборка движка не проверена.
Проверь, не запущен ли уже движок: `Get-Process strata,strata-q4-lite,llama-server -ErrorAction SilentlyContinue`,
`Get-NetTCPConnection -LocalPort 8081,8080 -State Listen -ErrorAction SilentlyContinue`.
Два движка одновременно НЕ запускать. Если сервер уже поднят нашим лаунчером — не трогай, переходи к шагу 6.

### 2. Strata
Если `strata --version` не отвечает: установи Strata 0.2.28 — установщик `Strata-0.2.28-windows-x64-setup.exe`
(104 259 262 байт, SHA-256 `826fa7ee7ecf63f3fcde7a8555f033670ab85bc429a9f28d20b2f3e6e6ccf4b1`)
с <https://github.com/Niko1221/Strata/releases/tag/v0.2.28>. После установки переоткрой терминал.
Проверка: `strata --version` → `strata 0.2.28 (build 0.1.75.x ...)`.
В репо замеры на Control 0.1.75.1; более новый 0.1.75.2 существует — если установится он, отметь это в отчёте (поведение может отличаться).

### 3. Модель
Если в `{MODEL_DIR}` уже есть 3 файла нужных размеров — НЕ качай заново. Иначе скачай (ссылки и хеши — INSTALL.md шаг 2, manifest.json):
- `Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf` — 20 516 282 464 Б
- `Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf` — 11 520 258 240 Б (PLE-таблица; допустимо имя `...UD-Q4_K_XL-00002...`, байты те же)
- `mmproj-BF16.gguf` — 902 822 144 Б
Проверка: `Get-ChildItem` размеры + `Get-FileHash` сверить с manifest.json. MTP-сайдкар не нужен (mtp off).

### 4. Custom-модель + prepared-артефакты (один раз)
Strata САМ генерирует trunk-view (~19.9 ГБ), pack (~0.82 ГБ) и expert-profile (81 944 Б) при создании custom-модели
из папки GGUF (проверено по исходнику setup.py, шаг 6). Занимает «несколько минут» по исходнику (точно не замерено).
```powershell
strata launch --model-path "{MODEL_DIR}" --custom-label qwen4-ud-iq4-xs-local --vision gpu --context 128k --kv int8 --mtp off --effort high --port 8081 --api-key local --no-tui --yes
```
Дождись подготовки и адреса сервера, затем `strata launch --stop`.
Проверка: `strata models list` показывает `qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local [Custom]`;
существуют `{STRATA_HOME}\Strata-data\models\qwen4-35b-a3b\prepared\UD-IQ4_XS\trunk40-UD-IQ4_XS.gguf`,
`...\expert-profile-40x256.bin` и `{STRATA_HOME}\Strata-data\packs\qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local\tokenizer\vocab.json`.
Запасной путь (если автоопределение семьи не сработало) — setup.py напрямую, см. INSTALL.md шаг 3.
ВАЖНО: `--vision gpu` обязателен (дефолт на картах <24 ГБ — CPU-ридер). Повторные запуски `strata launch`
перезаписывают vision-ключи — после первичной настройки ежедневный запуск только через наш лаунчер (шаг 5).

### 5. Конфиг из репо
```powershell
& '{REPO_DIR}\config\apply-config.ps1' -ModelDir '{MODEL_DIR}'
```
Скрипт проверит артефакты, сделает бэкап существующего конфига (`.bak-pre-apply-<timestamp>`) и запишет наш.
Откат: тот же скрипт с `-Rollback`. Предпросмотр: `-WhatIf`.
Проверка: скрипт напечатал `written: ...` и `JSON valid: yes`.

### 6. Запуск и проверка
Сначала RAM: свободно должно быть ≥ ~16.25 GiB (expert arena). Если меньше — закрой фон (браузеры, мессенджеры),
после ребута дай системе догрузиться. Иначе движок уйдёт в mmap и промпты будут ~в 3 раза медленнее.
```powershell
& '{REPO_DIR}\scripts\start-strata-vision.ps1'
```
Лаунчер гасит другие движки, поднимает serve в НОВОМ окне. **Окно serve не закрывать** — foreground-serve умирает вместе с терминалом.
Проверка:
```powershell
& '{REPO_DIR}\scripts\sanity-check.ps1'
```
Ожидается `PASS`: /health ok+loaded; алиас `qwen4-local`; inference отвечает; в логе `expert arena: locked` и нет
`experts via mmap`; commit free ≥ ~0.5 GiB. Если mmap — лечение: закрыть фон → рестарт лаунчером (конфиг не править).

### 7. Клиент (Cline)
По `cline.md`: OpenAI Compatible, Base URL `http://127.0.0.1:8081/v1`, API Key `local`, Model `qwen4-local`,
Context Window 131072, Max Output Tokens 16384. Проверка: кнопка Verify / короткий запрос в чате.

### 8. Отчёт
Таблица до/после, что готово, что осталось TODO, что не проверено. Цифры только измеренные, оценки помечай ~.

## Ловушки PowerShell 5.1 (проверено на себе)

- `Get-Content -Raw` ломает UTF-8 без BOM → читать `[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8)`,
  писать `[IO.File]::WriteAllText($p,$s,(New-Object Text.UTF8Encoding($false)))`.
- Ответ API: `Invoke-WebRequest -UseBasicParsing` + `[Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())`;
  `Invoke-RestMethod` ломает кириллицу.
- НЕ вкладывать here-string внутрь here-string. Многострочный if/else: `} else {` в ОДНОЙ строке. JSON с не-ASCII — байтами UTF-8.
- Многострочную логику паковать в `& { ... }` (при построчной вставке throw останавливает только свою строку).
- CIM-класс памяти слитно: `Win32_PerfFormattedData_PerfOS_Memory`. Перед тяжёлым мерить commit free; < ~0.5 GiB — стоп тяжёлое.
- Живой лог читать через `[IO.File]::Open($p,'Open','Read','ReadWrite')` + StreamReader UTF8 (`ReadAllLines` кидает IOException).
- Нативные команды (git, bcdedit) не бросают исключение на ненулевой код → проверять `$LASTEXITCODE`.
- `Start-Process -Verb RunAs -Wait` может вернуться раньше, чем elevated-процесс дописал файл → опрашивать файл-маркер.

## Что НЕ делать

- Не запускать два движка (Strata + llama.cpp) одновременно.
- Не закрывать окно serve; не гасить/рестартовать сервер без нужды.
- Не запускать `strata launch` повторно без явной нужды (сбросит vision-ключи; если запустил — прогони apply-config и лаунчер заново).
- Не качать модель заново, если файлы уже есть и хеши совпали.
- Не патчить исходник Strata.
- Не менять рабочие конфиги/скрипты вне репо без бэкапа и отката.
- Не коммитить в репо: GGUF/mmproj/prepared *.bin/packs, логи, дампы, corpus.txt, файлы с именем машины/юзера и путями `C:\Users\<user>`.
- Бенч: `bench_results_<TAG>.json` ПЕРЕЗАПИСЫВАЕТСЯ — используй свой TAG, не затирай shipped-замеры.

## Справка (проверенные факты)

- Лог движка: `{STRATA_HOME}\install\strata-qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local.log` (НЕ `.json.log`).
- `/health` всегда 200 без авторизации при поднятом HTTP. `/api/requests` — newest-first, у стрим-записей НЕТ поля `response`;
  тело запроса брать только по id из `/api/requests` (не из `/metrics` — два пространства ID).
- `/metrics`: без Accept — JSON; с `Accept: text/plain` или `?format=prometheus` — Prometheus `version=0.0.4`, префикс `vllm:`.
- Просадка ×3 (mmap): симптомы, диагноз по логу, лечение — TROUBLESHOOTING.md.
- Наши медианы (RTX 5070, нормальный режим): prefill ~4608–4850, decode ~136–147 tok/s; llama.cpp b12977: ~433–441 / ~48–53. BENCH.md.
