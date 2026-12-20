import DiskCore
import SwiftUI

extension RecentWindow {
    enum Unit: Int, CaseIterable {
        case minute = 1, hour = 60, day = 1440, week = 10080
        func name(_ tr: AppLanguage) -> String {
            switch self {
            case .minute: return tr("分鐘")
            case .hour: return tr("小時")
            case .day: return tr("天")
            case .week: return tr("週")
            }
        }
    }

    var unit: Unit { Unit.allCases.last { minutes % $0.rawValue == 0 } ?? .minute }
    func title(_ tr: AppLanguage) -> String {
        let value = minutes / unit.rawValue
        if tr == .en {
            let suffix: [Unit: String] = [.minute: "min", .hour: "h", .day: "d", .week: "wk"]
            return "Last \(value) \(suffix[unit]!)"
        }
        return tr("近 {0} {1}", value, unit.name(tr))
    }
}

struct WindowPicker: View {
    @ObservedObject var model: Model
    let close: () -> Void
    @State private var input: String
    @State private var unit: RecentWindow.Unit
    private let options = [15, 30, 60, 360, 1440, 10080]

    init(model: Model, close: @escaping () -> Void) {
        self.model = model
        self.close = close
        let unit = model.window.unit
        _input = State(initialValue: String(model.window.minutes / unit.rawValue))
        _unit = State(initialValue: unit)
    }

    static func minutes(_ text: String, _ unit: RecentWindow.Unit) -> Int? {
        guard let n = Int(text), n > 0, n <= RecentWindow.validMinutes.upperBound / unit.rawValue else { return nil }
        return n * unit.rawValue
    }

    private func apply(_ minutes: Int) {
        model.window = RecentWindow(minutes: minutes)
        close()
    }

    var body: some View {
        let tr = model.language
        let minutes = Self.minutes(input, unit)
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("顯示區間")).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(options, id: \.self) { value in
                    Button { apply(value) } label: {
                        Text(RecentWindow(minutes: value).title(tr)).lineLimit(1)
                            .minimumScaleFactor(0.82).frame(maxWidth: .infinity)
                    }.tint(model.window.minutes == value ? .accentColor : .secondary)
                }
            }.controlSize(.small)
            Divider()
            HStack {
                TextField(tr("自訂"), text: $input)
                    .onSubmit { if let minutes { apply(minutes) } }
                Picker(tr("單位"), selection: $unit) {
                    ForEach(RecentWindow.Unit.allCases, id: \.self) { unit in
                        Text(unit.name(tr)).tag(unit)
                    }
                }.labelsHidden().frame(width: 106)
                Button(tr("套用")) { if let minutes { apply(minutes) } }
                    .disabled(minutes == nil).buttonStyle(.borderedProminent)
            }
            Text(tr("1 分鐘至 90 天。超過 15 分鐘會合併已存檔和 RAM 的五分鐘摘要，缺少紀錄的時段留白。"))
                .font(.caption).foregroundStyle(minutes == nil ? Color.orange : .secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button(tr("取消"), action: close).keyboardShortcut(.cancelAction)
            }
        }
    }
}

struct WindowButton: View {
    @ObservedObject var model: Model
    @Binding var open: Bool
    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 4) {
                Text(model.window.title(model.language)).lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.caption2)
            }
        }
        .controlSize(.small).help(model.language("顯示區間"))
    }
}
