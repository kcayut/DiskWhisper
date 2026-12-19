import SwiftUI
import DiskCore

struct DrivesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var baseline: [UInt64: DriveReading] = [:]
    @State private var current: [DriveReading] = []
    @State private var busy = false
    @State private var health: SSDHealth?
    @State private var failure = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("磁碟裝置", systemImage: "externaldrive").font(.title2.bold())
                Spacer()
                Button("重新計算") { baseline = [:]; update() }
            }
            Text("從開啟面板或接上裝置開始計算，每 2 秒更新。只顯示能讀取計數的實體裝置，不寫入歷史。")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 8) {
                    if current.isEmpty { Text("沒有可讀的裝置").foregroundStyle(.secondary) }
                    ForEach(current) { drive in
                        HStack {
                            Label("disk\(drive.number)", systemImage: "internaldrive")
                            if drive.number == 0 { Text("主畫面").foregroundStyle(.secondary).font(.caption) }
                            Spacer()
                            Text(bytes(drive.change(since: baseline[drive.id]))).monospacedDigit()
                        }.padding(10).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }.frame(height: 132)
            Divider()
            HStack {
                Text("disk0 · S.M.A.R.T.").font(.headline)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Button("讀取健康資訊") {
                    busy = true
                    failure = false
                    health = nil
                    Task {
                        health = await Task.detached(priority: .utility) { try? SSDHealth.read() }.value
                        failure = health == nil
                        busy = false
                    }
                }.disabled(busy || SSDHealth.tool == nil)
            }
            if let health {
                HStack {
                    Text(health.passed.map { $0 ? "通過" : "警告" } ?? "狀態未知")
                        .foregroundStyle(health.passed == false ? Color.orange : Color.primary)
                    Spacer()
                    Text("耗用 \(health.used.map { "\($0)%" } ?? "—")")
                    Text("備用空間 \(health.spare.map { "\($0)%" } ?? "—")")
                    Text(health.temperature.map { "\($0) °C" } ?? "溫度未知")
                }.monospacedDigit()
            }
            if failure { Text("無法讀取，請確認裝置支援及讀取權限。").foregroundStyle(.orange) }
            Text(SSDHealth.tool.map { "按下按鈕才會執行 \($0)。耗用率是裝置估計值，可能超過 100%。" }
                 ?? "如需健康資訊，請另外安裝 smartmontools。其他監控功能不受影響。")
                .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 460)
        .task {
            while !Task.isCancelled {
                update()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private func update() {
        current = DriveReading.read()
        var next: [UInt64: DriveReading] = [:]
        for drive in current {
            let first = baseline[drive.id]
            next[drive.id] = drive.change(since: first) == nil ? drive : first
        }
        baseline = next
    }
}
