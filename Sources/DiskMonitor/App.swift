import AppKit
import SwiftUI
import DiskCore

@main
enum App {
    static func main() {
        let application = NSApplication.shared
        if let id = Bundle.main.bundleIdentifier,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .first(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) {
            running.activate(options: [])
            return
        }
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

final class Model: ObservableObject {
    @Published var language: AppLanguage {
        didSet {
            defaults.set(language.rawValue, forKey: "language")
            languageChanged()
        }
    }
    var languageChanged: () -> Void = {}
    var openAbout: () -> Void = {}
    @Published private(set) var updateCheck = UpdateCheck.idle

    @MainActor func checkForUpdates() {
        guard updateCheck != .checking else { return }
        updateCheck = .checking
        Task { updateCheck = await UpdateCheck.check(info: Bundle.main.infoDictionary ?? [:]) }
    }

    private var tr: AppLanguage { language }
    @Published private(set) var detail: Detail
    @Published private(set) var storage: Storage
    @Published private(set) var report: Report?
    @Published private var failure: (key: String, reason: String)?
    @Published private var lastSave: (date: Date, wrote: Bool)?
    var error: String? { failure.map { tr($0.key, $0.reason) } }
    var saved: String? {
        guard let lastSave else { return nil }
        return lastSave.wrote ? tr("已儲存 ") + lastSave.date.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: tr.locale)) : tr("沒有新紀錄")
    }
    @Published var window: RecentWindow {
        didSet {
            guard window != oldValue else { return }
            defaults.set(window.minutes, forKey: "recentMinutes")
            if day == nil { report = nil }
            recorder.setWindow(window)
        }
    }
    static let allowedMB = 1...256
    @Published var limitMB: Int {
        didSet {
            defaults.set(limitMB, forKey: "limitMB")
            recorder.setBufferLimit(bytes: limitMB * 1_000_000)
        }
    }
    func observeBuffer(_ callback: ((Int, HistoryWarning?) -> Void)?) {
        recorder.observeBuffer(callback)
    }

    @Published var saveMemoryOnExit: Bool {
        didSet { defaults.set(saveMemoryOnExit, forKey: "saveMemoryOnExit") }
    }
    @Published var budgetGB: Int {
        didSet { defaults.set(budgetGB, forKey: "budgetGB"); setWatch() }
    }
    @Published var rateMB: Int {
        didSet { defaults.set(rateMB, forKey: "rateMB"); setWatch() }
    }
    @Published private(set) var status = WriteStatus()
    var indicate: (Bool) -> Void = { _ in }
    private func setWatch() {
        recorder.setWatch(budgetGB: budgetGB, rateMB: rateMB) { [weak self] new in
            guard let self else { return }
            if self.status.warning != new.warning { self.indicate(new.warning) }
            self.status = new
        }
    }
    var openSettings: () -> Void = {}
    let defaultDirectory: URL
    @Published private(set) var historyDirectory: URL
    var customDirectory: Bool { historyDirectory.path != defaultDirectory.path }
    @Published private(set) var snapshot: HistorySnapshot?
    @Published var day: Date? { didSet { snapshot = nil; refresh() } }
    @Published var visible = false { didSet { refresh() } }
    private let recorder: Recorder
    private let defaults: UserDefaults

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "DiskUsageMonitor/History"),
         defaults: UserDefaults = .standard) {
        language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "") ?? .zh
        defaultDirectory = directory
        let custom = defaults.string(forKey: "historyDirectory")
        let location = custom.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? directory
        historyDirectory = location
        self.defaults = defaults
        window = RecentWindow(minutes: defaults.integer(forKey: "recentMinutes"))
        let limit = defaults.integer(forKey: "limitMB")
        limitMB = Self.allowedMB.contains(limit) ? limit : 0
        budgetGB = defaults.integer(forKey: "budgetGB")
        rateMB = defaults.integer(forKey: "rateMB")
        let detail = Detail(rawValue: defaults.string(forKey: "detail") ?? "") ?? .standard
        let storage = Storage(rawValue: defaults.string(forKey: "storage") ?? "") ?? .memory
        self.detail = detail
        self.storage = storage
        saveMemoryOnExit = defaults.object(forKey: "saveMemoryOnExit") as? Bool ?? true
        recorder = Recorder(directory: location, detail: detail, storage: storage, createIfMissing: custom == nil)
        recorder.setWindow(window)
        recorder.setBufferLimit(bytes: limitMB * 1_000_000)
        setWatch()
        recorder.start { [weak self] report in
            guard let self, self.visible, self.snapshot == nil, report.day == self.day, report.window == self.window else { return }
            self.report = report
        }
    }

    func setHistoryDirectory(_ url: URL?) throws {
        let location = url?.standardizedFileURL ?? defaultDirectory
        let useDefault = location.path == defaultDirectory.path
        if !useDefault {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isReadableKey, .isWritableKey]
            let values = try location.resourceValues(forKeys: keys)
            guard location.isFileURL, values.isDirectory == true, values.isReadable == true,
                  values.isWritable == true else { throw CocoaError(.fileWriteNoPermission) }
        }
        recorder.switchDirectory(to: location, createIfMissing: useDefault)
        if useDefault { defaults.removeObject(forKey: "historyDirectory") }
        else { defaults.set(location.path, forKey: "historyDirectory") }
        historyDirectory = location
        lastSave = nil
        failure = nil
        snapshot = nil
        refresh()
    }

    func configure(detail: Detail, storage: Storage) {
        guard self.detail != detail || self.storage != storage else { return }
        do {
            try recorder.configure(detail: detail, storage: storage)
            self.detail = detail
            self.storage = storage
            defaults.set(detail.rawValue, forKey: "detail")
            defaults.set(storage.rawValue, forKey: "storage")
            failure = nil
        } catch {
            failure = ("平衡模式尚有資料無法存檔，已保留原設定。{0}", error.localizedDescription)
        }
    }

    // Resolve days only when a calendar opens. Single-day archives need no decompression.
    func recordedDates(calendar: Calendar = .current) async -> Set<Date> {
        let keys = recorder.unsavedKeys()
        let directory = historyDirectory
        return await Task.detached(priority: .userInitiated) {
            func date(_ stamp: Int) -> Date {
                calendar.startOfDay(for: Date(timeIntervalSince1970: Double(stamp)))
            }
            var days = Set(keys.map(date))
            for file in (try? HistoryFile.list(in: directory)) ?? [] {
                guard let span = file.interval else { continue }
                if calendar.isDate(span.start, inSameDayAs: span.end.addingTimeInterval(-1)) {
                    days.insert(calendar.startOfDay(for: span.start))
                } else if let data = try? SavedHistory(contentsOf: file.url) {
                    days.formUnion(data.timeline.keys.map(date))
                }
            }
            return days
        }.value
    }

    func display(_ history: HistorySnapshot) {
        snapshot = history
        refresh()
    }

    private func refresh() {
        report = nil
        recorder.observe(visible: visible && snapshot == nil, day: day)
    }

    func observeSummary(_ observer: ((Report) -> Void)?) {
        recorder.observeSummary(observer)
    }

    func saveNow() {
        do {
            let wrote = try recorder.saveNow()
            lastSave = (Date(), wrote)
            failure = nil
        } catch {
            lastSave = nil
            failure = ("無法儲存，紀錄仍保留在記憶體。{0}", error.localizedDescription)
        }
    }

    enum ExitChoice { case save, cancel, discard }

    func finish(confirm: () -> ExitChoice) throws -> Bool {
        let choice = storage == .ramOnly || !saveMemoryOnExit ? confirm() : .save
        guard choice != .cancel else { return false }
        // Only Balanced has a mandatory pending batch. Discard must not trigger a final sample/save.
        if choice == .save || storage == .balanced {
            try recorder.flush(includeMemory: choice == .save)
        }
        return true
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSPopoverDelegate {
    private var tr: AppLanguage { model.language }
    private(set) var aboutWindow: NSWindow?
    private var item: NSStatusItem!
    let popover = NSPopover()
    private var fallbackAnchor: NSPanel?
    private(set) var window: NSWindow!
    private var model: Model!
    private(set) var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        model = Model()
        model.openAbout = { [weak self] in self?.showAbout() }
        model.languageChanged = { [weak self] in
            guard let self else { return }
            self.model.indicate(self.model.status.warning)
            self.settingsWindow?.title = self.tr("DiskWhisper 設定")
            self.aboutWindow?.title = self.tr("關於 DiskWhisper")
        }
        model.openSettings = { [weak self] in self?.showSettings() }
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let button = item.button
        button?.image = NSImage(systemSymbolName: "internaldrive", accessibilityDescription: "DiskWhisper")
        button?.toolTip = tr("DiskWhisper · 右鍵顯示選單")
        model.indicate = { [weak button, weak model] warning in
            guard let tr = model?.language else { return }
            button?.image = NSImage(systemSymbolName: warning ? "exclamationmark.triangle.fill" : "internaldrive",
                                    accessibilityDescription: warning ? tr("DiskWhisper 寫入提醒") : "DiskWhisper")
            button?.toolTip = warning ? tr("DiskWhisper · 已達寫入門檻，按一下查看") : tr("DiskWhisper · 右鍵顯示選單")
        }
        button?.target = self
        button?.action = #selector(statusClicked)
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        popover.behavior = .transient
        popover.delegate = self
        popover.animates = false

        if Bundle.main.bundleIdentifier == "local.smallmac.DiskUsageMonitor",
           !UserDefaults.standard.bool(forKey: "didIntroduceDiskWhisper"),
           UserDefaults.standard.object(forKey: "storage") == nil {
            UserDefaults.standard.set(true, forKey: "didIntroduceDiskWhisper")
            DispatchQueue.main.async { [weak self] in self?.showSummary() }
        }
    }

    private func createWindow() {
        window = NSWindow(contentRect: NSRect(origin: .zero, size: DashboardViewport.initial),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "DiskWhisper"
        window.contentView = DashboardViewport(model: model)
        window.contentMinSize = DashboardViewport.minimum
        window.center()
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
    }

    @objc private func statusClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp || NSApp.currentEvent?.modifierFlags.contains(.control) == true {
            popover.close()
            let menu = NSMenu()
            menu.addItem(withTitle: tr("查看詳細資料"), action: #selector(show), keyEquivalent: "").target = self
            menu.addItem(withTitle: tr("設定…"), action: #selector(showSettings), keyEquivalent: ",").target = self
            menu.addItem(withTitle: tr("檢查更新…"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: tr("結束監視器"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showSummary()
        }
    }

    func showSummary() {
        guard let button = item.button, !popover.isShown else { return }
        let summary = SummaryModel()
        let view = SummaryView(model: model, summary: summary) { [weak self] in self?.show() }
        popover.contentViewController = NSHostingController(rootView: view)
        popover.contentSize = SummaryView.size(for: model)
        // A hidden/overflowing menu bar can report a zero-height status window.
        // Reopening the app should still give the user a way to reach the panel.
        let anchor: NSView
        if let frame = button.window?.frame, !frame.isEmpty {
            anchor = button
        } else {
            let mouse = NSEvent.mouseLocation
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main
                else { return }
            let bounds = screen.visibleFrame
            let x = mouse.y > bounds.maxY - 40
                ? mouse.x : bounds.maxX - SummaryView.size.width / 2 - 12
            let rect = NSRect(x: x, y: bounds.maxY - 1, width: 1, height: 1)
            let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            guard let content = panel.contentView else { return }
            panel.orderFrontRegardless()
            fallbackAnchor = panel
            anchor = content
        }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func popoverDidShow(_ notification: Notification) {
        guard let controller = popover.contentViewController as? NSHostingController<SummaryView> else { return }
        let summary = controller.rootView.summary
        model.observeSummary { [weak summary] report in summary?.report = report }
    }

    func popoverDidClose(_ notification: Notification) {
        model.observeSummary(nil)
        popover.contentViewController = nil
        fallbackAnchor?.orderOut(nil)
        fallbackAnchor = nil
    }

    @MainActor @objc private func checkForUpdates() {
        showAbout()
        model.checkForUpdates()
    }

    @objc func showAbout() {
        popover.close()
        if aboutWindow == nil {
            let panel = NSWindow(contentViewController: NSHostingController(rootView: AboutView(model: model)))
            panel.title = tr("關於 DiskWhisper")
            panel.styleMask = [.titled, .closable]
            panel.isRestorable = false
            panel.isReleasedWhenClosed = false
            panel.center()
            aboutWindow = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() {
        popover.close()
        if settingsWindow == nil {
            let controller = NSHostingController(rootView: PreferencesView(model: model))
            let panel = NSWindow(contentViewController: controller)
            panel.title = tr("DiskWhisper 設定")
            panel.styleMask = [.titled, .closable]
            panel.isRestorable = false
            panel.isReleasedWhenClosed = false
            panel.center()
            settingsWindow = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func show() {
        popover.close()
        if window == nil { createWindow() }
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        model.visible = true
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        model.visible = window.occlusionState.contains(.visible)
    }
    func windowWillClose(_ notification: Notification) { model.visible = false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSummary()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        popover.close()
        if let item { NSStatusBar.system.removeStatusItem(item) }
    }

    static func historyPrompt(language tr: AppLanguage, storage: Storage) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = tr("結束前要儲存歷史紀錄嗎？")
        alert.informativeText = storage == .balanced
            ? tr("平衡模式的摘要會自動儲存。請選擇是否一併儲存先前留在 RAM 的歷史紀錄。")
            : tr("儲存會將 RAM 裡的紀錄寫入歷史資料夾。捨棄只會清除未存的紀錄，已存的歷史檔會保留。")
        alert.addButton(withTitle: tr("儲存歷史紀錄並結束"))
        alert.addButton(withTitle: tr("取消")).keyEquivalent = "\u{1b}"
        let discard = storage == .balanced ? tr("只儲存平衡模式紀錄並結束") : tr("捨棄未存紀錄並結束")
        alert.addButton(withTitle: discard).hasDestructiveAction = true
        return alert
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            let finished = try model.finish {
                popover.close()
                sender.activate(ignoringOtherApps: true)
                let alert = Self.historyPrompt(language: tr, storage: model.storage)
                switch alert.runModal() {
                case .alertFirstButtonReturn: return .save
                case .alertThirdButtonReturn: return .discard
                default: return .cancel
                }
            }
            return finished ? .terminateNow : .terminateCancel
        } catch {
            let alert = NSAlert()
            alert.messageText = tr("尚有未儲存的寫入紀錄")
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: tr("取消結束"))
            alert.addButton(withTitle: tr("捨棄未存紀錄並結束")).hasDestructiveAction = true
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }
}
