import Foundation
import AppKit
import Combine
import ImageIO
import UniformTypeIdentifiers
import PDFKit
import MyNotchCore

var passed = 0
var failed = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #file, line: Int = #line) {
    if condition() {
        passed += 1
    } else {
        failed += 1
        fputs("[FAIL] \(message) (\(file):\(line))\n", stderr)
    }
}

func run(_ name: String, _ block: () throws -> Void) {
    let beforeFail = failed
    do {
        try block()
        if failed == beforeFail {
            print("[PASS] \(name)")
        }
    } catch {
        failed += 1
        fputs("[FAIL] \(name) threw error: \(error)\n", stderr)
    }
}

// 1. Версии и GitHub Releases JSON
run("AppVersion & Updater JSON") {
    expect(AppVersion.isNewer(remote: "v0.3.0", than: "0.2.0"), "0.3.0 > 0.2.0")
    expect(!AppVersion.isNewer(remote: "v0.2.0", than: "0.2.0"), "0.2.0 == 0.2.0")
    expect(!AppVersion.isNewer(remote: "0.2.9", than: "0.3.0"), "0.2.9 < 0.3.0")
    expect(AppVersion.isNewer(remote: "v1.0.0-beta1", than: "0.9.9"), "1.0.0 > 0.9.9")

    let sample = """
    {
      "tag_name": "v0.4.0",
      "assets": [
        {"name": "MyNotch.zip", "browser_download_url": "https://example.com/MyNotch.zip"}
      ]
    }
    """.data(using: .utf8)!
    let parsed = Updater.parseReleaseJSON(sample)
    expect(parsed?.tag == "v0.4.0", "parsed tag")
    expect(parsed?.assetURL?.absoluteString == "https://example.com/MyNotch.zip", "parsed asset URL")
}

// 2. Подписки и мультивалютный бюджет
run("Subscriptions & BudgetCalculator") {
    let ref = dayFmt.date(from: "2026-12-15")!
    let pastSub = Sub(name: "Claude Pro", price: 20, currency: "usd", next: dayFmt.date(from: "2026-10-20")!, cycle: "month", source: "Codex")
    let next = pastSub.nextCharge(from: ref)
    expect(dayFmt.string(from: next) == "2026-12-20", "roll forward monthly nextCharge got \(dayFmt.string(from: next))")
    expect(pastSub.symbol == "$", "USD symbol")

    let yearlyRub = Sub(name: "Yandex Plus", price: 3600, currency: "RUB", next: ref, cycle: "year")
    expect(abs(yearlyRub.perMonth - 300.0) < 0.01, "yearly perMonth")

    let totalConverted = BudgetCalculator.monthlySpent(subs: [pastSub, yearlyRub], targetCurrency: "RUB", convertCurrencies: true)
    // 20 * 96 + 300 = 2220
    expect(abs(totalConverted - 2220.0) < 0.1, "converted budget total got \(totalConverted)")

    let totalSameOnly = BudgetCalculator.monthlySpent(subs: [pastSub, yearlyRub], targetCurrency: "RUB", convertCurrencies: false)
    expect(abs(totalSameOnly - 300.0) < 0.1, "non-converted budget total")
}

// 3. Тихий режим и уведомления за день до списания + превышение бюджета
run("QuietHours & Notifications") {
    expect(QuietHours.isQuiet(hour: 23, enabled: true, from: 22, to: 8), "23 is quiet in 22..8")
    expect(QuietHours.isQuiet(hour: 3, enabled: true, from: 22, to: 8), "3 is quiet in 22..8")
    expect(!QuietHours.isQuiet(hour: 8, enabled: true, from: 22, to: 8), "8 is active in 22..8")
    expect(!QuietHours.isQuiet(hour: 15, enabled: true, from: 22, to: 8), "15 is active in 22..8")
    expect(!QuietHours.isQuiet(hour: 23, enabled: false, from: 22, to: 8), "disabled quiet mode")

    let suite = "mynotch.test.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }

    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmpDir) }

    let m = Model(
        defaults: ud,
        subsURL: tmpDir.appendingPathComponent("subs.json"),
        logURL: tmpDir.appendingPathComponent("log.jsonl"),
        startTimers: false
    )
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let chargeDay = dayFmt.date(from: "2026-12-16")!
    m.subs = [Sub(name: "ChatGPT Plus", price: 20, currency: "USD", next: chargeDay, cycle: "month")]
    m.budget = 10
    m.budgetCurrency = "USD"
    m.quietEnabled = true
    m.quietFrom = 22
    m.quietTo = 8

    var delivered: [(String, String)] = []
    let quietNight = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 23, minute: 0))!
    m.checkNotifications(now: quietNight, calendar: cal) { delivered.append(($0, $1)) }
    expect(delivered.isEmpty, "deferred during quiet hours")

    let daytime = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12, minute: 0))!
    m.checkNotifications(now: daytime, calendar: cal) { delivered.append(($0, $1)) }
    expect(delivered.count == 2, "delivered billing + budget warnings after quiet hours, got \(delivered.count)")

    // Повторная проверка в тот же день не должна дублировать уведомления
    m.checkNotifications(now: daytime, calendar: cal) { delivered.append(($0, $1)) }
    expect(delivered.count == 2, "no duplicate notifications")
}

// 4. AirPods + Apple Watch Bluetooth JSON & Watch fallback
run("DevicesService AirPods & Apple Watch") {
    let btJSON = """
    {
      "SPBluetoothDataType": [
        {
          "device_not_connected": [
            {
              "AirPods Pro 2": {
                "device_batteryLevelCase": "59%",
                "device_batteryLevelLeft": "87%",
                "device_batteryLevelRight": "97%",
                "device_minorType": "Headphones",
                "device_rssi": "-42"
              }
            },
            {
              "Apple\u{00A0}Watch\u{00A0}— Demo": {
                "device_address": "AA:BB:CC:DD:EE:FF"
              }
            }
          ]
        }
      ]
    }
    """.data(using: .utf8)!

    var info = DevicesService.parseBluetoothJSON(btJSON)
    expect(info.airPodsLevel == 87, "AirPods min L/R level 87, got \(String(describing: info.airPodsLevel))")
    expect(info.airPodsLeft == 87 && info.airPodsRight == 97 && info.airPodsCase == 59, "AirPods L/R/Case")
    expect(info.watchName == "Apple Watch — Demo", "Normalized NBSP in Apple Watch name")
    expect(info.watchLevel == nil, "No BT watch battery yet")

    let tmpWatch = FileManager.default.temporaryDirectory.appendingPathComponent("watch-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: tmpWatch) }
    try """
    {"watch": {"level": 82, "charging": true}}
    """.data(using: .utf8)!.write(to: tmpWatch)

    DevicesService.applyWatchFallback(into: &info, urls: [tmpWatch])
    expect(info.watchLevel == 82, "Watch fallback battery 82")
    expect(info.watchCharging == true, "Watch charging true")
}

// 5. Плееры Spotify / Apple Music / VOX
run("MusicService parser") {
    let sp = MusicService.supportedPlayers[0]
    let t1 = MusicService.parseScriptOutput("playing|||Starlight|||Muse|||https://i.scdn.co/image/123", player: sp)
    expect(t1?.playing == true && t1?.track == "Starlight" && t1?.artist == "Muse" && t1?.artURL != nil, "Spotify track parsed")

    let am = MusicService.supportedPlayers[1]
    let t2 = MusicService.parseScriptOutput("paused|||Numb|||Linkin Park|||", player: am)
    expect(t2?.playing == false && t2?.playerName == "Apple Music" && t2?.artURL == nil, "Apple Music track parsed")
}

// 6. Помодоро и прогресс загрузок
run("Pomodoro & Downloads") {
    let p = PomodoroService()
    p.workMinutes = 1
    p.breakMinutes = 1
    p.reset()
    expect(p.formatted == "01:00", "initial 01:00")
    p.running = true
    p.step()
    expect(p.remaining == 59, "step decrements")
    p.reset()
    expect(!p.running && p.remaining == 60, "reset restores")

    let dlDir = FileManager.default.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dlDir) }

    let bundle = dlDir.appendingPathComponent("archive.zip.download")
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    let plist: NSDictionary = [
        "DownloadEntryProgressBytesSoFar": 500_000,
        "DownloadEntryProgressTotalToLoad": 1_000_000,
    ]
    plist.write(to: bundle.appendingPathComponent("Info.plist"), atomically: true)

    let ds = DownloadsService()
    ds.poll(directory: dlDir)
    expect(ds.active?.name == "archive.zip", "clean Safari download name")
    expect(abs((ds.active?.fraction ?? 0) - 0.5) < 0.01, "50% download fraction")
    expect(ds.active?.finished == false, "in progress")

    try FileManager.default.removeItem(at: bundle)
    ds.poll(directory: dlDir)
    expect(ds.active?.finished == true && ds.active?.name == "archive.zip", "download finished banner")
}

// 7. Календарь, хоткеи, экспорт и импорт настроек
run("Calendar, HotKeys & Export/Import round-trip") {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let ev = UpcomingMeeting(title: "Дейли", startDate: now.addingTimeInterval(15 * 60), endDate: now.addingTimeInterval(45 * 60))
    expect(ev.badgeText(now: now) == "Дейли · через 15 мин", "meeting badge got \(ev.badgeText(now: now))")
    expect(HotKeyPreset.optCmdN.keyCodeAndModifiers != nil, "optCmdN keycode")
    expect(HotKeyPreset.disabled.keyCodeAndModifiers == nil, "disabled hotkey nil")

    let s1 = "mynotch.exp1.\(UUID().uuidString)"
    let s2 = "mynotch.exp2.\(UUID().uuidString)"
    let ud1 = UserDefaults(suiteName: s1)!
    let ud2 = UserDefaults(suiteName: s2)!
    defer {
        ud1.removePersistentDomain(forName: s1)
        ud2.removePersistentDomain(forName: s2)
    }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("exp-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let m1 = Model(defaults: ud1, subsURL: dir.appendingPathComponent("s1.json"), logURL: dir.appendingPathComponent("l1.jsonl"), startTimers: false)
    m1.themeRaw = IslandTheme.midnight.rawValue
    m1.accent = "orange"
    m1.width = 540
    m1.height = 260
    m1.budget = 5000
    m1.budgetCurrency = "RUB"
    m1.quietFrom = 23
    m1.quietTo = 7
    m1.hotKeyRaw = HotKeyPreset.ctrlOptN.rawValue
    m1.subs = [Sub(name: "Cursor Pro", price: 20, currency: "USD", next: dayFmt.date(from: "2026-12-25")!, cycle: "month", source: "Claude Code")]

    let exported = try m1.exportJSONData()
    let dict = try JSONSerialization.jsonObject(with: exported) as! [String: Any]

    let m2 = Model(defaults: ud2, subsURL: dir.appendingPathComponent("s2.json"), logURL: dir.appendingPathComponent("l2.jsonl"), startTimers: false)
    m2.apply(dict)
    expect(m2.theme == .midnight && m2.accent == "orange", "imported theme & accent")
    expect(m2.width == 540 && m2.height == 260, "imported dimensions")
    expect(m2.budget == 5000 && m2.quietFrom == 23 && m2.quietTo == 7, "imported budget & quiet hours")
    expect(m2.hotKeyPreset == .ctrlOptN, "imported hotkey")
    expect(m2.subs.count == 1 && m2.subs[0].name == "Cursor Pro" && m2.subs[0].source == "Claude Code", "imported subscriptions")
}

// 8. Боковые ушки в стиле iPhone 16 Pro Max и цвет обложки
run("iPhone 16 Pro Max Compact Wings & ArtworkColorExtractor") {
    func solidImage(_ color: NSColor) -> NSImage {
        let img = NSImage(size: NSSize(width: 32, height: 32))
        img.lockFocus()
        color.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: 32, height: 32)).fill()
        img.unlockFocus()
        return img
    }

    let redTint = ArtworkColorExtractor.extract(from: solidImage(NSColor(srgbRed: 0.85, green: 0.12, blue: 0.14, alpha: 1)))
    expect(redTint.r > 0.7 && redTint.r > redTint.g * 1.8 && redTint.r > redTint.b * 1.8, "red album cover -> red waveform tint: \(redTint)")

    let blueTint = ArtworkColorExtractor.extract(from: solidImage(NSColor(srgbRed: 0.1, green: 0.3, blue: 0.9, alpha: 1)))
    expect(blueTint.b > 0.7 && blueTint.b > blueTint.r * 1.8, "blue album cover -> blue waveform tint: \(blueTint)")

    let grayTint = ArtworkColorExtractor.extract(from: solidImage(NSColor(srgbRed: 0.3, green: 0.3, blue: 0.3, alpha: 1)))
    expect(abs(grayTint.r - grayTint.b) < 0.05 && grayTint.r > 0.8, "monochrome cover -> silver fallback: \(grayTint)")

    let shapePath = NotchShape(topRadius: 6, bottomRadius: 14).path(in: CGRect(x: 0, y: 0, width: 316, height: 32))
    expect(Int(shapePath.boundingRect.width.rounded()) == 316 && Int(shapePath.boundingRect.height.rounded()) == 32, "NotchShape top+bottom curves bounding rect")

    let suite = "mynotch.wings.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("wings-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let m = Model(defaults: ud, subsURL: dir.appendingPathComponent("s.json"), logURL: dir.appendingPathComponent("l.jsonl"), startTimers: false)
    m.notchW = 200
    expect(!m.wingsVisible && m.collapsedWidth == 200, "idle collapsedWidth == notchW")

    m.nowPlaying = NowPlayingTrack(playerID: "com.spotify.client", playerName: "Spotify", track: "Song", artist: "Artist", playing: true, tint: redTint)
    expect(m.wingsVisible, "wings visible when track active")
    expect(m.collapsedWidth == 200 + 2 * Model.wingWidth + 2 * Model.topFillet, "collapsedWidth includes both wings + top fillets")

    m.showWings = false
    expect(!m.wingsVisible && m.collapsedWidth == 200, "disabling showWings collapses back to notchW")
}

// 9. Отсутствие наложений при минимальных и средних размерах острова
run("IslandLayoutMetrics anti-overlap at small sizes") {
    let smallest = IslandLayoutMetrics(width: 380, height: 160, notchW: 206, notchH: 38, topRadius: 8)
    expect(smallest.estimatedContentHeight <= smallest.height - 16, "all 4 rows fit inside 160pt height with >=16pt margin, got \(smallest.estimatedContentHeight)")
    expect(smallest.sideSlotWidth * 2 + smallest.notchW == smallest.innerWidth, "header slots strictly partition innerWidth around physical notch")
    expect(!smallest.showSubInHeader, "at 380pt width subscription moves out of header into ChipsRow so it never goes under notch")
    expect(smallest.useShortClock, "short HH:mm clock at narrow 380pt width")
    expect(!smallest.showPlayerBadge, "hide player pill at narrow width to protect transport buttons")
    expect(smallest.bottomTrailingForHandle >= 32, "reserved trailing space for resize handle")

    let wide = IslandLayoutMetrics(width: 520, height: 220, notchW: 200, notchH: 34, topRadius: 8)
    expect(wide.showSubInHeader, "at 520pt width subscription fits cleanly to the left of physical notch")
    expect(!wide.useShortClock && wide.showPlayerBadge, "full clock and player badge at wide size")
}

// 10. Все подключённые Bluetooth-соединения Мака + слияние с BLE HID (ioreg BatteryPercent)
run("All Connected Bluetooth Devices & HID Battery Merge") {
    let multiBT = """
    {
      "SPBluetoothDataType": [
        {
          "device_connected": [
            {
              "WH-1000XM4": {
                "device_address": "11:22:33:44:55:01",
                "device_batteryLevelMain": "75%",
                "device_minorType": "Headphones"
              }
            },
            {
              "DualSense Wireless Controller": {
                "device_address": "11:22:33:44:55:02",
                "device_batteryLevelMain": "18%",
                "device_minorType": "Gamepad"
              }
            },
            {
              "MX Master 3S": {
                "device_address": "11:22:33:44:55:03",
                "device_minorType": "Mouse"
              }
            },
            {
              "Divoom MiniToo-Audio": {
                "device_address": "11:22:33:44:55:04",
                "device_minorType": "Hi-Fi Stereo"
              }
            }
          ]
        }
      ]
    }
    """.data(using: .utf8)!

    let ioRegPlist = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <array>
      <dict>
        <key>Product</key><string>MX Master 3S</string>
        <key>Transport</key><string>Bluetooth Low Energy</string>
        <key>BatteryPercent</key><integer>64</integer>
      </dict>
      <dict>
        <key>Product</key><string>Node 75 LP-1</string>
        <key>Transport</key><string>Bluetooth Low Energy</string>
        <key>BatteryPercent</key><integer>91</integer>
      </dict>
    </array>
    </plist>
    """.data(using: .utf8)!

    let hid = DevicesService.parseIORegBatteryPlist(ioRegPlist)
    expect(hid.count == 2, "parsed 2 BLE HID entries from ioreg XML")

    let parsed = DevicesService.parseBluetoothJSON(multiBT, hidBatteries: hid)
    expect(parsed.connectedDevices.count == 5, "all 5 active BT + BLE HID devices included, got \(parsed.connectedDevices.count)")

    let mouse = parsed.connectedDevices.first { $0.name == "MX Master 3S" }
    expect(mouse?.kind == .mouse && mouse?.battery == 64, "MX Master 3S merged 64% battery from ioreg")

    let kb = parsed.connectedDevices.first { $0.name == "Node 75 LP-1" }
    expect(kb?.kind == .keyboard && kb?.battery == 91, "BLE keyboard Node 75 LP-1 added from ioreg with 91%")

    let pad = parsed.connectedDevices.first { $0.name.contains("DualSense") }
    expect(pad?.kind == .gamepad && pad?.battery == 18 && pad?.isLowBattery == true, "DualSense detected as low battery gamepad")

    let speaker = parsed.connectedDevices.first { $0.name.contains("Divoom") }
    expect(speaker?.kind == .speaker && speaker?.connected == true && speaker?.battery == nil, "Connected BT speaker without battery sensor still visible")
}

// 11. Реальный спектральный анализатор звука (FFT БПФ: тишина, бас-бочка, высокие частоты) и стили эквалайзера
run("AudioBeatService FFT Spectrum & Equalizer Styles") {
    var base = 0.08
    var peak = 0.04

    // Тишина
    let silence = [Float](repeating: 0, count: 512)
    let silentFrame = AudioBeatService.analyzeMonoSamples(silence, bassBaseline: &base, rollingPeak: &peak)
    expect(!silentFrame.isLiveAudio && silentFrame.rms == 0, "silence produces idle non-live frame")

    // Суб-бас 93.75 Гц (точно бин 1 при 48 кГц / 512)
    var bassWave = [Float](repeating: 0, count: 512)
    for i in 0..<512 {
        bassWave[i] = 0.65 * sin(2.0 * .pi * 93.75 * Float(i) / 48000.0)
    }
    var bassFrame = AudioBeatFrame.idle
    for _ in 0..<3 {
        bassFrame = AudioBeatService.analyzeMonoSamples(bassWave, previous: bassFrame, bassBaseline: &base, rollingPeak: &peak)
    }
    expect(bassFrame.isLiveAudio, "bass wave marked as live audio")
    expect(bassFrame.bands[0] > bassFrame.bands[7] * 2.5, "sub-bass band dominates high treble on 94 Hz kick: \(bassFrame.bands[0]) vs \(bassFrame.bands[7])")
    expect(bassFrame.beatPulse > 0.1, "kick transient triggers beatPulse > 0.1, got \(bassFrame.beatPulse)")

    // Высокие частоты 6500 Гц
    var hiHatWave = [Float](repeating: 0, count: 512)
    for i in 0..<512 {
        hiHatWave[i] = 0.45 * sin(2.0 * .pi * 6500.0 * Float(i) / 48000.0)
    }
    var hatFrame = AudioBeatFrame.idle
    for _ in 0..<4 {
        hatFrame = AudioBeatService.analyzeMonoSamples(hiHatWave, previous: hatFrame, bassBaseline: &base, rollingPeak: &peak)
    }
    expect(hatFrame.bands[7] > hatFrame.bands[0] * 2.0, "treble band dominates sub-bass on 6.5 kHz tone: \(hatFrame.bands[7]) vs \(hatFrame.bands[0])")
    expect(EqualizerStyle.allCases.count == 4, "4 equalizer styles available (bars, circle, wave, dots)")
}

// 12. API-квоты (OpenRouter, OpenAI, Anthropic, DeepSeek) и локальные логи токенов Claude Code / Codex
run("QuotaService API Parsers & Local Token Scanners") {
    let orJSON = #"{"data":{"usage_monthly":14.25,"limit":50.0}}"#.data(using: .utf8)!
    let orParsed = QuotaService.parseOpenRouterKeyJSON(orJSON)
    expect(orParsed?.used == 14.25 && orParsed?.limit == 50.0, "OpenRouter usage & limit parsed")

    let oaiJSON = #"{"data":[{"results":[{"amount":{"value":8.40,"currency":"usd"}},{"amount":{"value":3.10,"currency":"usd"}}]}]}"#.data(using: .utf8)!
    expect(abs((QuotaService.parseOpenAICostsJSON(oaiJSON) ?? 0) - 11.50) < 0.001, "OpenAI monthly costs summed")

    let antJSON = #"{"data":[{"results":[{"amount":"19.75"}]}]}"#.data(using: .utf8)!
    expect(abs((QuotaService.parseAnthropicCostsJSON(antJSON) ?? 0) - 19.75) < 0.001, "Anthropic cost_report parsed")

    let dsJSON = #"{"is_available":true,"balance_infos":[{"currency":"USD","total_balance":"9.85"}]}"#.data(using: .utf8)!
    let dsParsed = QuotaService.parseDeepSeekBalanceJSON(dsJSON)
    expect(dsParsed?.balance == 9.85 && dsParsed?.currency == "USD", "DeepSeek balance parsed")

    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("quota-scan-\(UUID().uuidString)")
    let claudeProj = tmp.appendingPathComponent("claude/projA")
    let codexDir = tmp.appendingPathComponent("codex/2026/12/16")
    try FileManager.default.createDirectory(at: claudeProj, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    let claudeLog = """
    {"message":{"usage":{"input_tokens":1200,"output_tokens":300,"cache_creation_input_tokens":500}}}
    {"message":{"usage":{"input_tokens":800,"output_tokens":200}}}
    """
    try claudeLog.write(to: claudeProj.appendingPathComponent("s1.jsonl"), atomically: true, encoding: .utf8)

    let codexLog = """
    {"payload":{"info":{"total_token_usage":{"total_tokens":15000}}}}
    {"payload":{"info":{"total_token_usage":{"total_tokens":42000}}}}
    """
    try codexLog.write(to: codexDir.appendingPathComponent("rollout.jsonl"), atomically: true, encoding: .utf8)

    let cStats = QuotaService.scanLocalClaudeCodeTokens(rootDir: tmp.appendingPathComponent("claude"), since: Date().addingTimeInterval(-3600))
    expect(cStats.tokens == 3000 && cStats.messages == 2, "Claude Code local JSONL tokens summed: \(cStats)")

    let xStats = QuotaService.scanLocalCodexTokens(rootDir: tmp.appendingPathComponent("codex"), since: Date().addingTimeInterval(-3600))
    expect(xStats.tokens == 42000 && xStats.sessions == 1, "Codex local JSONL takes max session cumulative tokens: \(xStats)")

    let acc = QuotaAccount(provider: .openrouter, title: "OpenRouter", used: 45, limit: 50)
    expect(acc.isNearLimit && abs((acc.usageRatio ?? 0) - 0.9) < 0.001, "90% quota triggers near-limit warning")
}

// 13. Гибкий таймер Помодоро (произвольные минуты, часы, +/- на лету) и 7-дневный бейдж Календаря
run("Flexible Pomodoro & Extended Calendar Badges") {
    let p = PomodoroService()
    p.applyCustomMinutes(47, startImmediately: false)
    expect(p.workMinutes == 47 && p.remaining == 47 * 60 && p.formatted == "47:00", "custom 47-min Pomodoro")

    p.applyCustomMinutes(135, startImmediately: false)
    expect(p.formatted == "2:15:00", "2h 15m Pomodoro formats with hours, got \(p.formatted)")

    p.adjustRemaining(deltaSeconds: 300)
    expect(p.remaining == 140 * 60, "+5 min live adjustment")

    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let ongoing = UpcomingMeeting(title: "Синк", startDate: now.addingTimeInterval(-300), endDate: now.addingTimeInterval(1200), calendarTitle: "Работа")
    expect(ongoing.badgeText(now: now) == "Синк · сейчас", "ongoing meeting badge")
}

// 14. Питомцы вокруг острова: геометрия контура, игра с мячиком, голод/еда, отключение мисок, будка и когтеточка
run("PetWorldService Dog & Cat Behavior, Ball Physics, Food & Props") {
    let geom = PetPerimeterGeometry(islandWidth: 220, islandHeight: 34, notchHeight: 34)
    expect(geom.groundY(at: geom.islandLeft - 50) == 34, "left menu-bar shoulder groundY == notchH")
    expect(geom.groundY(at: geom.islandRight + 50) == 34, "right menu-bar shoulder groundY == notchH")
    expect(geom.groundY(at: geom.islandLeft + 110) == 34 + 24, "under-island promenade sits 24pt below island rim")

    let world = PetWorldService()
    let bothCfg = PetWorldConfig(selection: .both, foodEnabled: true, foodKind: .fish, ballEnabled: true, propsEnabled: true, pace: .playful, scale: 1.1)
    world.resetWorld(geometry: geom, config: bothCfg)

    var snap = world.stepForTesting(dt: 0.05)
    expect(snap.pets.count == 2, "both dog and cat spawned")

    // Бросок мячика -> оба питомца бегут играть и пинают мячик
    world.tossBallNow()
    var kicked = false
    for _ in 0..<160 {
        snap = world.stepForTesting(dt: 0.05)
        if !snap.particles.filter({ $0.text == "✦" }).isEmpty {
            kicked = true
            break
        }
    }
    expect(kicked, "pets chased and kicked the ball, spawning impact spark")

    // Насыпаем еду и зовём кушать -> питомцы доходят до мисок, едят и снижают голод до 0
    world.refillBowlsAndCallToEat()
    for _ in 0..<240 {
        snap = world.stepForTesting(dt: 0.05)
    }
    let dogAfterMeal = snap.pets.first { $0.species == .dog }!
    expect(dogAfterMeal.hunger < 15.0 && snap.dogBowlFill < 0.95, "dog ate food from bowl: hunger=\(dogAfterMeal.hunger), bowl=\(snap.dogBowlFill)")

    // Отключение еды убирает голод и переводит из состояния еды в прогулку
    var noFoodCfg = bothCfg
    noFoodCfg.foodEnabled = false
    noFoodCfg.selection = .cat
    world.syncConfiguration(geometry: geom, config: noFoodCfg)
    snap = world.stepForTesting(dt: 0.05)
    expect(snap.pets.count == 1 && snap.pets[0].species == .cat && snap.pets[0].hunger == 0, "only cat active and hunger=0 when food disabled")

    // Отправка кота к когтеточке -> точит когти и раскачивает помпон
    world.sendPetsHome()
    var scratched = false
    for _ in 0..<180 {
        snap = world.stepForTesting(dt: 0.05)
        if snap.pets[0].state == .scratchingPost || snap.pets[0].state == .restingAtHome {
            scratched = true
            break
        }
    }
    expect(scratched, "cat reached scratching post and started scratching/resting")

    // Полное выключение питомцев
    var offCfg = noFoodCfg
    offCfg.selection = .off
    world.syncConfiguration(geometry: geom, config: offCfg)
    snap = world.stepForTesting(dt: 0.05)
    expect(snap.pets.isEmpty, "turning pets off clears active actors")

    // Экспорт и импорт настроек питомцев в JSON-профиль
    let s1 = "mynotch.pet1.\(UUID().uuidString)"
    let s2 = "mynotch.pet2.\(UUID().uuidString)"
    let ud1 = UserDefaults(suiteName: s1)!
    let ud2 = UserDefaults(suiteName: s2)!
    defer {
        ud1.removePersistentDomain(forName: s1)
        ud2.removePersistentDomain(forName: s2)
    }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("petexp-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let m1 = Model(defaults: ud1, subsURL: dir.appendingPathComponent("s1.json"), logURL: dir.appendingPathComponent("l1.jsonl"), startTimers: false)
    m1.petModeRaw = PetSelection.dog.rawValue
    m1.petFoodEnabled = false
    m1.petFoodRaw = PetFoodKind.meat.rawValue
    m1.petScale = 1.25
    let exported = try JSONSerialization.jsonObject(with: try m1.exportJSONData()) as! [String: Any]

    let m2 = Model(defaults: ud2, subsURL: dir.appendingPathComponent("s2.json"), logURL: dir.appendingPathComponent("l2.jsonl"), startTimers: false)
    m2.apply(exported)
    expect(m2.petSelection == .dog && m2.petFoodEnabled == false && m2.petFood == .meat && abs(m2.petScale - 1.25) < 0.01, "pet settings round-trip export/import")
}

// 15. BLE GATT клавиатуры и аксессуары через IOKit Accessory Power Sources + pmset fallback
run("IOKit Accessory Power Sources BLE Keyboard Battery & pmset Fallback") {
    let btOnlyNameJSON = """
    {
      "SPBluetoothDataType": [
        {
          "device_connected": [
            {
              "Node 75 LP-1": {
                "device_address": "AA:00:50:01:BB:CC",
                "device_minorType": "Keyboard",
                "device_services": "0x400020 < HID BLE >"
              }
            }
          ]
        }
      ]
    }
    """.data(using: .utf8)!

    let iopsDicts: [[String: Any]] = [
        [
            "Name": "InternalBattery-0",
            "Type": "InternalBattery",
            "Transport Type": "Internal",
            "Current Capacity": 68,
        ],
        [
            "Name": "Node 75 LP-1",
            "Type": "Accessory Source",
            "Transport Type": "Bluetooth LE",
            "Accessory Category": "Keyboard",
            "Power Source State": "Battery Power",
            "Current Capacity": 17,
        ],
        [
            "Name": "Demo Buds Case",
            "Type": "Accessory Source",
            "Transport Type": "Bluetooth LE",
            "Accessory Category": "Audio Battery Case",
            "Part Identifier": "Case",
            "Current Capacity": 63,
        ],
        [
            "Name": "Demo Buds",
            "Type": "Accessory Source",
            "Transport Type": "Bluetooth LE",
            "Accessory Category": "Headset",
            "Part Identifier": "Combined",
            "Is Charging": 1,
            "Current Capacity": 100,
            "Combined Parts": [
                ["Part Identifier": "Left", "Current Capacity": 98],
                ["Part Identifier": "Right", "Current Capacity": 100],
            ],
        ],
    ]

    let parsedAcc = DevicesService.parseIOPSAccessoryDicts(iopsDicts)
    expect(parsedAcc.count == 2, "InternalBattery skipped, Case+Combined merged into 1 audio entry + 1 keyboard entry, got \(parsedAcc.count)")

    let merged = DevicesService.parseBluetoothJSON(btOnlyNameJSON, accessoryPower: parsedAcc)
    let kb = merged.connectedDevices.first { $0.name == "Node 75 LP-1" }
    expect(kb?.kind == .keyboard && kb?.battery == 17 && kb?.isLowBattery == true, "BLE keyboard Node 75 LP-1 shows 17% battery from IOPS: \(String(describing: kb))")
    expect(kb?.chipLabel == "Node 75 LP-1 17%", "chipLabel includes keyboard name and 17%, got \(String(describing: kb?.chipLabel))")

    let buds = parsedAcc.first { $0.name == "Demo Buds" }
    expect(buds?.leftBattery == 98 && buds?.rightBattery == 100 && buds?.caseBattery == 63 && buds?.charging == true, "Combined L/R + Case merged")

    let pmsetSample = """
    Now drawing from 'AC Power'
     -InternalBattery-0 (id=23068771)\t67%; charging; 1:06 remaining present: true
     - (id=42014181)\t63%; discharging present: true
     -Node 75 LP-1 (id=39589351)\t17%;
    """
    let pmParsed = DevicesService.parsePmsetAccpsOutput(pmsetSample)
    expect(pmParsed.count == 1 && pmParsed[0].name == "Node 75 LP-1" && pmParsed[0].battery == 17, "pmset -g accps fallback parsed 17%")
}

// 16. Полка файлов (сжатие картинок + текстовые сниппеты) и защита буфера обмена от паролей 1Password/Keychain
run("FileTrayService Image Compression & ClipboardNotesService Security") {
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("tray-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }

    // Генерируем тестовый PNG 120x120 и проверяем сжатие в JPEG
    let pngURL = tmp.appendingPathComponent("photo.png")
    let img = NSImage(size: NSSize(width: 120, height: 120))
    img.lockFocus()
    NSColor.systemTeal.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 120, height: 120)).fill()
    img.unlockFocus()
    let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
    try rep.representation(using: .png, properties: [:])!.write(to: pngURL)

    let tray = FileTrayService(storageURL: tmp.appendingPathComponent("tray.json"))
    expect(tray.addFileURL(pngURL), "PNG added to FileTray")
    let comp = FileTrayService.compressImage(at: pngURL)
    expect(comp != nil && FileManager.default.fileExists(atPath: comp!.outputURL.path), "compressed JPEG written to disk")

    let snippetURL = tray.addDroppedText("Быстрый фрагмент текста на полку")
    expect(snippetURL != nil && tray.items.count == 2, "dropped text saved as snippet on tray")

    // Буфер обмена: секреты игнорируются, обычный текст и заметка сохраняются
    expect(ClipboardNotesService.shouldIgnorePasteboardTypes(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]), "1Password/Keychain concealed clipboard skipped")
    expect(!ClipboardNotesService.shouldIgnorePasteboardTypes(["public.utf8-plain-text"]), "normal text allowed")

    let notesFile = tmp.appendingPathComponent("scratchpad.txt")
    let clip = ClipboardNotesService(notesURL: notesFile)
    clip.recordText("https://mynotch.vercel.app")
    clip.recordText("вторая строка")
    clip.recordText("https://mynotch.vercel.app") // повтор поднимается наверх без дубля
    expect(clip.history.count == 2 && clip.history[0].text == "https://mynotch.vercel.app", "clipboard history deduplicates and orders")
    clip.scratchpad = "Купить батарейки и проверить PR"
    let reloaded = ClipboardNotesService(notesURL: notesFile)
    expect(reloaded.scratchpad == "Купить батарейки и проверить PR", "scratchpad note persisted to disk")
}

// 17. Системные HUD, пуш низкого заряда Bluetooth <= 15%, статус ИИ-агентов и парсер портов localhost
run("SystemHUD Low-BT Alerts, AgentStatusService & LocalServers lsof Parser") {
    let hud = SystemHUDService()
    var notifications: [(String, String)] = []
    let lowKB = BluetoothDeviceItem(id: "kb1", name: "Node 75", kind: .keyboard, connected: true, battery: 14)

    hud.tickMicrophoneAndBatteryAlerts(
        devices: [lowKB],
        hudEnabled: true,
        lowBatteryAlertsEnabled: true,
        isQuietNow: false
    ) { notifications.append(($0, $1)) }

    expect(notifications.count == 1 && hud.activeHUD?.kind == .lowBattery, "14% BT device fires low-battery HUD & notification")

    // Повторный тик с тем же зарядом не спамит
    hud.tickMicrophoneAndBatteryAlerts(
        devices: [lowKB],
        hudEnabled: true,
        lowBatteryAlertsEnabled: true,
        isQuietNow: false
    ) { notifications.append(($0, $1)) }
    expect(notifications.count == 1, "low-battery alert deduplicated per charge cycle")

    // Статус ИИ-агентов
    let now = Date()
    let rawAgents: [[String: Any]] = [
        ["agent": "Claude Code", "state": "waiting", "task": "Ждёт ревью", "unix": now.timeIntervalSince1970],
        ["agent": "Codex", "state": "working", "task": "Билд", "unix": now.timeIntervalSince1970],
    ]
    let agents = AgentStatusService.parseAgentStatusJSONArray(rawAgents, now: now)
    expect(agents.count == 2 && agents.first(where: { $0.agentName == "Claude Code" })?.state == .waiting, "parsed waiting Claude Code status")

    // Локальные dev-серверы из вывода lsof
    let sampleLsof = """
    p101
    cControlCe
    n*:5000
    p4321
    cnode
    n*:3000
    p5512
    cpython3
    n127.0.0.1:8000
    p9911
    cbun
    n[::1]:5173
    """
    let ports = LocalServersService.parseLsofOutput(sampleLsof)
    expect(ports.map(\.port) == [3000, 5173, 8000], "filtered ControlCenter on :5000 and kept dev servers :3000, :5173, :8000, got \(ports.map(\.port))")
}

// 18. Все 5 питомцев, интерактив мышкой (погладить + бросить мяч), танцы под бит, флаг агента и ночной фонарик
run("5 Pets Squad, Mouse Petting, Ball Drag/Fling, Beat Dance & Night Lantern") {
    let geom = PetPerimeterGeometry(islandWidth: 220, islandHeight: 34, notchHeight: 34)
    let world = PetWorldService()
    let allCfg = PetWorldConfig(
        selection: .all,
        foodEnabled: true,
        foodKind: .meat,
        ballEnabled: true,
        propsEnabled: true,
        pace: .playful,
        scale: 1.0,
        nightLanternOn: true,
        musicPlaying: true
    )
    world.resetWorld(geometry: geom, config: allCfg)
    var snap = world.stepForTesting(dt: 0.05, beatPulse: 0.85)
    expect(snap.pets.count == 5, "all 5 species (dog, cat, parrot, fox, robodog) active")
    expect(snap.pets.contains(where: { $0.danceBounce < -0.5 }), "pets bounce/dance to live music beatPulse")

    // Поглаживание питомца курсором мыши
    let firstPet = snap.pets[0]
    let petHitPoint = CGPoint(x: firstPet.x, y: firstPet.y - 8)
    expect(world.isInteractiveTarget(at: petHitPoint), "hitTest recognizes cursor over pet")
    expect(!world.isInteractiveTarget(at: CGPoint(x: 2, y: 2)), "hitTest passes clicks through empty background")
    expect(world.petAnimal(at: petHitPoint), "petAnimal triggers petting state")
    snap = world.stepForTesting(dt: 0.02)
    expect(snap.pets[0].state == .beingPetted, "pet entered .beingPetted happy state")

    // Перетаскивание и бросок мячика мышкой
    let ballPt = CGPoint(x: snap.ball.x, y: snap.ball.y)
    world.beginOrUpdateInteraction(at: ballPt, timestamp: 100.0)
    world.beginOrUpdateInteraction(at: CGPoint(x: ballPt.x + 25, y: ballPt.y - 15), timestamp: 100.08)
    world.endBallDrag()
    snap = world.stepForTesting(dt: 0.02)
    expect(abs(snap.ball.vx) > 20, "mouse fling imparted horizontal velocity to ball: vx=\(snap.ball.vx)")

    // Реакция питомцев на сигнал ИИ-агента
    world.celebrateAgentEvent(agentName: "Claude Code")
    snap = world.stepForTesting(dt: 0.02)
    expect(snap.particles.contains(where: { $0.text == "⚑" }), "agent alert spawned celebration flag above pets")
}

// 19. Виджет зелёных колец заряда macOS (MacBook + AirPods + Кейс AirPods + Клавиатура), отступ сверху и автовысота модулей
run("macOS Battery Rings (MacBook, AirPods, Case, Keyboard), Top Inset & Auto-Height") {
    // Точная имитация состояния Mac: клавиатура в device_connected, а AirPods + Кейс передают заряд через IOPS Bluetooth LE без device_rssi
    let btJSON = """
    {
      "SPBluetoothDataType": [
        {
          "device_connected": [
            {
              "Node 75 LP-1": {
                "device_address": "AA:00:50:01:BB:CC",
                "device_minorType": "Keyboard"
              }
            }
          ],
          "device_not_connected": [
            {
              "AirPods Pro 2": {
                "device_address": "EC:73:79:00:11:22",
                "device_minorType": "Headphones"
              }
            }
          ]
        }
      ]
    }
    """.data(using: .utf8)!

    let iopsDicts: [[String: Any]] = [
        [
            "Name": "AirPods Pro 2 Case",
            "Type": "Accessory Source",
            "Transport Type": "Bluetooth LE",
            "Accessory Category": "Audio Battery Case",
            "Part Identifier": "Case",
            "Is Present": 1,
            "Current Capacity": 63,
        ],
        [
            "Name": "AirPods Pro 2",
            "Type": "Accessory Source",
            "Transport Type": "Bluetooth LE",
            "Accessory Category": "Headset",
            "Part Identifier": "Combined",
            "Is Charging": 1,
            "Is Present": 1,
            "Current Capacity": 100,
        ],
        [
            "Name": "Node 75 LP-1",
            "Type": "Accessory Source",
            "Transport Type": "Bluetooth LE",
            "Accessory Category": "Keyboard",
            "Is Present": 1,
            "Current Capacity": 17,
        ],
    ]

    let acc = DevicesService.parseIOPSAccessoryDicts(iopsDicts)
    let btParsed = DevicesService.parseBluetoothJSON(btJSON, accessoryPower: acc)
    expect(btParsed.airPodsLevel == 100 && btParsed.airPodsCase == 63, "AirPods 100% + Case 63% populated from IOPS even without SPBluetooth RSSI")

    let suite = "mynotch.rings.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rings-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let m = Model(defaults: ud, subsURL: dir.appendingPathComponent("s.json"), logURL: dir.appendingPathComponent("l.jsonl"), startTimers: false)
    m.macBatteryPercent = 91
    m.macBatteryCharging = true

    let rings = m.buildBatteryRingItems(devices: btParsed.connectedDevices)
    expect(rings.count == 4, "4 rings built: MacBook, Node 75 LP-1, AirPods Pro 2, AirPods Case, got \(rings.map(\.title))")
    expect(rings.contains(where: { $0.symbolName == "laptopcomputer" && $0.percent == 91 && $0.charging }), "MacBook 91% charging ring")
    expect(rings.contains(where: { $0.symbolName == "airpodspro" && $0.percent == 100 && $0.charging }), "AirPods 100% charging ring")
    expect(rings.contains(where: { $0.symbolName == "airpodspro.chargingcase.wireless.fill" && $0.percent == 63 }), "AirPods Case 63% ring")
    expect(rings.contains(where: { $0.symbolName == "keyboard.fill" && $0.percent == 17 }), "Keyboard 17% ring")

    // Проверка автоподстройки высоты острова при переносе чипов на 2-3 строки и смене стиля батареи
    m.height = 190
    m.topInset = 9
    m.wrappedChipsHeight = 30
    let h1 = m.effectiveExpandedHeight
    m.wrappedChipsHeight = 76
    let h2 = m.effectiveExpandedHeight
    expect(h2 >= h1 + 38, "effectiveExpandedHeight dynamically grows when chips wrap onto multiple lines: \(h1) -> \(h2)")

    m.batteryStyleRaw = BatteryDisplayStyle.percentOnly.rawValue
    expect(m.batteryStyle == .percentOnly && m.effectiveExpandedHeight < h2, "switching to percentOnly reduces needed height")
}

// 20. Масштабирование интерфейса внутри острова (uiScale 0.85...1.75 для 2K / 4K мониторов)
run("Dynamic Island Interior UI Scaling (uiScale 85%...175% for 4K Displays)") {
    let suite = "mynotch.scale.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("scale-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let m = Model(defaults: ud, subsURL: dir.appendingPathComponent("s.json"), logURL: dir.appendingPathComponent("l.jsonl"), startTimers: false)
    expect(abs(m.uiScale - 1.0) < 0.001, "default uiScale is 1.0 (100%)")

    m.width = 500
    m.height = 190
    m.wrappedChipsHeight = 32
    let baseW = m.effectiveExpandedWidth
    let baseH = m.effectiveExpandedHeight
    expect(abs(baseW - 500) < 0.01, "at 100% effectiveExpandedWidth == 500, got \(baseW)")

    // Увеличиваем масштаб интерфейса до 140% (пресет для 4K мониторов)
    m.uiScale = 1.4
    let scaledW = m.effectiveExpandedWidth
    let scaledH = m.effectiveExpandedHeight
    expect(abs(scaledW - 700) < 0.01, "at 140% effectiveExpandedWidth scales 500 -> 700, got \(scaledW)")
    expect(scaledH > baseH * 1.30, "effectiveExpandedHeight scales proportionally: \(baseH) -> \(scaledH)")

    // Векторные метрики компоновки увеличивают обложку, чипы и эквалайзер, сохраняя логическую ширину 500 (!isCompactWidth)
    let lay100 = IslandLayoutMetrics(width: 500, height: 210, notchW: 200, notchH: 32, scale: 1.0)
    let lay140 = IslandLayoutMetrics(width: 700, height: 294, notchW: 200, notchH: 32, scale: 1.4)
    expect(!lay140.isCompactWidth && !lay140.isCompactHeight, "logical 500x210 at 140% keeps full layout mode")
    expect(abs(lay140.artworkSize - lay100.artworkSize * 1.4) < 0.01, "artworkSize scales 50 -> 70: \(lay140.artworkSize)")
    expect(abs(lay140.chipFontSize - lay100.chipFontSize * 1.4) < 0.01, "chipFontSize scales 11 -> 15.4: \(lay140.chipFontSize)")
    expect(abs(lay140.eqMaxHeight - lay100.eqMaxHeight * 1.4) < 0.01, "eqMaxHeight scales 22 -> 30.8: \(lay140.eqMaxHeight)")

    // Экспорт и импорт JSON сохраняют uiScale и ограничивают выход за пределы 0.85...1.75
    m.uiScale = 1.45
    let exported = try m.exportJSONData()
    let parsed = try JSONSerialization.jsonObject(with: exported) as! [String: Any]
    let m2 = Model(defaults: ud, subsURL: dir.appendingPathComponent("s2.json"), logURL: dir.appendingPathComponent("l2.jsonl"), startTimers: false)
    m2.uiScale = 1.0
    m2.apply(parsed)
    expect(abs(m2.uiScale - 1.45) < 0.001, "JSON export/import round-trips uiScale 1.45")

    m2.apply(["settings": ["uiScale": 3.0]])
    expect(abs(m2.uiScale - 1.75) < 0.001, "apply() clamps uiScale upper bound to 1.75")
    m2.apply(["settings": ["uiScale": 0.3]])
    expect(abs(m2.uiScale - 0.85) < 0.001, "apply() clamps uiScale lower bound to 0.85")
}

// 21. Полноширинный реалистичный эквалайзер на реальном миксе (бочка + вокал + хэты одновременно) и стабильный холст без ресайза на hover
run("Full-Spectrum Mixed Music Equalizer (Left/Center/Right Active) & Zero-Resize Hover Canvas") {
    var base = 0.08
    var peak = 0.04
    var bPeaks = Array(repeating: 0.03, count: 9)

    // Реальный музыкальный микс: мощная бочка 94 Гц (0.65) + вокал 1050 Гц (0.11) + синт 3200 Гц (0.06) + хай-хэт 6800 Гц (0.036) + воздух 9500 Гц (0.024) одновременно!
    var mix = [Float](repeating: 0, count: 1024)
    for i in 0..<1024 {
        let t = Float(i) / 48000.0
        mix[i] =
            0.65 * sin(2.0 * .pi * 94.0 * t) +
            0.11 * sin(2.0 * .pi * 1050.0 * t) +
            0.06 * sin(2.0 * .pi * 3200.0 * t) +
            0.036 * sin(2.0 * .pi * 6800.0 * t) +
            0.024 * sin(2.0 * .pi * 9500.0 * t)
    }

    var frame = AudioBeatFrame.idle
    for _ in 0..<5 {
        frame = AudioBeatService.analyzeMonoSamples(
            mix,
            previous: frame,
            bassBaseline: &base,
            rollingPeak: &peak,
            bandPeaks: &bPeaks,
            stereoBalance: 0.0
        )
    }

    // Проверяем, что мощный суб-бас НЕ подавляет средние и высокие частоты на правой стороне эквалайзера
    expect(frame.bands[0] > 0.65, "sub-bass band active on mixed track: \(frame.bands[0])")
    expect(frame.bands[4] > 0.60, "center vocal band active despite heavy kick: \(frame.bands[4])")
    expect(frame.bands[6] > 0.58, "presence band active despite heavy kick: \(frame.bands[6])")
    expect(frame.bands[7] > 0.58, "hi-hat treble band active despite heavy kick: \(frame.bands[7])")
    expect(frame.bands[8] > 0.55, "air brilliance band active despite heavy kick: \(frame.bands[8])")

    let nine = frame.visualNineBars
    let leftAvg = (nine[0] + nine[1] + nine[2]) / 3.0
    let centerAvg = (nine[3] + nine[4] + nine[5]) / 3.0
    let rightAvg = (nine[6] + nine[7] + nine[8]) / 3.0
    expect(leftAvg > 0.50 && centerAvg > 0.50 && rightAvg > 0.50, "all 3 zones (left=\(leftAvg), center=\(centerAvg), right=\(rightAvg)) dance lively on mixed music")

    // Стереопанорама вправо (+0.85) поднимает правое крыло выше левого при равных частотах
    let pannedRight = AudioBeatFrame(bands: Array(repeating: 0.65, count: 9), beatPulse: 0.3, rms: 0.5, stereoBalance: 0.85, isLiveAudio: true)
    let prNine = pannedRight.visualNineBars
    expect(prNine[8] > prNine[0] + 0.12, "right stereo pan boosts right bars over left bars: R=\(prNine[8]) vs L=\(prNine[0])")

    // Проверка инвариантности размера холста PetPerimeterGeometry при раскрытии по наведению (0 вызовов setFrame)
    let fixedW: CGFloat = 700 + 2 * PetPerimeterGeometry.shoulderWidth
    let fixedH: CGFloat = 310 + PetPerimeterGeometry.bottomMargin
    let collapsedGeom = PetPerimeterGeometry(islandWidth: 200, islandHeight: 32, notchHeight: 32, canvasWidthOverride: fixedW, canvasHeightOverride: fixedH)
    let expandedGeom = PetPerimeterGeometry(islandWidth: 700, islandHeight: 310, notchHeight: 32, canvasWidthOverride: fixedW, canvasHeightOverride: fixedH)
    expect(collapsedGeom.canvasWidth == expandedGeom.canvasWidth && collapsedGeom.canvasHeight == expandedGeom.canvasHeight, "pet canvas frame size stays 100% constant across hover expand/collapse")
    expect(abs((collapsedGeom.islandLeft + collapsedGeom.islandRight) * 0.5 - (expandedGeom.islandLeft + expandedGeom.islandRight) * 0.5) < 0.01, "island remains centered inside fixed pet canvas")
}

// 22. Фильтрация виртуальных камер (OBS Virtual Camera и др.) в Зеркале в пользу физической FaceTime HD Camera
run("CameraMirrorService Ignores Orphaned OBS Virtual Camera & Picks FaceTime HD Camera") {
    let obsVirtual = VideoCameraCandidate(
        uniqueID: "obs-virt-1",
        localizedName: "OBS Virtual Camera",
        manufacturer: "OBS Project",
        isBuiltIn: false
    )
    let faceTime = VideoCameraCandidate(
        uniqueID: "apple-facetime-hd",
        localizedName: "FaceTime HD Camera",
        manufacturer: "Apple Inc.",
        isBuiltIn: true,
        isFrontPosition: true
    )
    let externalUSB = VideoCameraCandidate(
        uniqueID: "logitech-brio",
        localizedName: "Logitech BRIO",
        manufacturer: "Logitech",
        isBuiltIn: false
    )

    expect(obsVirtual.isVirtualCamera, "OBS Virtual Camera recognized as virtual stub")
    expect(!faceTime.isVirtualCamera && !externalUSB.isVirtualCamera, "physical cameras are not flagged virtual")

    // Даже если OBS Virtual Camera стоит ПЕРВОЙ в системном списке AVCaptureDevice, выбирается FaceTime HD Camera
    let picked = CameraMirrorService.selectPreferredCameraID(from: [obsVirtual, externalUSB, faceTime])
    expect(picked == "apple-facetime-hd", "FaceTime HD Camera selected over first-listed OBS Virtual Camera, got \(picked ?? "nil")")

    // В режиме закрытой крышки с внешним 4K-монитором (только OBS + USB камера) выбирается реальная USB-камера
    let pickedClamshell = CameraMirrorService.selectPreferredCameraID(from: [obsVirtual, externalUSB])
    expect(pickedClamshell == "logitech-brio", "physical external camera chosen over OBS Virtual Camera")

    // Если физическая камера недоступна совсем (осталась только заглушка OBS), возвращается nil вместо зависшей заглушки OBS
    let pickedOnlyVirtual = CameraMirrorService.selectPreferredCameraID(from: [obsVirtual])
    expect(pickedOnlyVirtual == nil, "virtual-only OBS stub rejected cleanly")
}

// 23. Файловый буфер обмена со счётчиком файлов и подготовкой URL для перетаскивания в Dock macOS
run("ClipboardNotesService File Buffer, File Counter Pluralization & Pasteboard File Capture") {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-files-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let f1 = dir.appendingPathComponent("presentation.pdf")
    let f2 = dir.appendingPathComponent("screenshot.png")
    let f3 = dir.appendingPathComponent("demo.mp4")
    try Data("pdf-data".utf8).write(to: f1)
    try Data("png-data".utf8).write(to: f2)
    try Data("mp4-data".utf8).write(to: f3)

    let notesURL = dir.appendingPathComponent("scratch.txt")
    let filesJsonURL = dir.appendingPathComponent("clip-files.json")
    let clip = ClipboardNotesService(notesURL: notesURL, filesStorageURL: filesJsonURL)
    expect(clip.fileCount == 0, "starts with 0 files in clipboard buffer")

    // Проверка склонения счётчика файлов для чипа острова
    expect(ClipboardNotesService.filesCountLabel(1) == "1 файл", "1 файл pluralization")
    expect(ClipboardNotesService.filesCountLabel(3) == "3 файла", "3 файла pluralization")
    expect(ClipboardNotesService.filesCountLabel(5) == "5 файлов", "5 файлов pluralization")
    expect(ClipboardNotesService.filesCountLabel(12) == "12 файлов", "12 файлов teen pluralization")
    expect(ClipboardNotesService.filesCountLabel(21) == "21 файл", "21 файл pluralization")

    // Имитация копирования 2 файлов через ⌘C в изолированный NSPasteboard
    let testPB = NSPasteboard(name: NSPasteboard.Name("io.github.lookforexcuses.mynotch.test.\(UUID().uuidString)"))
    testPB.clearContents()
    testPB.writeObjects([f1 as NSURL, f2 as NSURL])
    clip.pollGeneralPasteboard(testPB)
    expect(clip.fileCount == 2 && clip.files[0].name == "presentation.pdf" && clip.files[1].name == "screenshot.png", "pollGeneralPasteboard captured 2 copied files: \(clip.files.map(\.name))")

    // Добавление 3-го файла перетаскиванием (и повтор 1-го файла без дубликата)
    _ = clip.recordFileURLs([f3, f1])
    expect(clip.fileCount == 3, "deduplicated file count is 3, got \(clip.fileCount)")
    expect(clip.fileURLs.count == 3, "all 3 file URLs ready for Dock NSDraggingSession")

    // Проверка сохранения списка файлов на диск и очистки
    let reloaded = ClipboardNotesService(notesURL: notesURL, filesStorageURL: filesJsonURL)
    expect(reloaded.fileCount == 3, "persisted 3 clipboard files across restarts")

    clip.removeFile(path: f2.standardizedFileURL.path)
    expect(clip.fileCount == 2, "removeFile decrements counter to 2")
    clip.clearFiles()
    expect(clip.fileCount == 0, "clearFiles resets counter to 0")
}

// 24. Определение полного имени приложения, фреймворка/проекта и macOS-иконки для локальных портов (v0.8.6)
run("LocalServersService Full App Name, Project Framework & macOS App Icon Resolution") {
    // Прямой macOS .app-бандл (как Dolphin Anty на :3001, где lsof обрезает cDolphin до 7 символов)
    let directAppExec = "/Applications/Dolphin Anty.app/Contents/MacOS/Dolphin Anty"
    expect(
        LocalServersService.extractOutermostAppBundlePath(from: directAppExec) == "/Applications/Dolphin Anty.app",
        "extracts outermost .app path for Dolphin Anty"
    )

    // Вложенный Helper.app внутри основного приложения
    let nestedHelper = "/Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Plugin).app/Contents/MacOS/Code Helper (Plugin)"
    expect(
        LocalServersService.extractOutermostAppBundlePath(from: nestedHelper) == "/Applications/Visual Studio Code.app",
        "extracts outermost parent .app instead of nested Code Helper.app"
    )

    let dolphinMeta = LocalServersService.resolveDisplayMetadata(
        rawCommand: "Dolphin",
        executablePath: directAppExec,
        workingDirectory: "/",
        ancestorAppBundlePaths: [],
        homeDirectory: "/Users/test",
        bundleNameLookup: { path in path == "/Applications/Dolphin Anty.app" ? "Dolphin Anty" : nil },
        directoryFilesLookup: { _ in [] }
    )
    expect(dolphinMeta.appName == "Dolphin Anty", "resolves truncated 'Dolphin' to full 'Dolphin Anty', got \(dolphinMeta.appName)")
    expect(dolphinMeta.iconSourcePath == "/Applications/Dolphin Anty.app", "resolves .app icon source path")

    // CLI dev-сервер Next.js, запущенный из проекта внутри Cursor.app
    let nextMeta = LocalServersService.resolveDisplayMetadata(
        rawCommand: "node",
        executablePath: "/opt/homebrew/bin/node",
        workingDirectory: "/Users/test/projects/mynotch-web",
        ancestorAppBundlePaths: ["/Applications/Cursor.app"],
        homeDirectory: "/Users/test",
        bundleNameLookup: { _ in "Cursor" },
        directoryFilesLookup: { _ in ["package.json", "next.config.mjs"] }
    )
    expect(nextMeta.appName == "Next.js · mynotch-web", "detects Next.js + project folder, got \(nextMeta.appName)")
    expect(nextMeta.iconSourcePath == "/Applications/Cursor.app", "uses launcher .app bundle for CLI server icon")

    // Внешний бинарник вне .app/, порождённый родительским macOS-приложением
    let childHelperMeta = LocalServersService.resolveDisplayMetadata(
        rawCommand: "Anty",
        executablePath: "/Users/test/Library/Application Support/dolphin_anty/browser/anty",
        workingDirectory: "/",
        ancestorAppBundlePaths: ["/Applications/Dolphin Anty.app"],
        homeDirectory: "/Users/test",
        bundleNameLookup: { _ in "Dolphin Anty" },
        directoryFilesLookup: { _ in [] }
    )
    expect(childHelperMeta.appName == "Dolphin Anty" && childHelperMeta.appBundlePath == "/Applications/Dolphin Anty.app", "inherits parent .app name & icon for helper binary")

    // Реальная загрузка иконки системного macOS-приложения и живое чтение PID текущего процесса
    let selfPort = LocalServersService.enrichWithKernelMetadata(
        LocalServerPort(port: 3001, pid: ProcessInfo.processInfo.processIdentifier, processName: "MyNotchTe")
    )
    expect(selfPort.executablePath != nil && !(selfPort.executablePath ?? "").isEmpty, "proc_pidpath resolved live executable path")
    expect(selfPort.chipText.contains(":3001"), "chipText displays app name and port: \(selfPort.chipText)")

    let finderSrv = LocalServerPort(
        port: 3001,
        pid: 0,
        processName: "Finder",
        appName: "Finder",
        appBundlePath: "/System/Library/CoreServices/Finder.app",
        iconSourcePath: "/System/Library/CoreServices/Finder.app"
    )
    let finderIcon = LocalServersService.shared.icon(for: finderSrv)
    expect(finderIcon != nil && (finderIcon?.size.width ?? 0) > 0, "NSWorkspace extracted real macOS icon for .app bundle")
}

// 25. Анонимная телеметрия установок и активных запусков MyNotch (v0.8.7)
run("TelemetryService Anonymous Install UUID, Daily Deduplication & Version Upgrade Funnel") {
    let suiteName = "io.github.lookforexcuses.mynotch.telemetry.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suiteName)!
    defer { ud.removePersistentDomain(forName: suiteName) }

    let telemetry = TelemetryService(defaults: ud)
    let id1 = telemetry.installID
    let id2 = telemetry.installID
    expect(id1.count >= 32 && id1 == id2, "generates and persists stable anonymous install UUID")

    let day1 = Date(timeIntervalSince1970: 1_766_220_000) // 2025-12-20 UTC
    let firstPing = telemetry.preparePingIfNeeded(now: day1, currentVersion: "0.8.7", chip: "Apple M3 Pro", osVersion: "macOS 15.2.0")
    expect(firstPing?.event == "app_install" && firstPing?.version == "0.8.7" && firstPing?.install_id == id1, "first run of v0.8.7 emits app_install")

    let sameDaySecondRun = telemetry.preparePingIfNeeded(now: day1.addingTimeInterval(120), currentVersion: "0.8.7")
    expect(sameDaySecondRun == nil, "deduplicates repeated launches on the same UTC day")

    let day2 = day1.addingTimeInterval(86_400)
    let nextDayPing = telemetry.preparePingIfNeeded(now: day2, currentVersion: "0.8.7")
    expect(nextDayPing?.event == "app_launch", "emits app_launch once on the next UTC day")

    let upgradePing = telemetry.preparePingIfNeeded(now: day2.addingTimeInterval(60), currentVersion: "0.8.8")
    expect(upgradePing?.event == "app_install" && upgradePing?.version == "0.8.8", "upgrading version emits app_install immediately")

    expect(!TelemetryService.detectHardwareChip().isEmpty, "detectHardwareChip returns non-empty CPU brand")
    expect(TelemetryService.detectMacOSVersion().hasPrefix("macOS "), "detectMacOSVersion returns macOS prefix")
}

// 26. Уведомления об обновлении сборки, дедупликация пушей, тихие часы и баннер на острове (v0.8.8)
run("Updater Push Notification Deduplication, Quiet Hours, Release Summary & Snooze Banner") {
    let suiteName = "io.github.lookforexcuses.mynotch.updater.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suiteName)!
    defer { ud.removePersistentDomain(forName: suiteName) }

    let releaseJSON = """
    {
      "tag_name": "v0.8.8",
      "name": "MyNotch v0.8.8: Быстрое обновление сборки в 1 клик",
      "body": "### Что нового\\n- **Обновление в 1 клик прямо на острове**: заметная плашка и системный пуш.",
      "assets": [
        {"name": "MyNotch.zip", "browser_download_url": "https://github.com/LookForExcuses/mynotch/releases/download/v0.8.8/MyNotch.zip"}
      ]
    }
    """.data(using: .utf8)!

    let detailed = Updater.parseReleaseDetailedJSON(releaseJSON)
    expect(detailed?.tag == "v0.8.8", "parsed tag v0.8.8")
    expect(detailed?.summary == "Обновление в 1 клик прямо на острове", "extracted clean release summary: \(detailed?.summary ?? "")")

    let updater = Updater(defaults: ud)
    var hudCalls: [String] = []
    var pushCalls: [(String, String)] = []

    // 1) В тихие часы показывается беззвучный HUD у камеры, а громкий пуш откладывается до окончания тихих часов
    let foundQuiet = updater.applyDiscoveredRelease(
        tag: "v0.8.8",
        assetURL: detailed?.assetURL,
        summary: detailed?.summary ?? "",
        localVersion: "0.8.7",
        userInitiated: false,
        isQuietNow: true,
        showHUD: { hudCalls.append($0) },
        sendPush: { pushCalls.append(($0, $1)) }
    )
    expect(foundQuiet && updater.shouldShowBanner, "updateAvailable & shouldShowBanner active")
    expect(hudCalls == ["v0.8.8"] && pushCalls.isEmpty, "quiet hours suppressed push while showing HUD")

    // 2) После окончания тихих часов отправляется ровно 1 системный пуш для v0.8.8
    _ = updater.applyDiscoveredRelease(
        tag: "v0.8.8",
        assetURL: detailed?.assetURL,
        summary: detailed?.summary ?? "",
        localVersion: "0.8.7",
        userInitiated: false,
        isQuietNow: false,
        showHUD: { hudCalls.append($0) },
        sendPush: { pushCalls.append(($0, $1)) }
    )
    expect(pushCalls.count == 1 && pushCalls[0].0 == "v0.8.8", "sent 1 macOS push once outside quiet hours")

    // 3) Повторная фоновая проверка через 2 часа для той же версии v0.8.8 не дублирует пуш
    _ = updater.applyDiscoveredRelease(
        tag: "v0.8.8",
        assetURL: detailed?.assetURL,
        summary: detailed?.summary ?? "",
        localVersion: "0.8.7",
        userInitiated: false,
        isQuietNow: false,
        showHUD: { hudCalls.append($0) },
        sendPush: { pushCalls.append(($0, $1)) }
    )
    expect(pushCalls.count == 1, "deduplicated push notification for same tag")

    // 4) Скрытие баннера пользователем работает только для текущей версии и сбрасывается при выходе v0.8.9
    updater.dismissBannerForCurrentLatest()
    expect(!updater.shouldShowBanner, "snoozed banner for v0.8.8")

    _ = updater.applyDiscoveredRelease(
        tag: "v0.8.9",
        assetURL: detailed?.assetURL,
        summary: "Новые улучшения",
        localVersion: "0.8.7",
        userInitiated: false,
        isQuietNow: false,
        showHUD: { hudCalls.append($0) },
        sendPush: { pushCalls.append(($0, $1)) }
    )
    expect(updater.shouldShowBanner && pushCalls.count == 2, "newer tag v0.8.9 re-opens banner and sends new push")
}

// 27. Сохранение истории буфера обмена (текст, пины, скриншоты ⌘⌃⇧4) после перезагрузки Mac
run("Reboot-Persistent Clipboard History, Pasteboard Auto-Restore, Pinning, Search & Image Capture") {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-reboot-clip-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let notesURL = dir.appendingPathComponent("scratch.txt")
    let filesURL = dir.appendingPathComponent("files.json")
    let histURL = dir.appendingPathComponent("history.json")

    let clip1 = ClipboardNotesService(notesURL: notesURL, filesStorageURL: filesURL, historyStorageURL: histURL)
    clip1.recordText("git status -sb")
    clip1.recordText("https://mynotch.vercel.app")
    clip1.recordText("ssh prod-server")
    let pinTarget = clip1.history.last!.id // "git status -sb"
    clip1.togglePin(id: pinTarget)
    expect(clip1.history.first?.text == "git status -sb" && clip1.history.first?.pinned == true, "pinned item moves to top")

    // Захват скриншота из буфера (⌘⌃⇧4) на диск
    let img = NSImage(size: NSSize(width: 12, height: 12))
    img.lockFocus()
    NSColor.systemGreen.setFill()
    NSBezierPath.fill(NSRect(x: 0, y: 0, width: 12, height: 12))
    img.unlockFocus()
    if let tiff = img.tiffRepresentation {
        let savedShot = clip1.recordPasteboardImageData(tiff)
        expect(savedShot != nil && clip1.fileCount == 1, "saved ⌘⌃⇧4 clipboard screenshot into persistent file buffer")
    }

    // Имитация перезагрузки Mac: новый экземпляр сервиса + пустой системный NSPasteboard
    let rebootedClip = ClipboardNotesService(notesURL: notesURL, filesStorageURL: filesURL, historyStorageURL: histURL)
    expect(rebootedClip.history.count == 3, "restored all 3 text entries from disk after reboot")
    expect(rebootedClip.history.first?.pinned == true && rebootedClip.history.first?.text == "git status -sb", "preserved pinned state across reboot")
    expect(rebootedClip.fileCount == 1, "preserved captured clipboard screenshot across reboot")

    // Поиск и очистка незакреплённых
    rebootedClip.searchQuery = "vercel"
    expect(rebootedClip.filteredHistory.map(\.text) == ["https://mynotch.vercel.app"], "filteredHistory matches search query")
    rebootedClip.searchQuery = ""
    rebootedClip.clearHistory(includePinned: false)
    expect(rebootedClip.history.count == 1 && rebootedClip.history[0].pinned, "clearHistory keeps pinned snippets intact")

    // Автовосстановление последнего элемента в пустой NSPasteboard после ребута для мгновенного ⌘V
    rebootedClip.clearFiles()
    let freshRebootPB = NSPasteboard(name: NSPasteboard.Name("io.github.lookforexcuses.mynotch.rebootpb.\(UUID().uuidString)"))
    freshRebootPB.clearContents()
    let restored = rebootedClip.restoreLatestToSystemPasteboardIfEmpty(freshRebootPB)
    expect(restored && freshRebootPB.string(forType: .string) == "git status -sb", "auto-restores latest item to empty pasteboard after reboot")
}

// 28. Полная замена Rectangle: геометрия AXUIElement, циклы 1/2 -> 2/3 -> 1/3, четверти и перенос окна на 4K-монитор
run("Rectangle Replacement: AX Coordinate Transform, 1/2-2/3-1/3 Repeat Cycling, Quarters & 4K Multi-Display Throw") {
    // 1) AppKit visibleFrame -> Quartz AXUIElement (ось Y сверху вниз от главного экрана)
    // Главный экран MacBook Pro 14": полный размер 1512x982, visibleFrame с учётом Notch (38) и Dock (70): y=70, h=874 -> maxY=944 -> axY = 982 - 944 = 38
    let primaryFullH: CGFloat = 982
    let macVisible = CGRect(x: 0, y: 70, width: 1512, height: 874)
    let axScreen = WindowManagerService.appKitVisibleFrameToAXRect(visibleFrame: macVisible, primaryScreenFullHeight: primaryFullH)
    expect(axScreen == CGRect(x: 0, y: 38, width: 1512, height: 874), "AppKit visibleFrame converts cleanly to Quartz AX coordinates below Notch: \(axScreen)")

    // 2) Половины, четверти, центр и максимизация
    let leftHalf = WindowManagerService.computeTargetAXFrame(layout: .leftHalf, screenAXVisibleRect: axScreen, horizontalFraction: 0.5)
    expect(leftHalf == CGRect(x: 0, y: 38, width: 756, height: 874), "leftHalf 1/2 frame: \(leftHalf)")

    let rightTwoThirds = WindowManagerService.computeTargetAXFrame(layout: .rightHalf, screenAXVisibleRect: axScreen, horizontalFraction: 2.0 / 3.0)
    expect(rightTwoThirds == CGRect(x: 504, y: 38, width: 1008, height: 874), "rightHalf 2/3 frame: \(rightTwoThirds)")

    let brQuarter = WindowManagerService.computeTargetAXFrame(layout: .bottomRight, screenAXVisibleRect: axScreen)
    expect(brQuarter == CGRect(x: 756, y: 475, width: 756, height: 437), "bottomRight 1/4 frame: \(brQuarter)")

    let centered = WindowManagerService.computeTargetAXFrame(layout: .center, screenAXVisibleRect: axScreen)
    expect(centered.minX > axScreen.minX && centered.maxX < axScreen.maxX && centered.width == round(1512 * 0.74), "centered window frame: \(centered)")

    // 3) Цикл повтора ⌃⌥← как в Rectangle: 1/2 -> 2/3 -> 1/3 -> 1/2, и сброс в 1/2 после паузы > 2.6с или смены стороны
    let c1 = WindowManagerService.nextHorizontalCycleFraction(previousLayout: nil, requestedLayout: .leftHalf, previousFraction: 0.5, elapsedSeconds: 0.4)
    let c2 = WindowManagerService.nextHorizontalCycleFraction(previousLayout: .leftHalf, requestedLayout: .leftHalf, previousFraction: c1, elapsedSeconds: 0.6)
    let c3 = WindowManagerService.nextHorizontalCycleFraction(previousLayout: .leftHalf, requestedLayout: .leftHalf, previousFraction: c2, elapsedSeconds: 0.7)
    let c4 = WindowManagerService.nextHorizontalCycleFraction(previousLayout: .leftHalf, requestedLayout: .leftHalf, previousFraction: c3, elapsedSeconds: 0.5)
    let cTimeout = WindowManagerService.nextHorizontalCycleFraction(previousLayout: .leftHalf, requestedLayout: .leftHalf, previousFraction: c2, elapsedSeconds: 4.0)
    expect(abs(c1 - 0.5) < 0.01 && abs(c2 - 2.0 / 3.0) < 0.01 && abs(c3 - 1.0 / 3.0) < 0.01 && abs(c4 - 0.5) < 0.01, "1/2 -> 2/3 -> 1/3 -> 1/2 repeat cycle")
    expect(abs(cTimeout - 0.5) < 0.01, "resets horizontal fraction to 1/2 after timeout")

    // 4) Перенос окна с экрана MacBook (1512x874) на внешний 4K-монитор справа (x=1512, y=-458, w=3840, h=2100) с сохранением пропорций
    let external4KAX = CGRect(x: 1512, y: -458, width: 3840, height: 2100)
    let thrown = WindowManagerService.computeNextDisplayAXFrame(
        currentWindowAXFrame: leftHalf,
        sourceScreenAXVisible: axScreen,
        targetScreenAXVisible: external4KAX
    )
    expect(thrown.origin.x == 1512 && thrown.width == 1920 && thrown.height == 2100, "proportional throw from Retina leftHalf to 4K leftHalf: \(thrown)")
}

// 29. Замена Raycast: умный калькулятор, проценты, валюты/крипта, постоянные сниппеты, парсер процессов ps и fuzzy-поиск
run("Raycast Replacement Suite: SmartCalcEngine, Currency/Crypto, Snippets Vault, Process Monitor & Fuzzy Launcher") {
    let calc = SmartCalcEngine()
    calc.updateRatesForTesting(
        usdToFiat: ["USD": 1.0, "RUB": 95.0, "EUR": 0.90],
        cryptoUSD: ["BTC": 100_000.0, "TON": 5.5]
    )

    // Арифметика, скобки, функции и проценты (без падений на неполном вводе "1450 *")
    expect(calc.evaluate("1450 *")?.rawClipboardValue == nil, "incomplete expression safely returns nil without crashing")
    expect(calc.evaluate("(1450 + 550) * 1.2")?.rawClipboardValue == "2400", "(1450 + 550) * 1.2 == 2400")
    expect(calc.evaluate("4800 - 15%")?.rawClipboardValue == "4080", "4800 - 15% == 4080")
    expect(calc.evaluate("1000 + 20%")?.rawClipboardValue == "1200", "1000 + 20% == 1200")
    expect(calc.evaluate("15% от 4800")?.rawClipboardValue == "720", "15% от 4800 == 720")
    expect(calc.evaluate("sqrt(144) + 2^3")?.rawClipboardValue == "20", "sqrt(144) + 2^3 == 20")

    // Конвертация фиата и крипты на русском и английском
    expect(calc.evaluate("100 usd to rub")?.rawClipboardValue == "9500", "100 usd to rub == 9500")
    expect(calc.evaluate("9500 руб в usd")?.rawClipboardValue == "100", "9500 руб в usd == 100")
    expect(calc.evaluate("0.25 btc to usd")?.rawClipboardValue == "25000", "0.25 btc to usd == 25000")

    // Постоянное хранилище сниппетов (переживает перезагрузку Mac)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-snippets-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let snipURL = dir.appendingPathComponent("snippets.json")
    let vault1 = SnippetsVaultService(storageURL: snipURL)
    _ = vault1.addSnippet(title: "Telegram воронка", keyword: ";tg", content: "https://t.me/aidevsecopsbot")
    _ = vault1.addSnippet(title: "Деплой прод", keyword: ";ship", content: "git push origin main --tags")

    let vaultRebooted = SnippetsVaultService(storageURL: snipURL)
    expect(vaultRebooted.snippets.count == 2, "snippets survive reboot on disk")
    expect(vaultRebooted.search(";tg").first?.content == "https://t.me/aidevsecopsbot", "search by ;keyword finds snippet")

    // Парсер процессов ps -axo pid=,pcpu=,rss=,comm= (защищает системные процессы и определяет .app)
    let samplePs = """
      101   4.2   81920 /System/Library/CoreServices/Finder.app/Contents/MacOS/Finder
     4821  63.5 1572864 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
     5902   1.8  409600 /opt/homebrew/bin/node
     6001   0.0    2048 /usr/libexec/tiny_daemon
    """
    let procs = ProcessMonitorService.parsePsOutput(samplePs, excludingPID: 9999)
    expect(!procs.contains(where: { $0.displayName.lowercased() == "finder" }), "Finder is protected from accidental termination")
    expect(!procs.contains(where: { $0.displayName == "tiny_daemon" }), "filters out tiny background daemons < 18 MB")
    expect(procs.contains(where: { $0.pid == 4821 && $0.memoryMB == 1536 }), "parses Google Chrome RSS into 1536 MB")
    expect(procs.contains(where: { $0.pid == 5902 && $0.displayName == "node" && $0.memoryMB == 400 }), "parses CLI node process")

    // Fuzzy-рейтинг лаунчера и экспорт/импорт новых настроек v0.9.0
    expect(QuickLauncherService.fuzzyScore(query: "tg", target: "telegram") > 0 || QuickLauncherService.fuzzyScore(query: "obs", target: "obsidian vault") >= 85, "fuzzyScore ranks word prefix high")
    expect(ClipboardNotesService.maxHistoryItems == 200, "Clipboard history capacity bumped to 200 items")
}

// 30. Защита от багов реальных пользователей v0.9.1: детектор запуска из .dmg / AppTranslocation / Загрузок, автозапуск LaunchAgent, трекинг мячика под островом и быстрое сворачивание
run("Real User Fixes v0.9.1: Volatile Launch Detection, LaunchAtLogin Plist Persistence, Pet Ball Island Exclusion & Collapse") {
    expect(!AppVersion.current.isEmpty && AppVersion.isNewer(remote: "v\(AppVersion.current)", than: "0.9.9"), "AppVersion >= 1.0.0")

    // 1) Классификация пути запуска MyNotch.app (чтобы приложение никогда не пропадало после перезагрузки из .dmg или карантина)
    let fakeHome = "/Users/realuser"
    expect(AppInstallService.classifyBundlePath("/Applications/MyNotch.app", homeDirectory: fakeHome) == .applications, "/Applications recognized as permanent")
    expect(AppInstallService.classifyBundlePath("/Users/realuser/Applications/MyNotch.app", homeDirectory: fakeHome) == .applications, "~/Applications recognized as permanent")
    expect(AppInstallService.classifyBundlePath("/Volumes/MyNotch 0.9.1/MyNotch.app", homeDirectory: fakeHome) == .diskImage, "/Volumes recognized as volatile DMG")
    expect(AppInstallService.classifyBundlePath("/private/var/folders/zz/abc/T/AppTranslocation/1234-5678/d/MyNotch.app", homeDirectory: fakeHome) == .translocated, "Gatekeeper AppTranslocation recognized as volatile")
    expect(AppInstallService.classifyBundlePath("/Users/realuser/Downloads/MyNotch.app", homeDirectory: fakeHome) == .downloadsOrTemp, "~/Downloads recognized as volatile")
    expect(AppInstallService.classifyBundlePath("/Users/realuser/Desktop/MyNotch.app", homeDirectory: fakeHome) == .downloadsOrTemp, "~/Desktop recognized as volatile")
    expect(AppInstallService.classifyBundlePath("/Users/realuser/dev/MyNotch/.build/debug/MyNotch", homeDirectory: fakeHome) == .developmentOrCustom, "CLI binary does not trigger move prompt")
    expect(AppInstallService.classifyBundlePath("/Volumes/MyNotch/MyNotch.app", homeDirectory: fakeHome).needsMoveToApplications == true, "DMG path requires move to /Applications")
    expect(AppInstallService.classifyBundlePath("/Applications/MyNotch.app", homeDirectory: fakeHome).needsMoveToApplications == false, "/Applications does not show move banner")

    // 2) Автозапуск при входе в систему (LaunchAtLoginService): включается при первой установке в /Applications и уважает ручное отключение
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-login-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let plistURL = tmpDir.appendingPathComponent("io.github.lookforexcuses.mynotch.plist")
    let suiteName = "io.github.lookforexcuses.mynotch.logintest.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suiteName)!
    defer { ud.removePersistentDomain(forName: suiteName) }

    let loginSvc = LaunchAtLoginService(plistURL: plistURL, defaults: ud, allowSMAppService: false)
    expect(loginSvc.enabled == false, "initially disabled before first install config")

    // Из папки Downloads автозапуск НЕ прописывает временный путь
    loginSvc.configureDefaultOnFirstInstallIfNeeded(bundlePath: "/Users/realuser/Downloads/MyNotch.app")
    expect(loginSvc.enabled == false && !FileManager.default.fileExists(atPath: plistURL.path), "does not register volatile Downloads path as LaunchAgent")

    // Из /Applications автоматически включает автозапуск при первом старте
    loginSvc.configureDefaultOnFirstInstallIfNeeded(bundlePath: "/Applications/MyNotch.app")
    expect(loginSvc.enabled == true && FileManager.default.fileExists(atPath: plistURL.path), "auto-enables LaunchAgent on first launch from /Applications")

    if let rawData = try? Data(contentsOf: plistURL),
       let dict = try? PropertyListSerialization.propertyList(from: rawData, options: [], format: nil) as? [String: Any] {
        expect(dict["Label"] as? String == LaunchAtLoginService.agentLabel, "LaunchAgent Label matches bundle ID")
        expect(dict["RunAtLoad"] as? Bool == true, "LaunchAgent RunAtLoad is true")
        expect((dict["ProgramArguments"] as? [String]) == ["/usr/bin/open", "-a", "/Applications/MyNotch.app"], "LaunchAgent opens /Applications/MyNotch.app")
    } else {
        expect(false, "LaunchAgent plist should be valid XML property list")
    }

    // Пользователь вручную выключает автозапуск — выбор сохраняется даже при следующих запусках
    _ = loginSvc.setEnabled(false)
    expect(loginSvc.enabled == false && !FileManager.default.fileExists(atPath: plistURL.path), "setEnabled(false) removes LaunchAgent plist")
    loginSvc.configureDefaultOnFirstInstallIfNeeded(bundlePath: "/Applications/MyNotch.app")
    expect(loginSvc.enabled == false, "respects user decision to keep Launch at Login disabled")

    // 3) Физика мячика питомцев при раскрытии острова: мячик выталкивается под нижнюю границу раскрытого острова, а не висит внутри него
    let petWorld = PetWorldService()
    let collapsedGeom = PetPerimeterGeometry(islandWidth: 200, islandHeight: 32, notchHeight: 32, canvasWidthOverride: 804, canvasHeightOverride: 285)
    let cfg = PetWorldConfig(selection: .both, foodEnabled: true, ballEnabled: true, propsEnabled: true)
    petWorld.resetWorld(geometry: collapsedGeom, config: cfg)
    let snapCollapsed = petWorld.stepForTesting(dt: 0.016)
    expect(snapCollapsed.ball.y < 80, "ball starts near collapsed notch height: \(snapCollapsed.ball.y)")

    let expandedGeom = PetPerimeterGeometry(islandWidth: 500, islandHeight: 240, notchHeight: 32, canvasWidthOverride: 804, canvasHeightOverride: 285)
    petWorld.syncConfiguration(geometry: expandedGeom, config: cfg)
    let snapExpanded = petWorld.stepForTesting(dt: 0.001)
    expect(snapExpanded.ball.y >= 240, "expanding island immediately pushes ball below expanded island contour: \(snapExpanded.ball.y)")
    expect(petWorld.isBallGrabbed == false, "ball is not grabbed by default")

    // 4) Быстрое сворачивание острова кнопкой ⏻ -> «Свернуть остров» и экспорт showMenuBarIcon
    let mSuite = "io.github.lookforexcuses.mynotch.mtest.\(UUID().uuidString)"
    let mUD = UserDefaults(suiteName: mSuite)!
    defer { mUD.removePersistentDomain(forName: mSuite) }
    let m = Model(defaults: mUD, subsURL: tmpDir.appendingPathComponent("s.json"), logURL: tmpDir.appendingPathComponent("l.jsonl"), startTimers: false)
    m.pinned = true
    m.hover = true
    m.hotkeyOpenHold = true
    m.activeInlineDrawer = "launcher"
    expect(m.expanded == true, "model is expanded when pinned and drawer open")
    m.collapseIslandNow()
    expect(m.expanded == false && m.pinned == false && m.hover == false && m.activeInlineDrawer.isEmpty && m.hotkeyOpenHold == false, "collapseIslandNow cleanly collapses and unpins island")

    m.showMenuBarIcon = false
    let exported = m.exportDict()
    m.showMenuBarIcon = true
    m.apply(exported)
    expect(m.showMenuBarIcon == false, "showMenuBarIcon round-trips through backup export/import")
}

// 31. Совместимость со снегом (Snowtop height <= 60 в свёрнутом виде), автоскрытие в играх и показ острова по кнопке (v0.9.2)
run("Snowtop Window Geometry Compatibility, Game/Fullscreen Auto-Hide & Button-Only Island Mode") {
    // 1) Свёрнутая панель и верхний холст питомцев обязаны иметь высоту строго <= 60 pt (порог Snowtop `r.height > 60`)
    for notchH: CGFloat in [30, 32, 37, 38, 44] {
        let collapsedPanel = Model.collapsedPanelSize(collapsedWidth: 316, notchHeight: notchH)
        expect(collapsedPanel.height <= 60, "collapsed panel height (\(collapsedPanel.height)) <= 60 for notchH=\(notchH)")
        expect(collapsedPanel.width == 324, "collapsed panel width tightly wraps capsule: \(collapsedPanel.width)")

        let petSafeH = PetPerimeterGeometry.snowSafeShoulderCanvasHeight(notchHeight: notchH)
        expect(petSafeH <= 59, "snow-safe pet canvas height (\(petSafeH)) < 60 for notchH=\(notchH)")

        let petGeom = PetPerimeterGeometry(
            islandWidth: 316,
            islandHeight: notchH,
            notchHeight: notchH,
            canvasWidthOverride: 804,
            canvasHeightOverride: petSafeH
        )
        expect(petGeom.canvasHeight == petSafeH && petGeom.canvasHeight < 60, "PetPerimeterGeometry respects snow-safe override (\(petGeom.canvasHeight)) without inflating past 60pt")
        let underCenter = petGeom.groundY(at: petGeom.islandLeft + 100)
        expect(underCenter <= petGeom.canvasHeight - 3.0, "pets and ball stay inside snow-safe canvas height: ground=\(underCenter), canvas=\(petGeom.canvasHeight)")
    }

    let expandedPanel = Model.expandedPanelSize(expandedWidth: 500, expandedHeight: 222)
    expect(expandedPanel.width == 500 && expandedPanel.height == 222, "expanded panel matches exact island bounds without extra padding")

    // 2) Детектор игр (App Store категории, Game Mode, Steam игры vs магазин Steam, Wine / CrossOver / Whisky)
    expect(
        FullscreenGameDetector.isRecognizedGameApp(
            bundleID: "com.larian.bg3",
            appName: "Baldur's Gate 3",
            categoryType: "public.app-category.role-playing-games",
            supportsGameMode: true,
            executableOrBundlePath: "/Applications/Baldur's Gate 3.app"
        ) == true,
        "detects App Store / RPG game category and Game Mode"
    )
    expect(
        FullscreenGameDetector.isRecognizedGameApp(
            bundleID: nil,
            appName: "cs2",
            categoryType: nil,
            supportsGameMode: false,
            executableOrBundlePath: "/Users/test/Library/Application Support/Steam/steamapps/common/Counter-Strike Global Offensive/game/bin/osx64/cs2"
        ) == true,
        "detects Steam game binary inside steamapps/common"
    )
    expect(
        FullscreenGameDetector.isRecognizedGameApp(
            bundleID: "com.valvesoftware.steam",
            appName: "Steam",
            categoryType: "public.app-category.games",
            supportsGameMode: false,
            executableOrBundlePath: "/Applications/Steam.app/Contents/MacOS/steam_osx"
        ) == false,
        "does NOT hide island when browsing windowed Steam Store client on desktop"
    )
    expect(
        FullscreenGameDetector.isRecognizedGameApp(
            bundleID: nil,
            appName: "wine64-preloader",
            categoryType: nil,
            supportsGameMode: false,
            executableOrBundlePath: "/Applications/Whisky.app/Contents/Resources/Libraries/Wine/bin/wine64-preloader"
        ) == true,
        "detects Wine / Whisky / CrossOver Windows game runtime"
    )
    expect(
        FullscreenGameDetector.isRecognizedGameApp(
            bundleID: "com.spotify.client",
            appName: "Spotify",
            categoryType: "public.app-category.music",
            supportsGameMode: false,
            executableOrBundlePath: "/Applications/Spotify.app"
        ) == false,
        "does not classify Spotify as a game"
    )

    // 3) Детектор полноэкранного окна на целевом мониторе (отличает Fullscreen от развёрнутого окна рабочего стола)
    let screenCG = FullscreenGameDetector.cgRectForScreen(
        screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        primaryScreenHeight: 1080
    )
    expect(screenCG == CGRect(x: 0, y: 0, width: 1920, height: 1080), "cgRectForScreen primary screen conversion")

    let maximizedDesktopWindow: [[String: Any]] = [[
        kCGWindowOwnerPID as String: Int32(4242),
        kCGWindowOwnerName as String: "Google Chrome",
        kCGWindowLayer as String: 0,
        kCGWindowAlpha as String: 1.0,
        kCGWindowBounds as String: ["X": CGFloat(0), "Y": CGFloat(37), "Width": CGFloat(1920), "Height": CGFloat(1043)],
    ]]
    expect(
        FullscreenGameDetector.hasFullscreenWindowOnScreen(
            windowList: maximizedDesktopWindow,
            frontmostPID: 4242,
            cgScreenRect: screenCG
        ) == false,
        "maximized desktop window below menu bar (Y=37) is NOT fullscreen"
    )

    let borderlessFullscreenWindow: [[String: Any]] = [[
        kCGWindowOwnerPID as String: Int32(4242),
        kCGWindowOwnerName as String: "CyberGame",
        kCGWindowLayer as String: 0,
        kCGWindowAlpha as String: 1.0,
        kCGWindowBounds as String: ["X": CGFloat(0), "Y": CGFloat(0), "Width": CGFloat(1920), "Height": CGFloat(1080)],
    ]]
    expect(
        FullscreenGameDetector.hasFullscreenWindowOnScreen(
            windowList: borderlessFullscreenWindow,
            frontmostPID: 4242,
            cgScreenRect: screenCG
        ) == true,
        "borderless fullscreen window covering Y=0..1080 IS detected as fullscreen"
    )
    expect(
        FullscreenGameDetector.hasFullscreenWindowOnScreen(
            windowList: borderlessFullscreenWindow,
            frontmostPID: 9999,
            cgScreenRect: screenCG
        ) == false,
        "background non-frontmost app window does not trigger fullscreen auto-hide"
    )

    // Snowtop полноэкранный прозрачный оверлей (layer=25, owner=Snowtop) никогда не должен вызывать скрытие острова
    let snowtopOverlayWindow: [[String: Any]] = [[
        kCGWindowOwnerPID as String: Int32(8888),
        kCGWindowOwnerName as String: "Snowtop",
        kCGWindowLayer as String: 25,
        kCGWindowAlpha as String: 1.0,
        kCGWindowBounds as String: ["X": CGFloat(0), "Y": CGFloat(0), "Width": CGFloat(1920), "Height": CGFloat(1080)],
    ]]
    expect(
        FullscreenGameDetector.hasFullscreenWindowOnScreen(
            windowList: snowtopOverlayWindow,
            frontmostPID: 8888,
            cgScreenRect: screenCG
        ) == false,
        "Snowtop weather overlay never triggers fullscreen auto-hide"
    )

    // 4) Режимы видимости острова: игра, ручное скрытие по кнопке ⌃⌥H и режим «Показывать только по кнопке»
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-vis-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let suite = "io.github.lookforexcuses.mynotch.vis.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }

    let m = Model(defaults: ud, subsURL: tmpDir.appendingPathComponent("s.json"), logURL: tmpDir.appendingPathComponent("l.jsonl"), startTimers: false)
    expect(m.autoHideInGames == true && m.showOnlyOnHotKey == false && m.islandHidden == false, "default visibility flags")
    expect(m.hideHotKeyPreset == .ctrlOptH && m.hideHotKeyPreset.keyCodeAndModifiers != nil, "default hide hotkey is ⌃⌥H")

    // На рабочем столе виден, в игре автоматически скрыт
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == true, "visible on desktop")
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: true) == false, "auto-hidden in game/fullscreen")
    expect(m.shouldAllowHoverExpansion(fullscreenOrGameActive: true) == false, "hover disabled while hidden in game")

    // Временный вызов острова по кнопке (⌥⌘N) прямо поверх игры и автоматическое скрытие обратно после сворачивания
    m.handlePrimaryIslandButton(fullscreenOrGameActive: true)
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: true) == true && m.expanded == true, "hotkey summons island temporarily over active game")
    m.handlePrimaryIslandButton(fullscreenOrGameActive: true)
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: true) == false && m.expanded == false, "second hotkey press collapses and re-hides island in game")

    // Ручное скрытие и возврат самого острова по кнопке ⌃⌥H
    m.toggleManualIslandHidden()
    expect(m.islandHidden == true && m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == false, "⌃⌥H manually hides island on desktop")
    m.toggleManualIslandHidden()
    expect(m.islandHidden == false && m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == true, "second ⌃⌥H restores island on desktop")

    // Режим «Показывать сам остров только по кнопке» (showOnlyOnHotKey)
    m.showOnlyOnHotKey = true
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == false, "hidden on desktop in button-only mode until button pressed")
    expect(m.shouldAllowHoverExpansion(fullscreenOrGameActive: false) == false, "mouse hover does not pop open island in button-only mode")
    m.handlePrimaryIslandButton(fullscreenOrGameActive: false)
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == true && m.expanded == true, "button press reveals and opens island in button-only mode")
    m.collapseIslandNow()
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == false, "collapsing island in button-only mode hides it completely off-screen again")

    // Вызов лаунчера ⌥Space в режиме «Только по кнопке» также показывает остров и прячет после закрытия
    m.toggleDrawerViaHotKey("launcher")
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == true && m.activeInlineDrawer == "launcher", "⌥Space reveals launcher even in button-only mode")
    m.toggleDrawerViaHotKey("launcher")
    expect(m.shouldDisplayIslandSurface(fullscreenOrGameActive: false) == false, "closing ⌥Space hides island again in button-only mode")

    // Экспорт/импорт новых настроек
    m.autoHideInGames = false
    m.showOnlyOnHotKey = true
    m.hideHotKeyRaw = HideHotKeyPreset.optCmdBackslash.rawValue
    let backup = m.exportDict()
    m.autoHideInGames = true
    m.showOnlyOnHotKey = false
    m.hideHotKeyRaw = HideHotKeyPreset.ctrlOptH.rawValue
    m.apply(backup)
    expect(m.autoHideInGames == false && m.showOnlyOnHotKey == true && m.hideHotKeyPreset == .optCmdBackslash, "v0.9.2 visibility settings round-trip in JSON backup")
}

// 32. Anti-Slop редизайн нативного острова v0.9.3: двухрядный док инструментов, валидность всех SF Symbols, правило одного акцента, TCP-порты без запятых и слитная телеметрия AirPods
run("Anti-Slop Native Island Design System v0.9.3: 2-Row Tool Dock, Valid SF Symbols, Single Accent & Verbatim Ports") {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-antislop-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let suite = "io.github.lookforexcuses.mynotch.antislop.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }

    let m = Model(defaults: ud, subsURL: tmpDir.appendingPathComponent("s.json"), logURL: tmpDir.appendingPathComponent("l.jsonl"), startTimers: false)

    // 1) Двухрядная панель с короткими подписями: 10 инструментов -> сбалансированные 5 + 5
    let toolsIdle = m.buildToolDescriptors(
        accessibilityTrusted: false,
        trayCount: 2,
        clipboardFileCount: 3,
        caffeinateActive: true,
        caffeinateBadge: "Кофеин · 45м"
    )
    expect(toolsIdle.count == 10, "all 10 default tools generated")
    let twoRows = IslandWorkspacePlanner.twoRowToolGrid(from: toolsIdle)
    expect(twoRows.count == 2 && twoRows[0].count == 5 && twoRows[1].count == 5, "10 tools split into balanced 5 + 5 two-row grid")
    expect(twoRows[0].map(\.shortTitle) == ["Поиск", "Окна", "Полка", "Буфер", "Зеркало"], "row 1 short Russian labels")
    expect(twoRows[1].map(\.shortTitle) == ["Система", "Процессы", "Аудио", "С iPhone", "Ожидание"], "row 2 short Russian labels")
    expect(IslandWorkspacePlanner.twoRowToolGrid(from: Array(toolsIdle.prefix(7))).map(\.count) == [4, 3], "7 tools split into 4 + 3")
    expect(IslandWorkspacePlanner.twoRowToolGrid(from: Array(toolsIdle.prefix(6))).map(\.count) == [3, 3], "6 tools split into 3 + 3")
    expect(IslandWorkspacePlanner.twoRowToolGrid(from: Array(toolsIdle.prefix(3))).map(\.count) == [3], "3 tools stay in 1 clean row")

    // 2) Гейт валидности системных SF Symbols (защита от пустых дыр вроде отсутствующего macwindow.split.2x1)
    let toolsAlt = m.buildToolDescriptors(
        accessibilityTrusted: true,
        trayCount: 0,
        clipboardFileCount: 0,
        caffeinateActive: false,
        caffeinateBadge: ""
    )
    for t in (toolsIdle + toolsAlt) {
        expect(NSImage(systemSymbolName: t.symbolName, accessibilityDescription: nil) != nil, "valid macOS SF Symbol for tool \(t.id): \(t.symbolName)")
    }
    let windowsTool = toolsIdle.first { $0.id == "windows" }
    expect(windowsTool?.symbolName == "rectangle.split.2x1" && windowsTool?.hasWarning == true, "Windows tool uses valid rectangle.split.2x1 and explicit warning flag when Accessibility missing")

    // 3) Правило одного акцента (One deliberate accent): в покое 0 активных акцентов, при открытой вкладке ровно 1
    expect(toolsIdle.filter(\.isSelected).isEmpty, "zero accent-selected tools when no inline drawer is open")
    m.activeInlineDrawer = "clipboard"
    let toolsSelected = m.buildToolDescriptors(
        accessibilityTrusted: true,
        trayCount: 0,
        clipboardFileCount: 1,
        caffeinateActive: false,
        caffeinateBadge: ""
    )
    expect(toolsSelected.filter(\.isSelected).map(\.id) == ["clipboard"], "strictly one tool accented when clipboard drawer is active")

    // 4) TCP-порты без разделителей тысяч (:4310 и :8384 вместо :4,310 и :8,384) + 2-колоночная сетка серверов
    let srv1 = LocalServerPort(port: 4310, pid: 101, processName: "node", appName: "Node · synapse-workshop-demos")
    let srv2 = LocalServerPort(port: 8384, pid: 202, processName: "syncthing", appName: "syncthing")
    expect(srv1.portBadgeText == ":4310" && !srv1.portBadgeText.contains(","), "port 4310 formatted verbatim without thousands comma")
    expect(srv2.portBadgeText == ":8384" && srv1.localhostURLString == "http://localhost:4310", "localhost URL and port 8384 formatted without comma")
    expect(IslandWorkspacePlanner.serverRows(from: [srv1, srv2], logicalWidth: 500).map(\.count) == [2], "2 servers placed side-by-side in 1 technical row at 500pt width")
    expect(IslandWorkspacePlanner.serverRows(from: [srv1, srv2], logicalWidth: 380).map(\.count) == [1, 1], "2 servers stack cleanly into 1 column at narrow 380pt width")

    // 5) Объединённая тихая телеметрия AirPods + Кейс и автосброс hover-состояния при сворачивании острова
    let pods = BluetoothDeviceItem(id: "pods", name: "AirPods Pro", kind: .airpods, connected: true, battery: 100, caseBattery: 82, charging: true)
    expect(pods.telemetryLabel == "⚡︎100% · Кейс 82%", "AirPods and case merged into single concise telemetry readout")

    m.pinned = true
    expect(m.expanded == true, "island expanded when pinned")
    m.setControlHovered("tool-launcher", true)
    expect(m.hoveredControlID == "tool-launcher", "hover tracking records active control")
    m.collapseIslandNow()
    expect(m.hoveredControlID.isEmpty, "collapsing island resets hoveredControlID cleanly")
}

// 33. Color Settings v0.9.4 (Calibrated Themes, 7 WCAG Accents, Auto-Tint Override, Live Settings Preview & Zero Log Churn)
run("Color Settings v0.9.4: Themes, 7 WCAG Accents, Auto-Tint Override & Live Settings Preview") {
    func relLum(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
    func wcagRatio(_ a: (Double, Double, Double), _ b: (Double, Double, Double)) -> Double {
        let l1 = relLum(a.0, a.1, a.2)
        let l2 = relLum(b.0, b.1, b.2)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-colors-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let suiteName = "io.github.lookforexcuses.mynotch.colors.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suiteName)!
    defer { ud.removePersistentDomain(forName: suiteName) }

    // 1) Миграция существующего пользователя с выбранным акцентом (например, Фиолетовый) и старым autoTintWaveform=true
    ud.set("purple", forKey: "accent")
    ud.set(true, forKey: "autoTintWaveform")
    let m = Model(
        defaults: ud,
        subsURL: tmpDir.appendingPathComponent("subs.json"),
        logURL: tmpDir.appendingPathComponent("log.jsonl"),
        startTimers: false
    )
    expect(m.accentPreset == .purple, "loaded existing purple accent preset")
    expect(m.autoTintWaveform == false, "v0.9.4 migration disables autoTintWaveform hijack when user had non-default accent")

    // Если пользователь после миграции сам явно включил autoTintWaveform, при следующем старте его выбор сохраняется
    m.autoTintWaveform = true
    let mReloaded = Model(
        defaults: ud,
        subsURL: tmpDir.appendingPathComponent("subs.json"),
        logURL: tmpDir.appendingPathComponent("log.jsonl"),
        startTimers: false
    )
    expect(mReloaded.autoTintWaveform == true, "explicit user autoTintWaveform toggle persists after one-time v0.9.4 migration")

    // 2) Явный выбор акцентного цвета через selectAccent сбрасывает перехват обложкой трека и меняет waveformColor
    m.nowPlaying = NowPlayingTrack(
        playerID: "com.spotify.client",
        playerName: "Spotify",
        track: "Test",
        artist: "Artist",
        playing: true,
        tint: RGBColor(r: 0.12, g: 0.80, b: 0.25)
    )
    m.autoTintWaveform = true
    m.selectAccent("blue")
    expect(m.accent == "blue" && m.accentPreset == .blue, "selectAccent updates accent to blue")
    expect(m.autoTintWaveform == false, "selectAccent turns off album-art override so chosen accent applies immediately")

    // 3) Все 5 тем поверхности (включая Liquid Glass v1.0.0) уникальны и корректно переключаются через selectTheme
    let uniqueHexBodies = Set(IslandTheme.allCases.map(\.hexBody))
    expect(uniqueHexBodies.count == 5, "all 5 IslandTheme presets (including Liquid Glass) have distinct surface hex bodies")
    var changeCount = 0
    m.onChange = { changeCount += 1 }
    m.selectTheme(.midnight)
    expect(m.theme == .midnight && ud.string(forKey: "theme") == "midnight" && changeCount >= 1, "selectTheme persists midnight and notifies IslandPanel")
    m.selectTheme(.emerald)
    expect(m.theme == .emerald && ud.string(forKey: "theme") == "emerald", "selectTheme switches to emerald")

    // 4) Математическая проверка WCAG AA (>= 4.5:1) для всех 7 акцентов на всех 4 темах и в светлой теме Настроек
    let darkCells: [(String, (Double, Double, Double))] = [
        ("classic", (0.094, 0.102, 0.125)),
        ("graphite", (0.157, 0.176, 0.231)),
        ("midnight", (0.102, 0.184, 0.349)),
        ("emerald", (0.090, 0.235, 0.188)),
    ]
    let lightSettingsCard = (0.902, 0.906, 0.925) // #E6E7EC
    for acc in IslandAccent.allCases {
        for (tName, cellRGB) in darkCells {
            let ratio = wcagRatio(acc.rgbOnDark, cellRGB)
            expect(ratio >= 4.5, "WCAG AA (>=4.5:1) passed for accent \(acc.rawValue) on \(tName) cell (\(String(format: "%.2f", ratio)):1)")
        }
        let blackOnPill = wcagRatio((0, 0, 0), acc.rgbOnDark)
        expect(blackOnPill >= 7.0, "WCAG AAA (>=7.0:1) black ink on filled \(acc.rawValue) accent pill")
        let lightRatio = wcagRatio(acc.rgbOnLightSettings, lightSettingsCard)
        expect(lightRatio >= 4.5, "WCAG AA (>=4.5:1) passed for Light-Mode Settings accent \(acc.rawValue) (\(String(format: "%.2f", lightRatio)):1)")
    }

    // 5) Живое превью острова при открытом окне Настроек (settingsPreviewActive) + Snowtop-safe возврат при закрытии
    m.pinned = false
    m.hover = false
    m.showOnlyOnHotKey = true
    expect(m.expanded == false, "island collapsed before opening Settings")
    m.settingsPreviewActive = true
    expect(m.expanded == true && m.shouldDisplayIslandSurface(fullscreenOrGameActive: false), "opening Settings expands real island for live color preview even in button-only mode")
    m.islandHidden = true
    expect(m.expanded == false && !m.shouldDisplayIslandSurface(fullscreenOrGameActive: false), "manual islandHidden still respected during Settings")
    m.islandHidden = false
    expect(m.expanded == true, "unhiding island restores live Settings preview")
    m.settingsPreviewActive = false
    expect(m.expanded == false, "closing Settings collapses island back to Snowtop-safe notch")

    // 6) Отсутствие лишних @Published-событий при неизменном журнале действий (защита от сброса фокуса в SettingsView)
    let logFile = tmpDir.appendingPathComponent("log.jsonl")
    try? "{\"at\":\"2026-12-23T16:00:00Z\",\"by\":\"Agent\",\"action\":\"add\",\"name\":\"Claude\"}\n".write(to: logFile, atomically: true, encoding: .utf8)
    m.loadLog()
    expect(m.log.count == 1, "initial changelog entry loaded")
    var pubSignals = 0
    let cancellable = m.objectWillChange.sink { _ in pubSignals += 1 }
    m.loadLog()
    m.loadLog()
    _ = cancellable
    expect(pubSignals == 0, "repeated loadLog() with unchanged file emits 0 @Published churn signals")
}

// 34. Видимая кнопка проверки обновлений, резервный CDN-манифест version.json и разделение индикации ушек/плашки v0.9.5
run("One-Click Update Check, CDN version.json Manifest Fallback & Wing/Banner State Separation v0.9.5") {
    let suiteName = "io.github.lookforexcuses.mynotch.updater95.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suiteName)!
    defer { ud.removePersistentDomain(forName: suiteName) }

    // 1) Парсинг резервного CDN-манифеста version.json (на случай лимита 60 req/hr у публичного GitHub API)
    let cdnJSON = """
    {
      "version": "v0.9.5",
      "zip_url": "https://mynotch.vercel.app/downloads/MyNotch.zip",
      "summary": "Видимая кнопка проверки актуальности и автообновления в 1 клик"
    }
    """.data(using: .utf8)!
    let parsedCDN = Updater.parseReleaseDetailedJSON(cdnJSON)
    expect(parsedCDN?.tag == "v0.9.5", "parseReleaseDetailedJSON reads version field from CDN version.json")
    expect(parsedCDN?.assetURL?.absoluteString == "https://mynotch.vercel.app/downloads/MyNotch.zip", "parseReleaseDetailedJSON reads direct zip_url from CDN version.json")
    expect(parsedCDN?.summary == "Видимая кнопка проверки актуальности и автообновления в 1 клик", "parseReleaseDetailedJSON reads explicit summary from CDN version.json")

    // 2) Разделение shouldShowBanner (внутри раскрытого острова) и shouldShowWingBadge (ушки свёрнутого выреза)
    let upd = Updater(defaults: ud)
    expect(upd.shouldShowBanner == false && upd.shouldShowWingBadge == false, "idle updater hides both banner and wing badge")

    upd.manualFeedbackVisible = true
    upd.applyDiscoveredRelease(
        tag: "v0.9.5",
        assetURL: parsedCDN?.assetURL,
        summary: parsedCDN?.summary ?? "",
        localVersion: "0.9.5",
        userInitiated: true
    )
    expect(upd.updateAvailable == false, "0.9.5 vs 0.9.5 recognized as up-to-date")
    expect(upd.statusText == "Установлена актуальная сборка v0.9.5", "user-initiated check reports clear up-to-date message")
    expect(upd.shouldShowBanner == true, "expanded island shows manual up-to-date confirmation banner with Rebuild option")
    expect(upd.shouldShowWingBadge == false, "collapsed wings stay clean when build is already up-to-date")

    upd.dismissBannerForCurrentLatest()
    expect(upd.manualFeedbackVisible == false && upd.shouldShowBanner == false, "closing manual feedback hides banner cleanly")

    // 3) При обнаружении новой сборки загораются и ушки, и баннер; повторный ручной клик снимает прежний snooze
    upd.applyDiscoveredRelease(
        tag: "v0.9.6",
        assetURL: parsedCDN?.assetURL,
        summary: "Новое обновление",
        localVersion: "0.9.5",
        userInitiated: false
    )
    expect(upd.updateAvailable == true && upd.shouldShowWingBadge == true && upd.shouldShowBanner == true, "new release enables both wing badge and island banner")
    upd.dismissBannerForCurrentLatest()
    expect(upd.shouldShowWingBadge == false && upd.shouldShowBanner == false, "dismissing hides update badge for snoozed tag")
    upd.applyDiscoveredRelease(
        tag: "v0.9.6",
        assetURL: parsedCDN?.assetURL,
        summary: "Новое обновление",
        localVersion: "0.9.5",
        userInitiated: true
    )
    expect(upd.shouldShowWingBadge == true && upd.shouldShowBanner == true, "manual check un-dismisses snoozed update banner")

    // 4) Валидность всех SF Symbols, используемых кнопкой и плашкой обновлений
    for sym in ["arrow.triangle.2.circlepath", "arrow.triangle.2.circlepath.circle.fill", "arrow.down.circle.fill", "checkmark.circle.fill"] {
        expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, "valid macOS SF Symbol for updater UI: \(sym)")
    }
}

// 35. Spatial Workspaces, Liquid Glass, Shake-to-Shelf, Color Clips, LRC Lyrics, Studio & Market Tickers v1.0.0
run("Spatial Workspaces, Liquid Glass, Shake-to-Shelf, Color Clips, LRC Lyrics, Studio & Tickers v1.0.0") {
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("mynotch-v100-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    let suiteName = "io.github.lookforexcuses.mynotch.v100.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suiteName)!
    defer { ud.removePersistentDomain(forName: suiteName) }

    let m = Model(
        defaults: ud,
        subsURL: tmpDir.appendingPathComponent("subs.json"),
        logURL: tmpDir.appendingPathComponent("log.jsonl"),
        startTimers: false
    )

    // 1) 4 пространства + парящая/встроенная капсула навигации + тема Liquid Glass + сохранение Snowtop Height <= 60 в покое
    expect(IslandWorkspace.allCases.count == 4 && m.workspace == .home, "4 spatial workspaces initialized on Home")
    expect(m.modeBarStyle == .floating && m.floatingModeBarExtraHeight > 30, "floating capsule mode bar adds detached height below island")
    m.modeBarStyleRaw = ModeBarStyle.integrated.rawValue
    expect(m.modeBarStyle == .integrated && m.floatingModeBarExtraHeight == 0, "integrated mode bar sits inside island shell")
    m.selectTheme(.liquidGlass)
    expect(m.theme == .liquidGlass && m.theme.isTranslucentGlass, "Liquid Glass theme activates native NSVisualEffectView backdrop")
    let collapsedSz = Model.collapsedPanelSize(collapsedWidth: m.collapsedWidth, notchHeight: m.notchH)
    expect(collapsedSz.height <= 60, "collapsed panel height remains strictly <= 60pt for Snowtop compatibility")

    // 2) Переключение пространств и автопереход dragHover / ⌥⌘V в Буфер 2.0
    m.selectWorkspace(.studio)
    expect(m.workspace == .studio && ud.string(forKey: "workspace") == "studio", "selectWorkspace persists Studio")
    m.dragHover = true
    expect(m.workspace == .shelf && m.expanded == true, "dragging file near notch or shaking file opens Shelf workspace")
    m.dragHover = false

    // 3) Детектор жеста горизонтального встряхивания файла (Shake-to-Shelf)
    var shaker = DragShakeDetector()
    expect(shaker.ingest(x: 400, timestamp: 1.00) == false, "initial drag point")
    expect(shaker.ingest(x: 450, timestamp: 1.08) == false, "swing right +50pt")
    expect(shaker.ingest(x: 390, timestamp: 1.18) == false, "reversal 1 left -60pt")
    expect(shaker.ingest(x: 455, timestamp: 1.29) == false, "reversal 2 right +65pt")
    expect(shaker.ingest(x: 385, timestamp: 1.41) == true, "reversal 3 left triggers Shake-to-Shelf!")
    expect(shaker.ingest(x: 460, timestamp: 1.52) == false, "cooldown prevents duplicate shake trigger")

    // 4) Парсер цветов #HEX и rgb() в карточках Буфера обмена 2.0
    let cHex = ClipboardColorParser.parse("#3ae36b")
    expect(cHex?.hex == "#3AE36B", "parsed 6-digit hex color")
    let cShort = ClipboardColorParser.parse("#F80")
    expect(cShort?.hex == "#FF8800", "parsed 3-digit shorthand hex color")
    let cRGB = ClipboardColorParser.parse("rgb(102, 181, 255)")
    expect(cRGB?.hex == "#66B5FF", "parsed CSS rgb() color into normalized hex")
    expect(ClipboardColorParser.parse("not a color") == nil, "non-color text ignored cleanly")

    // 5) Музыка 2.0: парсинг длительности/позиции Spotify (мс) и Apple Music (сек), .lrc лирика и ударное слово Poster Slam
    let spPlayer = MusicService.PlayerDef(bundleID: "com.spotify.client", name: "Spotify")
    let spTrack = MusicService.parseScriptOutput("playing|||Blinding Lights|||The Weeknd|||https://img.test/a.jpg|||200040|||63,5", player: spPlayer)
    expect(spTrack != nil && abs((spTrack?.durationSeconds ?? 0) - 200.04) < 0.1, "Spotify ms duration converted to seconds")
    expect(abs((spTrack?.positionSeconds ?? 0) - 63.5) < 0.1, "comma decimal player position parsed cleanly")
    expect(MusicService.formatClock(205) == "3:25", "formatClock formats mm:ss")

    let sampleLRC = """
    [ar:Imagine Dragons]
    [00:12.40] When the days are cold
    [00:15.10] And the cards all fold
    [00:18.05] Look into my eyes, hesitation fades
    """
    let parsedLRC = LyricsService.parseLRC(sampleLRC)
    expect(parsedLRC.count == 3, "parsed 3 timestamped LRC lines skipping metadata tag")
    let winMid = LyricsService.window(for: parsedLRC, synced: true, at: 15.2)
    expect(winMid?.previous == "When the days are cold", "3-line lyrics window carries previous line")
    expect(winMid?.current == "And the cards all fold", "3-line lyrics window highlights active line")
    expect(winMid?.next == "Look into my eyes, hesitation fades", "3-line lyrics window previews next line")
    let winLast = LyricsService.window(for: parsedLRC, synced: true, at: 19.0)
    expect(winLast?.punchWord == "HESITATION", "Poster Slam extracts punchy keyword from active lyric line")

    // 6) Студия: Телесуфлёр, позиция луча лампы Typewriter и калиброванный контраст всех 3 бумаг
    let prompterURL = tmpDir.appendingPathComponent("teleprompter.txt")
    let tp = TeleprompterService(storageURL: prompterURL)
    tp.scriptText = "Первая строка\nВторая строка\nТретья строка"
    tp.scrollProgress = 0.5
    expect(tp.activeLineIndex == 1 && tp.scriptLines[tp.activeLineIndex] == "Вторая строка", "teleprompter selects centered active script line")
    let leftCarriage = TypewriterSoundEngine.carriageRatio(for: "Hi")
    let rightCarriage = TypewriterSoundEngine.carriageRatio(for: String(repeating: "A", count: 40))
    expect(rightCarriage > leftCarriage + 0.4, "Typewriter spotlight cone advances right as characters are typed")
    expect(TypewriterPaper.cream.isLightPaper && !TypewriterPaper.noir.isLightPaper, "Typewriter archival paper modes configured")
    expect(TypewriterLimitPreset.telegram915.maxCharacters == 915, "Telegram photo caption preset fixed at 915 chars")

    // 7) 1-клик вход в звонки Календаря, 3-строчная история шагов ИИ-агентов и парсинг тикеров рынка со спарклайном
    let meetURL = UpcomingMeeting.extractMeetingCallURL(from: ["Созвон команды в https://meet.google.com/abc-defg-hij в 15:00"])
    expect(meetURL?.host == "meet.google.com", "extracted Google Meet call URL from meeting location/notes")
    let zoomURL = UpcomingMeeting.extractMeetingCallURL(from: ["https://us02web.zoom.us/j/123456789."])
    expect(zoomURL?.host == "us02web.zoom.us", "extracted Zoom call URL stripping trailing punctuation")

    let agentArr: [[String: Any]] = [[
        "agent": "Antigravity",
        "state": "working",
        "prev": "Разобрал 6 Reels в Instagram",
        "task": "Собираю MyNotch v1.0.0",
        "next": "Запуск 35 тест-сьютов"
    ]]
    let parsedAgents = AgentStatusService.parseAgentStatusJSONArray(agentArr)
    expect(parsedAgents.first?.previousStep == "Разобрал 6 Reels в Instagram" && parsedAgents.first?.nextHint == "Запуск 35 тест-сьютов", "3-line AI Agent Lyrics-Feed parses prev/current/next steps")

    let klinesJSON = """
    [
      [1700000000000, "95000.0", "95500.0", "94800.0", "95000.0", "120.0"],
      [1700003600000, "95000.0", "96200.0", "94900.0", "96900.0", "140.0"]
    ]
    """.data(using: .utf8)!
    let btcQuote = MarketTickerService.parseBinanceKlinesJSON(klinesJSON, symbol: "BTC")
    expect(btcQuote?.priceText == "$96900" && btcQuote?.isPositive == true && btcQuote?.sparkline.count == 2, "Binance Klines JSON parsed into BTC quote + sparkline")

    let fxJSON = #"{"result":"success","rates":{"RUB":98.4}}"#.data(using: .utf8)!
    let rubQuote = MarketTickerService.parseUSDRUBRateJSON(fxJSON)
    expect(rubQuote?.symbol == "USD" && rubQuote?.priceText == "98.4₽", "USD/RUB exchange rate JSON parsed cleanly")

    // 8) Экспорт/импорт резервной копии настроек v1.0.0 и валидность всех новых SF Symbols
    m.wingTickerSymbol = "BTC"
    m.stageStyleRaw = MusicStageStyle.poster.rawValue
    let exported = m.exportDict()
    let mImported = Model(
        defaults: UserDefaults(suiteName: suiteName + ".imp")!,
        subsURL: tmpDir.appendingPathComponent("subs2.json"),
        logURL: tmpDir.appendingPathComponent("log2.jsonl"),
        startTimers: false
    )
    mImported.apply(exported)
    expect(mImported.wingTickerSymbol == "BTC" && mImported.stageStyle == .poster && mImported.theme == .liquidGlass, "backup export/import preserves all v1.0.0 settings")

    for sym in ["slider.horizontal.3", "rectangle.stack.fill", "text.viewfinder", "sparkles.tv", "quote.bubble.fill", "paintbrush.pointed.fill", "hand.draw.fill", "video.fill", "chart.line.uptrend.xyaxis"] {
        expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, "valid macOS SF Symbol for v1.0.0 UI: \(sym)")
    }
}

// 36. Canopy & Ambient Inspired Refinements: Word-by-Word Lyrics, Haptic Timer, Agent Metrics, Depth Mask & Round Corners
run("Canopy & Ambient Refinements: Word Lyrics, Haptic Pomodoro, Agent Metrics, Depth Mask & Round Corners") {
    let suite = "mynotch.v11.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)

    // 1) Пословная подсветка лирики
    let tokensStart = LyricsWordTiming.wordTokens(for: "Hello brave world", lineStart: 10.0, nextLineStart: 14.0, positionSeconds: 10.0)
    expect(tokensStart.count == 3 && tokensStart[0].lit && !tokensStart[2].lit, "word-by-word lyrics lights early word before trailing words")
    let tokensEnd = LyricsWordTiming.wordTokens(for: "Hello brave world", lineStart: 10.0, nextLineStart: 14.0, positionSeconds: 13.9)
    expect(tokensEnd.allSatisfy { $0.lit }, "word-by-word lyrics lights all words by line end")

    // 2) HapticStrength & PomodoroService alert state
    let pomo = PomodoroService()
    pomo.hapticStrengthRaw = HapticStrength.off.rawValue
    pomo.triggerCompletionAlert(startHapticTimer: false)
    expect(pomo.alertRinging == true, "Pomodoro triggerCompletionAlert sets alertRinging")
    pomo.dismissAlert()
    expect(pomo.alertRinging == false, "Pomodoro dismissAlert clears alertRinging")

    // 3) Геометрия скругления нижних углов экрана
    let cornerRects = RoundBottomCornersMath.frames(for: CGRect(x: 0, y: 0, width: 1512, height: 982), radius: 14)
    expect(cornerRects.left == CGRect(x: 0, y: 0, width: 14, height: 14), "bottom-left corner frame matches radius")
    expect(cornerRects.right == CGRect(x: 1498, y: 0, width: 14, height: 14), "bottom-right corner frame pinned to screen right")
    let clampedCorners = RoundBottomCornersMath.frames(for: CGRect(x: 0, y: 0, width: 1280, height: 800), radius: 99)
    expect(clampedCorners.clampedRadius == 28, "corner radius clamped safely to <= 28pt")

    // 4) Живые метрики ИИ-агента (токены, стоимость, длительность) из JSONL и статуса
    let jsonlURL = tmpDir.appendingPathComponent("session.jsonl")
    let jsonlSample = """
    {"timestamp":"2026-12-24T19:00:00Z","type":"start"}
    {"timestamp":"2026-12-24T19:01:00Z","usage":{"input_tokens":12000,"output_tokens":2200},"costUSD":0.42}
    """
    try jsonlSample.write(to: jsonlURL, atomically: true, encoding: .utf8)
    let metrics = AgentStatusService.parseSessionMetricsFromJSONL(at: jsonlURL)
    expect(metrics.tokens == 14200 && abs((metrics.costUSD ?? 0) - 0.42) < 0.001 && metrics.startedAt != nil, "parses tokens, cost and start time from JSONL")

    let st = LiveAgentStatus(agentName: "Claude Code", state: .working, tokensUsed: 14200, estimatedCostUSD: 0.42, startedAt: Date().addingTimeInterval(-125))
    let badge = st.liveMetricsBadge()
    expect(badge == "14.2K tok · $0.42 · 2м", "formats live agent metrics badge, got \(badge ?? "nil")")

    // 5) Depth mask service persistence + fallback generation
    let depthDir = tmpDir.appendingPathComponent("stage-depth")
    let depthSvc = StageDepthMaskService(depthDirectoryURL: depthDir)
    let sampleImg = NSImage(size: NSSize(width: 64, height: 48))
    sampleImg.lockFocus()
    NSColor.systemBlue.setFill()
    NSRect(x: 0, y: 0, width: 64, height: 48).fill()
    sampleImg.unlockFocus()
    let generatedMask = StageDepthMaskService.generateForegroundMask(from: sampleImg)
    expect(generatedMask != nil, "StageDepthMaskService generates foreground mask from NSImage")
    if let mask = generatedMask {
        depthSvc.applyDepthPair(background: sampleImg, mask: mask, title: "TestWallpaper")
        let reloaded = StageDepthMaskService(depthDirectoryURL: depthDir)
        expect(reloaded.hasDepthPair, "StageDepthMaskService reloads saved depth pair from disk")
    }

    // 6) Настройки v1.1 (экспорт/импорт и онбординг в чёлке) + Snowtop-безопасная свёрнутая высота
    let m = Model(defaults: ud, subsURL: tmpDir.appendingPathComponent("subs.json"), logURL: tmpDir.appendingPathComponent("log.jsonl"), startTimers: false)
    m.roundBottomCornersOn = true
    m.wordByWordLyricsOn = false
    m.depthStageClockOn = false
    m.hapticStrengthRaw = HapticStrength.hard.rawValue
    m.restartOnboardingInNotch()
    expect(!m.onboardingCompleted && m.expanded && m.pinned, "restartOnboardingInNotch opens notch onboarding cleanly")

    let exported = m.exportDict()
    let m2 = Model(defaults: UserDefaults(suiteName: suite + ".imp")!, subsURL: tmpDir.appendingPathComponent("subs2.json"), logURL: tmpDir.appendingPathComponent("log2.jsonl"), startTimers: false)
    m2.apply(exported)
    expect(m2.roundBottomCornersOn && !m2.wordByWordLyricsOn && !m2.depthStageClockOn && m2.hapticStrength == .hard, "v1.1 settings survive export/import round-trip")
    expect(Model.collapsedPanelSize(collapsedWidth: m.collapsedWidth, notchHeight: m.notchH).height <= 60, "collapsed height stays Snowtop-safe (<= 60pt)")

    // 7) Конвертер файлов на Полке (JPEG -> PNG, очистка EXIF/GPS, склейка PDF) и мини-док быстрого пуска
    expect(AppVersion.current == "1.2.0", "AppVersion bumped to 1.2.0")
    let exifJPG = tmpDir.appendingPathComponent("camera-shot.jpg")
    let testImg = NSImage(size: NSSize(width: 40, height: 30))
    testImg.lockFocus()
    NSColor.systemTeal.setFill()
    NSRect(x: 0, y: 0, width: 40, height: 30).fill()
    testImg.unlockFocus()
    var rect = CGRect(x: 0, y: 0, width: 40, height: 30)
    if let cg = testImg.cgImage(forProposedRect: &rect, context: nil, hints: nil),
       let dest = CGImageDestinationCreateWithURL(exifJPG as CFURL, UTType.jpeg.identifier as CFString, 1, nil) {
        let fakeMeta: [CFString: Any] = [
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifLensModel: "TestLens 24mm"],
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 55.7558, kCGImagePropertyGPSLongitude: 37.6173]
        ]
        CGImageDestinationAddImage(dest, cg, fakeMeta as CFDictionary)
        _ = CGImageDestinationFinalize(dest)
    }

    let pngOut = FileTrayService.convertImageToPNG(at: exifJPG)
    expect(pngOut != nil && pngOut?.pathExtension.lowercased() == "png" && FileManager.default.fileExists(atPath: pngOut!.path), "convertImageToPNG writes valid .png output")

    let stripped = FileTrayService.stripImageMetadata(at: exifJPG)
    expect(stripped != nil && (stripped?.strippedDictionaries ?? 0) >= 2, "stripImageMetadata detects and strips EXIF+GPS dictionaries")
    if let cleanURL = stripped?.outputURL,
       let cleanSrc = CGImageSourceCreateWithURL(cleanURL as CFURL, nil),
       let cleanProps = CGImageSourceCopyPropertiesAtIndex(cleanSrc, 0, nil) as? [CFString: Any] {
        expect(cleanProps[kCGImagePropertyGPSDictionary] == nil, "stripped image contains zero GPS coordinates")
    }

    let pdf1 = tmpDir.appendingPathComponent("part1.pdf")
    let pdf2 = tmpDir.appendingPathComponent("part2.pdf")
    for (idx, pURL) in [pdf1, pdf2].enumerated() {
        let pageImg = NSImage(size: NSSize(width: 200, height: 260))
        pageImg.lockFocus()
        (idx == 0 ? NSColor.white : NSColor.lightGray).setFill()
        NSRect(x: 0, y: 0, width: 200, height: 260).fill()
        pageImg.unlockFocus()
        if let page = PDFPage(image: pageImg) {
            let doc = PDFDocument()
            doc.insert(page, at: 0)
            _ = doc.write(to: pURL)
        }
    }
    let mergedPDF = FileTrayService.mergePDFs(urls: [pdf1, pdf2], outputURL: tmpDir.appendingPathComponent("combined.pdf"))
    expect(mergedPDF?.totalPages == 2 && PDFDocument(url: mergedPDF!.outputURL)?.pageCount == 2, "mergePDFs combines 2 PDF files into a 2-page PDF")

    let qlFile = tmpDir.appendingPathComponent("quick-apps.json")
    let ql = QuickLaunchService(storageURL: qlFile, seedDefaultsIfMissing: false)
    let fakeAppBundle = tmpDir.appendingPathComponent("DemoTool.app")
    try FileManager.default.createDirectory(at: fakeAppBundle, withIntermediateDirectories: true)
    expect(ql.addApp(at: fakeAppBundle) && ql.apps.count == 1, "QuickLaunchService pins .app bundle")
    expect(ql.addApp(at: fakeAppBundle) && ql.apps.count == 1, "QuickLaunchService deduplicates existing .app bundle")
    let qlReloaded = QuickLaunchService(storageURL: qlFile, seedDefaultsIfMissing: false)
    expect(qlReloaded.apps.first?.name == "DemoTool", "QuickLaunchService persists pinned apps to JSON")
    qlReloaded.removeApp(path: fakeAppBundle.path)
    expect(qlReloaded.apps.isEmpty, "QuickLaunchService removes unpinned app")

    // v1.1.1 Author Links, Crypto Donation Service, QR Generator & Launcher Integration
    expect(AuthorLinks.telegramFunnel.absoluteString == "https://t.me/aidevsecopsbot", "AuthorLinks exposes Telegram funnel URL")
    expect(AuthorLinks.blogSite.absoluteString == "https://labsnotes.xyz", "AuthorLinks exposes labsnotes.xyz blog URL")
    expect(AuthorLinks.mynotchSite.absoluteString == "https://mynotch.vercel.app", "AuthorLinks exposes MyNotch product site URL")
    expect(AuthorLinks.telegramDonate.absoluteString == "https://t.me/aidevsecopsbot?start=donate_mynotch", "AuthorLinks exposes Telegram donate deep-link")

    for sym in ["heart.fill", "paperplane.fill", "book.closed.fill", "graduationcap.fill", "star.fill", "globe", "arrow.up.right.square"] {
        expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, "SF Symbol \(sym) exists on macOS")
    }

    let donateCacheDir = tmpDir.appendingPathComponent("donate-cache")
    let donateSvc = DonationService(cacheDirectory: donateCacheDir)
    let sampleDonateJSON = """
    {
      "ok": true,
      "telegramStars": {
        "enabled": true,
        "botDeepLink": "https://t.me/aidevsecopsbot?start=donate_mynotch"
      },
      "wallets": [
        {
          "network": "TON",
          "symbol": "TON / USDT (TON)",
          "shortTitle": "TON + USDT",
          "label": "The Open Network",
          "address": "UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJKZ",
          "deepLink": "ton://transfer/UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJKZ",
          "explorerUrl": "https://tonviewer.com/UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJKZ"
        },
        {
          "network": "TRC20",
          "symbol": "USDT (TRC-20)",
          "shortTitle": "USDT TRC-20",
          "label": "TRON",
          "address": "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t"
        }
      ],
      "links": [
        {
          "provider": "tribute",
          "title": "Карта РФ (Tribute)",
          "url": "https://t.me/tribute/app?startapp=synapse"
        }
      ],
      "stats": { "donationsCount": 7 }
    }
    """.data(using: .utf8)!
    expect(donateSvc.applyJSONData(sampleDonateJSON), "DonationService parses live /api/donate JSON")
    expect(donateSvc.wallets.count == 2 && donateSvc.activeWallet?.network == "TON", "DonationService selects first wallet by default")
    expect(donateSvc.activeWallet?.qrPayload == "ton://transfer/UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJKZ", "TON wallet prefers ton:// deep-link for QR payload")
    donateSvc.selectNetwork("TRC20")
    expect(donateSvc.activeWallet?.network == "TRC20" && donateSvc.activeWallet?.qrPayload == "TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t", "DonationService switches selected network")
    expect(donateSvc.links.count == 1 && donateSvc.donationsCount == 7, "DonationService parses external links and donation count")

    let qrImage = DonationService.generateQRCodeImage(for: "ton://transfer/UQAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAJKZ", size: 96)
    expect(qrImage != nil && qrImage!.size.width == 96 && qrImage!.size.height == 96, "DonationService generates crisp 96x96 CoreImage QR code")

    QuickLauncherService.shared.query = "телеграм"
    expect(QuickLauncherService.shared.results.contains(where: { $0.id == "cmd-open_telegram" }), "Launcher finds author Telegram command")
    QuickLauncherService.shared.query = "донат"
    expect(QuickLauncherService.shared.results.contains(where: { $0.id == "cmd-open_donate" }), "Launcher finds crypto donation command")
    QuickLauncherService.shared.query = "блог"
    expect(QuickLauncherService.shared.results.contains(where: { $0.id == "cmd-open_blog" }), "Launcher finds author labsnotes.xyz blog command")
    QuickLauncherService.shared.query = ""
}

// 37. WebDrop QR, Lock Desk Idle & Touch ID, Motion Video, Audio Mixer & Side-by-Side Live Wings
run("WebDrop QR, Lock Desk, Motion Loop Video, Per-App Audio Mixer & Live Wings") {
    let suite = "mynotch.v12.\(UUID().uuidString)"
    let ud = UserDefaults(suiteName: suite)!
    defer { ud.removePersistentDomain(forName: suite) }
    let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: tmpDir) }
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)

    // 1) WebDrop HTTP/Multipart parser + QR generation
    let rawReq = Data("POST /upload?token=AB12CD HTTP/1.1\r\nHost: 192.168.1.10\r\nContent-Type: multipart/form-data; boundary=----MyBoundary\r\nContent-Length: 148\r\n\r\n------MyBoundary\r\nContent-Disposition: form-data; name=\"file\"; filename=\"../../shot 1.png\"\r\nContent-Type: image/png\r\n\r\nPNGDATA\r\n------MyBoundary--\r\n".utf8)
    let head = WebDropHTTPParser.parseRequestHead(from: rawReq)
    expect(head?.method == "POST" && head?.path == "/upload" && head?.queryToken == "AB12CD", "WebDrop parses HTTP method, path and query token")
    let boundary = WebDropHTTPParser.extractBoundary(from: head?.contentType ?? "")
    expect(boundary == "----MyBoundary", "WebDrop extracts multipart boundary")
    if let head = head, let boundary = boundary {
        let body = rawReq.subdata(in: head.headerEndOffset..<rawReq.count)
        let files = WebDropHTTPParser.parseMultipartFiles(body: body, boundary: boundary)
        expect(files.count == 1 && files[0].filename == "shot 1.png" && files[0].data == Data("PNGDATA".utf8), "WebDrop parses multipart file and sanitizes path traversal")
    }
    let webQR = WebDropService.makeQRCode(from: "http://192.168.1.10:54321/?token=AB12CD")
    expect(webQR != nil && webQR!.size.width > 20, "WebDrop generates non-empty CoreImage QR code")

    // 2) Lock Desk Idle logic
    expect(!LockDeskIdleLogic.shouldAutoEngage(idleSeconds: 600, thresholdMinutes: 5, enabled: false, alreadyPresented: false, blockedByGameOrStage: false), "LockDesk stays off when auto-engage disabled")
    expect(!LockDeskIdleLogic.shouldAutoEngage(idleSeconds: 299, thresholdMinutes: 5, enabled: true, alreadyPresented: false, blockedByGameOrStage: false), "LockDesk waits until idle threshold reached")
    expect(LockDeskIdleLogic.shouldAutoEngage(idleSeconds: 300, thresholdMinutes: 5, enabled: true, alreadyPresented: false, blockedByGameOrStage: false), "LockDesk engages at exact idle threshold")
    expect(!LockDeskIdleLogic.shouldAutoEngage(idleSeconds: 600, thresholdMinutes: 5, enabled: true, alreadyPresented: false, blockedByGameOrStage: true), "LockDesk skips when blocked by game or Stage Mode")

    // 3) Per-App Audio Mixer channels & output symbols
    let channels = PerAppAudioService.buildChannels(fromRunningBundleIDs: ["com.spotify.client", "com.google.Chrome"]) { _ in 64.0 }
    expect(channels.count == 2, "PerAppAudioService detects running media & browser channels")
    expect(channels.first(where: { $0.bundleID == "com.spotify.client" })?.supportsDirectVolume == true, "Spotify supports direct volume")
    expect(channels.first(where: { $0.bundleID == "com.google.Chrome" })?.supportsDirectVolume == false, "Chrome marked as non-direct active channel")
    let btDev = AudioOutputDevice(id: 1, name: "AirPods Pro", uid: "ap-1", isDefault: true, isBluetooth: true)
    expect(btDev.symbolName == "airpodspro", "AirPods Pro mapped to airpodspro SF Symbol")

    // 4) Motion video persistence in StageDepthMaskService
    let depthDir = tmpDir.appendingPathComponent("stage-depth")
    let depthSvc = StageDepthMaskService(depthDirectoryURL: depthDir)
    let fakeMP4 = tmpDir.appendingPathComponent("loop.mp4")
    try Data("MP4BYTES".utf8).write(to: fakeMP4)
    depthSvc.applyMotionVideo(from: fakeMP4)
    let reloadedDepth = StageDepthMaskService(depthDirectoryURL: depthDir)
    expect(reloadedDepth.motionVideoURL != nil && FileManager.default.fileExists(atPath: reloadedDepth.motionVideoURL!.path), "StageDepthMaskService persists and reloads motion loop video")
    reloadedDepth.clearMotionVideo()
    expect(reloadedDepth.motionVideoURL == nil, "StageDepthMaskService clears motion loop video")

    // 5) Model v1.2 settings round-trip, tool descriptors & valid SF Symbols
    let m = Model(defaults: ud, subsURL: tmpDir.appendingPathComponent("subs.json"), logURL: tmpDir.appendingPathComponent("log.jsonl"), startTimers: false)
    m.webDropArrivalStyleRaw = WebDropArrivalStyle.rainbow.rawValue
    m.lockDeskAutoOn = true
    m.lockDeskIdleMinutes = 12
    m.lockDeskRequireAuth = false
    m.sideBySideLiveWingsOn = false
    m.menuBarPopoverOn = false
    m.perAppMixerOn = true

    let tools = m.buildToolDescriptors(accessibilityTrusted: true, trayCount: 0, clipboardFileCount: 0, caffeinateActive: false, caffeinateBadge: "")
    expect(tools.contains(where: { $0.id == "audio" }), "Tool grid includes audio mixer")
    expect(tools.contains(where: { $0.id == "webdrop" }), "Tool grid includes WebDrop QR")
    expect(tools.contains(where: { $0.id == "lockdesk" }), "Tool grid includes Lock Desk")

    let exported = m.exportDict()
    let m2 = Model(defaults: UserDefaults(suiteName: suite + ".imp")!, subsURL: tmpDir.appendingPathComponent("subs2.json"), logURL: tmpDir.appendingPathComponent("log2.jsonl"), startTimers: false)
    m2.apply(exported)
    expect(
        m2.webDropArrivalStyle == .rainbow
        && m2.lockDeskAutoOn
        && m2.lockDeskIdleMinutes == 12
        && !m2.lockDeskRequireAuth
        && !m2.sideBySideLiveWingsOn
        && !m2.menuBarPopoverOn,
        "v1.2 settings survive export/import round-trip"
    )

    for sym in ["speaker.wave.3.fill", "qrcode", "moon.stars.fill", "touchid", "paperplane.fill", "iphone.and.arrow.forward", "airplayaudio"] {
        expect(NSImage(systemSymbolName: sym, accessibilityDescription: nil) != nil, "valid macOS SF Symbol: \(sym)")
    }
}

// 38. Live Antigravity Session Detection (.system_generated/logs/transcript.jsonl) & AirDrop Helpers
run("Live Antigravity Transcript Detector & Session Metrics") {
    let tmpHome = FileManager.default.temporaryDirectory.appendingPathComponent("agy-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: tmpHome) }
    let logsDir = tmpHome
        .appendingPathComponent(".gemini/antigravity/brain/conv-123/.system_generated/logs", isDirectory: true)
    try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)

    let transcriptURL = logsDir.appendingPathComponent("transcript.jsonl")
    let sample = """
    {"step_index":1,"source":"MODEL","type":"PLANNER_RESPONSE","status":"DONE","created_at":"2026-12-25T07:50:00Z","input_tokens":4200,"cache_read_tokens":18000,"output_tokens":310,"tool_calls":[{"name":"run_command"}]}
    {"step_index":2,"source":"MODEL","type":"PLANNER_RESPONSE","status":"RUNNING","created_at":"2026-12-25T07:54:50Z","input_tokens":1200,"cache_read_tokens":2000,"output_tokens":150,"tool_calls":[{"name":"edit_file"}]}
    """
    try sample.write(to: transcriptURL, atomically: true, encoding: .utf8)

    let now = Date()
    let found = AgentStatusService.freshestAntigravityTranscript(
        in: tmpHome.appendingPathComponent(".gemini/antigravity/brain"),
        withinSeconds: 120,
        now: now
    )
    expect(
        found?.url.resolvingSymlinksInPath().path == transcriptURL.resolvingSymlinksInPath().path,
        "detects Antigravity transcript inside hidden .system_generated dir"
    )

    let parsed = AgentStatusService.parseSessionMetricsFromJSONL(at: transcriptURL)
    expect(parsed.tokens == (4200 + 18000 + 310 + 1200 + 2000 + 150), "parses Antigravity top-level token fields")
    expect(parsed.startedAt != nil, "parses Antigravity created_at timestamp")
    expect(parsed.lastStepSummary == "Инструмент: edit_file", "extracts last tool_calls step name")
    expect(parsed.isInProgress == true, "recognizes RUNNING step status")

    let scan = AgentStatusService.scanLocalAgentSessions(now: now, homeDir: tmpHome)
    expect(scan.statuses["antigravity"]?.state == .working, "scanLocalAgentSessions reports Antigravity as working")
    expect(scan.statuses["antigravity"]?.task == "Инструмент: edit_file", "Antigravity live task shows tool name")

    // QuotaService + Antigravity local tokens + manual quota adjust + presets + SettingsTab.modes
    let agyQ = QuotaService.scanLocalAntigravityTokens(
        brainDir: tmpHome.appendingPathComponent(".gemini/antigravity/brain"),
        since: Date().addingTimeInterval(-3600)
    )
    expect(agyQ.tokens == Double(4200 + 18000 + 310 + 1200 + 2000 + 150) && agyQ.sessions == 1, "QuotaService sums Antigravity local transcript tokens")

    let qURL = tmpHome.appendingPathComponent("quotas.json")
    let qs = QuotaService(quotasURL: qURL, autoStart: false)
    qs.connect(provider: .antigravityLocal, customTitle: "", apiKey: "", limit: 0)
    expect(qs.accounts.count == 1 && qs.accounts[0].provider == .antigravityLocal, "QuotaService connects Antigravity local provider")
    qs.connect(provider: .antigravityLocal, customTitle: "", apiKey: "", limit: 0)
    expect(qs.accounts.count == 1, "QuotaService deduplicates default local provider on repeated connect")

    qs.connect(provider: .agentManual, customTitle: "Cursor Pro", apiKey: "", limit: 500, initialUsed: 100)
    if let manualID = qs.accounts.last?.id {
        qs.adjustManualQuota(id: manualID, delta: 25)
        expect(qs.accounts.last?.used == 125, "adjustManualQuota updates manual quota usage cleanly")
    }
    expect(AISubscriptionPreset.allPresets.count >= 5, "AI subscription presets available")
    expect(SettingsTab.allCases.contains(.modes) && SettingsTab.modes.symbolName == "square.grid.2x2.fill", "SettingsTab includes redesigned Modes tab")

    // Narrow-width adaptive tool wrapping, atomic resize (zero UserDefaults thrashing) & clipboard archive selection
    let dummyTools = (1...10).map { i in
        IslandToolDescriptor(id: "t\(i)", shortTitle: "T\(i)", symbolName: "circle")
    }
    expect(IslandWorkspacePlanner.twoRowToolGrid(from: dummyTools, logicalWidth: 520).map(\.count) == [5, 5], "wide width keeps 5+5 layout")
    expect(IslandWorkspacePlanner.twoRowToolGrid(from: dummyTools, logicalWidth: 440).map(\.count) == [4, 3, 3], "medium-narrow width wraps to 4+3+3 without squishing")
    expect(IslandWorkspacePlanner.twoRowToolGrid(from: dummyTools, logicalWidth: 365).map(\.count) == [3, 3, 2, 2], "ultra-narrow width wraps to max 3 per row")

    let suiteR = "mynotch.resize.\(UUID().uuidString)"
    let udR = UserDefaults(suiteName: suiteR)!
    defer { udR.removePersistentDomain(forName: suiteR) }
    let mr = Model(defaults: udR, subsURL: tmpHome.appendingPathComponent("sr.json"), logURL: tmpHome.appendingPathComponent("lr.jsonl"), startTimers: false)
    mr.resizing = true
    var notifyCount = 0
    mr.onChange = { notifyCount += 1 }
    mr.updateSize(width: 420, height: 240)
    mr.resizing = false
    mr.commitSize()
    expect(mr.width == 420 && mr.height == 240 && udR.double(forKey: "width") == 420 && notifyCount == 2, "atomic updateSize batches drag resize and commits once")
    expect(ClipboardNotesService.maxHistoryItems >= 200, "Clipboard history supports >= 200 entries")
}

print("\nИтого: \(passed) проверок пройдено, ошибок: \(failed)")
exit(failed == 0 ? 0 : 1)
