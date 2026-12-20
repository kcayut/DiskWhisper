import AppKit
import SwiftUI
import UniformTypeIdentifiers
import DiskCore

enum HistoryMode: String, Identifiable {
    case statistics = "歷史統計", file = "載入歷史紀錄"
    var id: String { rawValue }
}

struct HistoryPicker: View {
    private var tr: AppLanguage { model.language }
    @ObservedObject var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var mode: HistoryMode
    @State private var files: [HistoryFile] = []
    @State private var selection: URL?
    @State private var busy = false
    @State private var message: String?
    @State private var days = 7
    @State private var start = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
    @State private var end = Date()

    init(model: Model, mode: HistoryMode) {
        self.model = model
        _mode = State(initialValue: mode)
    }

    private func intervalFormatter() -> DateIntervalFormatter {
        let format = DateIntervalFormatter()
        format.locale = tr.locale
        format.dateStyle = .short
        format.timeStyle = .short
        return format
    }

    var body: some View {
        let formatter = intervalFormatter()
        VStack(alignment: .leading, spacing: 14) {
            Picker(tr("檢視方式"), selection: $mode) {
                Text(tr("歷史統計")).tag(HistoryMode.statistics)
                Text(tr("單次存檔")).tag(HistoryMode.file)
            }.labelsHidden().pickerStyle(.segmented)
            if mode == .statistics {
                Text(tr("統計期間")).font(.headline)
                Picker(tr("統計期間"), selection: $days) {
                    ForEach([7, 30, 90], id: \.self) { Text(tr("近 {0} 天", $0)).tag($0) }
                    Text(tr("自訂")).tag(0)
                }.labelsHidden().pickerStyle(.segmented)
                if days == 0 {
                    HStack {
                        Text(tr("從"))
                        CalendarButton(model: model, selected: start, includesWeekday: false) {
                            start = $0
                            if end < start { end = start }
                        }
                        Text(tr("至"))
                        CalendarButton(model: model, selected: end, includesWeekday: false) {
                            end = $0
                            if start > end { start = end }
                        }
                        Spacer()
                        Text(tr("最多 90 天")).foregroundStyle(.secondary)
                    }
                }
                Text(tr("只統計已存檔的資料。日均寫入量只計入有裝置紀錄的日期，未滿一天也算一天。"))
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                HStack {
                    Text(tr("摘要涵蓋時段")).font(.headline)
                    Spacer()
                    Text(tr("共 {0} 個存檔", files.count)).foregroundStyle(.secondary)
                }
                if files.isEmpty {
                    Text(tr("尚無本機存檔。可先按「儲存歷史紀錄」，或選取其他位置的 .dwm 備份。"))
                        .frame(maxWidth: .infinity, minHeight: 90)
                        .foregroundStyle(.secondary)
                } else {
                    List(files, selection: $selection) { file in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(file.interval.map { formatter.string(from: $0.start, to: $0.end) } ?? file.url.lastPathComponent)
                                    .lineLimit(1).truncationMode(.middle)
                                Text(tr("儲存於 {0}", file.modified.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: tr.locale))))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(bytes(UInt64(max(0, file.size)))).monospacedDigit()
                        }.padding(.vertical, 3).tag(file.url).help(file.url.lastPathComponent)
                    }.frame(height: 210).listStyle(.bordered)
                }
                Text(tr("僅供查看。載入不會改寫原檔，也不會重複加入統計。")).font(.callout).foregroundStyle(.secondary)
            }
            if let message {
                Label(tr(message), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if mode == .file { Button(tr("選擇其他 .dwm 檔案…"), action: chooseFile) }
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(tr("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(mode == .file ? tr("載入") : tr("查看統計")) {
                    load(file: mode == .file ? selection : nil)
                }.keyboardShortcut(.defaultAction).disabled(mode == .file && selection == nil)
            }
        }
        .padding(20).frame(width: 492)
        .disabled(busy).interactiveDismissDisabled(busy)
        .task(id: mode.rawValue + model.historyDirectory.path) {
            files = []
            selection = nil
            message = nil
            guard mode == .file else { return }
            let directory = model.historyDirectory
            do {
                let entries = try await Task.detached(priority: .userInitiated) {
                    try HistoryFile.list(in: directory)
                }.value
                guard !Task.isCancelled else { return }
                files = entries
                selection = entries.first?.url
            } catch { message = error.localizedDescription }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = tr("選擇磁碟寫入歷史紀錄")
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let type = UTType(filenameExtension: "dwm") { panel.allowedContentTypes = [type] }
        if panel.runModal() == .OK, let url = panel.url { load(file: url) }
    }

    private func load(file: URL?) {
        let directory = model.historyDirectory
        let through = days == 0 ? end : Date()
        let from = days == 0 ? start : Calendar.current.date(byAdding: .day, value: 1 - days, to: through) ?? through
        busy = true
        message = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    if let file { return try HistorySnapshot(file: file) }
                    return try HistorySnapshot(directory: directory, from: from, through: through)
                }.value
                guard directory == model.historyDirectory else { return }
                model.display(snapshot)
                dismiss()
            } catch { message = error.localizedDescription }
        }
    }
}
