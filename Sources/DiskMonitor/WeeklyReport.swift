import SwiftUI
import DiskCore

struct WeeklyReport: View {
    let snapshot: HistorySnapshot
    @Environment(\.dismiss) private var dismiss

    static func text(for snapshot: HistorySnapshot) -> String {
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd"
        date.calendar = Calendar(identifier: .gregorian)
        var lines = ["DiskWhisper · 七日寫入週報", "",
                     "disk0 累計 \(bytes(snapshot.total.disk))　日均 \(bytes(snapshot.dailyAverage))",
                     "裝置有紀錄 \(snapshot.recordedDays) / 7 天，略過 \(snapshot.failed) 個無法讀取的存檔。", ""]
        for stamp in snapshot.dates {
            let value = snapshot.values[stamp]
            let duration = Duration.seconds(value?.seconds ?? 0).formatted(.time(pattern: .hourMinuteSecond))
            lines.append("\(date.string(from: Date(timeIntervalSince1970: Double(stamp))))    \(bytes(value?.disk))    監控 \(duration)")
        }
        lines += ["", "寫入最多的 App 或程序"]
        let top = ProcessFilters().rows(in: snapshot.total.grouped, order: ProcessOrder()).prefix(5)
        if top.isEmpty { lines.append("沒有可讀的寫入紀錄") }
        for row in top {
            lines.append("\(row.key.components(separatedBy: .controlCharacters).joined(separator: " "))    \(bytes(row.value.bytes))")
        }
        lines += ["", "只統計已存檔的時段。缺少裝置數據的日期以 — 表示，不列入平均。程序與裝置計數範圍不同。"]
        return lines.joined(separator: "\n")
    }

    var body: some View {
        let text = Self.text(for: snapshot)
        VStack(alignment: .leading) {
            ScrollView {
                Text(text).textSelection(.enabled).monospacedDigit().lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 425)
            Divider()
            HStack {
                Button("複製週報") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 440)
    }
}
