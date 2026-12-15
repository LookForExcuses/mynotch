# MyNotch

Динамический остров для MacBook с вырезом (macOS 13+). SwiftUI, без зависимостей.

- Spotify: трек, обложка, управление, эквалайзер
- Заряд батареи и время
- Растягивание ручкой и закрепление
- Трекер подписок: ближайший платёж на острове

## Сборка

```bash
swift build -c release
```

Затем упакуйте `.build/release/MyNotch` в `MyNotch.app` (см. Info.plist: `LSUIElement`, `NSAppleEventsUsageDescription`) и подпишите: `codesign --force --sign - MyNotch.app`.

## Подписки и агенты

Данные лежат в `~/.mynotch/subscriptions.json`. Агентам добавлять записи через `tools/mynotch-sub`, инструкция в [AGENTS.md](AGENTS.md).
