import SwiftUI
import DiskCore

let ink = Color.indigo
let sea = Color(red: 0.07, green: 0.62, blue: 0.53)
func bytes(_ value: UInt64?) -> String {
    guard let value else { return "—" }
    let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    var number = Double(value), index = 0
    while number >= 1000 && index < units.count - 1 { number /= 1000; index += 1 }
    return number.formatted(.number.precision(.fractionLength(0...(number >= 100 ? 0 : 1)))) + " " + units[index]
}

private extension Bucket {
    var processBytes: UInt64 { writers.values.reduce(0) { $0 + $1.bytes } }
}
private extension View {
    func panel(_ inset: CGFloat = 16) -> some View {
        self.padding(inset)
            .background(.background, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.08)))
    }
}

struct Slot: Identifiable {
    let id: Int
    var value = Bucket()
    var date: Date { Date(timeIntervalSince1970: Double(id)) }
    var daily = false
    var crossesMidnight = false
    func label(_ tr: AppLanguage) -> String {
        if daily { return date.formatted(.dateTime.locale(tr.locale).month(.defaultDigits).day()) }
        if crossesMidnight { return date.formatted(.dateTime.locale(tr.locale).month(.defaultDigits).day().hour().minute()) }
        return date.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: tr.locale))
    }
}

struct PlotData {
    var slots: [Slot]
    var total = Bucket()
    let step: Int

    init(_ report: Report?, day: Date?, snapshot: HistorySnapshot? = nil) {
        if let snapshot {
            step = snapshot.step
            total = snapshot.total
            let dates = snapshot.dates
            let multi = !Calendar.current.isDate(Date(timeIntervalSince1970: Double(dates.first ?? 0)),
                                                 inSameDayAs: Date(timeIntervalSince1970: Double(dates.last ?? 0)))
            slots = dates.map { Slot(id: $0, value: snapshot.values[$0] ?? Bucket(),
                                     daily: snapshot.file == nil, crossesMidnight: multi) }
            return
        }
        let start, count: Int
        if let day, let span = Calendar.current.dateInterval(of: .day, for: day) {
            start = Int(span.start.timeIntervalSince1970)
            count = Int(span.duration / 3600)
            step = 3600
        } else {
            let now = Int((report?.timestamp ?? Date()).timeIntervalSince1970)
            let window = report?.window ?? RecentWindow()
            start = window.bin(window.lowerBound(at: now))
            step = window.step
            count = (now - start) / step + 1
        }
        let interval = step
        let multi = day == nil && !Calendar.current.isDate(Date(timeIntervalSince1970: Double(start)),
            inSameDayAs: report?.timestamp ?? Date())
        slots = (0..<count).map { Slot(id: start + $0 * interval, crossesMidnight: multi) }
        for (time, sample) in report?.timeline ?? [:] where time >= start {
            let index = (time - start) / step
            guard slots.indices.contains(index) else { continue }
            slots[index].value.merge(sample)
            total.merge(sample)
        }
    }
}

struct Dashboard: View {
    @ObservedObject var model: Model
    var body: some View {
        GeometryReader { geometry in
            DashboardContent(report: model.report, model: model, compact: geometry.size.width < DashboardViewport.breakpoint)
                .localized(model.language)
        }
    }
}

struct DashboardContent: View {
    let report: Report?
    private var tr: AppLanguage { model.language }
    @ObservedObject var model: Model
    let compact: Bool
    @Environment(\.colorScheme) private var scheme
    @State var selection: Int?
    @State private var showProcesses = false
    @State private var groupApps = false
    @State private var order = ProcessOrder()
    @State private var filters = ProcessFilters()
    @State private var showFilters = false
    @State private var query: FileQuery?
    @State private var showWindow = false
    @State private var showDrives = false
    @State private var showWeek = false
    @State private var historyMode: HistoryMode?
    @State private var hover: Int?
    @State private var exportError: String?

    private var live: Bool { model.day == nil }
    private var color: Color { showProcesses ? sea : ink }
    private func amount(_ slot: Slot) -> UInt64? {
        guard slot.value.samples > 0 else { return nil }
        return showProcesses ? slot.value.processBytes : slot.value.disk
    }

    var body: some View {
        let plot = PlotData(report, day: model.day, snapshot: model.snapshot)
        let picked = plot.slots.first { $0.id == selection }
        let value = picked?.value ?? plot.total
        VStack(spacing: 12) {
            if let snapshot = model.snapshot {
                historyHeader(snapshot)
            } else {
                controls
            }
            HStack(spacing: compact ? 8 : 12) {
                metric(deviceTitle(picked), "internaldrive.fill", bytes(value.disk), ink)
                    .help(tr("只計入所選時段的有效取樣。沒有取樣或無法讀取時顯示 —。"))
                metric(tr("可讀程序寫入"), "square.stack.3d.up.fill", bytes(value.samples > 0 ? value.processBytes : nil), sea)
                    .help(tr("所有可讀程序的寫入差值。此數值與 disk0 統計範圍不同，請分開解讀。"))
                metric(tr("監視器自身寫入"), "waveform.path.ecg", bytes(value.samples > 0 ? value.monitor : nil), .orange)
                    .help(tr("本程式取樣期間的寫入差值，已包含在可讀程序寫入中。"))
            }
            chart(plot)
            ranking(groupApps ? value.grouped : value, picked: picked)
            if let warning = model.error ?? report?.warning.map(tr.warning) {
                Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let snapshot = model.snapshot {
                HStack {
                    Text(tr("{0} 個存檔 · {1} 次取樣 · 累計監控 {2}", snapshot.fileCount, snapshot.total.samples, Duration.seconds(snapshot.total.seconds).formatted(.time(pattern: .hourMinuteSecond))))
                        .monospacedDigit()
                    Spacer()
                    if snapshot.failed > 0 {
                        Text(tr("已略過 {0} 個無法讀取的檔案", snapshot.failed)).foregroundStyle(.orange)
                    }
                }.font(.callout).foregroundStyle(Color.primary.opacity(0.68))
            }
            footer
        }
        .padding(compact ? 12 : 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(scheme == .light
                    ? Color(red: 0.947, green: 0.953, blue: 0.974)
                    : Color(nsColor: .windowBackgroundColor))
        .onChange(of: model.window) { _, _ in selection = nil; hover = nil }
        .onChange(of: model.day) { _, _ in selection = nil; hover = nil }
        .onChange(of: model.snapshot?.id) { _, _ in selection = nil; hover = nil }
        .alert(tr("匯出失敗"), isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button(tr("好")) { exportError = nil }
        } message: { Text(exportError ?? "") }
        .sheet(item: $query) { FileActivityView(process: $0.id) }
        .sheet(isPresented: $showDrives) { DrivesView() }
        .sheet(isPresented: $showWeek) {
            if let snapshot = model.snapshot { WeeklyReport(snapshot: snapshot) }
        }
        .sheet(item: $historyMode) { mode in HistoryPicker(model: model, mode: mode) }
    }

    private var historyButtons: some View {
        HStack(spacing: 8) {
            Button { historyMode = .file } label: { Label(tr("載入歷史紀錄"), systemImage: "folder") }
                .help(tr("載入歷史紀錄"))
            Button { historyMode = .statistics } label: { Label(tr("歷史統計"), systemImage: "chart.bar") }
                .help(tr("歷史統計"))
        }.controlSize(.small)
    }

    @ViewBuilder private var historyActions: some View {
        if compact { historyButtons.labelStyle(.iconOnly) } else { historyButtons }
        PreferencesButton(action: model.openSettings)
    }

    private func historyHeader(_ snapshot: HistorySnapshot) -> some View {
        let first = Date(timeIntervalSince1970: Double(snapshot.dates.first ?? 0))
        let last = Date(timeIntervalSince1970: Double(snapshot.dates.last ?? 0))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(snapshot.file == nil ? tr("歷史統計") : tr("單次存檔")).font(.headline)
                if snapshot.file == nil {
                    Text("\(first.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: tr.locale))) – \(last.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: tr.locale)))")
                } else {
                    Text(first.formatted(Date.FormatStyle(date: .numeric, time: .shortened, locale: tr.locale)))
                        .help(snapshot.file?.lastPathComponent ?? "")
                }
                Spacer()
                historyActions
                Button(tr("回到即時")) { model.day = nil }.controlSize(.small).buttonStyle(.borderedProminent)
            }
            HStack(spacing: 14) {
                if snapshot.file == nil {
                    Text(tr("裝置有紀錄 {0} / {1} 天", snapshot.recordedDays, snapshot.dates.count))
                    Text(tr("日均寫入 {0}", bytes(snapshot.dailyAverage)))
                        .help(tr("只計入有裝置紀錄的日期，含未滿一天的紀錄。"))
                    if let key = snapshot.busiestDay {
                        Text(tr("最高 {0} · {1}", Date(timeIntervalSince1970: Double(key)).formatted(.dateTime.locale(tr.locale).month().day()), bytes(snapshot.values[key]?.disk)))
                    }
                } else {
                    Text(tr("一般取樣 {0} 次 · 詳細取樣 {1} 次", snapshot.total.samples - snapshot.total.detailed, snapshot.total.detailed))
                }
                Spacer()
                if snapshot.file == nil && snapshot.dates.count == 7 {
                    Button(tr("七日週報")) { showWeek = true }.controlSize(.small)
                } else {
                    Text(tr("寫入程序 {0} 個", snapshot.total.writers.count))
                }
            }.font(.callout).foregroundStyle(Color.primary.opacity(0.68))
        }
    }

    private func deviceTitle(_ picked: Slot?) -> String {
        if picked != nil { return tr("所選時段 · disk0") }
        if model.snapshot != nil { return tr("存檔合計 · disk0") }
        return live ? model.window.title(tr) + " · disk0" : tr("當日寫入 · disk0")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Picker(tr("範圍"), selection: Binding(get: { live },
                    set: { model.day = $0 ? nil : Calendar.current.startOfDay(for: Date()) })) {
                    Text(tr("即時")).tag(true)
                    Text(tr("按日查看")).tag(false)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
                if live {
                    WindowButton(model: model, open: $showWindow)
                        .popover(isPresented: $showWindow, arrowEdge: .bottom) {
                            WindowPicker(model: model) { showWindow = false }.padding(16).frame(width: 320)
                        }
                }
                Spacer(minLength: 0)
                Button { showDrives = true } label: {
                    if compact { Image(systemName: "internaldrive") } else { Text(tr("磁碟裝置")) }
                }.controlSize(.small).help(tr("磁碟裝置")).accessibilityLabel(tr("磁碟裝置"))
                historyActions
            }
            HStack(spacing: 10) {
                if let day = model.day {
                    DayNavigation(model: model, selected: day)
                } else {
                    DeviceCounterLabel(value: report?.deviceCounter)
                    if let report {
                        let seconds = report.timeline.values.reduce(0) { $0 + $1.seconds }
                        Text(report.loading ? tr("讀取歷史中…") : tr("已取樣 {0}", Duration.seconds(seconds).formatted(.time(pattern: .hourMinuteSecond))))
                            .foregroundStyle(Color.primary.opacity(0.68)).font(.callout).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
                if !compact {
                    Button(action: model.openSettings) {
                        Text(tr("{0} · 每 {1} 秒  /  {2}", tr(model.detail.rawValue), Int(model.detail.interval), tr(model.storage.rawValue)))
                            .foregroundStyle(Color.primary.opacity(0.68)).font(.callout)
                    }.buttonStyle(.plain).help(tr("調整取樣頻率和儲存方式"))
                }
            }.frame(height: 28)
        }
    }

    private func metric(_ title: String, _ icon: String, _ value: String, _ tint: Color) -> some View {
        HStack(spacing: 10) {
            if !compact {
                Image(systemName: icon).font(.title3).foregroundStyle(tint)
                    .frame(width: 36, height: 36).background(tint.opacity(0.12), in: Circle())
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    if compact { Image(systemName: icon).foregroundStyle(tint) }
                    Text(title).font(.callout).foregroundStyle(Color.primary.opacity(0.68))
                        .lineLimit(1).minimumScaleFactor(0.82)
                }
                Text(value).font(.system(size: compact ? 21 : 23, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel(compact ? 12 : 16)
    }

    private func chart(_ data: PlotData) -> some View {
        let largest = data.slots.compactMap(amount).max() ?? 0
        let focused = data.slots.first { $0.id == (hover ?? selection) }
        return VStack(spacing: 10) {
            HStack {
                Text(tr("寫入趨勢")).font(.headline)
                if !compact || focused == nil {
                    Text(data.step == 0 ? tr("每日") : data.step < 60 ? tr("每 {0} 秒", data.step) : data.step >= 3600 ? tr("每 {0} 小時", data.step / 3600) : tr("每 {0} 分鐘", data.step / 60)).foregroundStyle(Color.primary.opacity(0.68))
                }
                Spacer()
                if let focused {
                    Text(tr("{0} 起  ·  {1}", focused.label(tr), bytes(amount(focused)))).monospacedDigit()
                } else {
                    Text(largest > 0 ? tr("最高 {0}", bytes(largest)) : tr("尚無寫入量")).foregroundStyle(Color.primary.opacity(0.68))
                }
                Picker(tr("資料來源"), selection: $showProcesses) {
                    Text(tr("裝置")).tag(false)
                    Text(tr("程序")).tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize().controlSize(.small)
            }
            GeometryReader { geo in
                ZStack {
                    VStack { Divider(); Spacer(); Divider(); Spacer(); Divider() }.opacity(0.55)
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(data.slots) { slot in
                            let quantity = amount(slot)
                            let height = geo.size.height * Double(quantity ?? 0) / Double(max(1, largest))
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(color.opacity(selection == nil || selection == slot.id ? 0.9 : 0.3))
                                    .frame(height: max(quantity == nil ? 0 : 2, height))
                            }
                            .padding(.horizontal, data.slots.count > 48 ? 1 : data.slots.count <= 10 ? 6 : 2)
                            .background(color.opacity(hover == slot.id || selection == slot.id ? 0.10 : 0))
                            .contentShape(Rectangle())
                            .onHover { inside in
                                if inside { hover = slot.id } else if hover == slot.id { hover = nil }
                            }
                            .onTapGesture { if slot.value.samples > 0 { selection = selection == slot.id ? nil : slot.id } }
                            .accessibilityLabel(tr("{0} 起，{1}", slot.label(tr), bytes(quantity)))
                        }
                    }
                }
            }.frame(height: 76)
            HStack {
                if model.day != nil && model.snapshot == nil {
                    ForEach([0, 6, 12, 18, data.slots.count - 1], id: \.self) { index in
                        if index > 0 { Spacer() }
                        if data.slots.indices.contains(index) {
                            Text(String(format: "%02d:00", Calendar.current.component(.hour, from: data.slots[index].date)))
                        }
                    }
                } else {
                    Text(data.slots.first?.label(tr) ?? "")
                    Spacer()
                    if !compact || data.slots.first?.crossesMidnight != true {
                        Text(data.step == 0 ? tr("點選日期查看當天程序 · 空白表示無資料") : tr("點選長條查看該時段的程序"))
                    }
                    Spacer()
                    Text(data.slots.last?.label(tr) ?? "")
                }
            }.font(.caption).foregroundStyle(Color.primary.opacity(0.68))
        }.panel()
    }

    private func heading(_ column: ProcessOrder.Column) -> some View {
        let selected = order.column == column
        return Button {
            order.select(column)
        } label: {
            HStack(spacing: 3) {
                Text(groupApps && column == .name ? tr("App 名稱") : tr(column.rawValue))
                Image(systemName: selected ? (order.ascending ? "chevron.up" : "chevron.down") : "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(selected ? (order.ascending ? tr("升冪") : tr("降冪")) : tr("未排序"))
        .help(tr("依{0}排序，再按一次反向排列。", tr(column.rawValue)))
    }

    private func ranking(_ data: Bucket, picked: Slot?) -> some View {
        let rows = filters.rows(in: data, order: order)
        let maxBytes = max(1, rows.map { $0.value.bytes }.max() ?? 0)
        return VStack(spacing: 9) {
            let layout = compact ? AnyLayout(VStackLayout(spacing: 7)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                HStack(spacing: 8) {
                    Picker(tr("排行分組"), selection: $groupApps) {
                        Text(tr("程序")).tag(false)
                        Text("App").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).fixedSize()
                        .help(tr("依執行檔所在的最外層 App 合併。無法辨識時及舊紀錄沿用程序名稱。"))
                    if filters.active {
                        Text("\(rows.count) / \(data.writers.count) · \(bytes(rows.reduce(0) { $0 + $1.value.bytes }))")
                            .foregroundStyle(Color.primary.opacity(0.68)).monospacedDigit().lineLimit(1)
                            .help(tr("符合條件的程序數量、全部程序數量與篩選後的寫入量總和"))
                    } else {
                        Text("\(rows.count)").foregroundStyle(Color.primary.opacity(0.68))
                    }
                    if let picked {
                        Button { selection = nil } label: {
                            if compact || filters.active { Image(systemName: "xmark.circle") }
                            else { Text(tr("取消時段")) }
                        }.controlSize(.small).help(tr("取消時段") + " · " + picked.label(tr))
                            .accessibilityLabel(tr("取消時段"))
                    }
                    Spacer(minLength: 0)
                    if compact {
                        Menu {
                            ForEach(ProcessOrder.Column.allCases, id: \.self) { column in
                                Button(tr(column.rawValue)) { order.select(column) }
                            }
                        } label: {
                            Label(tr(order.column.rawValue), systemImage: "arrow.up.arrow.down")
                        }.fixedSize()
                        Button { order.ascending.toggle() } label: {
                            Image(systemName: order.ascending ? "arrow.up" : "arrow.down")
                        }.help(tr("反向排序"))
                    }
                }
                HStack(spacing: 8) {
                    TextField(groupApps ? tr("搜尋 App") : tr("搜尋程序"), text: $filters.query)
                        .textFieldStyle(.roundedBorder).frame(minWidth: 80, idealWidth: 135, maxWidth: compact ? .infinity : 148)
                        .help(tr("可輸入多個關鍵字，以逗號分隔。"))
                    Button {
                        showFilters.toggle()
                    } label: {
                        Label(filters.advancedCount > 0 ? tr("篩選 {0}", filters.advancedCount) : tr("篩選"),
                              systemImage: filters.advancedCount > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .popover(isPresented: $showFilters, arrowEdge: .top) { FilterPanel(filters: $filters) }
                    Button {
                        do { try RankingCSV.save(rows, seconds: data.seconds, language: tr) }
                        catch { exportError = error.localizedDescription }
                    } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(rows.isEmpty)
                    .help(tr("匯出目前時段與篩選後的排行為 CSV")).accessibilityLabel(tr("匯出 CSV"))
                    if filters.active {
                        Button(tr("清除")) { filters = ProcessFilters() }.help(tr("清除程序搜尋與篩選條件"))
                    }
                }
            }
            if !compact {
                HStack {
                    heading(.name).frame(maxWidth: .infinity, alignment: .leading)
                    heading(.bytes).frame(width: 102, alignment: .trailing)
                    heading(.peak).frame(width: 114, alignment: .trailing)
                    heading(.time).frame(width: 100, alignment: .trailing)
                    heading(.activity).frame(width: 76, alignment: .trailing)
                        .help(tr("有觀察到寫入的取樣區間，占這段監控時間的比例。點選可排序。"))
                }.font(.callout)
            }
            Divider()
            if rows.isEmpty {
                Text(filters.error.map { tr($0) } ?? (data.samples == 0 ? tr("這段時間尚無取樣資料") : filters.active ? tr("沒有符合條件的程序") : tr("這段時間尚未觀察到程序寫入")))
                    .foregroundStyle(Color.primary.opacity(0.68)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows, id: \.key) { name, writer in
                            let rowLayout = compact ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout())
                            rowLayout {
                                HStack {
                                    Text(name).lineLimit(1).truncationMode(.middle).help(name)
                                        .padding(.leading, 6).frame(maxWidth: .infinity, alignment: .leading)
                                        .frame(height: 25).background(alignment: .leading) {
                                            GeometryReader { size in
                                                RoundedRectangle(cornerRadius: 5).fill(sea.opacity(0.13))
                                                    .frame(width: size.size.width * Double(writer.bytes) / Double(maxBytes))
                                            }
                                        }
                                    Text(bytes(writer.bytes)).frame(width: 102, alignment: .trailing)
                                }
                                HStack(spacing: 8) {
                                    if compact { Text(tr("取樣尖峰")) }
                                    Text(bytes(UInt64(writer.peak)) + "/s").frame(width: compact ? nil : 114, alignment: .trailing)
                                    Text(model.snapshot != nil
                                         ? writer.peakTime.formatted(.dateTime.locale(tr.locale).month(.defaultDigits).day().hour().minute())
                                         : writer.peakTime.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: tr.locale)))
                                        .lineLimit(1).minimumScaleFactor(0.75)
                                        .help(writer.peakTime.formatted(Date.FormatStyle(date: .numeric, time: .standard, locale: tr.locale)))
                                        .frame(width: compact ? nil : 100, alignment: .trailing)
                                    if compact { Spacer(); Text(tr("活躍占比")) }
                                    Text((data.seconds > 0 ? min(1, writer.active / data.seconds) : 0).formatted(.percent.precision(.fractionLength(0))))
                                        .frame(width: compact ? nil : 76, alignment: .trailing)
                                }
                                .font(compact ? .callout : .body)
                                .foregroundStyle(compact ? Color.secondary : Color.primary)
                            }.monospacedDigit().frame(height: compact ? 54 : 32)
                            .contentShape(Rectangle())
                            .contextMenu {
                                if model.snapshot == nil && live && !groupApps {
                                    Button(tr("查看目前可寫入的檔案…")) { query = FileQuery(id: name) }
                                }
                                Button(tr("複製名稱")) {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(name, forType: .string)
                                }
                            }
                        }
                    }
                }.frame(minHeight: 40, idealHeight: 100, maxHeight: .infinity)
            }
        }.panel()
    }

    private var footer: some View {
        HStack(spacing: 7) {
            if model.snapshot != nil {
                Label(tr("唯讀檢視 · 背景取樣仍在進行"), systemImage: "clock.arrow.circlepath")
            } else if let report {
                Circle().fill(report.readable > 0 ? sea : .orange).frame(width: 7, height: 7)
                Text(tr("可讀程序 {0} / {1}", report.readable, report.listed))
                if !compact || (report.deviceAvailable && !report.pending && model.saved == nil) { Text(tr("·  更新於 {0}", report.timestamp.formatted(Date.FormatStyle(date: .omitted, time: .standard, locale: tr.locale)))) }
                if !report.deviceAvailable { Text(tr("·  disk0 無法讀取")).foregroundStyle(.orange) }
                if report.pending { Text(tr("·  等待批次存檔")) }
            } else { Text(tr("讀取中…")) }
            Spacer()
            if model.snapshot == nil {
                if let saved = model.saved {
                    Text(saved).lineLimit(1).help(saved)
                } else if !compact { Text(tr("關閉視窗後仍會取樣")) }
                Button(action: model.saveNow) {
                    Label(tr("立即儲存"), systemImage: "square.and.arrow.down")
                }.controlSize(.small).help(tr("儲存目前所有尚未存檔的摘要，包含極低寫入模式的紀錄。"))
            }
            Button(tr("結束監視器")) { NSApp.terminate(nil) }.controlSize(.small).keyboardShortcut("q")
        }.font(.callout).foregroundStyle(.secondary)
    }
}
