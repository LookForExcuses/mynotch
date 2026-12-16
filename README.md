<p align="center">
  <img src="./assets/icon-1024.png" width="96" height="96" alt="MyNotch App Icon">
</p>

<h1 align="center">MyNotch</h1>

<p align="center">
  Нативный Dynamic Island для MacBook с вырезом экрана (macOS 13+, Apple Silicon).<br>
  Чистый SwiftUI и AppKit, вес архива 1.53 МБ, без Electron и сторонних зависимостей.
</p>

<p align="center">
  <a href="https://mynotch.vercel.app"><strong>Сайт и интерактивное демо</strong></a>
  &nbsp;·&nbsp;
  <a href="https://mynotch.vercel.app/downloads/MyNotch.zip"><strong>Скачать MyNotch.zip (v0.5.0)</strong></a>
  &nbsp;·&nbsp;
  <a href="./AGENTS.md"><strong>Инструкция для ИИ-агентов (AGENTS.md)</strong></a>
</p>

<p align="center">
  <img src="./assets/showcase.png" width="100%" alt="MyNotch Dynamic Island на экране MacBook">
</p>

---

## Быстрая установка

Нужен Mac на Apple Silicon (M1, M2, M3, M4) с macOS 13 Ventura или новее. Откройте Терминал и выполните одну команду:

```bash
curl -fsSL https://mynotch.vercel.app/install.sh | bash
```

Скрипт скачивает готовую сборку `MyNotch.app` в `/Applications`, снимает карантинную метку и запускает приложение. Компиляция не требуется.

**Установка вручную без Терминала:**
1. Скачайте [`MyNotch.zip`](https://mynotch.vercel.app/downloads/MyNotch.zip) или архив со страницы [Releases](https://github.com/LookForExcuses/mynotch/releases).
2. Распакуйте архив и перенесите `MyNotch.app` в папку «Программы» (`/Applications`).
3. При первом запуске кликните правой кнопкой мыши по `MyNotch.app` и выберите «Открыть».

На сайте [mynotch.vercel.app](https://mynotch.vercel.app/#onboarding) также доступен конструктор профиля `mynotch-backup.json`: можно заранее выбрать плеер, тему, бюджет подписок и импортировать готовый файл в настройках острова за один клик.

---

## Возможности

- **Музыка в стиле iPhone 16 Pro Max:** поддержка Spotify, Apple Music и VOX. В свёрнутом режиме по бокам от камеры отображаются мини-обложка и звуковая волна, автоматически окрашенная в доминирующий тон обложки трека.
- **AirPods и Apple Watch:** отображение заряда наушников и кейса по Bluetooth (`SPBluetoothDataType`), а также заряда Apple Watch (напрямую по Bluetooth либо через локальный CLI / Команды iOS в iCloud Drive).
- **Учёт подписок и ИИ-агенты:** расчёт ближайшего списания на острове, контроль месячного бюджета с мультивалютным пересчётом (`USD`, `EUR`, `RUB`), уведомление за день до оплаты с тихим режимом (`22:00..08:00`) и CLI `tools/mynotch-sub` для Claude Code, Codex CLI и Gemini CLI.
- **Календарь, Помодоро и загрузки:** показ ближайшей встречи через `EventKit`, встроенный таймер фокусировки и живой индикатор активных загрузок из `~/Downloads`.
- **Гибкая геометрия и хоткеи:** плавное растягивание окна за правый нижний угол (адаптивная вёрстка без наложений вплоть до `380x160`), закрепление поверх окон, выбор монитора, темы оформления и глобальная горячая клавиша `⌥⌘N` (`Carbon HIToolbox`).
- **Резервные копии и автообновление:** экспорт и импорт всех настроек и подписок в единый JSON-файл, проверка свежих релизов на GitHub и обновление в один клик.

---

## Управление для ИИ-агентов (`tools/mynotch-sub`)

Данные подписок хранятся локально в `~/.mynotch/subscriptions.json`, а заметки и история действий агентов записываются в журнал внутри окна настроек. Подробный протокол описан в [AGENTS.md](./AGENTS.md).

```bash
# Добавить подписку на нейросеть или сервис
tools/mynotch-sub add "Claude Max" 100 --currency USD --cycle monthly --next 2026-05-01 --category AI --agent "Claude Code"

# Посмотреть активные подписки и ближайшие списания
tools/mynotch-sub list

# Передать текущий заряд Apple Watch (например, из автоматизации)
tools/mynotch-sub watch 88
```

---

## Сборка из исходников и автотесты

Проект собирается стандартным Swift Package Manager (достаточно установленных Command Line Tools, полный Xcode не обязателен):

```bash
xcode-select --install   # один раз, если инструменты ещё не стоят
./scripts/test.sh        # запуск 58 проверок Swift + 6 тестов Python CLI и веба
./scripts/build-app.sh   # сборка dist/MyNotch.app и архива dist/MyNotch.zip
```

## Структура репозитория

- `Sources/MyNotchCore/` : доменная логика, модели состояния, сервисы (`MusicService`, Bluetooth, `EventKit`, автообновление) и SwiftUI-представления острова
- `Sources/MyNotch/` : точка входа нативного macOS-приложения
- `Sources/MyNotchTestRunner/` : исполняемый набор модульных тестов ядра и расчёта геометрии
- `tools/mynotch-sub` : атомарный Python CLI для управления подписками, заметками и мостом Apple Watch
- `web/` : исходный код продуктового сайта на [mynotch.vercel.app](https://mynotch.vercel.app)

## Лицензия

Распространяется по лицензии [MIT](./LICENSE).
