# 發行及驗收

## 內部候選版

使用有桌面工作階段、完整 Xcode 和 Rust 的 Mac。首次建置通用版本前以 rustup target add aarch64-apple-darwin x86_64-apple-darwin 安裝兩個目標。在專案根目錄執行

```sh
./scripts/package.sh candidate
./scripts/dmg.sh
```

腳本會執行測試，產生通用 App，檢查兩個架構的 Rust 核心符號、最低系統版本和 Hardened Runtime，打包 ZIP，再次解壓檢查簽章並輸出 SHA-256。第二個指令建立唯讀 DMG 並掛載，檢查 App 與應用程式捷徑、簽章及兩種架構。檔案位於 dist。候選版使用 ad hoc 簽署，供測試使用，須明確告知尚未經 Apple 公證。若 Gatekeeper 阻止開啟，請使用原始碼本機建置，不要停用系統安全功能。

完整舊檔相容性測試可用 DISK_MONITOR_TEST_ARCHIVE 指定既有 .dwm 的絕對路徑。未指定時會略過這一項。有可信任的 smartctl 及支援的 disk0 時可設定 DISKWHISPER_TEST_SMART=1，額外實讀健康資料。兩者都不會被打包。

## 獨立網站正式發行

需要有效的 Developer ID Application 憑證和配對私鑰，以及在本機鑰匙圈設定好的 notarytool 認證描述檔。正式流程會把 App 上傳到 Apple 公證服務，請在已確認發行授權、版號、簽署團隊和乾淨的 Git 版本後才執行。不要把密碼、私鑰或憑證檔加入儲存庫。

```sh
SIGNING_IDENTITY='Developer ID Application: 開發者名稱 (團隊代碼)' NOTARY_PROFILE='本機描述檔名稱' ./scripts/package.sh distribution
```

正式模式會以安全時間戳簽署，等待 Apple 回傳 Accepted，附加公證票據，解壓後再以 stapler 及 Gatekeeper 驗證。任一步驟失敗均不可發布。只交付本次成功產出的正式 ZIP 和同名 .sha256，不可用先前檔案代替。腳本不會自行上架或推送。參考 [Apple 公證文件](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)。

## 發行前實機驗收

- 使用全新帳號，從瀏覽器下載正式 ZIP，保留系統隔離標記，移至「應用程式」後首次啟動。確認可正常開啟並看到選單列入口。
- 在 Apple Silicon、Intel 及最低支援的 macOS 14 實機檢查。確認登入項目完成註冊、重新登入後啟動、取消註冊後不啟動。單元測試使用模擬登入服務，不修改測試機設定。
- 從 0.5 或 RC 1 升級前先保存、正常結束並備份歷史。確認模式、存檔及日期統計不變。需要回復時先正常結束新版，再打開原程式。兩個版本共用資料目錄，避免同時執行。
- 實測外接磁碟插拔、睡眠喚醒與跨日。對照磁碟計數器和程序歸屬，記錄工作負載與資料缺口。確認長時間低寫入模式的資源消耗及平衡模式批次檔案大小。
- 以獨立通道核對 SHA-256。交付前確認正式下載頁、隱私說明、開發者聯絡方式及授權條款。

## 重建 README 截圖

在專案根目錄執行以下指令。測試以範例資料渲染原生 macOS 視圖，包含三種語言、淺色與深色、小視窗、設定和關於頁。輸出資料夾與實機取樣測試分開，請只選取已檢查的範例圖片加入文件。

```sh
mkdir -p .build/DiskMonitor.iconset .build/showcase
swift scripts/icon.swift .build/DiskMonitor.iconset
DISKWHISPER_SCREENSHOTS="$PWD/.build/showcase" ./scripts/test.sh --filter ShowcaseTests
```

- 檢查 543 點可用寬度、560 點窄版、760 點臨界寬度與寬版。確認搜尋、排序、儲存及回到即時都能使用。
- 以測試帳號切換歷史位置，確認原檔未搬移、退出詢問可取消，以及重新啟動保留語言和資料夾。
- 確認 App 封裝含有四個本機圖示。核對「關於」所列連結與會員編號，驗收不需要付款。

## 網站與影片

GitHub Pages 使用 main 分支的 docs 目錄。首頁為 index.html，無外部字型及追蹤程式。上傳 DMG 和同名 SHA-256 檔到對應 GitHub Release，更新首頁與 README 的下載連結，實際下載後核對校驗碼。

在專案根目錄執行 `swift scripts/promo.swift`，從 docs/images/rc5 的示範截圖產生 30 秒 H.264 與 AAC 配樂影片和封面。以支援 HTTP Range 的伺服器預覽並驗證進度拖曳。配樂由程式合成。
