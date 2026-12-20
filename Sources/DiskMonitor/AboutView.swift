import SwiftUI

struct SupportLink: Identifiable {
    let id: String
    let logo: String
    let destination: URL

    static let all = [
        SupportLink(id: "PayPal", logo: "paypal.svg", destination: URL(string: "https://www.paypal.com/paypalme/oilstuck")!),
        SupportLink(id: "Ko-fi", logo: "ko-fi.png", destination: URL(string: "https://ko-fi.com/kcayut")!),
        SupportLink(id: "歐付寶", logo: "opay.png", destination: URL(string: "https://payment.opay.tw/Broadcaster/Donate/6CF8CF9E519E0ED13E244399607ADDD7")!),
        SupportLink(id: "綠界科技", logo: "ecpay.png", destination: URL(string: "https://p.ecpay.com.tw/A2FA21C")!)
    ]
}

struct AboutView: View {
    @ObservedObject var model: Model
    var resources = Bundle.main.resourceURL?.appendingPathComponent("Support")
    var icon: NSImage = NSApp.applicationIconImage
    var info = Bundle.main.infoDictionary ?? [:]

    private var version: String {
        ["CFBundleShortVersionString", "DWChannel"].compactMap { info[$0] as? String }.joined(separator: " ")
    }

    var body: some View {
        let tr = model.language
        VStack(spacing: 14) {
            Image(nsImage: icon).resizable().frame(width: 90, height: 90).accessibilityHidden(true)
            VStack(spacing: 5) {
                Text("DiskWhisper").font(.system(size: 25, weight: .bold, design: .rounded))
                Text("\(tr("版本")) \(version)  ·  kcayut").foregroundStyle(.secondary)
            }
            VStack(spacing: 6) {
                Button(tr(model.updateCheck == .checking ? "檢查中…" : "檢查更新…")) {
                    model.checkForUpdates()
                }
                .disabled(model.updateCheck == .checking)
                updateStatus.font(.callout)
            }
            Text(tr("在選單列觀察 Mac 的磁碟寫入，找出寫入最多的 App 與程序。"))
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Label(tr("歷史紀錄由你保管"), systemImage: "lock.shield").font(.callout).foregroundStyle(sea)
            Divider()
            Text(tr("支持開發")).font(.headline)
            LazyVGrid(columns: [.init(.flexible()), .init(.flexible())], spacing: 10) {
                ForEach(SupportLink.all) { link in
                    Link(destination: link.destination) {
                        HStack(spacing: 10) {
                            if let url = resources?.appendingPathComponent(link.logo), let logo = NSImage(contentsOf: url) {
                                Image(nsImage: logo).resizable().scaledToFit().frame(width: 25, height: 23)
                                    .padding(4).background(.white, in: RoundedRectangle(cornerRadius: 6))
                                    .accessibilityHidden(true)
                            }
                            Text(tr(link.id)).fontWeight(.medium)
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 12).frame(height: 49)
                        .background(.background, in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain).help(link.destination.absoluteString)
                }
            }
            Text(tr("歐付寶會員編號") + "  2218408").monospacedDigit().textSelection(.enabled)
            Text(tr("點選後會在瀏覽器開啟贊助頁面。")).font(.caption).foregroundStyle(.secondary)
        }
        .padding(24).frame(width: 420).localized(tr)
    }

    @ViewBuilder private var updateStatus: some View {
        let tr = model.language
        switch model.updateCheck {
        case .idle, .checking:
            Text(tr("從 GitHub Releases 查詢新版本")).foregroundStyle(.secondary)
        case .current:
            Label(tr("目前沒有新版本"), systemImage: "checkmark.circle").foregroundStyle(sea)
        case .available(let tag):
            Link(destination: UpdateCheck.releases.appending(path: "tag").appending(path: tag)) {
                Label(tr("前往 GitHub 下載 {0}", tag), systemImage: "arrow.up.right.square")
            }
        case .failed:
            HStack {
                Text(tr("檢查失敗，請稍後再試。"))
                Link("GitHub Releases ↗", destination: UpdateCheck.releases)
            }
        }
    }
}
