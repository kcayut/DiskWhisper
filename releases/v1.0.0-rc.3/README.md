# DiskWhisper 1.0.0 RC 3

[下載 macOS 通用版](./DiskWhisper-1.0.0-rc.3-universal-adhoc.zip) · [SHA-256 校驗檔](./DiskWhisper-1.0.0-rc.3-universal-adhoc.zip.sha256)

對應原始碼 49ea4ad。這是 ad hoc 簽署的內測版，尚未完成 Developer ID 簽署與 Apple 公證。如 macOS 阻止開啟，請依[專案說明](../../README.md)從原始碼建置，不要停用安全檢查。

## 修正內容

- 詳細視窗可縮至 560 × 400 點。空間不足時，底部與右側出現可拖曳的捲軸，放大後自動恢復滿版。
- 選單列和詳細資料的即時畫面新增「disk0 裝置累計」，可對照活動監視器底部「寫入的資料」。這個值包含監視器啟動前的資料。多顆磁碟、裝置重設及取樣時刻可能造成差異。
- 圖表和程序排行仍依所選時段統計。加入取樣涵蓋時間，不改變歷史檔格式及 RAM 儲存策略。

## 驗證

10 項 Rust 測試與 49 項 XCTest 通過。涵蓋實際視窗縮放、水平及垂直滑塊、捲至最右下角後再放大，以及實機連續取樣的計數器差值與圖表合計比對。已驗證雙架構封裝及 Apple Silicon 啟動。Intel 仍需實機驗收。

```sh
shasum -a 256 -c DiskWhisper-1.0.0-rc.3-universal-adhoc.zip.sha256
```
