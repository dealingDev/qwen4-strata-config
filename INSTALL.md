# INSTALL — пошагово

Все команды — готовые блоки PowerShell 5.1: вставляй и запускай. Пути-плейсхолдеры: `{MODEL_DIR}` — папка с GGUF-файлами модели,
`{REPO_DIR}` — папка этого репо, `{STRATA_HOME}` = `%LOCALAPPDATA%\Strata` (дефолт установки Strata).

**До начала:** два движка (Strata и llama.cpp) одновременно не запускать. Окно foreground-serve не закрывать — сервер умирает вместе с терминалом.

---

## Часть 1. Для человека

### Шаг 0. Проверки машины

```powershell
$PSVersionTable.PSVersion.ToString()
(Get-CimInstance Win32_OperatingSystem).Caption
[math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 2)   # GiB RAM свободно
Get-CimInstance Win32_VideoController | Select-Object Name, AdapterRAM, DriverVersion
```

Нужно: Win11 x64, PS 5.1, NVIDIA-карта с драйвером под CUDA 13 (эталон: RTX 5070 12 ГБ), ~55 ГБ свободного места
на диске под модель + prepared, RAM 32 ГБ (впритык — см. TROUBLESHOOTING про arena 16.25 GiB).

### Шаг 1. Установить Strata 0.2.28

Источник проверен: GitHub `Niko1221/Strata`, релиз `v0.2.28` (страница релиза и ассеты сверены 06.12.2026).

- Страница релиза: <https://github.com/Niko1221/Strata/releases/tag/v0.2.28>
- Установщик Windows: `Strata-0.2.28-windows-x64-setup.exe`, **104 259 262 байт**,
  SHA-256 `826fa7ee7ecf63f3fcde7a8555f033670ab85bc429a9f28d20b2f3e6e6ccf4b1` (из `SHA256SUMS.txt` релиза).
- Прямая ссылка: <https://github.com/Niko1221/Strata/releases/download/v0.2.28/Strata-0.2.28-windows-x64-setup.exe>

Запусти установщик. После установки закрой и заново открой терминал (PATH). Проверка:

```powershell
strata --version
```

Ожидается строка вида `strata 0.2.28 (build 0.1.75.1; python 3.12.15 ...)`.
Если `strata` не найден: команда лежит в `{STRATA_HOME}\terminal\current\bin\strata.cmd` — добавь папку `bin` в PATH
или используй полный путь (проверено на эталонной машине: `strata` резолвится именно туда).
Движок (`strata-q4-lite`, ~613 МБ архив) установщик НЕ содержит — его скачает `strata launch` на шаге 3
из подписанного фида (`https://github.com/Niko1221/Strata/releases/latest/download/strata-feed.json`, проверено в исходнике).
Если хочешь поставить движок вручную: ассет `strata-q4-lite-0.1.75.1-windows-x86_64-cuda-cuda13.tar.gz`
(613 451 733 байт, SHA-256 `09c07620d847c1baa2b82956fbd83fad15fd3d1831e06f42c0945c7934c5ab10`) → `strata components install-file <архив>`.
Для CUDA 12 есть отдельная сборка `cuda-cuda12` — не перепутай суффиксы.

### Шаг 2. Скачать модель (3 файла, ~32.94 ГБ)

Источник: Hugging Face `unsloth/Qwen4-35B-A3B-GGUF`, ревизия `85a51187d937d87d799be9a10fa30732ee31432c`
(ревизия, размеры и SHA-256 запинены в исходнике Strata `strata_control/qwen4_family.py`; размеры и хеши наших файлов сверены локально — совпали).

Положи все три файла в одну папку `{MODEL_DIR}` (например `D:\models\Qwen4-35B-A3B-GGUF\UD-IQ4_XS`):

| Файл | Байт | SHA-256 |
|---|---|---|
| `UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf` | 20 516 282 464 | `513d029c8c267ee07c9d6742dd9958629bb73d4046604524ce3a6734b813120c` |
| `UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf` | 11 520 258 240 | `419b93856e79a6f2338160d98d3b6b75042c57786af92c3010405b7b808dc4b4` |
| `mmproj-BF16.gguf` (корень репо) | 902 822 144 | `db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e` |

Ссылки (паттерн собран из исходника Strata: repo + pinned revision + путь):

```
https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/85a51187d937d87d799be9a10fa30732ee31432c/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf
https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/85a51187d937d87d799be9a10fa30732ee31432c/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf
https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/85a51187d937d87d799be9a10fa30732ee31432c/mmproj-BF16.gguf
```

Готовый блок скачивания (curl.exe встроен в Win11; `-C -` продолжает оборванную загрузку; подставь `{MODEL_DIR}`):

```powershell
New-Item -ItemType Directory -Force '{MODEL_DIR}' | Out-Null
$rev = '85a51187d937d87d799be9a10fa30732ee31432c'
$base = "https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/$rev"
curl.exe -L --retry 3 -C - -o '{MODEL_DIR}\Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf' "$base/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf"
curl.exe -L --retry 3 -C - -o '{MODEL_DIR}\Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf' "$base/UD-IQ4_XS/Qwen4-35B-A3B-UD-IQ4_XS-00002-of-00002.gguf"
curl.exe -L --retry 3 -C - -o '{MODEL_DIR}\mmproj-BF16.gguf' "$base/mmproj-BF16.gguf"
```

Нюанс шарда 2: это PLE-таблица, **байт-в-байт одинаковая у всех квантов** (проверено в исходнике и локальным SHA-256).
Strata при скачивании сама кладёт её под именем `Qwen4-35B-A3B-UD-Q4_K_XL-00002-of-00002.gguf`; в папке Unsloth-кванта она называется
`...UD-IQ4_XS-00002...`. `apply-config.ps1` принимает оба имени. MTP-сайдкар (`MTP/mtp-Qwen4-35B-A3B-Q8_0.gguf`) НЕ нужен: в нашем конфиге `mtp off`.

Проверка после скачивания:

```powershell
Get-ChildItem -LiteralPath '{MODEL_DIR}' | Select-Object Name, Length
Get-FileHash -Algorithm SHA256 '{MODEL_DIR}\Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf'   # сверь с таблицей (остальные аналогично)
```

### Шаг 3. Создать custom-модель — Strata САМ генерирует prepared-артефакты

**Проверено по исходнику** (`setup.py`, `install_qwen4_gguf`, шаг 6 «preparing the model for Strata»):
при создании custom-модели из папки GGUF Strata автоматически делает:

1. `tools/qwen4_split_gguf.py --gguf <shard1> --out <trunk>` → `trunk40-UD-IQ4_XS.gguf` (40-блочный trunk-view для движка;
   в исходнике: «a few minutes, one time» — **несколько минут, один раз**; точное время на нашей машине не зафиксировано).
2. `tools/iq_pack.py --gguf <trunk> --out <pack> --compat-bf16` → pack (dense.bin, tokenizer, индексы).
3. `write_uniform_profile` → `expert-profile-40x256.bin` (81 944 байт, равномерный профиль 40×256).

Куда пишутся (дефолт для своей папки, проверено по исходнику `qwen4_prepared_folder` и по нашему диску):
- trunk + profile: `{STRATA_HOME}\Strata-data\models\qwen4-35b-a3b\prepared\UD-IQ4_XS\`
- pack: `{STRATA_HOME}\Strata-data\packs\qwen4-35b-a3b-custom-<slug>\`
- твоя папка с GGUF **не меняется** (если не просить `--prepared-beside-files`).

Замеренные размеры на нашей машине: trunk **19 922 402 432 Б (18.55 GiB)**, pack **819 996 558 Б (~0.76 GiB)**,
profile **81 944 Б**. Итого prepared ~**20.74 ГБ**. Повторный запуск шаги пропускает (артефакты уже есть).

Команда (один раз; скачает движок, подготовит модель, напишет run-config и поднимет serve):

```powershell
strata launch --model-path "{MODEL_DIR}" --custom-label qwen4-ud-iq4-xs-local --vision gpu --context 128k --kv int8 --mtp off --effort high --port 8081 --api-key local --no-tui --yes
```

Флаги сверены с `strata launch --help` и исходником: `--model-path` принимает папку шардов (family/model определяются автоматически),
`--custom-label` даёт отдельный run-config `strata-qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local.json` (официальные установки не трогаются),
`--vision gpu` форсирует GPU-ридер (дефолт `on` на картах <24 ГБ выбрал бы CPU!), `--mtp off` сохраняется в конфиг (`"mtp": false`).

Дождись `model prepared` / адреса сервера, затем останови:

```powershell
strata launch --stop
```

Проверка:

```powershell
strata models list    # должна быть строка qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local ... [Custom]
Get-ChildItem "$env:LOCALAPPDATA\Strata\Strata-data\models\qwen4-35b-a3b\prepared\UD-IQ4_XS"
Get-ChildItem "$env:LOCALAPPDATA\Strata\Strata-data\packs\qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local"
```

**Запасной путь** (если автоопределение не сработало): установщик напрямую, флаги сверены с `setup.py --help`-аргументами:

```powershell
& "$env:LOCALAPPDATA\Strata\terminal\current\python\python.exe" "$env:LOCALAPPDATA\Strata\terminal\current\setup.py" --gguf-dir "{MODEL_DIR}" --family qwen4-35b-a3b --model UD-IQ4_XS --custom-label qwen4-ud-iq4-xs-local --vision gpu --vision-tokens 4096 --context 131072 --kv int8 --mtp off --effort high --yes --no-start
```

### Шаг 4. Применить наш конфиг

**Про «импорт» run-config JSON — проверено по исходнику:** отдельной команды/эндпоинта/UI «import config» в Strata нет.
Механизмы такие: (а) `strata serve --config <любой путь к JSON>` — сервер читает конфиг прямо из файла;
(б) run-config'и обнаруживаются из папки `{STRATA_HOME}\install` (`strata_control/discovery.py`, `strata models list` — проверено вживую).
Поэтому «импорт» = положить правильный JSON в `install\` и стартовать serve с ним. Это и делает наш скрипт:

```powershell
& '{REPO_DIR}\config\apply-config.ps1' -ModelDir '{MODEL_DIR}'
```

Что делает: подставляет локальные пути в `run-config.template.json`, проверяет наличие всех артефактов,
**бэкапит существующий конфиг** в `.bak-pre-apply-<timestamp>`, пишет UTF-8 без BOM.
Откат: `& '{REPO_DIR}\config\apply-config.ps1' -ModelDir '{MODEL_DIR}' -Rollback` (вернёт свежайший бэкап).
Предпросмотр без записи: добавь `-WhatIf`.

Что наш конфиг добавляет поверх дефолтов launch: `vision.max_tokens 4096` (у `strata launch` флага токенов нет; дефолты
setup.py — 1024 для GPU-ридера и 300 для CPU-ридера, зачем именно 4096 — TROUBLESHOOTING п.3),
алиас `qwen4-local`, `api_monitor true`, `--kv-resident 16384`, `--spec 2`, `--prefill 4096`, `--vram-reserve-mib 512`, `sampling.temperature 0.7`.

Допущение (проверено на эталонной машине): data-folder Strata — дефолтный `{STRATA_HOME}\Strata-data`.
Если ты менял папку данных в приложении, prepared/pack лежат в другом месте — `apply-config.ps1` об этом скажет
(не найдёт артефакты); верни дефолт или поправь пути в шаблоне под свою установку.

### Шаг 5. Ежедневный запуск

```powershell
& '{REPO_DIR}\scripts\start-strata-vision.ps1'
```

Что делает: чинит vision-ключи, гасит чужие движки, поднимает serve в новом окне, ждёт движок и `/health` (шаги — ниже). **Окно serve не закрывать.**

После ребута: дай фону догрузиться или закрой его ДО запуска — иначе arena не влезет в RAM и будет просадка ×3 (TROUBLESHOOTING).

**Как работает лаунчер (внутренняя механика).** Порядок ровно как в `scripts\start-strata-vision.ps1`:

1. Проверяет run-конфиг (`Test-Path`; нет — выход с подсказкой прогонять `config\apply-config.ps1`) и мерит свободную RAM:
   `< 16.25 GiB` — предупреждение, что движок может уйти в mmap и читать промпты ~×3 медленнее (TROUBLESHOOTING п.1).
2. Правляет конфиг regex'ом: `"gpu": false` → `true` и `"max_tokens": <число>` → `4096` (параметр `-VisionMaxTokens`).
   Это «любое число → 4096», а не «1024 → 4096»: после `strata launch` в `max_tokens` стоит дефолт setup.py
   (`VISION` в setup.py: 1024 для GPU-ридера, 300 для CPU-ридера). Regex не привязан к блоку `vision` — он ищет ключ
   `"gpu"` по всему файлу; в нашем конфиге под замену попадает только `vision.gpu` (верхнеуровневый `"gpu": 0` — число,
   `"gpus_asked"` не совпадает из-за закрывающей кавычки).
3. Если файл изменился — сохраняет бэкап `.bak-auto` и пишет новый конфиг (UTF-8 без BOM).
4. Гасит всё, что мешает: `llama-server` и процессы `strata` / `strata-vision` / `strata-q4-lite` — по имени, независимо
   от порта; отдельно — владельца порта 8081; плюс `strata launch --stop`.
5. Поднимает `serve-vision.ps1` в **новом окне** (`powershell -NoExit`): внутри `strata serve --config <файл> --host
   127.0.0.1 --port 8081 --parallel 1`, ключ — через `STRATA_API_KEY`.
6. Ждёт загрузку движка (процесс `strata`/`strata-q4-lite` с рабочим набором > 12 ГБ, 120 проб × 3 с), потом пробует
   `/health` с ретраями (40 × 3 с).

**Важно:** окно serve **нельзя закрывать** — `strata serve` это foreground-процесс, сервер умирает вместе с терминалом
(TROUBLESHOOTING п.5). Лаунчер и поднимает его отдельным окном, чтобы окно случайно не закрылось вместе с установочной
сессией.

**Почему не `strata launch`?**
- `strata launch` прогоняет setup.py (`launch/runner.py`: «the model comes from setup.py in the app's own installer
  mode»), а `vision` и `gpu` входят в `SETUP_KEYS` — «the run config's keys setup writes itself (and rewrites on every
  setup run)». Значит vision-ключи возвращаются к дефолтам: на картах < ~23.5 ГБ (`IMAGES_GPU_ENCODER_MIN_VRAM_GB`)
  `--vision yes` даёт CPU-ридер с cap 300 (у GPU-ридера дефолт 1024; наш конфиг поднимает до 4096 — TROUBLESHOOTING п.3);
- `strata serve --config` при старте конфиг только читает; единственная запись в run-config со стороны serve — это
  `POST /config` из панели Settings (она трогает лишь 18 своих ключей, vision не трогает; TROUBLESHOOTING п.4);
- разница: `launch` = setup + serve, `serve` = только serve.

### Шаг 6. Проверка

```powershell
& '{REPO_DIR}\scripts\sanity-check.ps1'
```

Ожидается `PASS`: /health ok+loaded, алиас `qwen4-local` в /v1/models, короткий inference отвечает,
в логе последнего старта есть `expert arena: locked` и НЕТ `experts via mmap`, commit free ≥ ~0.5 GiB.

### Шаг 7. Cline

См. [`cline.md`](cline.md): API Provider **OpenAI Compatible**, Base URL `http://127.0.0.1:8081/v1`, API Key `local`,
Model `qwen4-local`, Context Window 131072, Max Output Tokens 16384.

### Шаг 8. Бенч (опционально)

См. [`BENCH.md`](BENCH.md). Корпус в репо не лежит — генерируется `bench/build_corpus.py` из исходников твоей установки Strata.

---

## Часть 2. Для агента

Дай агенту файл [`AGENT-PROMPT.md`](AGENT-PROMPT.md) целиком — он самодостаточный: плейсхолдеры путей, порядок шагов,
проверки после каждого шага, ловушки PS 5.1 и запреты. Краткий чеклист:

1. Шаг 0–1: проверки машины, `strata --version` = 0.2.28.
2. Шаг 2: 3 файла в `{MODEL_DIR}`, размеры/хеши по таблице.
3. Шаг 3: `strata launch --model-path ...` (один раз) → `strata launch --stop` → `strata models list` + prepared-папки на месте.
4. Шаг 4: `apply-config.ps1 -ModelDir ...` (с бэкапом).
5. Шаг 5: `start-strata-vision.ps1`, окно serve не закрывать.
6. Шаг 6: `sanity-check.ps1` = PASS, в логе `expert arena: locked`, нет `experts via mmap`.
7. Не запускать два движка; не запускать `strata launch` повторно без нужды (перезапишет vision-ключи); не качать модель заново, если файлы уже есть.
