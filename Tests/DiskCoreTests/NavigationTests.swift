import AppKit
import SwiftUI
import XCTest
@testable import DiskMonitor
@testable import DiskCore

final class NavigationTests: XCTestCase {
    @MainActor private func render<Content: View>(_ content: Content, name: String,
                                                  size: NSSize? = nil) throws {
        let view = NSHostingView(rootView: content.background(Color(nsColor: .windowBackgroundColor)))
        let bounds = size ?? view.fittingSize
        view.frame = NSRect(origin: .zero, size: bounds)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        view.layoutSubtreeIfNeeded()
        XCTAssertLessThanOrEqual(view.fittingSize.width, bounds.width)
        XCTAssertLessThanOrEqual(view.fittingSize.height, bounds.height)
        if let path = ProcessInfo.processInfo.environment["DISK_MONITOR_UX"] {
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let url = URL(fileURLWithPath: path).appendingPathComponent(name + ".png")
            try image.representation(using: .png, properties: [:])?.write(to: url)
        }
    }

    @MainActor func testDailyScreen() throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let day = Int(Calendar.current.startOfDay(for: selected).timeIntervalSince1970)
        var values: [Int: Bucket] = [:]
        for hour in 7...20 {
            let key = day + hour * 3600
            var sample = Bucket()
            sample.samples = 60
            sample.seconds = 300
            sample.disk = UInt64(120_000 * (hour * 23 % 15 + 1))
            sample.writers["Finder"] = Writer(bytes: sample.disk! / 2, peak: Double(hour * 3000),
                peakTime: Date(timeIntervalSince1970: Double(key + 95)), active: 45)
            values[key] = sample
        }
        try Archive(directory: root).save(values)
        let model = Model(directory: root)
        model.day = selected
        model.visible = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertEqual(model.report?.timeline.count, 14)
        try render(Dashboard(model: model), name: "02-daily", size: NSSize(width: 850, height: 670))
        model.visible = false
    }
}

import ServiceManagement

private final class MockLoginService: LoginService {
    var status: SMAppService.Status = .notRegistered
    var registrationStatus: SMAppService.Status = .enabled
    var shouldFail = false
    var calls: [Bool] = []
    func register() throws {
        calls.append(true)
        if shouldFail { throw CocoaError(.fileWriteNoPermission) }
        status = registrationStatus
    }
    func unregister() throws {
        calls.append(false)
        if shouldFail { throw CocoaError(.fileWriteNoPermission) }
        status = .notRegistered
    }
}

extension NavigationTests {
    func testCalendarBoundariesLeapDayAndWeekdays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        calendar.firstWeekday = 2
        let march = calendar.date(from: DateComponents(year: 2024, month: 3, day: 1, hour: 16))!
        let range = DayRange(now: march, calendar: calendar)
        let leapDay = try XCTUnwrap(range.move(march, by: -1))
        XCTAssertEqual(calendar.component(.day, from: leapDay), 29)
        XCTAssertEqual(range.move(leapDay, by: 1), range.today)
        XCTAssertNil(range.move(march, by: 1))
        XCTAssertNil(range.move(range.earliest, by: -1))
        XCTAssertNotNil(range.move(march, by: -89))
        XCTAssertNil(range.month(march, offset: 1))
        XCTAssertNil(range.month(range.earliest, offset: -1))
        let cells = range.cells(for: leapDay)
        XCTAssertEqual(cells.compactMap { $0 }.count, 29)
        XCTAssertEqual(cells.firstIndex(where: { $0 != nil }), 3)
        XCTAssertEqual(cells.compactMap { $0 }.last, leapDay)
        XCTAssertEqual(calendar.component(.year, from: range.month(march, offset: -3)!), 2023)
    }

    func testLoginChangesRequireExplicitRequestAndReflectSystemState() {
        let service = MockLoginService()
        let login = LoginItem(service: service)
        XCTAssertFalse(login.registered)
        XCTAssertTrue(service.calls.isEmpty)
        login.setRegistered(true)
        login.setRegistered(true)
        XCTAssertEqual(service.calls, [true])
        XCTAssertTrue(login.registered)
        service.shouldFail = true
        login.setRegistered(false)
        XCTAssertNotNil(login.failure)
        XCTAssertTrue(login.registered)
        service.shouldFail = false
        login.setRegistered(false)
        XCTAssertFalse(login.registered)
        XCTAssertNil(login.failure)
        service.registrationStatus = .requiresApproval
        login.setRegistered(true)
        XCTAssertEqual(login.status, .requiresApproval)
        service.status = .enabled
        login.refresh()
        XCTAssertEqual(login.status, .enabled)
        service.status = .notRegistered
        login.refresh()
        service.shouldFail = true
        login.setRegistered(true)
        XCTAssertFalse(login.registered)
        XCTAssertNotNil(login.failure)
    }

    @MainActor func testCalendarAndSettingsScreens() throws {
        _ = NSApplication.shared
        let range = DayRange()
        let yesterday = try XCTUnwrap(range.move(range.today, by: -1))
        let dates = Set([1,2,3,6,7,10,11].compactMap { range.move(range.today, by: -$0) })
        try render(CalendarGrid(selected: yesterday, range: range, recorded: dates) { _ in }, name: "03-calendar")
        let mock = MockLoginService()
        let model = Model()
        try render(PreferencesView(model: model, login: LoginItem(service: mock)), name: "04-settings")
        mock.status = .requiresApproval
        try render(PreferencesView(model: model, login: LoginItem(service: mock)), name: "05-approval")
        XCTAssertTrue(mock.calls.isEmpty)
    }

    @MainActor func testDataMarkersAndQuickSwitching() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let range = DayRange()
        let yesterday = try XCTUnwrap(range.move(range.today, by: -1))
        let older = try XCTUnwrap(range.move(range.today, by: -3))
        var bucket = Bucket()
        bucket.disk = 1234
        bucket.samples = 1
        bucket.seconds = 1
        let archive = Archive(directory: root)
        try archive.save([Int(yesterday.timeIntervalSince1970): bucket, Int(older.timeIntervalSince1970): bucket])
        let model = Model(directory: root)
        let marked = await model.recordedDates()
        XCTAssertTrue(marked.contains(yesterday))
        XCTAssertTrue(marked.contains(older))
        XCTAssertFalse(marked.contains(range.move(range.today, by: -2)!))
        model.visible = true
        model.day = older
        model.day = range.today
        model.day = yesterday
        try await Task.sleep(for: .milliseconds(350))
        XCTAssertEqual(model.report?.day, yesterday)
        XCTAssertEqual(model.report?.timeline.count, 1)
        model.visible = false
    }

    @MainActor func testPreferencesWindowOpensWithoutDashboard() {
        _ = NSApplication.shared
        let delegate = AppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer {
            delegate.settingsWindow?.close()
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
        delegate.showSettings()
        XCTAssertTrue(delegate.settingsWindow?.isVisible == true)
        XCTAssertNil(delegate.window)
        let original = delegate.settingsWindow
        delegate.showSettings()
        XCTAssertTrue(delegate.settingsWindow === original)
    }
}
