import Foundation
import AppKit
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

print("\nИтого: \(passed) проверок пройдено, ошибок: \(failed)")
exit(failed == 0 ? 0 : 1)
