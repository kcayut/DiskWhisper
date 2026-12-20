import AppKit
import ServiceManagement
import SwiftUI
import XCTest
@testable import DiskCore
@testable import DiskMonitor

private final class PreviewLogin: LoginService {
    var status: SMAppService.Status = .notRegistered
    func register() throws { XCTFail() }
    func unregister() throws { XCTFail() }
}

/// Render the shipping views using synthetic counters only. Never export a running user's process list.
final class ShowcaseTests: XCTestCase {
    private let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()

    @MainActor private func render<V: View>(_ content: V, _ name: String, size: CGSize? = nil,
                                           dark: Bool = false) throws {
        let view = NSHostingView(rootView: content.background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, dark ? .dark : .light))
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let bounds = size ?? view.fittingSize
        view.frame = NSRect(origin: .zero, size: bounds)
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        view.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(view.fittingSize.width, bounds.width + 1, name)
        XCTAssertLessThanOrEqual(view.fittingSize.height, bounds.height + 1, name)
        guard let folder = ProcessInfo.processInfo.environment["DISKWHISPER_SCREENSHOTS"] else { return }
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent(name + ".png"))
    }

    private func sample(_ amount: Int, _ stamp: Int, seconds: Int = 30) -> Bucket {
        var b = Bucket()
        b.seconds = Double(seconds)
        b.samples = seconds / 5
        b.disk = UInt64(amount) * 1_000_000
        let apps = ["Xcode", "Safari", "Photos", "Finder", "Mail", "Music", "Preview"]
        for (i, name) in apps.enumerated() {
            let share = [48, 23, 12, 6, 4, 2, 1][i]
            b.writers[name] = Writer(bytes: UInt64(amount * share * 10_000),
                peak: Double(share * amount * 2_000),
                peakTime: Date(timeIntervalSince1970: Double(stamp + i * 4)), active: Double([25,20,15,10,15,5,5][i]))
        }
        return b
    }

    @MainActor func testLocalizedLayouts() throws {
        _ = NSApplication.shared
        let name = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: temp)
        }
        let model = Model(directory: temp, defaults: prefs)
        let demoSettings = Model(directory: URL.applicationSupportDirectory.appending(path: "DiskUsageMonitor/History"),
                                 defaults: prefs)
        demoSettings.limitMB = 8
        let now = 1_787_111_100
        let series = [8,15,12,32,18,9,7,16,25,58,84,38,21,18,30,14,8,16,29,35,20,42,73,126,98,60,31,19,24,40]
        var recent: Timeline = [:]
        for (i, amount) in series.enumerated() {
            let stamp = now - (30 - i) * 30
            recent[stamp] = sample(amount, stamp)
        }
        var report = Report(timestamp: Date(timeIntervalSince1970: Double(now - 1)), day: nil,
            listed: 624, readable: 497, deviceCounter: 57_284_223_000, warning: nil,
            timeline: recent, pending: false)
        report.latestRate = 1_333_333
        let summary = SummaryModel()
        summary.report = report
        let full = CGSize(width: 896, height: 766)
        let small = CGSize(width: 560, height: 800)
        let assets = source.appendingPathComponent("docs/images/support")
        for link in SupportLink.all {
            XCTAssertNotNil(NSImage(contentsOf: assets.appendingPathComponent(link.logo)), link.logo)
        }
        for lang in AppLanguage.allCases {
            let suffix = lang.rawValue
            model.language = lang
            demoSettings.language = lang
            let main = DashboardContent(report: report, model: model, compact: false).localized(lang)
            let narrow = DashboardContent(report: report, model: model, compact: true).localized(lang)
            try render(main, "middle-\(suffix)", size: CGSize(width: 760, height: 630))
            if lang == .zh {
                let peak = DashboardContent(report: report, model: model, compact: false, selection: now - 210)
                try render(peak.localized(lang), "peak", size: full)
            }
            try render(main, "dashboard-\(suffix)", size: full)
            try render(narrow, "compact-\(suffix)", size: small, dark: true)
            try render(narrow, "minimum-\(suffix)", size: CGSize(width: 543, height: 650))
            try render(SummaryView(model: model, summary: summary, showDetails: {}), "menu-\(suffix)", dark: true)
            try render(WindowPicker(model: model, close: {}).padding(16).frame(width: 332, height: 344),
                       "range-\(suffix)", dark: true)
            for tab in [PreferencesView.Tab.general, .monitoring, .history] {
                let settings = PreferencesView(model: demoSettings, tab: tab, login: LoginItem(service: PreviewLogin()))
                try render(settings, "settings-\(tab)-\(suffix)")
            }
            demoSettings.configure(detail: .standard, storage: .ramOnly)
            for tab in [PreferencesView.Tab.monitoring, .history] {
                let settings = PreferencesView(model: demoSettings, tab: tab, login: LoginItem(service: PreviewLogin()))
                try render(settings, "ram-\(tab)-\(suffix)")
            }
            demoSettings.configure(detail: .standard, storage: .memory)
            try render(FilterPanel(filters: .constant(ProcessFilters())).localized(lang), "filters-\(suffix)")
        }
        model.language = .zh
        if ProcessInfo.processInfo.environment["DISKWHISPER_SCREENSHOTS"] != nil {
            let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: source.appendingPathComponent("Info.plist")),
                                                                format: nil) as? [String: Any]
            let icon = try XCTUnwrap(NSImage(contentsOf: source.appendingPathComponent(".build/DiskMonitor.iconset/icon_256x256.png")))
            try render(AboutView(model: model, resources: assets, icon: icon, info: try XCTUnwrap(info)), "about")
        }
        let start = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: Double(now - 6 * 86400)))
        let days = [8540, 4790, 12890, 9960, 5340, 15880, 7130]
        for (i, amount) in days.enumerated() {
            let stamp = Int(start.timeIntervalSince1970) + i * 86400 + 36000
            var history: Timeline = [:]
            for interval in 0..<96 {
                let key = stamp + interval * 300
                history[key] = sample(amount / 96 + (interval < amount % 96 ? 1 : 0), key, seconds: 300)
            }
            try Archive(directory: temp).save(history)
        }
        let snapshot = try HistorySnapshot(directory: temp, from: start, through: start.addingTimeInterval(6 * 86400))
        XCTAssertEqual(snapshot.recordedDays, 7)
        let selected = start.addingTimeInterval(5 * 86400)
        let recorded = Set(snapshot.dates.map { Date(timeIntervalSince1970: Double($0)) })
        model.day = selected
        for lang in AppLanguage.allCases {
            model.language = lang
            let calendar = CalendarGrid(selected: selected, range: DayRange(now: start.addingTimeInterval(6 * 86400)),
                                        recorded: recorded) { _ in }
            try render(calendar.localized(lang), "calendar-\(lang.rawValue)")
            try render(Dashboard(model: model), "daily-\(lang.rawValue)", size: CGSize(width: 543, height: 650))
        }
        let week = RecentWindow(minutes: 10080)
        let key = WindowCacheKey(week, at: now, revision: 0)
        let stored = key.load(Archive(directory: temp), at: now).0
        let history = History(storage: .memory, archive: Archive(directory: temp), now: now)
        var rolling = Report(timestamp: report.timestamp, day: nil, listed: report.listed, readable: report.readable,
            deviceCounter: report.deviceCounter, warning: nil,
            timeline: history.rolling(week, now: now - 1, saved: stored), pending: false)
        rolling.window = week
        model.window = week
        model.day = nil
        for lang in AppLanguage.allCases {
            model.language = lang
            let overview = DashboardContent(report: rolling, model: model, compact: true).localized(lang)
            try render(overview, "rolling-\(lang.rawValue)", size: CGSize(width: 543, height: 650))
        }
        model.display(snapshot)
        for lang in AppLanguage.allCases {
            model.language = lang
            XCTAssertTrue(WeeklyReport.text(for: snapshot, language: lang).contains(lang("寫入最多的 App 或程序")))
            try render(Dashboard(model: model), "history-\(lang.rawValue)", size: full, dark: true)
            try render(Dashboard(model: model), "week-\(lang.rawValue)", size: CGSize(width: 543, height: 650))
        }
    }
}
