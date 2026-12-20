# Инструкция для ИИ-агентов: подписки и API-квоты в MyNotch

MyNotch: нативный остров у выреза MacBook. Он показывает ближайшие списания по подпискам, реальный расход API-квот и токенов ИИ, а также подключённые гаджеты. Ты (Claude Code, Codex CLI, Gemini CLI и другие агенты) можешь управлять этими данными через атомарный CLI `tools/mynotch-sub`.

## 1. Подписки и регулярные платежи

Используй только CLI (не редактируй JSON вручную):

```bash
tools/mynotch-sub add "Claude Max" 100 --currency USD --cycle month --next 2026-12-28 --note "основной тариф" --by "Claude Code"
tools/mynotch-sub update "Claude Max" --price 100 --by "Claude Code"
tools/mynotch-sub remove "Claude Max" --by "Claude Code"
tools/mynotch-sub list
```

## 2. Подключение API-квот и реального расхода токенов ИИ

Остров умеет отслеживать реальное потребление квот по API и по локальным логам сессий:

```bash
# Локальный подсчёт реальных токенов на этом Mac (без API-ключей):
tools/mynotch-sub quota connect claude_code_local --limit 5000000 --by "Claude Code"
tools/mynotch-sub quota connect codex_local --limit 5000000 --by "Codex"

# Прямое подключение по API-ключу (ключ безопасно сохраняется в Связку ключей macOS Keychain, не в JSON):
tools/mynotch-sub quota connect openrouter --key "$OPENROUTER_API_KEY" --limit 50 --by "Claude Code"
tools/mynotch-sub quota connect openai --key "$OPENAI_ADMIN_KEY" --limit 100 --by "Codex"
tools/mynotch-sub quota connect anthropic --key "$ANTHROPIC_ADMIN_KEY" --limit 100 --by "Claude Code"
tools/mynotch-sub quota connect deepseek --key "$DEEPSEEK_API_KEY" --by "Claude Code"

# Обновление кастомного счётчика веб-подписки (например Cursor Pro или лимит запросов):
tools/mynotch-sub quota set "Cursor Pro" --used 310 --limit 500 --unit "запр." --by "Claude Code"

# Список и удаление квот:
tools/mynotch-sub quota list
tools/mynotch-sub quota remove "Cursor Pro" --by "Claude Code"
```

## 3. Сигнал статуса фонового ИИ-агента на острове

Когда запускаешь долгую задачу, заканчиваешь её или ждёшь ответа пользователя, сообщи статус на остров (загорится бейдж агента, а питомец поднимет флажок):

```bash
tools/mynotch-sub agent set --state working --task "Собираю проект" --by "Claude Code"
tools/mynotch-sub agent set --state waiting --task "Нужно подтверждение" --by "Claude Code"
tools/mynotch-sub agent set --state done --task "Тесты зелёные" --by "Claude Code"
tools/mynotch-sub agent clear --by "Claude Code"
```

## 4. Мост заряда Apple Watch

```bash
tools/mynotch-sub watch 85 --charging
```

## Правила безопасности

1. **Не выдумывай цены, лимиты и ключи.** Бери только подтверждённые пользователем данные или переменные окружения по его прямому запросу.
2. **Никогда не пиши API-ключи в `--note` или открытые файлы.** Флаг `--key` в `quota connect` сохраняет секрет в системный macOS Keychain (`io.github.lookforexcuses.mynotch.apikeys`), а в `~/.mynotch/quotas.json` остаётся только маска вида `sk-or-…1a2b`.
3. Всегда передавай `--by "<Имя агента>"` (или переменную `MYNOTCH_AGENT`), чтобы действие отобразилось в журнале `~/.mynotch/changelog.jsonl`.
4. Не отправляй файлы из `~/.mynotch/` во внешние сети и не коммить их в Git.

## Автор

Олег Гапонов ([@LookForExcuses](https://github.com/LookForExcuses)) · Telegram: [t.me/aidevsecopsbot](https://t.me/aidevsecopsbot) · X: [x.com/ViceBuilder](https://x.com/ViceBuilder) · YouTube: [SYNAPSE // AI & Web3](https://www.youtube.com/@SynapseAIBlog)
