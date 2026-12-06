# Cline + наш сервер

Проверено в бою на Cline **4.1.28** (ID `saoudrizwan.claude-dev`): Plan (2 хода) + реальный Act-таск (10 ходов),
native tool calls исполняются (`run_commands`, `read_files`, `search_codebase`, `fetch_web_content`, editor, ask_question),
тулл-ходы с пустым content, truncation False, парсер при effort high / `reasoning_content` не ломается.
Деcode агентский: медиана 121.0 tok/s (95.8–171.1), кэш префикса до 98.9%.

## Настройка (названия полей — как в доке docs.cline.bot/provider-config/openai-compatible)

1. VS Code → панель Cline → иконка настроек (⚙️).
2. **API Provider** → `OpenAI Compatible`.
3. **Base URL** → `http://127.0.0.1:8081/v1`
4. **API Key** → `local` (локальный плейсхолдер, не секрет)
5. **Model** → `qwen4-local` (алиас из нашего конфига; можно и полное имя `qwen4-35b-a3b-custom-qwen4-ud-iq4-xs-local`)
6. **Model Configuration**:
   - **Max Output Tokens** → `16384`
   - **Context Window size** → `131072`
   - Image Support — по желанию (vision у сервера включён, mmproj на GPU)
7. **Verify** — проверка соединения.

## Примечания

- Сервер по умолчанию effort high / thinking on: ответ содержит `reasoning_content` отдельным полем.
  Cline это переваривает (проверено). Рычаги `reasoning_budget_tokens` / `effort_position` не понадобились.
- Per-request можно гасить thinking: `"reasoning_effort": "off"` в теле запроса (так делает бенч).
- Контекст: серверный ctx 131072; занятость текущего чата видна по `prompt_tokens` запроса
  (отдельного счётчика занятости в UI Strata нет — дизайн).
- Отладка запросов: `/api/requests` (серверные id! у стрим-записей нет поля `response` — см. TROUBLESHOOTING п.8).

## Troubleshooting

- «Model Not Found» → проверь Base URL (именно `/v1`) и имя модели: `Invoke-WebRequest -UseBasicParsing http://127.0.0.1:8081/v1/models -Headers @{Authorization='Bearer local'}`.
- «Invalid API Key» → ключ `local`; сервер требует `Authorization: Bearer local` на `/v1/*`.
- Connection errors → сервер поднят? Окно serve открыто? `scripts\sanity-check.ps1`.
- Медленно → проверь mmap-просадку ×3 (TROUBLESHOOTING п.1).
