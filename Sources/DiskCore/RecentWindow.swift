import Foundation

/// A trailing duration, independent of the current calendar day.
public struct RecentWindow: Equatable, Sendable {
    public static let validMinutes = 1...(90 * 1440)
    public let minutes: Int
    public init(minutes: Int = 15) {
        self.minutes = Self.validMinutes.contains(minutes) ? minutes : 15
    }

    public var seconds: Int { minutes * 60 }
    public var usesArchives: Bool { minutes > 15 }
    public var step: Int {
        if !usesArchives { return minutes <= 5 ? 10 : 30 }
        let sizes = [300, 600, 900, 1800, 3600, 7200, 14400, 21600, 43200, 86400, 172800]
        return sizes.first { seconds <= 48 * $0 } ?? 172800
    }

    /// The archives contain five-minute summaries, never individual samples.
    /// Exclude a partial leading bucket rather than counting writes outside the window.
    public func lowerBound(at now: Int) -> Int {
        let start = now - seconds
        return usesArchives ? Int(ceil(Double(start) / 300)) * 300 : start + 1
    }

    public func bin(_ stamp: Int) -> Int {
        Int(floor(Double(stamp) / Double(step))) * step
    }
}

/// Only the first chart column needs five-minute resolution as the window slides.
/// Remaining files are reduced as they are read, never expanded into 90 days of RAM.
struct WindowCacheKey: Equatable {
    let start: Int
    let step: Int
    let revision: Int

    init(_ window: RecentWindow, at now: Int, revision: Int) {
        start = window.bin(window.lowerBound(at: now))
        step = window.step
        self.revision = revision
    }

    func load(_ archive: Archive, at now: Int) -> (Timeline, HistoryWarning?) {
        do {
            let (data, failed) = try archive.load(range: start..<(now + 1)) { time in
                time < start + step ? time : time / step * step
            }
            return (data, failed == 0 ? nil : .unreadable(failed))
        } catch { return ([:], .directory(error.localizedDescription)) }
    }
}
