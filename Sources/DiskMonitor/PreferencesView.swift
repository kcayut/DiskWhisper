import AppKit
import ServiceManagement
import SwiftUI
import DiskCore

protocol LoginService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginService {}

final class LoginItem: ObservableObject {
    private let service: LoginService
    @Published private(set) var status: SMAppService.Status
    @Published private(set) var failure: String?

    init(service: LoginService = SMAppService.mainApp) {
        self.service = service
        status = service.status
    }

    var registered: Bool { status == .enabled || status == .requiresApproval }

    func refresh() {
        if status != service.status { failure = nil }
        status = service.status
    }

    func setRegistered(_ enabled: Bool) {
        refresh()
        guard enabled != registered else { return }
        do {
            if enabled { try service.register() }
            else { try service.unregister() }
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
        status = service.status
    }
}

struct PreferencesView: View {
    private var tr: AppLanguage { model.language }
    @ObservedObject var model: Model
    enum Tab { case general, monitoring, history }
    @State var tab = Tab.general
    @State private var nextMode: Storage?
    @State private var locationError: String?
    @StateObject var login = LoginItem()

    @ViewBuilder private var generalControls: some View {
        GroupBox {
            Picker(tr("介面語言"), selection: $model.language) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.name).tag(language)
                }
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity, alignment: .leading).padding(10)
        } label: { Label(tr("介面語言"), systemImage: "globe").font(.headline) }
        GroupBox {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(tr("登入 Mac 時自動啟動"))
                    Spacer()
                    Toggle(tr("登入 Mac 時自動啟動"), isOn: Binding(
                        get: { login.registered }, set: login.setRegistered))
                        .labelsHidden().toggleStyle(.switch)
                }
                Text(tr("登入後在選單列開始監控，不會彈出詳細視窗。"))
                    .font(.callout).foregroundStyle(.secondary)
                if login.status == .requiresApproval {
                    Label(tr("等待核准，登入時尚不會啟動。"), systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                } else if login.status == .notFound {
                    Text(tr("系統找不到登入項目，請確認 App 的位置及簽署。"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                if let failure = login.failure {
                    Text(tr("無法更新登入項目。{0}", failure)).foregroundStyle(.red)
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Button(tr("開啟系統的登入項目…")) { SMAppService.openSystemSettingsLoginItems() }
                    .controlSize(.small)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
        } label: { Label(tr("啟動"), systemImage: "power").font(.headline) }
    }

    private var storageHelp: String {
        switch model.storage {
        case .ramOnly: return tr("最近 24 小時的摘要只留在 RAM。可手動儲存歷史紀錄，結束時會詢問。")
        case .memory: return tr("RAM 快取最多 24 小時的摘要，減少 SSD 寫入。可隨時按「儲存歷史紀錄」。")
        case .balanced: return tr("每 30 分鐘自動儲存。離開平衡模式或正常結束時，也會儲存待寫入的摘要。")
        }
    }

    @ViewBuilder private var monitoringControls: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Picker(tr("取樣頻率"), selection: Binding(get: { model.detail },
                    set: { model.configure(detail: $0, storage: model.storage) })) {
                    Text(tr("一般 · 每 5 秒")).tag(Detail.standard)
                    Text(tr("詳細 · 每 1 秒")).tag(Detail.detailed)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Picker(tr("儲存方式"), selection: Binding(get: { model.storage },
                    set: { mode in
                        if model.storage == .ramOnly && mode != .ramOnly {
                            nextMode = mode
                        } else {
                            model.configure(detail: model.detail, storage: mode)
                        }
                    })) {
                    Text(tr("純 RAM")).tag(Storage.ramOnly)
                    Text(tr("極低寫入")).tag(Storage.memory)
                    Text(tr("平衡")).tag(Storage.balanced)
                }.frame(maxWidth: .infinity, alignment: .leading)
                .alert(tr("要離開純 RAM 模式嗎？"), isPresented: Binding(
                    get: { nextMode != nil }, set: { if !$0 { nextMode = nil } }
                ), presenting: nextMode) { mode in
                    Button(tr("切換至{0}", tr(mode.rawValue))) { model.configure(detail: model.detail, storage: mode) }
                    Button(tr("取消"), role: .cancel) {}
                } message: { _ in
                    Text(tr("目前的 RAM 紀錄會保留，之後可能依快取門檻或結束設定自動寫入歷史資料夾。"))
                }
                Text(storageHelp)
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(.secondary).font(.callout)
                if let error = model.error {
                    Text(error).foregroundStyle(.red).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
            .pickerStyle(.segmented).frame(maxWidth: .infinity, alignment: .leading).padding(10)
        } label: { Label(tr("監控與儲存"), systemImage: "internaldrive").font(.headline) }
        BufferSettings(model: model)
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Picker(tr("每日預算"), selection: $model.budgetGB) {
                        Text(tr("關閉")).tag(0)
                        ForEach([5, 10, 20, 50, 100, 200, 500, 1000], id: \.self) { Text("\($0) GB").tag($0) }
                    }
                    Picker(tr("持續速率"), selection: $model.rateMB) {
                        Text(tr("關閉")).tag(0)
                        ForEach([1, 5, 10, 25, 50, 100, 250, 500], id: \.self) { Text("\($0) MB/s").tag($0) }
                    }
                }
                Text(tr("今日累計達預算，或連續 30 秒達指定速率，選單列會顯示警示圖示。只計算監控期間的 disk0 寫入。"))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(8)
        } label: { Label(tr("選單列提醒"), systemImage: "bell").font(.headline) }
    }

    private var historyControls: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "folder.fill").foregroundStyle(.blue)
                    Text((model.historyDirectory.path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                        .help(model.historyDirectory.path)
                }
                HStack {
                    Button(tr("選擇資料夾…")) {
                        let panel = NSOpenPanel()
                        panel.title = tr("歷史紀錄存放位置")
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        panel.allowsMultipleSelection = false
                        panel.directoryURL = model.historyDirectory
                        if panel.runModal() == .OK, let url = panel.url { setLocation(url) }
                    }
                    Button(tr("恢復預設")) { setLocation(nil) }.disabled(!model.customDirectory)
                    Spacer()
                }
                Text(tr("新存檔與統計使用此資料夾，舊檔不會搬移。請選專用資料夾，超過 90 天的歷史批次會自動清理。"))
                    .fixedSize(horizontal: false, vertical: true).font(.callout).foregroundStyle(.secondary)
                Divider()
                if model.storage == .ramOnly {
                    Label(tr("純 RAM 模式每次結束時都會詢問是否儲存歷史紀錄。"), systemImage: "questionmark.circle")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                } else {
                    Toggle(tr("結束時自動儲存歷史紀錄"), isOn: $model.saveMemoryOnExit)
                    Text(model.saveMemoryOnExit
                         ? tr("正常結束時一併儲存極低寫入模式的紀錄。平衡模式的待存資料一律會保存。")
                         : tr("關閉後，每次正常結束前都會詢問是否儲存歷史紀錄。"))
                        .fixedSize(horizontal: false, vertical: true).font(.callout).foregroundStyle(.secondary)
                }
            }.padding(10)
        } label: { Label(tr("歷史紀錄存放位置"), systemImage: "folder").font(.headline) }
        .alert(tr("無法使用此資料夾"), isPresented: Binding(get: { locationError != nil },
            set: { if !$0 { locationError = nil } })) {
            Button(tr("好")) { locationError = nil }
        } message: { Text(locationError ?? "") }
    }

    private func setLocation(_ url: URL?) {
        do { try model.setHistoryDirectory(url) }
        catch { locationError = error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(tr("設定"), selection: $tab) {
                Text(tr("一般設定")).tag(Tab.general)
                Text(tr("監控")).tag(Tab.monitoring)
                Text(tr("歷史紀錄")).tag(Tab.history)
            }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch tab {
                    case .general: generalControls
                    case .monitoring: monitoringControls
                    case .history: historyControls
                    }
                }.padding(.horizontal, 3).padding(.vertical, 4)
            }.frame(height: 306).id(tab)
            HStack {
                Button(action: model.openAbout) {
                    Label(tr("關於 DiskWhisper"), systemImage: "info.circle")
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                Button(tr("完成")) { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 450)
        .fixedSize(horizontal: false, vertical: true)
        .localized(tr)
        .onAppear { login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in login.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in login.refresh() }
    }
}

struct PreferencesButton: View {
    @Environment(\.appLanguage) private var tr
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "gearshape").font(.system(size: 15)).frame(width: 20, height: 18)
        }
        .help(tr("設定 ⌘,")).accessibilityLabel(tr("設定"))
        .keyboardShortcut(",", modifiers: .command)
    }
}
