import SwiftUI

struct FilterPanel: View {
    @Environment(\.appLanguage) private var tr
    @Binding var filters: ProcessFilters
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(tr("篩選程序")).font(.headline)
                Spacer()
                Button(tr("全部清除")) { filters = ProcessFilters() }
                    .disabled(!filters.active)
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    Text(tr("包含名稱"))
                    TextField(tr("例如 Safari，Finder"), text: $filters.query)
                        .gridCellColumns(4)
                }
                GridRow {
                    Text(tr("排除名稱"))
                    TextField(tr("例如 Helper，Agent"), text: $filters.excluded)
                        .gridCellColumns(4)
                }
                limits(tr("寫入量"), value: $filters.volume) {
                    units($filters.volumeUnit, suffix: "")
                }
                limits(tr("取樣尖峰"), value: $filters.peak) {
                    units($filters.peakUnit, suffix: "/s")
                }
                limits(tr("活躍占比"), value: $filters.activity) { Text("%").padding(.leading, 8) }
            }.textFieldStyle(.roundedBorder)
            if let error = filters.error {
                Text(tr(error)).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("名稱可用逗號分隔，符合任一關鍵字即可。各項條件同時生效，留白表示不限。"))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(tr("只篩選清單，不影響圖表與存檔。")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("完成")) { dismiss() }.keyboardShortcut(.defaultAction).disabled(filters.error != nil)
            }
        }
        .padding(16)
        .frame(width: 374)
    }

    private func limits<Content: View>(_ title: String, value: Binding<RangeInput>,
                                       @ViewBuilder unit: () -> Content) -> some View {
        GridRow {
            Text(title)
            TextField(tr("下限"), text: value.lower).accessibilityLabel(tr("{0}下限", title))
            Text(tr("至")).foregroundStyle(.secondary)
            TextField(tr("上限"), text: value.upper).accessibilityLabel(tr("{0}上限", title))
            unit()
        }
    }

    private func units(_ selection: Binding<SizeUnit>, suffix: String) -> some View {
        Picker(suffix.isEmpty ? tr("寫入量單位") : tr("尖峰速率單位"), selection: selection) {
            ForEach(SizeUnit.allCases, id: \.self) { unit in
                Text(unit.rawValue + suffix).tag(unit)
            }
        }.labelsHidden().frame(width: 80)
    }
}
