import SwiftUI

struct FilterPanel: View {
    @Binding var filters: ProcessFilters
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("篩選程序").font(.headline)
                Spacer()
                Button("全部清除") { filters = ProcessFilters() }
                    .disabled(!filters.active)
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 10) {
                GridRow {
                    Text("包含名稱")
                    TextField("例如 Safari，Finder", text: $filters.query)
                        .gridCellColumns(4)
                }
                GridRow {
                    Text("排除名稱")
                    TextField("例如 Helper，Agent", text: $filters.excluded)
                        .gridCellColumns(4)
                }
                limits("寫入量", value: $filters.volume) {
                    units($filters.volumeUnit, suffix: "")
                }
                limits("取樣尖峰", value: $filters.peak) {
                    units($filters.peakUnit, suffix: "/s")
                }
                limits("活躍占比", value: $filters.activity) { Text("%").padding(.leading, 8) }
            }.textFieldStyle(.roundedBorder)
            if let error = filters.error {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Text("名稱可用逗號分隔，符合任一關鍵字即可。各項條件同時生效，留白表示不限。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("只篩選清單，不影響圖表與存檔。").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction).disabled(filters.error != nil)
            }
        }
        .padding(16)
        .frame(width: 374)
    }

    private func limits<Content: View>(_ title: String, value: Binding<RangeInput>,
                                       @ViewBuilder unit: () -> Content) -> some View {
        GridRow {
            Text(title)
            TextField("下限", text: value.lower).accessibilityLabel("\(title)下限")
            Text("至").foregroundStyle(.secondary)
            TextField("上限", text: value.upper).accessibilityLabel("\(title)上限")
            unit()
        }
    }

    private func units(_ selection: Binding<SizeUnit>, suffix: String) -> some View {
        Picker(suffix.isEmpty ? "寫入量單位" : "尖峰速率單位", selection: selection) {
            ForEach(SizeUnit.allCases, id: \.self) { unit in
                Text(unit.rawValue + suffix).tag(unit)
            }
        }.labelsHidden().frame(width: 80)
    }
}
