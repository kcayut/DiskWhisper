import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class DeliveryTests: XCTestCase {
    func testCSVPreservesSelectionAndNeutralizesFormulaNames() {
        var b = Bucket()
        b.seconds = 10
        for name in ["normal", "\t=APP(\"a,b\")", "@x", "hide"] {
            b.writers[name] = Writer(bytes: name == "normal" ? 999 : 10, peak: 1.5,
                                     peakTime: Date(timeIntervalSince1970: 0), active: 4)
        }
        var filters = ProcessFilters()
        filters.excluded = "hide"
        let text = String(decoding: RankingCSV.encode(filters.rows(in: b, order: ProcessOrder()), seconds: 10), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("\u{feff}"))
        XCTAssertTrue(text.contains("\r\n\"normal\",999,1.5,1970-01-01T00:00:00Z,4.0,10.0,40.0\r\n"))
        XCTAssertTrue(text.contains("\"' =APP(\"\"a,b\"\")\""))
        XCTAssertTrue(text.contains("\"'@x\""))
        XCTAssertFalse(text.contains("hide"))
    }

    func testDayIgnoresRenamedBackupsAndRejectsInvalidData() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = Archive(directory: root)
        var sample = Bucket()
        sample.disk = 10
        try archive.save([300: sample])
        let backup = root.appendingPathComponent("300-300-copy-\(UUID()).dwm")
        let original = try XCTUnwrap(HistoryFile.list(in: root).first)
        try FileManager.default.copyItem(at: original.url, to: backup)
        sample.disk = UInt64.max
        try archive.save([300: sample])
        sample.seconds = -1
        try archive.save([600: sample])
        let (day, failures) = try archive.load(range: 0..<900)
        XCTAssertEqual(failures, 2)
        XCTAssertEqual(day[300]?.disk, 10)
        try archive.prune(now: Archive.retention + 901)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }
}
