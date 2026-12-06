# BENCH — методика, наши медианы, как повторить

## Методика

Скрипт `bench/bench_both.py` (параметризованная копия рабочего):
- argv: `BASE` (без `/v1`, дефолт `http://127.0.0.1:8081`), `RUNS` (дефолт 3), `TAG` (дефолт `strata`),
  `CORPUS` (дефолт `corpus.txt` рядом со скриптом), `OUTDIR` (дефолт папка скрипта).
- Таргеты 10k / 24k / 40k / 80k токенов промпта; ответ 128 токенов (`max_tokens`), `temperature 0`,
  **`reasoning_effort: "off"` per-request** (серверный effort high не мешает), стрим с `include_usage`.
- **Холодный кэш:** каждый промпт начинается с UUID-префикса `bench-<uuid> d<target> r<run>` — префикс-кэш не переиспользуется между прогонами.
- **Адаптивный ratio:** скрипт подстраивает длину текста под фактические токены (`ratio = need / pt`),
  поэтому реальные pt отличаются от номиналов: у нас ~11.0k / 24.6k / 33.2k / 66.1k.
- Метрики: `ttft` (до первого content-токена), `decode = (ct-1)/(last-first)`, **`prefill~ = pt/ttft` — ОЦЕНКА, не чистый prefill**
  (в ttft входит очередь/деток и т.п.). Медианы по 3 прогонам.
- Пишет `bench_results_<TAG>.json` и **ПЕРЕЗАПИСЫВАЕТ** его при каждом запуске. Используй свой TAG (например `strata-mybox`),
  чтобы не затереть shipped-замеры (они в git, новые локальные результаты gitignored).

Корпус: `bench/build_corpus.py` — ASCII-текст из исходников Strata твоей установки (`strata_cli`, `strata_control`, `serve`),
обрезка до 600 000 символов. **corpus.txt в репо НЕ лежит** (наш корпус содержал локальные пути из логов llama-сервера).
Важно для сравнимости: наши замеры сделаны на корпусе, который дополнительно включал логи llama-сервера и заметки сессий
эталонной машины. Твой регенерированный корпус будет другим → абсолютные цифры не строго сравнимы между машинами.
Сравнивай **отношение Strata/llama.cpp на одном корпусе на своей машине**.

Python: системный 3.x или bundled Strata:
`& "$env:LOCALAPPDATA\Strata\terminal\current\python\python.exe" bench\bench_both.py ...`

## Наши медианы (замерено 06.12.2026, RTX 5070 sm_120, 32 ГБ RAM)

Все JSON — в `bench/`. Режим «нормальный» = expert arena locked (не mmap), гипервизор выключен, фон закрыт.

### Strata, нормальный режим (`bench_results_strata4.json`)

| Таргет | реальный pt | ttft, с | prefill~, tok/s | decode, tok/s |
|---|---|---|---|---|
| 10k | ~11.0k | 2.37 | 4640 | 145.4 |
| 24k | ~24.6k | 5.07 | 4850 | 147.1 |
| 40k | ~33.2k | 7.12 | 4659 | 145.0 |
| 80k | ~66.1k | 14.34 | 4608 | 136.4 |

### llama.cpp b12977 (`bench_results_llama.json`)

| Таргет | ttft, с | prefill~, tok/s | decode, tok/s | ct |
|---|---|---|---|---|
| 10k | 25.09 | 439 | 52.9 | 128 |
| 24k | 55.42 | 441 | 49.6 | 17–18 (ранний стоп) |
| 40k | 76.67 | 433 | 48.1 | 17–25 (ранний стоп) |
| 80k | — отсутствует (причина не установлена) | | | |

### Отношение Strata / llama.cpp

- prefill ~**10.6–11.0×**, decode ~**2.75–3.01×**, ttft ~**10.6–10.9×**.

### Контрольные прогоны

- `bench_results_strata.json` — тот же бенч с включённым гипервизором (HV on): ttft 2.51 / 5.63 / 7.50 / 15.15,
  prefill~ 4387 / 4364 / 4422 / 4363, decode 123.4 / 117.0 / 116.8 / 113.4.
- `bench_results_strata3.json` — **mmap-режим** (просадка ×3, arena не влезла в RAM): ttft 8.22 / 18.66 / 24.02 / 45.28,
  prefill~ 1340 / 1317 / 1381 / 1459, decode 38.5 / 45.0 / 47.4 / 44.2.
- `bench_results_strata2.json` — частичный прогон (только 10k/24k: ttft 2.41 / 5.42, prefill~ 4565 / 4540, decode 141.7 / 145.7);
  условия прогона в хэндоффе не зафиксированы — использовать только как справочный.

### Vision и агентская нагрузка (замеры прошлых сессий)

- Vision: скриншот 3640×1920, prompt_tokens 4117; GPU-ридер тёплый: wall ~12.29 с (энкодер 0.09 с, decode 138.8)
  против llama.cpp ~114.8 с. Прогрев ридера ~19.6 с разово. Лог движка подтверждает: prompt 4117 токенов прочитан
  за 1103 мс (3732.3 tok/s), 1605 токенов сгенерировано за 12371 мс (129.7 tok/s).
- Cline (агентские ходы): decode медиана 121.0 (разброс 95.8–171.1), thinking 1–469 ток/ход, max completion 805 из 16384,
  кэш префикса до 98.9%.

## Как повторить

1. Корпус:
```powershell
& "$env:LOCALAPPDATA\Strata\terminal\current\python\python.exe" '{REPO_DIR}\bench\build_corpus.py'
```
2. Strata-прогон (сервер поднят нашим лаунчером, нормальный режим — проверь `sanity-check.ps1`):
```powershell
& "$env:LOCALAPPDATA\Strata\terminal\current\python\python.exe" '{REPO_DIR}\bench\bench_both.py' http://127.0.0.1:8081 3 strata-mybox
```
3. Останови Strata полностью (`strata launch --stop`, закрой окно serve). Два движка одновременно НЕ запускать.
4. llama.cpp-эталон. Наш бинарь: `llama-server.exe` version 1.1.1-dev, build 12977, commit 1579b0254
   (релиз <https://github.com/ggml-org/llama.cpp/releases/tag/b12977>, Windows CUDA 13: `llama-b12977-bin-win-cuda-13.5-x64.zip`
   + `cudart-llama-bin-win-cuda-13.5-x64.zip`; какой именно архив стоял у нас — не зафиксировано).
   Наши флаги запуска (из рабочего .cmd, порт 8080):
```
llama-server.exe -m "{MODEL_DIR}\Qwen4-35B-A3B-UD-IQ4_XS-00001-of-00002.gguf" --mmproj "{MODEL_DIR}\mmproj-BF16.gguf" --load-mode none -ot per_layer_token_embd=CPU --n-cpu-moe 25 -ngl 999 -fa on --jinja -c 131072 -ctk q8_0 -ctv q8_0 --temp 1.0 --top-p 0.95 --top-k 20 --port 8080
```
   (перед запуском: `set CUDA_MODULE_LOADING=EAGER`; ctx выше 131072 не расширять; MTP не предлагать — замедлял).
5. llama-прогон:
```powershell
& "$env:LOCALAPPDATA\Strata\terminal\current\python\python.exe" '{REPO_DIR}\bench\bench_both.py' http://127.0.0.1:8080 3 llama-mybox
```
6. Сравни медианы и отношение. Помни: `prefill~` — оценка pt/ttft; корпус у тебя свой.

## Честные оговорки

- Замеры для RTX 5070 (sm_120, Blackwell): движок включает 12 перф-переключателей под эту архитектуру
  (`STRATA_SM120_PERF=0` отключает). На других GPU цифры могут отличаться.
- HV on/off — не идеальный A/B (фон/кэш/свежий бут отличались); разница HV on vs off в наших медианах ~5–25%,
  причина до конца не изолирована.
- llama 80k отсутствовал, на 24k/40k ранний стоп (17–25 токенов) — причины не установлены.
- Паритет качества Strata vs llama по дословности мелкого текста не доказан.
