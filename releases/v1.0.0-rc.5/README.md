# DiskWhisper 1.0.0 RC 5

[下載 DMG](./DiskWhisper-1.0.0-rc.5-universal-adhoc.dmg) · [SHA-256](./DiskWhisper-1.0.0-rc.5-universal-adhoc.dmg.sha256) · [影片與截圖](https://kcayut.github.io/DiskWhisper/) · [完整操作指南](../../docs/GUIDE.md)

適用於 macOS 14 以上的 Apple Silicon 和 Intel Mac。建置編號 14，程式碼 `a470763`。這是公開測試版，使用 ad hoc 簽署，尚未完成 Developer ID 簽署與 Apple 公證。

## 安裝

正常結束舊版，開啟 DMG，將 `DiskWhisper.app` 拖到「應用程式」捷徑，退出映像檔後從「應用程式」啟動。若 Gatekeeper 阻止開啟，請依[首頁](../../README.md)使用原始碼建置，保留系統安全檢查。

## 新功能

- **RAM 快取**。預設極低寫入模式先把紀錄留在記憶體，避免逐筆寫入 SSD。仍支援手動存檔與正常結束時儲存。
- **自訂存檔門檻**。在「設定 → 監控」啟用，輸入 1 至 256 MB。門檻針對待存摘要的估計大小，整個 App 的記憶體另含視窗、圖表與快取。預設停用。
- **共用顯示區間**。選單列和詳細首頁可選最近 30 分鐘、1 天、1 週或自訂 1 分鐘至 90 天，會記住上次選擇。超過 15 分鐘時，使用五分鐘摘要合併已存檔和待存資料，左端不完整的摘要不計入。實際取樣時間依已有紀錄而定。
- 繁體中文、English、日本語，支援 App 排行、CSV、七日週報與自訂歷史資料夾。

## 驗證

11 項 Rust 測試與 62 項 XCTest 通過。唯讀掛載 DMG 後驗證應用程式簽章、兩種架構及安裝捷徑。已在 Apple Silicon 實機啟動，Intel 尚待實機驗收。下載 DMG 和校驗檔後，在同一目錄執行

```sh
shasum -a 256 -c DiskWhisper-1.0.0-rc.5-universal-adhoc.dmg.sha256
```
