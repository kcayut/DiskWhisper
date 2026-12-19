# DiskWhisper 1.0.0 RC 2

[下載通用版 ZIP](./DiskWhisper-1.0.0-rc.2-universal-adhoc.zip) · [SHA-256](./DiskWhisper-1.0.0-rc.2-universal-adhoc.zip.sha256) · [Rust 核心](../../RustCore/README.md)

對應原始碼提交 95f793a，支援 macOS 14 以上的 Apple Silicon 與 Intel 建置。此內測包使用 ad hoc 簽署。Gatekeeper 評估為拒絕，尚待 Developer ID 簽署與公證。請勿停用系統安全檢查。可使用[專案首頁](../../README.md)的原始碼建置方式。

## 升級

先從舊版選單列按「立即儲存」，再正常結束。保留原有偏好設定及歷史目錄，無須轉檔。啟動後可在設定頁下方確認版本。執行此 App 不需要安裝 Rust。

RC 2 將取樣差值、寫入排行、RAM 歷史、定期存檔時機、報表彙整及提醒移入 Rust。壓縮與解壓由 Rust 控制，沿用 macOS LZFSE 和既有 .dwm 格式。極低寫入仍只在手動儲存或啟用退出儲存時保存 RAM 摘要。

## 驗證

- Rust 格式檢查、Clippy、10 項 Rust 測試與 46 項 XCTest 通過，包括最佳化模式與 RC 1 壓縮格式雙向比對。
- 模擬一天每秒取樣，確認 RAM 模式不觸發定期存檔，最近 15 分鐘及 24 小時摘要均有上限。另以暫存目錄驗證 3,600 次取樣、手動存檔與讀回。
- 驗證 ZIP 解壓後每種架構均包含 Rust 核心符號與 Hardened Runtime，本機 Apple Silicon 可啟動。Intel 與最低支援版本仍待實機測試。
- SHA-256 請透過獨立可信管道比對，或於下載目錄執行下列指令。

```sh
shasum -a 256 -c DiskWhisper-1.0.0-rc.2-universal-adhoc.zip.sha256
```

```text
c65ea82aa5693ea16ec85ab60bd4d7c6ed4c317056bcd1de4d0286832bfedb2f
```

[隱私說明](../../docs/PRIVACY.md) · [正式發行與驗收](../../docs/RELEASE.md)
