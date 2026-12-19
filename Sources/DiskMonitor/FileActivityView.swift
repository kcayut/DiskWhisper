import DiskCore
import SwiftUI

struct FileQuery: Identifiable {
    let id: String
}

struct FileActivityView: View {
    @Environment(\.appLanguage) private var tr
    let process: String
    @Environment(\.dismiss) private var dismiss
    @State private var files: [FileActivity]?
    @State private var refresh = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr("可寫入的檔案 · {0}", process)).font(.headline).lineLimit(1)
            Text(tr("比較目前帳號下同名程序的兩次快照，相隔 2 秒。標記代表檔案大小或修改時間改變，其他程序也可能寫入同一檔案。"))
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Group {
                if let files {
                    if files.isEmpty {
                        Text(tr("找不到可見的可寫入檔案。程序可能已結束，或存取權限受限。"))
                            .foregroundStyle(.secondary)
                    } else {
                        List(files) { file in
                            VStack(alignment: .leading, spacing: 3) {
                                if file.changed { Label(tr("有變動"), systemImage: "pencil").foregroundStyle(.orange) }
                                Text(file.id).textSelection(.enabled).font(.system(.callout, design: .monospaced))
                            }
                        }
                    }
                } else { ProgressView(tr("正在比對檔案…")) }
            }.frame(maxWidth: .infinity, minHeight: 230, maxHeight: 230)
            HStack {
                Text(tr("抽樣結果可能不完整，路徑不會存入歷史。")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(tr("再查一次")) { files = nil; refresh += 1 }.disabled(files == nil)
                Button(tr("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 550)
        .task(id: refresh) {
            files = try? await FileActivity.inspect(process: process)
        }
    }
}
