import CDisk
import Foundation

public struct Report {
    public let timestamp: Date
    public let day: Date?
    public let listed: Int
    public let readable: Int
    // Absolute driver reading, separate from the deltas that feed charts and archives.
    public let deviceCounter: UInt64?
    public var deviceAvailable: Bool { deviceCounter != nil }
    public let warning: HistoryWarning?
    public let timeline: [Int: Bucket]
    public let pending: Bool
    public internal(set) var window = RecentWindow()
    public internal(set) var latestRate: UInt64?
    public internal(set) var loading = false
}

public final class Recorder {
    private let queue = DispatchQueue(label: "DiskMonitor.sampling", qos: .utility)
    private let sampler = Sampler()
    private let history: History
    private var watch = WriteWatch(budgetGB: 0, rateMB: 0)
    private var onStatus: ((WriteStatus) -> Void)?
    private var previous: Snapshot?
    private var timer: DispatchSourceTimer?
    private var detail: Detail
    private var window = RecentWindow()
    private var latestRate: UInt64?
    private var windowData: (key: WindowCacheKey, values: Timeline, warning: HistoryWarning?)?
    private var loadingKey: WindowCacheKey?
    private let loader = DispatchQueue(label: "DiskWhisper.history", qos: .utility)
    private var visible = false
    private var day: Date?
    private var usageObserver: ((Int, HistoryWarning?) -> Void)?
    private var summary: ((Report) -> Void)?
    private var receive: ((Report) -> Void)?
    private var now: Int { Int(Date().timeIntervalSince1970) }

    public init(directory: URL, detail: Detail, storage: Storage, createIfMissing: Bool = true) {
        self.detail = detail
        history = History(storage: storage, archive: Archive(directory: directory, createIfMissing: createIfMissing),
                          now: Int(Date().timeIntervalSince1970))
    }

    public func start(receive: @escaping (Report) -> Void) {
        queue.async {
            self.receive = receive
            self.previous = self.sampler.read()
            self.schedule()
        }
    }

    private func schedule() {
        timer?.cancel()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + detail.interval, repeating: detail.interval, leeway: .milliseconds(100))
        source.setEventHandler { [weak self] in self?.sample() }
        timer = source
        source.resume()
    }

    public func setWatch(budgetGB: Int, rateMB: Int, observer: @escaping (WriteStatus) -> Void) {
        queue.async {
            self.watch = WriteWatch(budgetGB: budgetGB, rateMB: rateMB)
            self.onStatus = observer
            self.evaluate(at: Date(), sample: nil, force: true)
        }
    }

    private func evaluate(at date: Date, sample: Bucket?, force: Bool = false) {
        guard let callback = onStatus else { return }
        let before = watch.status
        let archive = history
        let stamp = Int(date.timeIntervalSince1970)
        watch.update(at: date, sample: sample) { range in
            let values = archive.day(range, now: stamp).values.compactMap(\.disk)
            return (values.isEmpty ? nil : values.reduce(0, +), archive.readWarning != nil || archive.truncated)
        }
        let status = watch.status
        if force || before != status { DispatchQueue.main.async { callback(status) } }
    }

    private func sample() {
        latestRate = nil
        let current = sampler.read()
        if let last = previous, let delta = sampler.sample(from: last, to: current, detail: detail) {
            history.add(delta, now: Int(current.time.timeIntervalSince1970))
            // Only the device counters cross back to Swift for the optional warning.
            let totals = dw_totals(delta.handle)
            var reading = Bucket()
            reading.disk = totals.has_disk ? totals.disk : nil
            reading.seconds = totals.seconds
            if let disk = reading.disk, totals.seconds > 0 {
                let rate = Double(disk) / totals.seconds
                latestRate = rate >= Double(UInt64.max) ? UInt64.max : UInt64(rate)
            }
            evaluate(at: current.time, sample: reading)
        } else {
            evaluate(at: current.time, sample: nil)
        }
        previous = current
        publish()
    }

    public func setWindow(_ value: RecentWindow) {
        queue.async {
            guard self.window != value else { return }
            self.window = value
            self.windowData = nil
            self.publish()
        }
    }

    // Disk reads never block the sampler. A save or folder change invalidates any
    // in-flight result before it can be combined with the current RAM queues.
    private func prepareWindow(at stamp: Int) -> Bool {
        guard window.usesArchives else { return true }
        let key = WindowCacheKey(window, at: stamp, revision: history.revision)
        if windowData?.key == key { return true }
        guard loadingKey == nil else { return false }
        loadingKey = key
        let archive = history.archive
        loader.async { [weak self] in
            let (values, warning) = key.load(archive, at: stamp)
            guard let self else { return }
            self.queue.async {
                self.loadingKey = nil
                if key == WindowCacheKey(self.window, at: Int(self.previous?.time.timeIntervalSince1970 ?? 0), revision: self.history.revision) {
                    self.windowData = (key, values, warning)
                }
                self.publish()
            }
        }
        return false
    }

    public func observe(visible: Bool, day: Date?) {
        queue.async {
            self.visible = visible
            self.day = day
            self.publish()
        }
    }

    public func unsavedKeys() -> Set<Int> {
        queue.sync { history.unsavedKeys(now: now) }
    }

    public func observeSummary(_ observer: ((Report) -> Void)?) {
        queue.async {
            self.summary = observer
            self.publish()
        }
    }

    public func setBufferLimit(bytes: Int) {
        queue.async {
            self.history.setLimit(bytes: bytes, now: self.now)
            self.publish()
        }
    }

    public func observeBuffer(_ observer: ((Int, HistoryWarning?) -> Void)?) {
        queue.async {
            self.usageObserver = observer
            if observer != nil { self.publish() }
        }
    }

    private func publish() {
        if let usageObserver {
            let usage = history.bufferBytes, warning = history.warning
            DispatchQueue.main.async { usageObserver(usage, warning) }
        }
        let needsLive = summary != nil || (visible && day == nil)
        if !needsLive { windowData = nil }
        guard visible || summary != nil, let current = previous else { return }
        let stamp = Int(current.time.timeIntervalSince1970)
        let ready = needsLive && prepareWindow(at: stamp)
        let recent = ready ? history.rolling(window, now: stamp, saved: windowData?.values ?? [:]) : [:]
        func report(_ timeline: Timeline, day: Date? = nil, dayWarning: HistoryWarning? = nil) -> Report {
            let warning = history.truncated ? .truncated : history.warning ?? dayWarning
            var result = Report(timestamp: current.time, day: day, listed: current.listed,
                          readable: current.entries.count, deviceCounter: current.diskID == nil ? nil : current.bytes,
                          warning: warning, timeline: timeline, pending: history.hasPending)
            result.window = window
            result.latestRate = latestRate
            result.loading = day == nil && !ready
            return result
        }
        if let summary {
            let snapshot = report(recent, dayWarning: ready ? windowData?.warning : nil)
            DispatchQueue.main.async { summary(snapshot) }
        }
        guard visible, let receive else { return }
        let snapshot: Report
        if let day, let span = Calendar.current.dateInterval(of: .day, for: day) {
            let range = Int(span.start.timeIntervalSince1970)..<Int(span.end.timeIntervalSince1970)
            snapshot = report(history.day(range, now: stamp), day: day, dayWarning: history.readWarning)
        } else {
            snapshot = report(recent, dayWarning: ready ? windowData?.warning : nil)
        }
        DispatchQueue.main.async { receive(snapshot) }
    }

    public func configure(detail: Detail, storage: Storage) throws {
        try queue.sync {
            sample() // Attribute the last partial interval to the old settings.
            try history.change(to: storage, now: now)
            self.detail = detail
            previous = sampler.read()
            schedule()
            publish()
        }
    }

    public func switchDirectory(to directory: URL, createIfMissing: Bool) {
        queue.sync {
            history.switchArchive(to: Archive(directory: directory, createIfMissing: createIfMissing))
            watch = WriteWatch(budgetGB: watch.budgetGB, rateMB: watch.rateMB)
            evaluate(at: Date(), sample: nil, force: true)
            publish()
        }
    }

    public func saveNow() throws -> Bool {
        try queue.sync {
            defer { publish() }
            return try history.flush(now: now, includeMemory: true)
        }
    }

    public func flush(includeMemory: Bool = false) throws {
        try queue.sync {
            sample()
            try history.flush(now: now, includeMemory: includeMemory)
        }
    }
}
