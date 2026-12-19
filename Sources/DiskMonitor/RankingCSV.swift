import AppKit
import UniformTypeIdentifiers

enum RankingCSV {
    private static func cell(_ text: String) -> String {
        let value = text.components(separatedBy: .controlCharacters).joined(separator: " ")
        let first = value.trimmingCharacters(in: .whitespacesAndNewlines).first
        let prefix = first.map { "=+-@＝＋－＠".contains($0) } == true ? "'" : ""
        return "\"" + prefix + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func encode(_ rows: [ProcessRow], seconds: Double, language tr: AppLanguage = .zh) -> Data {
        let stamp = ISO8601DateFormatter()
        var csv = tr("\u{feff}名稱,寫入量(B),取樣尖峰(B/s),尖峰時間(UTC),活躍秒數,監控秒數,活躍占比(%)\r\n")
        for (name, writer) in rows {
            let share = seconds > 0 ? min(100, writer.active / seconds * 100) : 0
            let time = writer.peakTime == .distantPast ? "" : stamp.string(from: writer.peakTime)
            csv += [cell(name), String(writer.bytes), String(writer.peak), time,
                    String(writer.active), String(seconds), String(share)].joined(separator: ",") + "\r\n"
        }
        return Data(csv.utf8)
    }

    @MainActor static func save(_ rows: [ProcessRow], seconds: Double, language tr: AppLanguage = .zh) throws {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "DiskWhisper-\(Int(Date().timeIntervalSince1970)).csv"
        panel.message = tr("將匯出目前顯示的 {0} 筆排行，包含名稱與尖峰時間。", rows.count)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try encode(rows, seconds: seconds, language: tr).write(to: url, options: .atomic)
    }
}
