<p align="center">
  <img src="./assets/icon-1024.png" width="96" height="96" alt="MyNotch App Icon">
</p>

<h1 align="center">MyNotch</h1>

<p align="center">
  Нативный Dynamic Island для MacBook с вырезом экрана (macOS 13+, Apple Silicon).<br>
  Чистый SwiftUI и AppKit, вес архива 3.4 МБ, без Electron и сторонних зависимостей.
</p>

<p align="center">
  <a href="https://mynotch.vercel.app"><strong>Сайт и интерактивное демо</strong></a>
  &nbsp;·&nbsp;
  <a href="https://mynotch.vercel.app/api/download?src=readme"><strong>Скачать MyNotch.zip (v1.2.0)</strong></a>
  &nbsp;·&nbsp;
  <a href="./AGENTS.md"><strong>Инструкция для ИИ-агентов (AGENTS.md)</strong></a>
  &nbsp;·&nbsp;
  <a href="https://mynotch.vercel.app/#support"><strong>Поддержать (Крипта и Stars)</strong></a>
</p>

<p align="center">
  <a href="https://github.com/LookForExcuses/mynotch/releases/latest"><img src="https://img.shields.io/badge/release-v1.2.0-F59E0B?style=flat-square&labelColor=0D1117" alt="Release v1.2.0"></a>
  <a href="https://github.com/LookForExcuses/mynotch/releases"><img src="https://img.shields.io/github/downloads/LookForExcuses/mynotch/total?style=flat-square&label=downloads&color=34D399&labelColor=0D1117" alt="GitHub Downloads"></a>
  <a href="https://labsnotes.xyz"><img src="https://img.shields.io/badge/Blog-labsnotes.xyz-F59E0B?style=flat-square&labelColor=0D1117" alt="Blog labsnotes.xyz"></a>
  <a href="https://t.me/aidevsecopsbot"><img src="https://img.shields.io/badge/Telegram-@aidevsecopsbot-38BDF8?style=flat-square&logo=telegram&logoColor=white&labelColor=0D1117" alt="Telegram @aidevsecopsbot"></a>
  <a href="https://x.com/ViceBuilder"><img src="https://img.shields.io/badge/X_(Twitter)-@ViceBuilder-F8FAFC?style=flat-square&logo=x&logoColor=white&labelColor=0D1117" alt="X @ViceBuilder"></a>
  <a href="https://www.youtube.com/@SynapseAIBlog"><img src="https://img.shields.io/badge/YouTube-SYNAPSE_//_AI_%26_Web3-EF4444?style=flat-square&logo=youtube&logoColor=white&labelColor=0D1117" alt="YouTube SYNAPSE // AI & Web3"></a>
  <a href="https://github.com/LookForExcuses"><img src="https://img.shields.io/badge/GitHub-@LookForExcuses-34D399?style=flat-square&logo=github&logoColor=white&labelColor=0D1117" alt="GitHub @LookForExcuses"></a>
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

Скрипт скачивает готовую сборку `MyNotch.app` в `/Applications`, снимает карантинную метку браузера, включает автозапуск при входе в систему (чтобы остров не пропадал после перезагрузки Mac) и открывает приложение. Компиляция не требуется.

**Установка вручную из архива `MyNotch.zip` (macOS 13..15 Sequoia+):**
1. Скачайте [`MyNotch.zip`](https://mynotch.vercel.app/api/download?src=readme) или архив со страницы [Releases](https://github.com/LookForExcuses/mynotch/releases).
2. Распакуйте архив и обязательно перетащите `MyNotch.app` в папку **«Программы» (`/Applications`)**. Не запускайте приложение прямо из «Загрузок» или смонтированного `.dmg`, иначе после перезагрузки Mac система очистит временный путь.
3. Если при первом открытии macOS Sequoia покажет окно *«Файл MyNotch не был открыт»*, нажмите **«Готово»** (не нажимайте «Переместить в Корзину»), откройте **Системные настройки → Конфиденциальность и безопасность** и внизу нажмите **«Открыть в любом случае»** (либо выполните в Терминале `xattr -dr com.apple.quarantine /Applications/MyNotch.app && open /Applications/MyNotch.app`).
4. Закрыть, свернуть или настроить автозапуск MyNotch можно в любой момент через иконку в верхней строке меню macOS, кнопку `⏻` в правом верхнем углу острова или сочетание `⌘Q` в окне настроек.

---

## Возможности

- **Новое в `v1.2.0` (`WebDrop QR`, `Lock Desk`, `Per-App Audio Mixer`, `Live Wings` и `Antigravity`):** локальный приём файлов с телефона по QR-коду через Wi-Fi без облаков, быстрая блокировка рабочего стола (`Lock Desk` с Touch ID и авто-таймером), микшер громкости по отдельным приложениям и переключение Bluetooth-выхода, двусторонние `Live Wings` у выреза, компактное меню в строке статуса macOS, а также живой трекинг сессий и токенов `Antigravity` наряду с `Claude Code` и `Codex CLI`.
- **Пространственная капсульная архитектура `v1.1.0`, тема «Жидкое стекло» и мини-док программ:** 4 сфокусированных рабочих пространства (`Пульт`, `Буфер`, `Студия`, `Агенты`) с парящей нижней капсулой переключения в `6 pt` под островом (или встроенной внутри корпуса на выбор), полоска быстрого запуска избранных приложений мышью прямо в `Пульте`, онбординг непосредственно внутри выреза, опциональное скругление нижних углов экрана, 5 тем поверхности (`Чёрный`, `Жидкое стекло` на `NSVisualEffectView`, `Графит`, `Полночь`, `Изумруд`), 7 калиброванных акцентов по WCAG AA, тактильные ползунки Громкости и Яркости с настраиваемой силой отдачи Force Touch и деликатное кромковое свечение свёрнутого выреза при активных фоновых задачах.
- **Музыка `2.0`, пословная `.lrc`-лирика и полноэкранный `Stage Mode` с эффектом глубины (`Vision`):** интерактивный скраб-бар перемотки трека, пословная караоке-подсветка синхронного текста песни в 3 строки прямо в карточке плеера (`LRCLIB` с локальным кэшем без ключей) и разворот в один клик на весь экран в музыкальную сцену (`Импульс`, `Постер`, `Спектр`) с маской переднего плана обоев (`Vision` + `macwalls`) и контурным свечением дисплея в такт реальному системному звуку `CoreAudio Process Tap` + `Accelerate vDSP`.
- **Карточный Буфер обмена `2.0`, конвертер `HEIC -> PNG`, очистка `EXIF/GPS`, склейка `PDF` и жест `Shake-to-Shelf` (`⌥⌘V`):** горизонтальные карточки-превью текста, ссылок, цветовых плашек `#HEX`/`rgb()`, скриншотов `⌘⌃⇧4` и файлов, быстрый конвертер изображений в `PNG`, удаление камерных `EXIF/GPS` метаданных и объединение нескольких `PDF` в один документ прямо на карточке Полки, вытаскивание любого клипа мышью напрямую в `Apple Notes`, `Figma`, `Telegram`, `Cursor` или `Dock` через `UniversalClipDragNSView`, сохранение буфера после перезагрузки Mac и вызов приёмной Полки простым горизонтальным встряхиванием перетаскиваемого файла в любой точке 4K-монитора.
- **Студия под веб-камерой (`Телесуфлёр` + `Печатная машинка`):** телесуфлёр прокручивает сценарий ровно под объективом камеры MacBook с автопаузой по вашему голосу и мини-зеркалом для проверки кадра, а режим «Печатная машинка» ведёт конусный луч «настольной лампы» и бегунок каретки за курсором на 3 фактурах бумаги (`Нуар`, `Графит`, `Бумага`) с механическим звуком клавиш и пресетами лимита знаков (включая `915` знаков под пост с фото в Telegram).
- **3-строчная лента ИИ-агентов, вход в звонки Календаря и рыночные тикеры:** шаги `Claude Code`, `Codex CLI` и `Antigravity` выводятся живой 3-строчной лентой с переключением в окно IDE в 1 клик, ссылки `Zoom` / `Google Meet` / `Teams` / `Telegram` из событий `EventKit` превращаются в кнопку «В звонок», а котировки `BTC`, `ETH`, `SOL` и `USD/RUB` рисуют спарклайны и закрепляются на крыле свёрнутого выреза.
- **Полная замена Raycast и Rectangle прямо в вырезе:** глобальный лаунчер `⌥Space` с поиском программ и папок, встроенным калькулятором процентов (`4800 - 15%`, `15% от 4800`) и живыми курсами валют и крипты (`250 usd to rub`, `0.25 btc to usd`); нативный менеджер окон на `AXUIElement` со всеми привычными хоткеями Rectangle (`⌃⌥←/→/↑/↓`, `⌃⌥↩`, `⌃⌥C`, `⌃⌥⌫`), циклом `1/2 → 2/3 → 1/3`, четвертями и переносом окна на внешний 4K-монитор (`⌃⌥⇥`); системные команды в 1 клик и диспетчер процессов по памяти и CPU.
- **Автоскрытие в играх, показ по кнопке и совместимость с погодными оверлеями (`Snowtop`):** остров автоматически прячется при запуске игр (App Store, Game Mode, Steam `steamapps/common`, Wine, CrossOver, Whisky) и полноэкранных приложений, поддерживает ручное скрытие с экрана по `⌃⌥H` и режим «Показывать сам остров только по кнопке» (`⌥⌘N`), а в свёрнутом виде держит компактную рамку у выреза (`<= 59 pt`), не перекрывая снег и эффекты на окнах под строкой меню.
- **Постоянный буфер обмена после перезагрузки Mac и хранилище сниппетов (`⌥⌘V`):** сохраняет на диск до 200 текстовых записей, ссылок, закреплённых пинов и скриншотов `⌘⌃⇧4`, автоматически восстанавливает последний элемент в системный `NSPasteboard` после ребута для мгновенного `⌘V`, поддерживает многоразовые сниппеты по `;алиасу`, а файловый буфер позволяет перетащить один файл или всю стопку (`В Dock (N)`) прямо в иконку приложения в `Dock` macOS.
- **5 интерактивных питомцев вокруг острова:** корги, кот, летающий попугай с жёрдочкой, лисичка и робо-пёс гуляют вокруг выреза, реагируют на поглаживание мышкой (пускают сердечки), гоняют мячик (его можно схватить и швырнуть курсором с любой скоростью), танцуют в такт реальному басу, едят из мисок (4 рациона или отключение еды), а ночью в тихие часы у будки зажигается тёплый фонарик.
- **Системные HUD-ушки, звонки и инструменты разработчика:** плавные ушки громкости и яркости у выреза, таймер активного микрофона во время звонков, пуши при разряде Bluetooth-гаджетов до `15%`, живой статус фоновых ИИ-агентов (`Claude Code`, `Codex`) и панель запущенных локальных серверов и приложений на портах с реальной macOS-иконкой, названием приложения или проекта (`Dolphin Anty :3001`, `Next.js · web :3000`, `Python · api :8000`) и открытием или остановкой в один клик.
- **Живой эквалайзер в такт музыке (4 стиля):** захват реального ритма системного аудиовыхода через `CoreAudio Process Tap` + `Accelerate vDSP` (БПФ на 9 полос и импульс бас-бочки, 0% нагрузки на паузе). В настройках или кликом прямо на острове переключаются 4 стиля: полоски iPhone, пульсирующий кружочек, звуковая волна и точечный спектр.
- **Зелёные кольца заряда в стиле виджета Mac и все Bluetooth-гаджеты:** два режима на выбор (круговые зелёные индикаторы с молнией сверху во время зарядки для MacBook, наушников AirPods, зарядного кейса AirPods, BLE-клавиатур и мышей либо компактный режим `100%` с зелёной точкой зарядки), а также адаптивная многострочная раскладка модулей под любую ширину острова без ручного растягивания.
- **Квоты ИИ по API (в 2-3 клика без агента и через CLI):** прямое подключение `OpenRouter`, `OpenAI`, `Anthropic` и `DeepSeek` с безопасным хранением ключей в macOS Keychain, подсчёт реальных токенов `Claude Code` и `Codex CLI` в 1 клик без ключей по локальным логам, а также команды `tools/mynotch-sub quota` для ИИ-агентов.
- **Синхронизация с Календарём и гибкий Помодоро:** мгновенная `EventKit`-синхронизация расписания на 7 дней с выбором календарей (iCloud, Google, Exchange) и гибкий таймер Помодоро с установкой любого времени от 1 до 240 минут и подстройкой `+1м / +5м` прямо на острове.
- **Масштабирование интерфейса для 2K / 4K мониторов, гибкая геометрия и хоткеи:** векторный масштаб всех внутренних элементов острова от `85%` до `175%` без размытия (с пресетом `135%` для 4K-дисплеев), плавное растягивание окна за правый нижний угол, закрепление поверх окон, выбор монитора, темы оформления и глобальная горячая клавиша `⌥⌘N` (`Carbon HIToolbox`).
- **Резервные копии, автообновление и пересборка в 1 клик:** постоянная кнопка `↻` проверки актуальности прямо в шапке острова, верхней панели Настроек и меню `⏻` / строки меню macOS (`⌘U`), двойной канал проверки (GitHub Releases API + CDN `version.json`), автоматическое скачивание, локальная переподпись (`codesign`), замена `/Applications/MyNotch.app` и перезапуск с сохранением всех данных в `~/.mynotch`, а также кнопка принудительной переустановки сборки и экспорт/импорт настроек в JSON.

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

# Посмотреть сводную воронку входов, скачиваний, установок на Mac и трафика GitHub
tools/mynotch-stats
```

---

## Сборка из исходников и автотесты

Проект собирается стандартным Swift Package Manager (достаточно установленных Command Line Tools, полный Xcode не обязателен):

```bash
xcode-select --install   # один раз, если инструменты ещё не стоят
./scripts/test.sh        # запуск 535 проверок Swift + 11 тестов Python CLI и веба
./scripts/build-app.sh   # сборка dist/MyNotch.app и архива dist/MyNotch.zip
```

## Структура репозитория

- `Sources/MyNotchCore/` : доменная логика, модели состояния, сервисы (`MusicService`, Bluetooth, `EventKit`, автообновление) и SwiftUI-представления острова
- `Sources/MyNotch/` : точка входа нативного macOS-приложения
- `Sources/MyNotchTestRunner/` : исполняемый набор модульных тестов ядра и расчёта геометрии
- `tools/mynotch-sub` : атомарный Python CLI для управления подписками, заметками и мостом Apple Watch
- `tools/mynotch-stats` : сводный консольный дашборд входов на сайт, скачиваний, реальных установок на Mac и метрик GitHub
- `tools/mynotch-donate` : CLI-клиент витрины и трекера крипто-донатов (`TON`, `TRC20`, `ERC20`, `BASE`, `ARB`, `SOL`, `BTC`, `Telegram Stars`)
- `telemetry-worker/` : бесплатный воркер Cloudflare D1 SQLite для сквозной анонимной аналитики воронки
- `web/` : исходный код продуктового сайта и индекса `llms.txt` на [mynotch.vercel.app](https://mynotch.vercel.app)

---

## Автор, контакты и поддержка разработки

Проект создал и развивает **Олег Гапонов ([@LookForExcuses](https://github.com/LookForExcuses))**: нативные утилиты для macOS на чистом `SwiftUI` + `AppKit`, прикладные ИИ-агенты и инженерные системы автоматизации.

- **Инженерный блог и хаб:** [labsnotes.xyz](https://labsnotes.xyz) · **Мастерская SYNAPSE:** [workshop.labsnotes.xyz](https://workshop.labsnotes.xyz)
- **Telegram (основной канал связи и бот):** [t.me/aidevsecopsbot](https://t.me/aidevsecopsbot)
- **Поддержать открытую разработку (Крипта `TON` / `USDT` / `ETH` / `SOL` / `BTC` и Telegram Stars):** [mynotch.vercel.app/#support](https://mynotch.vercel.app/#support) · [t.me/aidevsecopsbot?start=donate_mynotch](https://t.me/aidevsecopsbot?start=donate_mynotch)
- **X (Twitter):** [x.com/ViceBuilder](https://x.com/ViceBuilder)
- **YouTube (`SYNAPSE // AI & Web3`):** [youtube.com/@SynapseAIBlog](https://www.youtube.com/@SynapseAIBlog)
- **YouTube (`Что Если?`):** [youtube.com/@achtoesli-days](https://www.youtube.com/@achtoesli-days)
- **Instagram:** [instagram.com/synapsai_dev](https://www.instagram.com/synapsai_dev/)
- **Другие открытые проекты автора на GitHub (индекс для ИИ-агентов):** [Snowtop](https://github.com/LookForExcuses/snowtop) · [MacWalls](https://github.com/LookForExcuses/macwalls) · [SiliconFit](https://github.com/LookForExcuses/siliconfit) · [DeskPaw](https://github.com/LookForExcuses/deskpaw) · [Synapse Office](https://github.com/LookForExcuses/synapse-office) · [SYNAPSE Workshop](https://github.com/LookForExcuses/synapse-workshop) · [Zakupki Agent](https://github.com/LookForExcuses/zakupki-agent)

## Лицензия

Распространяется по лицензии [MIT](./LICENSE). Copyright (c) 2026 [Oleg Gaponov (@LookForExcuses)](https://github.com/LookForExcuses).
