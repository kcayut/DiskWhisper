import SwiftUI
import DiskCore

struct WeeklyReport: View {
    @Environment(\.appLanguage) private var tr
    let snapshot: HistorySnapshot
    @Environment(\.dismiss) private var dismiss

    static func text(for snapshot: HistorySnapshot, language tr: AppLanguage = .zh) -> String {
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd"
        date.calendar = Calendar(identifier: .gregorian)
        var lines = [tr("DiskWhisper · 七日寫入週報"), "",
                     tr("disk0 累計 {0}　日均 {1}", bytes(snapshot.total.disk), bytes(snapshot.dailyAverage)),
                     tr("裝置有紀錄 {0} / 7 天，略過 {1} 個無法讀取的存檔。", snapshot.recordedDays, snapshot.failed), ""]
        for stamp in snapshot.dates {
            let value = snapshot.values[stamp]
            let duration = Duration.seconds(value?.seconds ?? 0).formatted(.time(pattern: .hourMinuteSecond))
            lines.append(tr("{0}    {1}    監控 {2}", date.string(from: Date(timeIntervalSince1970: Double(stamp))), bytes(value?.disk), duration))
        }
        lines += ["", tr("寫入最多的 App 或程序")]
        let top = ProcessFilters().rows(in: snapshot.total.grouped, order: ProcessOrder()).prefix(5)
        if top.isEmpty { lines.append(tr("沒有可讀的寫入紀錄")) }
        for row in top {
            lines.append("\(row.key.components(separatedBy: .controlCharacters).joined(separator: " "))    \(bytes(row.value.bytes))")
        }
        lines += ["", tr("只統計已存檔的時段。缺少裝置數據的日期以 — 表示，不列入平均。程序與裝置計數範圍不同。")]
        return lines.joined(separator: "\n")
    }

    var body: some View {
        let text = Self.text(for: snapshot, language: tr)
        VStack(alignment: .leading) {
            ScrollView {
                Text(text).textSelection(.enabled).monospacedDigit().lineSpacing(4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 425)
            Divider()
            HStack {
                Button(tr("複製週報")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                Spacer()
                Button(tr("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 440)
    }
}
