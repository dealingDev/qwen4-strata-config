# HANDOFF-public — проверенные факты (публичная версия)

Только измеренные/проверенные факты. Оценки помечены ~. Персональных данных, путей машины и дампов здесь нет.
Дата фиксации: 06.12.2026. Эталонная машина: Win11 26H2, PS 5.1, Ryzen 7 7800X3D (8c/16t), RAM 32 ГБ (31.10 видимо),
RTX 5070 12 ГБ (CUDA 13, sm_120 Blackwell), pagefile системный, плата MSI B650 GAMING PLUS WIFI, DDR5-6000 CL30 EXPO.

## Версии

- Strata app 0.2.28; Terminal/Control 0.1.75.1; `strata --version` → `strata 0.2.28 (build 0.1.75.1; python 3.12.15)`.
- Движок: `components\shapes\q4_lite\engine\0.1.75.1-windows-x86_64-cuda-cuda13\strata.exe` (установленный размер 959 630 892 Б).
  Vision-ридер: `strata-vision.exe` (один бинарь: CPU без `--gpu`, GPU с `--gpu`).
- В релизе v0.2.28 уже есть Control 0.1.75.2 — замеры ниже сделаны на 0.1.75.1.
- llama.cpp: 1.1.1-dev, build 12977, commit 1579b0254. Cline 4.1.28.

## Модель и конфиг

- unsloth/Qwen4-35B-A3B-GGUF, UD-IQ4_XS, ревизия `85a51187d937d87d799be9a10fa30732ee31432c` (пин Strata).
  3 файла: 20 516 282 464 + 11 520 258 240 + 902 822 144 = **32 939 362 848 Б (32.94 ГБ / 30.68 GiB)**.
  SHA-256 сверены локально с пинами Strata — совпали (manifest.json). Старая оценка «~34.7 GB» не подтвердилась.
- Prepared (генерируется Strata автоматически при создании custom-модели, setup.py шаг 6):
  trunk40-UD-IQ4_XS.gguf **19 922 402 432 Б (18.55 GiB)**, expert-profile-40x256.bin **81 944 Б**,
  pack **819 996 558 Б** (dense.bin 809 652 736 Б + tokenizer ~10.2 МБ + индексы). Итого ~20.74 ГБ.
  Время подготовки: «несколько минут, один раз» по исходнику; точно не замерено.
- API `http://127.0.0.1:8081/v1`, ключ `local`. Порт 8081 — CLI-override лаунчера (`strata serve --config ... --port 8081 --parallel 1`);
  в самом run-config `port: 8080` (его использует собственный .bat Strata).
- Ключи конфига: ctx 131072, kv int8, kv-resident 16384, prefill 4096, spec 2, mtp false, effort high, thinking on,
  expert-cache auto, vram-reserve-mib 512, vision.gpu true, vision.max_tokens 4096, vision.threads 8,
  sampling.temperature 0.7, aliases ["qwen4-local"], api_monitor true, drafting off.
- `--vram-elastic` сервер добавляет сам при GPU-ридере (наблюдалось: expert-кэш 4099→3465 слотов под ридер и обратно).
- Запуск только лаунчером (`strata serve --config`): `strata launch` перезаписывает vision-ключи (ими владеет setup.py).
  Окно foreground-serve не закрывать. Два движка одновременно не запускать.

## Память и просадка ×3 (замерено)

- Expert arena требует ~16.25 GiB доступной RAM на старте. При available 13.92 GiB движок ушёл в mmap
  («not enough RAM for the expert arena ... reads the experts from the file»): резерв vision 2048 вместо 512 MiB,
  expert cache ~3056 вместо ~4075–4183, RAM-копия 6.26 GiB, 0 из 984 lend-слотов, WARNING «prompts can read ~3x slower (#669)».
- Замер mmap: prefill~ 1317–1459, decode 38.5–47.4 (медианы по таргетам). Нормальный режим: prefill~ 4608–4850, decode 136.4–147.1.
- Лечение без правки конфига: закрыть фон → рестарт лаунчером. После: arena_mib 16640, expert_slots 4183.
- Нюанс и в быстрых прогонах: `cudaHostRegister` всей арены FAILED, pinned 30 slices (12 GiB) из 16.25;
  large pages refused (error 1314), 4 KB pages. Часть арены может вытесняться под давлением.
- Commit free после рестарта доходил до 0.56 GiB из 47.17; порог для тяжёлой работы ~0.5 GiB.
  Private commit strata ~30.7 GiB при WS 16.63 GiB. Фон (мессенджеры/браузеры) ел ~3+ GiB.

## Бенч (медианы 3, effort off per-request, UUID-префикс = холодный кэш, адаптивный ratio)

- Strata нормальный режим: ttft 2.37 / 5.07 / 7.12 / 14.34 с; prefill~ 4640 / 4850 / 4659 / 4608; decode 145.4 / 147.1 / 145.0 / 136.4
  (реальные pt ~11.0k / 24.6k / 33.2k / 66.1k).
- Strata HV on: ttft 2.51 / 5.63 / 7.50 / 15.15; prefill~ 4387 / 4364 / 4422 / 4363; decode 123.4 / 117.0 / 116.8 / 113.4.
- llama.cpp: ttft 25.09 / 55.42 / 76.67; prefill~ 439 / 441 / 433; decode 52.9 / 49.6 / 48.1; 80k отсутствует;
  на 24k/40k ранний стоп (17–25 токенов вместо 128) — причины не установлены.
- Отношение: prefill ~10.6–11.0×, decode ~2.75–3.01×, ttft ~10.6–10.9×. `prefill~` = pt/ttft (оценка).
- Vision: скриншот 3640×1920 → prompt_tokens 4117; GPU тёплый wall ~12.29 с (энкодер 0.09 с, decode 138.8) vs llama ~114.8 с;
  прогрев ридера ~19.6 с разово. Лог: prompt 4117 за 1103 мс (3732.3 tok/s), 1605 токенов за 12371 мс (129.7 tok/s).
- Cline агентский: decode медиана 121.0 (95.8–171.1), thinking 1–469 ток/ход, max completion 805/16384, кэш префикса до 98.9%.

## API и монитор (проверено)

- `/health` (= `/api/health`): всегда 200 без авторизации при поднятом HTTP; поля status/max_context/model/family/images/api_key/loaded/service.
- `/api/requests`: гейтится api_monitor + авторизация; список newest-first (retention 100, в памяти), время `started_at`,
  usage/timings/state/http_status в списке; `?id=` — полная запись; **у стрим-записей поля `response` НЕТ**;
  404 «request no longer retained» для вытесненных id.
- Два пространства ID: серверные (`/api/requests`) и движковые (`/metrics`) — тело запроса брать только по серверному id.
- `/metrics`: без Accept — JSON; `Accept: text/plain` или `?format=prometheus` → Prometheus exposition `version=0.0.4`,
  `# HELP/# TYPE`, префикс `vllm:` (проверено на 0.2.28).
- Веб-маршруты: `/` — чат; `/api-monitor` — монитор только при api_monitor true; `/monitor.html` и `/monitor` — 404 by design.
- Ключ в браузере вводится один раз (About → Settings → API key); query-параметра для ключа нет.
- Settings (About → Settings) — редактор ключей /config, персистентно со следующего старта, сервер сам делает .bak.
  Алиас `qwen4-local` отвечает в inference (проверено). Новый чат = свежий контекст; reused>0 — кэш системного префикса, норма.
- Лог: `%LOCALAPPDATA%\Strata\install\strata-<model>.log` (НЕ .json.log); читать FileShare ReadWrite + StreamReader UTF8.

## sm_120 (Blackwell)

Лог старта: «sm_120 (Blackwell): 12 speed switches on by default (STRATA_SM120_PERF=0 turns them off, as does
STRATA_DEFAULTS=026; a switch you set is kept; ADAPT_FETCH is on because this card has 16 GiB of memory or less,
it does not give bit-for-bit the same text, STRATA_ADAPT_FETCH=0 turns it off):
HC_UPMIX Q80_ROWS1 EXP_MODE SIDE_MIXER DEQUANT_SIDE QFUSE LFUSE PLE_COMPACT PLE_COPY_STREAM PREFILL_CPU_SHARE_NT PREFILL_NVFP4 ADAPT_FETCH».
На другой GPU набор переключателей/сборка движка другие — цифры могут отличаться.

## Стабильность и BSOD (кратко; подробности — TROUBLESHOOTING п.10)

- 3 BSOD HYPERVISOR_ERROR 0x20001, Arg1=0x28 (I/O MMU), 2 из 3 в простое; класс совпадает с открытым microsoft/WSL#40732
  (Blackwell + VBS). Гипервизор/VBS/HVCI отключены (Docker не использовался) — load-тест 12/12 после.
  **Idle-стабильность не доказана; причинная связь не доказана.** Это осознанный tradeoff, не шаг установки.
- Один случай смерти сервера без следов (всё умерло, лог обрывается на статистике) — причина не установлена.
- Health-фикс лаунчера (ретраи): холодные старты прошли, но вывод окна формально не зафиксирован.

## НЕ доказано (не утверждать без замера)

- Паритет качества с llama.cpp по дословности мелкого текста.
- Просадка декода от GPU-ридера (разброс перекрывает).
- Причина смерти сервера без следов; причины странностей llama-бенча (80k, ранний стоп).
- Что именно отключение гипервизора закрыло BSOD; idle-стабильность после отключения.
- Поведение на других GPU / меньше 32 ГБ RAM / больше 128k контекста (256k не пробовали: commit free уже у порога).

## Ловушки PS 5.1

См. TROUBLESHOOTING п.9 (UTF-8 без BOM, RawContentStream, here-string, `} else {`, CIM слитно, FileShare ReadWrite,
$LASTEXITCODE, RunAs-маркеры, commit free).
