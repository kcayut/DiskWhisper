import DiskCore
import SwiftUI

struct BufferSettings: View {
    @ObservedObject var model: Model
    @State private var input = ""
    @State private var usage = 0
    @State private var warning: HistoryWarning?

    var body: some View {
        let tr = model.language
        let value = Int(input) ?? -1
        GroupBox {
            VStack(alignment: .leading, spacing: 9) {
                if model.storage == .ramOnly {
                    HStack {
                        Button(tr("儲存歷史紀錄"), action: model.saveNow)
                        if let saved = model.saved { Text(saved).font(.callout) }
                    }
                } else {
                    HStack {
                        Toggle(tr("達門檻時自動儲存"), isOn: Binding(
                            get: { model.limitMB > 0 },
                            set: { model.limitMB = $0 ? 8 : 0 }))
                        Spacer()
                        if model.limitMB > 0 {
                            TextField("MB", text: $input).frame(width: 57)
                                .onSubmit { if Model.allowedMB.contains(value) { model.limitMB = value } }
                            Text("MB")
                            Button(tr("套用")) { model.limitMB = value }
                                .disabled(!Model.allowedMB.contains(value) || value == model.limitMB)
                        }
                    }
                    if model.limitMB > 0 && !Model.allowedMB.contains(value) {
                        Text(tr("請輸入 1 至 256 的整數。")).foregroundStyle(.orange)
                    }
                }
                Text(tr("待存摘要約 {0}", bytes(UInt64(usage))) +
                     (model.storage == .ramOnly || model.limitMB == 0 ? "" : " / \(model.limitMB) MB")).monospacedDigit()
                Text(model.storage == .ramOnly
                     ? tr("純 RAM 模式暫停門檻自動儲存。超過 24 小時的摘要會逐步移除。")
                     : tr("達到估計用量時，會將待存摘要寫入歷史資料夾。此數值不含視窗和即時圖表。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let warning { Text(tr.warning(warning)).foregroundStyle(.orange) }
            }.padding(10)
        } label: { Label(tr("RAM 快取"), systemImage: "memorychip").font(.headline) }
        .onChange(of: model.limitMB, initial: true) { _, limit in input = String(limit) }
        .onAppear { model.observeBuffer { usage = $0; warning = $1 } }
        .onDisappear { model.observeBuffer(nil) }
    }
}
