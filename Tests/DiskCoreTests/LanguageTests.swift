import AppKit
import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class LanguageTests: XCTestCase {
    func testThreeLanguagesAndPreferences() throws {
        let name = UUID().uuidString
        let settings = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { settings.removePersistentDomain(forName: name) }
        let model = Model(defaults: settings)
        XCTAssertEqual(model.language, .zh)
        XCTAssertTrue(model.saveMemoryOnExit)
        var changes = 0
        model.languageChanged = { changes += 1 }
        model.language = .en
        XCTAssertEqual(model.language("查看詳細資料"), "Show Details")
        model.language = .ja
        XCTAssertEqual(model.language("查看詳細資料"), "詳細を表示")
        XCTAssertEqual(Model(defaults: settings).language, .ja)
        XCTAssertEqual(changes, 2)
        XCTAssertTrue(model.saveMemoryOnExit)
        XCTAssertEqual(AppLanguage.en("可寫入的檔案 · {0}", "{0}.log"), "Writable files · {0}.log")
        XCTAssertEqual(AppLanguage.ja.warning(.unreadable(3)).prefix(13), "読み込めないファイルが3件")
    }

    func testTranslationsKeepPlaceholdersAndCSVColumns() {
        for (source, pair) in AppLanguage.translations {
            for translation in [pair.en, pair.ja] {
                XCTAssertFalse(translation.isEmpty)
                for n in 0...3 {
                    let mark = "{\(n)}"
                    XCTAssertEqual(source.components(separatedBy: mark).count,
                                   translation.components(separatedBy: mark).count, source)
                }
            }
        }
        for language in AppLanguage.allCases {
            let header = String(decoding: RankingCSV.encode([], seconds: 0, language: language), as: UTF8.self)
            XCTAssertEqual(header.split(separator: ",").count, 7)
            XCTAssertTrue(header.contains(language("寫入量")))
            for column in ProcessOrder.Column.allCases {
                XCTAssertNotNil(AppLanguage.translations[column.rawValue])
            }
        }
    }

    @MainActor func testAboutCanOpenFromSettingsWithoutStartingDetails() throws {
        _ = NSApplication.shared
        let delegate = AppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer {
            delegate.aboutWindow?.close()
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
        delegate.showAbout()
        let window = try XCTUnwrap(delegate.aboutWindow)
        XCTAssertTrue(window.isVisible)
        delegate.showAbout()
        XCTAssertTrue(delegate.aboutWindow === window)
        XCTAssertNil(delegate.window)
        XCTAssertEqual(SupportLink.all.count, 4)
        XCTAssertTrue(SupportLink.all.allSatisfy { $0.destination.scheme == "https" })
    }
}
