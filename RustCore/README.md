# DiskWhisper Rust 核心

Rust 核心編譯為靜態函式庫，與 Swift 放在同一個程序裡。沒有額外常駐服務或第三方 Rust 套件。讀取系統計數與歷史檔都在本機進行。

| 元件 | 責任 |
| --- | --- |
| sample.rs | 比對程序 ID、啟動時間和裝置識別碼，計算取樣差值、App 分組、尖峰與活躍時間 |
| watch.rs | 管理每日預算與 30 秒連續高寫入門檻。Swift 提供本機日界線及跨日初始值 |
| history.rs | 管理最近 900 秒、24 小時 RAM 摘要、待存批次、切換儲存模式與失敗重試 |
| archive.rs | 彙整歷史時段及每日統計，加入整份檔案前先檢查總量上限 |
| codec.rs | 在 macOS 使用系統 libcompression 做 LZFSE 壓縮和解壓。限制壓縮後 16 MiB、解壓後 32 MiB |
| ffi.rs | 與 Swift 透過 [C 介面](../Sources/CDisk/include/DiskWhisper.h) 傳遞資料 |

## 資料邊界

C 與 Swift 負責 macOS 計數器、程序名稱、硬體查詢及 UI。Rust 比對兩次計數，Swift 只為有寫入的程序提供名稱。背景時取樣結果直接加入 Rust 歷史，打開面板、查詢或儲存時才轉成 Swift 資料。

Recorder 在同一條序列佇列讀寫歷史。Swift 物件獨佔 Rust 配置的指標，釋放時呼叫配對函式。回呼借用的緩衝區與統計物件只在當次呼叫內有效。Rust 不保留 Swift 指標。

Swift 仍負責二進位 plist 編解碼、檔案驗證和原子寫入。只有成功寫入後才呼叫 dw_history_saved。純 RAM 和極低寫入共用 Rust 的 24 小時摘要佇列。純 RAM 會在 Swift 的自動存檔入口略過門檻檢查，並在正常結束時詢問。平衡模式的定期批次只包含平衡模式的摘要，使用者指定的用量門檻可涵蓋兩個佇列。檔案路徑和偏好設定沿用舊版。

## 建置與驗證

在專案根目錄執行以下任一指令。

| 指令 | 用途 |
| --- | --- |
| `./scripts/rust.sh test` | 離線執行格式檢查、Clippy 與 Rust 測試 |
| `./scripts/test.sh` | 建置 Rust 函式庫並執行 Swift 整合測試 |
| `./scripts/test.sh -c release` | 以最佳化模式執行整合測試 |
| `./scripts/build.sh` | 建置本機架構的 App |
| `./scripts/package.sh candidate` | 建置兩種架構的內測包，驗證連結符號、簽署與 ZIP |

請用上述腳本啟動 SwiftPM，腳本會提供包含內容摘要的靜態函式庫路徑，讓 Rust 修改也會觸發重新連結。執行已建置的 App 不需要 Rust 工具鏈。

## RAM 快取與顯示區間

Rust 對當次變更的待存區段增量估算大小，包含程序與 App 排行樹、名稱配置和節點預留空間。已存檔的即時資料不會重複計入存檔門檻。門檻預設關閉，Swift 只在成功寫入後確認清除批次。

長區間透過 dw_report_buffered 合併兩個待存佇列。另以背景佇列讀取已保存的摘要，依圖表刻度彙整並快取。存檔或切換歷史目錄會使先前讀取的版本失效。
