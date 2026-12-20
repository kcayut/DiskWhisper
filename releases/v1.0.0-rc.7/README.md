# DiskWhisper 1.0.0 RC 7

[下載 macOS 通用版 DMG](./DiskWhisper-1.0.0-rc.7-universal-adhoc.dmg) · [SHA-256](./DiskWhisper-1.0.0-rc.7-universal-adhoc.dmg.sha256) · [操作指南](../../docs/GUIDE.md) · [官網](https://kcayut.github.io/DiskWhisper/)

## 從選單列檢查更新

在選單列的磁碟圖示按右鍵，選「檢查更新…」，或從「設定 → 關於 DiskWhisper」按同名按鈕。有新版時，點版本連結就能在瀏覽器查看發行說明、下載 DMG。

- RC 版會檢查更新的 RC 和正式版。正式版只提示正式版。
- 按下按鈕才會查詢 GitHub Releases。版本比對在 Mac 上完成，監控資料留在本機。App 不會自動下載、替換程式或重新啟動。
- 無法連線時會提示稍後重試，也可以直接開啟發行清單。介面支援繁體中文、英文和日文。

## 安裝與驗證

使用 RC 6 或更早版本時，請從上方連結下載本次更新。先儲存需要的歷史紀錄並正常結束舊版，再打開 DMG，將 DiskWhisper.app 拖入「應用程式」。原有的設定和歷史資料夾會沿用。

適用於 macOS 14 以上的 Apple Silicon 與 Intel Mac，建置編號 16。這是 ad hoc 簽署的公開測試版，未經 Developer ID 簽署與 Apple 公證。若 macOS 阻止開啟，可依 [README](../../README.md) 從原始碼建置。

已通過 72 項 Swift 和 11 項 Rust 測試，涵蓋版本排序、預發行篩選、連線失敗和舊版歷史檔讀取。已唯讀掛載 DMG，驗證簽章、雙架構與安裝捷徑。尚未在 Intel Mac 實機測試。

將 DMG 與校驗檔存到同一個目錄，再執行

```sh
shasum -a 256 -c DiskWhisper-1.0.0-rc.7-universal-adhoc.dmg.sha256
```
