import SwiftUI
import DiskCore

final class SummaryModel: ObservableObject {
    @Published var report: Report?
}

struct SaveControls: View {
    @ObservedObject var model: Model
    var compact = false

    var body: some View {
        HStack(spacing: 8) {
            Toggle("結束時儲存記憶體紀錄", isOn: $model.saveMemoryOnExit)
                .toggleStyle(.checkbox)
                .help("正常結束時一併儲存極低寫入模式的紀錄。平衡模式的待存資料一律會保存。")
            Spacer(minLength: 0)
            if !compact, let message = model.saved {
                Text(message).foregroundStyle(.secondary)
            }
            Button(action: model.saveNow) {
                Label("立即儲存", systemImage: "square.and.arrow.down")
            }.help("儲存目前所有尚未存檔的摘要，包含極低寫入模式的紀錄。")
        }.controlSize(.small).font(.callout)
    }
}

struct DeviceCounterLabel: View {
    let value: UInt64?

    var body: some View {
        HStack(spacing: 5) {
            Label("disk0 裝置累計", systemImage: "internaldrive")
                .foregroundStyle(.secondary)
            Text(bytes(value)).fontWeight(.semibold).monospacedDigit()
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .font(.callout)
        .lineLimit(1)
        .help("裝置計數器自初始化以來的寫入量，包含開啟 DiskWhisper 前的資料。可與活動監視器底部的寫入總量對照。兩者涵蓋的磁碟可能不同。裝置重設後會重新累計。")
    }
}

struct SummaryView: View {
    static let size = NSSize(width: 332, height: 380)
    static func size(for model: Model) -> NSSize {
        NSSize(width: size.width, height: size.height + (model.budgetGB > 0 || model.rateMB > 0 ? 26 : 0))
    }
    @ObservedObject var model: Model
    @ObservedObject var summary: SummaryModel
    let showDetails: () -> Void

    var body: some View {
        let report = summary.report
        let plot = PlotData(report, day: nil)
        let latest = report?.timeline.max { $0.key < $1.key }?.value
        let rate = latest.flatMap { value -> UInt64? in
            guard let disk = value.disk, value.seconds > 0 else { return nil }
            return UInt64(Double(disk) / value.seconds)
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("DiskWhisper", systemImage: "internaldrive.fill").font(.headline)
                Spacer()
                Text("最近 15 分鐘 · disk0").font(.callout).foregroundStyle(.secondary)
                PreferencesButton(action: model.openSettings).buttonStyle(.plain)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(bytes(plot.total.disk))
                    .font(.system(size: 27, weight: .semibold, design: .rounded))
                Spacer()
                Text(rate.map { bytes($0) + "/s" } ?? "—")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .help("最近一次取樣的平均寫入速率")
            }.monospacedDigit()
            DeviceCounterLabel(value: report?.deviceCounter).frame(height: 18)
            if model.budgetGB > 0 || model.rateMB > 0 {
                HStack {
                    if model.budgetGB > 0 {
                        Text("今日 \(bytes(model.status.today)) / \(model.budgetGB) GB" + (model.status.incomplete ? "（部分）" : ""))
                            .foregroundStyle(model.status.overBudget ? Color.orange : Color.secondary)
                    }
                    Spacer(minLength: 0)
                    if model.rateMB > 0 {
                        Text(model.status.sustained ? "持續高寫入" : "門檻 \(model.rateMB) MB/s")
                            .foregroundStyle(model.status.sustained ? Color.orange : Color.secondary)
                    }
                }.font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(height: 18)
            }
            sparkline(plot)
            HStack {
                Text("寫入最多的程序").font(.subheadline.weight(.medium))
                Spacer()
                Text("\(model.detail.rawValue) · \(model.storage.rawValue)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            writers(plot.total)
            Divider()
            SaveControls(model: model, compact: true)
            Group {
                if let message = model.error ?? report?.warning {
                    Text(message).foregroundStyle(.orange).help(message)
                } else if let message = model.saved {
                    Label(message, systemImage: "checkmark.circle").foregroundStyle(sea)
                } else if report?.deviceAvailable == false {
                    Text("無法讀取 disk0").foregroundStyle(.orange)
                } else if let report {
                    Text("可讀程序 \(report.readable) / \(report.listed)　·　\(report.timestamp.formatted(date: .omitted, time: .standard)) 更新")
                } else { Text("正在讀取…") }
            }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            HStack {
                Button("查看詳細資料", action: showDetails)
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button("結束 App") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: Self.size.width, height: Self.size(for: model).height)
    }

    private func sparkline(_ plot: PlotData) -> some View {
        let peak = max(1, plot.slots.compactMap { $0.value.disk }.max() ?? 0)
        return GeometryReader { size in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(plot.slots) { slot in
                    let value = slot.value.disk
                    let ratio = Double(value ?? 0) / Double(peak)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(value == nil ? Color.secondary.opacity(0.18) : ink)
                        .frame(height: max(2, ratio * size.size.height))
                        .help("\(slot.label) 起 · \(bytes(value))")
                }
            }.frame(maxHeight: .infinity, alignment: .bottom)
        }.frame(height: 38).accessibilityLabel("最近 15 分鐘裝置寫入量，每 30 秒一格")
    }

    private func writers(_ total: Bucket) -> some View {
        let rows = total.writers.sorted {
            $0.value.bytes == $1.value.bytes ? $0.key < $1.key : $0.value.bytes > $1.value.bytes
        }.prefix(3)
        return VStack(spacing: 4) {
            if rows.isEmpty {
                Text(total.samples == 0 ? "等待首次取樣…" : "尚未觀察到程序寫入")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(rows, id: \.key) { name, writer in
                HStack(spacing: 8) {
                    Circle().fill(sea).frame(width: 6, height: 6)
                    Text(name).lineLimit(1).truncationMode(.middle).help(name)
                    Spacer(minLength: 0)
                    Text(bytes(writer.bytes)).monospacedDigit().fixedSize()
                }.frame(height: 20)
            }
        }.frame(height: 68, alignment: .top)
    }
}
