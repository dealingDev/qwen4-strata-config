# TROUBLESHOOTING — грабли, проверенные на себе

## 1. Просадка ×3 — главная грабля (mmap вместо expert arena)

**Симптом:** prefill ~1300–1500 tok/s вместо ~4600–4850, decode ~38–47 вместо ~136–147 (замерено, медианы 3).

**Причина:** expert arena требует **~16.25 GiB свободной RAM на старте движка**. Если доступной меньше — движок
не копирует экспертов в RAM, а читает их из файла (`experts via mmap`, «reads the experts from the file, like --mmap-experts»).
Каскад следствий (замерено на нашей машине при available 13.92 GiB):
- резерв под vision становится **2048 MiB вместо 512**;
- expert cache **~3056 слотов вместо ~4075–4183**;
- RAM-копия экспертов 6.26 GiB;
- **0 из 984** lend-слотов покрыты;
- движок сам пишет WARNING: «prompts can read ~3x slower (#669)».

**Диагноз по логу** (`%LOCALAPPDATA%\Strata\install\strata-<model>.log`, читать через FileShare ReadWrite — см. ниже):

```powershell
$p = "$env:LOCALAPPDATA\Strata\install\strata-qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local.log"
$fs = [IO.File]::Open($p, 'Open', 'Read', 'ReadWrite'); $sr = New-Object IO.StreamReader($fs, [Text.Encoding]::UTF8)
$txt = $sr.ReadToEnd(); $sr.Close(); $fs.Close()
($txt -split "`r?`n") | Where-Object { $_ -match 'expert arena|experts via mmap|not enough RAM|expert cache \d+ slots|#669' } | Select-Object -Last 12
```

Нормальный старт: `expert arena: locked ...`, `loaded 16.25 GiB at ...`, `expert cache 40xx slots`.
Плохой старт: `not enough RAM for the expert arena ...`, `experts via mmap`.

**Лечение БЕЗ правки конфига:** закрыть фон (браузеры, мессенджеры; на нашей машине фон ел ~3+ GiB) → рестарт лаунчером
`scripts\start-strata-vision.ps1`. После лечения (замер): arena_mib 16640, expert_slots 4183.

**Операционно:**
- После ребута НЕ стартовать лаунчер сразу: фон догружается и жрёт RAM. Дать догрузиться или закрыть фон до запуска.
- Перед тяжёлой работой проверять в логе `expert arena: locked` и отсутствие `experts via mmap` (`sanity-check.ps1` делает это).
- Нюанс (наблюдается и в быстрых прогонах, не является признаком проблемы): `cudaHostRegister` всей арены FAILED,
  pinned только 30 slices (12 GiB) из 16.25 — часть арены может вытесняться под давлением памяти.
- Меньше 32 ГБ RAM — режим не проверен; 32 ГБ уже впритык (commit free доходил до 0.56 GiB из 47.17).

## 2. Два движка одновременно

Strata и llama.cpp одновременно НЕ запускать: оба берут VRAM/RAM, лаунчер Strata сам гасит llama-server.
Если нужен llama-эталон — сначала останови Strata (`strata launch --stop` + закрыть окно serve), потом llama, и наоборот.

## 3. `strata launch` сбрасывает vision-ключи

Vision-ключами (`vision.gpu`, `vision.max_tokens`) владеет setup.py: любой повторный `strata launch` перезаписывает их
своими дефолтами (на картах <24 ГБ дефолт — CPU-ридер, cap 1024). Поэтому:
- первичная настройка — один раз launch с флагами (INSTALL.md шаг 3) или setup.py;
- ежедневный запуск — только `scripts\start-strata-vision.ps1` (внутри `strata serve --config`, launch не трогает конфиг);
- лаунчер дополнительно чинит `max_tokens`/`gpu` regex'ом с бэкапом `.bak-auto`;
- если launch всё же запустили — прогнать `config\apply-config.ps1` и лаунчер заново.

## 4. Окно serve закрывается = сервер умирает

`strata serve` — foreground: умирает вместе с терминалом. Окно, которое поднял лаунчер (`-NoExit`), не закрывать.
Случай «сервер умер без следов» (ни python, ни движка, порты пустые, лог обрывается на статистике последнего запроса,
ни stopping ни crash) у нас был один раз — причина НЕ установлена. Если повторится при заведомо открытом окне:
читать лог через FileShare ReadWrite, смотреть Windows Event Log на предмет kill/краша.

## 5. `/health` показывает down на холодном старте

`/health` всегда 200 БЕЗ авторизации, когда HTTP поднят; на холодном старте порт ещё не слушает.
Одиночная проба без ретрая врёт «down» при живом сервере. В лаунчере ретрай 40×3 с (~120 с). В своих скриптах — тоже ретраи.

## 6. Лог: путь и чтение

- Путь: `%LOCALAPPDATA%\Strata\install\strata-<model>.log` (НЕ `.json.log`). Движок держит файл открытым.
- Читать: `[IO.File]::Open($p,'Open','Read','ReadWrite')` + StreamReader UTF8. `ReadAllLines`/`Get-Content` кидает IOException.

## 7. `/metrics` vs `/api/requests` — два пространства ID

- `/api/requests` (нужен `api_monitor: true` + авторизация): список newest-first, время `started_at`, usage/timings/state/http_status
  есть прямо в списке; `?id=<серверный id>` — полная запись (input, output, reasoning, response, usage, timings).
  **У стрим-записей поля `response` НЕТ** — tool_calls/finish_reason через монитор недоступны; у не-стримов — полный JSON.
  Retention 100, в памяти; 404 «request no longer retained» если id вытеснен.
- `/metrics`: без Accept — JSON; с `Accept: text/plain` или `?format=prometheus` — Prometheus exposition
  `version=0.0.4`, маркеры `# HELP/# TYPE`, имена метрик с префиксом `vllm:` (проверено замером на 0.2.28).
- **ДВА пространства ID:** один и тот же запрос имеет разные id в `/api/requests` и `/metrics`.
  Тело запроса брать ТОЛЬКО по id из `/api/requests`. `/metrics` может отдавать предыдущую строку запроса — брать по max time и сверять output_tokens с usage.

## 8. Ловушки PowerShell 5.1

- `Get-Content -Raw` ломает UTF-8 без BOM → `[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8)`;
  писать `[IO.File]::WriteAllText($p,$s,(New-Object Text.UTF8Encoding($false)))`.
- Ответ API: `Invoke-WebRequest -UseBasicParsing` + `[Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray())`;
  `Invoke-RestMethod` ломает кириллицу.
- НЕ вкладывать here-string внутрь here-string. Многострочный if/else: `} else {` в ОДНОЙ строке.
- JSON с не-ASCII отправлять байтами UTF-8.
- Многострочную логику паковать в `& { ... }`: при построчной вставке throw останавливает только свою строку.
- CIM-класс памяти слитно: `Win32_PerfFormattedData_PerfOS_Memory` (с пробелом — ошибка параметра).
- Перед тяжёлым мерить commit free: `< ~0.5 GiB` — стоп тяжёлое.
- `Start-Process -Verb RunAs -Wait` может вернуться раньше, чем elevated-процесс дописал файл → опрашивать файл-маркер.
- Нативные команды (bcdedit, git) не бросают исключение на ненулевой код → проверять `$LASTEXITCODE`.

## 9. BSOD HYPERVISOR_ERROR 0x20001 — ОПЦИОНАЛЬНО, не шаг установки

> **Предупреждение:** отключение VBS/HVCI снимает защиту ядра (Credential Guard и др.) и ломает WSL2/Hyper-V/Docker.
> Это осознанный tradeoff, а не рекомендация по умолчанию. Делай только если ловишь точно такой же BSOD и понимаешь цену.

Что было у нас (только факты): 3 BSOD `HYPERVISOR_ERROR 0x20001`, Arg1=`0x28` («internal error in the I/O MMU module»),
2 из 3 в простое. Класс совпадает с открытым issue `microsoft/WSL#40732` (0x28 IOMMU под GPU-нагрузкой, Blackwell + VBS, фикса нет).
Железо: Ryzen 7 7800X3D + RTX 5070 (Blackwell), Win11 26H2. WHEA-ошибок не было.

Что сделали: `bcdedit /set hypervisorlaunchtype off` + отключение VBS/HVCI (DeviceGuard), ребут. Docker/WSL2 не использовались.
Проверено: `HypervisorPresent False`, VBS 0/0. Load-тест после этого прошёл 12/12 (та же нагрузка, что роняла раньше).
**НЕ доказано:** что именно отключение гипервизора закрыло баг (не идеальный A/B), и idle-стабильность (2 из 3 крашей были в простое — проверяется только временем, сутки+).

Откат (вернуть защиту): включить VBS/HVCI обратно в настройках безопасности Windows + `bcdedit /set hypervisorlaunchtype auto` + ребут.
Перед любыми правками BCD делай бэкап (`bcdedit /export`) и храни его вне репо.
Если у тебя Docker/WSL2 нужны — этот путь не подходит; ищи другие причины (драйверы, BIOS, EXPO).

## 10. llama.cpp-эталон: странности бенча (не расследованы)

- 80k-таргет отсутствовал в прогоне (причина не установлена).
- На 24k/40k llama генерил 17–25 токенов вместо 128 (ранний стоп; причина не установлена).
Медианы decode при этом считались по фактическим токенам. Если повторяешь бенч — учти.

## 11. Прочее

- `strata launch --help` — справочник флагов; `strata models list` — обнаруженные run-config'и; `strata doctor` — read-only инвентарь.
- Веб-чат Strata: ключ вводится один раз (About → Settings → API key); монитор — `/api-monitor` (только при `api_monitor: true`).
- Первый vision-запрос платит ~19.6 с прогрев ридера (разово, с карты не снимается); дальше энкодер ~0.1 с.
- `--vram-elastic` сервер добавляет сам при GPU-ридере: expert-кэш ужимается под ридер и отыгрывает обратно (наблюдалось вживую: 4099→3465→4099).
