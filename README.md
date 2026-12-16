<p align="center">
  <img src="./assets/icon-1024.png" width="96" height="96" alt="MyNotch App Icon">
</p>

<h1 align="center">MyNotch</h1>

<p align="center">
  Нативный Dynamic Island для MacBook с вырезом экрана (macOS 13+, Apple Silicon).<br>
  Чистый SwiftUI и AppKit, вес архива 1.87 МБ, без Electron и сторонних зависимостей.
</p>

<p align="center">
  <a href="https://mynotch.vercel.app"><strong>Сайт и интерактивное демо</strong></a>
  &nbsp;·&nbsp;
  <a href="https://mynotch.vercel.app/downloads/MyNotch.zip"><strong>Скачать MyNotch.zip (v0.7.1)</strong></a>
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

- **Живые питомцы вокруг острова:** корги и кот гуляют по контуру выреза и раскрытого острова, гоняют и пинают мячик с физикой отскоков, подходят есть из своих мисок (4 вида еды на выбор или полное отключение мисок), собака дремлет у своей маленькой будки, а кот точит когти о сизалевую когтеточку с качающимся помпоном.
- **Живой эквалайзер в такт музыке (4 стиля):** захват реального ритма системного аудиовыхода через `CoreAudio Process Tap` + `Accelerate vDSP` (БПФ на 9 полос и импульс бас-бочки, 0% нагрузки на паузе). В настройках или кликом прямо на острове переключаются 4 стиля: полоски iPhone, пульсирующий кружочек, звуковая волна и точечный спектр.
- **Все подключённые Bluetooth-устройства и их заряд:** объединение `IOKit Accessory Power Sources` (BLE GATT), `SPBluetoothDataType`, `IOBluetooth` и `IORegistry HID` показывает все активные Bluetooth-соединения Мака (BLE-клавиатуры вроде `Node 75`, мыши `MX Master`, трекпады, геймпады, наушники, колонки, AirPods и Apple Watch) с индивидуальными иконками и точным процентом заряда.
- **Квоты ИИ по API (в 2-3 клика без агента и через CLI):** прямое подключение `OpenRouter`, `OpenAI`, `Anthropic` и `DeepSeek` с безопасным хранением ключей в macOS Keychain, подсчёт реальных токенов `Claude Code` и `Codex CLI` в 1 клик без ключей по локальным логам, а также команды `tools/mynotch-sub quota` для ИИ-агентов.
- **Синхронизация с Календарём и гибкий Помодоро:** мгновенная `EventKit`-синхронизация расписания на 7 дней с выбором календарей (iCloud, Google, Exchange) и гибкий таймер Помодоро с установкой любого времени от 1 до 240 минут и подстройкой `+1м / +5м` прямо на острове.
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
./scripts/test.sh        # запуск 96 проверок Swift + 7 тестов Python CLI и веба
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
