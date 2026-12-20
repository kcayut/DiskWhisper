import SwiftUI
import DiskCore

final class SummaryModel: ObservableObject {
    @Published var report: Report?
}

struct DeviceCounterLabel: View {
    @Environment(\.appLanguage) private var tr
    let value: UInt64?

    var body: some View {
        HStack(spacing: 5) {
            Label(tr("disk0 裝置累計"), systemImage: "internaldrive")
                .foregroundStyle(.secondary)
            Text(bytes(value)).fontWeight(.semibold).monospacedDigit()
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .font(.callout)
        .lineLimit(1)
        .help(tr("裝置計數器自初始化以來的寫入量，包含開啟 DiskWhisper 前的資料。可與活動監視器底部的寫入總量對照。兩者涵蓋的磁碟可能不同。裝置重設後會重新累計。"))
    }
}

struct SummaryView: View {
    private var tr: AppLanguage { model.language }
    static let size = NSSize(width: 332, height: 344)
    static func size(for model: Model) -> NSSize {
        NSSize(width: size.width, height: size.height + (model.budgetGB > 0 || model.rateMB > 0 ? 26 : 0))
    }
    @ObservedObject var model: Model
    @ObservedObject var summary: SummaryModel
    let showDetails: () -> Void
    @State private var showWindow = false

    var body: some View {
        let report = summary.report?.window == model.window ? summary.report : nil
        let plot = PlotData(report, day: nil)
        let rate = report?.latestRate
        Group {
            if showWindow {
                WindowPicker(model: model) { showWindow = false }
            } else {
                overview(report, plot: plot, rate: rate)
            }
        }
        .padding(16)
        .localized(tr)
        .frame(width: Self.size.width, height: Self.size(for: model).height)
    }

    private func overview(_ report: Report?, plot: PlotData, rate: UInt64?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("DiskWhisper", systemImage: "internaldrive.fill").font(.headline)
                Spacer()
                WindowButton(model: model, open: $showWindow)
                PreferencesButton(action: model.openSettings).buttonStyle(.plain)
            }
            HStack(alignment: .firstTextBaseline) {
                Text(bytes(plot.total.disk))
                    .font(.system(size: 27, weight: .semibold, design: .rounded))
                Spacer()
                Text(rate.map { bytes($0) + "/s" } ?? "—")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .help(tr("最近一次取樣的平均寫入速率"))
            }.monospacedDigit()
            HStack {
                DeviceCounterLabel(value: report?.deviceCounter)
                Spacer(minLength: 2)
                if let report, !report.loading {
                    Label(Duration.seconds(plot.total.seconds).formatted(.time(pattern: .hourMinuteSecond)), systemImage: "clock")
                        .help(tr("實際取樣時間")).monospacedDigit().font(.caption).foregroundStyle(.secondary)
                }
            }.frame(height: 18)
            if model.budgetGB > 0 || model.rateMB > 0 {
                HStack {
                    if model.budgetGB > 0 {
                        Text(tr("今日 {0} / {1} GB", bytes(model.status.today), model.budgetGB) + (model.status.incomplete ? tr("（部分）") : ""))
                            .foregroundStyle(model.status.overBudget ? Color.orange : Color.secondary)
                    }
                    Spacer(minLength: 0)
                    if model.rateMB > 0 {
                        Text(model.status.sustained ? tr("持續高寫入") : tr("門檻 {0} MB/s", model.rateMB))
                            .foregroundStyle(model.status.sustained ? Color.orange : Color.secondary)
                    }
                }.font(.caption).lineLimit(1).minimumScaleFactor(0.8).frame(height: 18)
            }
            sparkline(plot)
            HStack {
                Text(tr("寫入最多的程序")).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(tr(model.detail.rawValue)) · \(tr(model.storage.rawValue))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            writers(plot.total)
            Divider()
            Group {
                if let message = model.error ?? report?.warning.map(tr.warning) {
                    Text(message).foregroundStyle(.orange).help(message)
                } else if report?.loading == true { Text(tr("讀取歷史中…"))
                } else if report?.deviceAvailable == false {
                    Text(tr("無法讀取 disk0")).foregroundStyle(.orange)
                } else if let report {
                    Text(tr("可讀程序 {0} / {1}　·　{2} 更新", report.readable, report.listed, report.timestamp.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: tr.locale))))
                } else { Text(tr("正在讀取…")) }
            }.font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
            HStack {
                Button(tr("查看詳細資料"), action: showDetails)
                    .buttonStyle(.borderedProminent)
                Spacer()
                Button(tr("結束 App")) { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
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
                        .help(tr("{0} 起 · {1}", slot.label(tr), bytes(value)))
                }
            }.frame(maxHeight: .infinity, alignment: .bottom)
        }.frame(height: 38).accessibilityLabel(model.window.title(tr) + " · disk0")
    }

    private func writers(_ total: Bucket) -> some View {
        let rows = total.writers.sorted {
            $0.value.bytes == $1.value.bytes ? $0.key < $1.key : $0.value.bytes > $1.value.bytes
        }.prefix(3)
        return VStack(spacing: 4) {
            if rows.isEmpty {
                Text(total.samples == 0 ? tr("等待首次取樣…") : tr("尚未觀察到程序寫入"))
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
