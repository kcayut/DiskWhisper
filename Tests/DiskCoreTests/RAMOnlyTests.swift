import AppKit
import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class RAMOnlyTests: XCTestCase {
    private let id = UUID().uuidString
    private var root: URL { FileManager.default.temporaryDirectory.appendingPathComponent(id) }

    override func tearDownWithError() throws {
        UserDefaults(suiteName: id)?.removePersistentDomain(forName: id)
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func sample() -> Bucket {
        var b = Bucket()
        b.samples = 1
        b.seconds = 1
        b.disk = 10
        return b
    }

    func testNoThresholdOrTimerWritesAndManualSaveOnlyIncludesRetainedData() throws {
        let history = History(storage: .ramOnly, archive: Archive(directory: root), now: 0)
        history.add(sample(), now: 0)
        history.setLimit(bytes: 1, now: 0)
        for n in 1...288 { history.add(sample(), now: n * 300) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        XCTAssertEqual(history.unsavedKeys(now: 86400).count, 288)
        XCTAssertFalse(try history.flush(now: 86400))
        XCTAssertTrue(try history.flush(now: 86400, includeMemory: true))
        XCTAssertFalse(try history.flush(now: 86400, includeMemory: true))
        history.add(sample(), now: 86401)
        XCTAssertGreaterThan(history.bufferBytes, 0)
        let files = try HistoryFile.list(in: root)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try HistorySnapshot(file: files[0].url).total.disk, 2880)
    }

    func testSwitchSuspendsAndRestoresThreshold() throws {
        let history = History(storage: .balanced, archive: Archive(directory: root), now: 0)
        history.add(sample(), now: 1)
        history.setLimit(bytes: history.bufferBytes + 1, now: 1)
        try history.change(to: .ramOnly, now: 2)
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
        for stamp in [300, 600, 1801, 3602] { history.add(sample(), now: stamp) }
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
        try history.change(to: .memory, now: 3603)
        history.add(sample(), now: 3604)
        XCTAssertEqual(try HistoryFile.list(in: root).count, 2)
        XCTAssertEqual(history.bufferBytes, 0)
        XCTAssertEqual(history.day(0..<3900, now: 3604).values.map { $0.disk ?? 0 }.reduce(0,+), 60)
    }

    @MainActor func testManualSaveThenCancelAndDiscardKeepsSavedFile() throws {
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        let model = Model(directory: root, defaults: prefs)
        model.limitMB = 8
        model.configure(detail: .detailed, storage: .ramOnly)
        XCTAssertTrue(model.saveMemoryOnExit)
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
        model.saveNow()
        let file = try XCTUnwrap(HistoryFile.list(in: root).first)
        let archived = try Data(contentsOf: file.url)
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
        XCTAssertFalse(try model.finish { .cancel })
        XCTAssertTrue(try model.finish { .discard })
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
        XCTAssertEqual(try Data(contentsOf: file.url), archived)
        let reopened = Model(directory: root, defaults: prefs)
        XCTAssertEqual(reopened.storage, .ramOnly)
        XCTAssertEqual(reopened.limitMB, 8)
        XCTAssertTrue(reopened.saveMemoryOnExit)
    }

    @MainActor func testQuitSaveAsksEveryTimeAndFailedSaveCanRetry() throws {
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        prefs.set(Storage.ramOnly.rawValue, forKey: "storage")
        let dir = root.appendingPathComponent("offline")
        prefs.set(dir.path, forKey: "historyDirectory")
        let model = Model(directory: root, defaults: prefs)
        model.configure(detail: .detailed, storage: .ramOnly)
        RunLoop.main.run(until: Date().addingTimeInterval(1.3))
        var prompts = 0
        XCTAssertThrowsError(try model.finish { prompts += 1; return .save })
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        model.saveMemoryOnExit = false
        XCTAssertTrue(try model.finish { prompts += 1; return .save })
        XCTAssertEqual(prompts, 2)
        let file = try XCTUnwrap(HistoryFile.list(in: dir).first)
        XCTAssertFalse(try SavedHistory(contentsOf: file.url).timeline.isEmpty)
    }

    @MainActor func testQuitActionsAreExplicitAndLocalized() {
        _ = NSApplication.shared
        for lang in AppLanguage.allCases {
            let alert = AppDelegate.historyPrompt(language: lang, storage: .ramOnly)
            XCTAssertEqual(alert.buttons.map(\.title),
                           [lang("儲存歷史紀錄並結束"), lang("取消"), lang("捨棄未存紀錄並結束")])
            XCTAssertEqual(alert.buttons[1].keyEquivalent, "\u{1b}")
            XCTAssertTrue(alert.buttons[2].hasDestructiveAction)
            if lang != .zh {
                for value in [alert.messageText, alert.informativeText, lang("儲存歷史紀錄"), lang("純 RAM")]
                    + alert.buttons.map(\.title) {
                    XCTAssertNil(AppLanguage.translations[value])
                }
            }
        }
    }
}
