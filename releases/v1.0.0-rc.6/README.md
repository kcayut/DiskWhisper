# DiskWhisper 1.0.0 RC 6

[下載 macOS 通用版 DMG](./DiskWhisper-1.0.0-rc.6-universal-adhoc.dmg) · [SHA-256](./DiskWhisper-1.0.0-rc.6-universal-adhoc.dmg.sha256) · [操作指南](../../docs/GUIDE.md) · [官網](https://kcayut.github.io/DiskWhisper/)

## 新增純 RAM 模式

在「設定 → 監控 → 儲存方式」選「純 RAM」。可搭配一般或詳細取樣。既有使用者的模式與新安裝預設值維持不變。

- 最近 24 小時的五分鐘摘要只留在 RAM，超出範圍會逐步移除。定時、快取門檻與結束時自動存檔都會暫停。需要長期保存時請定期手動存檔。
- 在詳細視窗或純 RAM 的監控設定按「儲存歷史紀錄」，只儲存目前待存的摘要，不會改變模式。
- 每次正常結束會詢問。「儲存歷史紀錄並結束」會寫入指定的資料夾。「捨棄未存紀錄並結束」會保留已儲存的檔案。「取消」會繼續監控。僅關閉視窗仍會在背景取樣。
- 切離純 RAM 前會提醒。留在 RAM 的摘要會沿用切換後的自動儲存設定。強制結束會失去未存紀錄。偏好設定、系統快取或交換記憶體仍可能產生磁碟寫入。

## 安裝與驗證

適用於 macOS 14 以上的 Apple Silicon 與 Intel Mac，建置編號 15。這是 ad hoc 簽署的公開測試版，未經 Developer ID 簽署與 Apple 公證。請先儲存歷史紀錄並正常結束舊版，再打開 DMG，將 DiskWhisper.app 拖入「應用程式」。若 macOS 阻止開啟，可依 [README](../../README.md) 從原始碼建置。

通過 11 項 Rust 測試和 67 項 Swift 測試，包含三語版面、純 RAM 儲存行為、舊檔讀取與失敗重試。已唯讀掛載 DMG，核對兩種架構、簽章與安裝捷徑。Intel 尚未實機測試。

下載安裝檔及校驗檔，在同一目錄執行

```sh
shasum -a 256 -c DiskWhisper-1.0.0-rc.6-universal-adhoc.dmg.sha256
```
