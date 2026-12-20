<p align="center">
  <img src="docs/images/rc5/icon.png" width="104" alt="DiskWhisper">
</p>

# DiskWhisper

**哪個 App 正在寫入你的 SSD？** 從 Mac 選單列打開寫入趨勢，點一下尖峰，找出那段時間寫入最多的程序。

**用 RAM 快取，減少 SSD 寫入。** 預設極低寫入模式把紀錄留在記憶體，不會每取樣一次就把資料寫進 SSD。想完全自己決定何時存檔，可選「純 RAM」模式。

**macOS 14+**　·　Apple Silicon / Intel　·　繁體中文 / English / 日本語　·　SwiftUI + Rust

[**下載 macOS 通用版 DMG**](https://github.com/kcayut/DiskWhisper/releases/download/v1.0.0-rc.7/DiskWhisper-1.0.0-rc.7-universal-adhoc.dmg)　·　[官網與 30 秒影片](https://kcayut.github.io/DiskWhisper/#video)　·　[版本與校驗檔](releases/v1.0.0-rc.7/)　·　[操作指南](docs/GUIDE.md)　·　[隱私說明](docs/PRIVACY.md)　·　[核心設計](RustCore/README.md)

![詳細視窗，從寫入尖峰追查程序用量](docs/images/rc6/dashboard-zh-Hant.png)

> 圖片取自 RC 6 的實際介面，使用模擬數據示範操作。圖中的程序排行和監視器自身寫入量不代表實測結果。

## 快速開始

升級前先正常結束舊版。開啟 DMG，把 `DiskWhisper.app` 拖到「應用程式」捷徑。退出映像檔後從「應用程式」啟動，再點選單列上的硬碟圖示。

從 RC 7 起，在選單列的磁碟圖示按右鍵，選「檢查更新…」即可查詢 GitHub Releases。有新版時，點版本連結查看發行說明並下載 DMG。使用 RC 6 或更早版本時，請先從上方連結下載新版。

RC 7 是公開測試版，採用 ad hoc 簽署，尚未完成 Developer ID 簽署與 Apple 公證。如果 macOS 阻擋下載的版本，可用完整 Xcode 和 Rust 1.82 以上，從專案根目錄建置。請保留 macOS 安全設定。

```sh
./scripts/build.sh && open "dist/DiskWhisper.app"
```

## 從選單列找到寫入尖峰

| 平常只看摘要 | 需要追查時 |
| --- | --- |
| <img src="docs/images/rc5/menu-zh-Hant.png" width="332" alt="深色選單列摘要和寫入前三名"> | <img src="docs/images/rc5/filters-en.png" width="374" alt="英文篩選面板，可指定名稱、寫入量、速率和活躍占比"> |
| 看總量、最近一次取樣速率和前三名。按面板外部即可收起。 | 點「查看詳細資料」，選取尖峰後搜尋程序、排除名稱或限制寫入量。結果可以匯出 CSV。 |

**為什麼活動監視器顯示 57 GB，這裡卻只有 1 GB？** 上圖的「disk0 裝置累計」是 57.3 GB，包含開啟 App 前的寫入。大字的 1 GB 是最近 15 分鐘內觀察到的量。對照活動監視器底部的「寫入的資料」時，請看裝置累計。兩者涵蓋的磁碟可能不同。

## 兩個入口，共用一個區間

| 選單列與首頁共用區間 | 自訂 RAM 快取門檻 |
| --- | --- |
| <img src="docs/images/rc6/range-zh-Hant.png" width="332" alt="選擇顯示區間，支援分鐘、小時、天或週"> | <img src="docs/images/rc6/settings-monitoring-zh-Hant.png" width="430" alt="設定達到 8 MB 時自動儲存的示範"> |
| 選 30 分鐘、1 天、1 週，或輸入 1 分鐘至 90 天的區間。 | 設定 → 監控 → RAM 快取。極低寫入與平衡模式可使用，預設關閉。 |

超過 15 分鐘的區間會合併歷史檔與 RAM 中的五分鐘摘要。起點跨到的第一個不完整摘要不計入。時鐘旁顯示實際取樣時間。純 RAM 和極低寫入模式只在 RAM 保留最多 24 小時摘要，要完整回看一週，請定期存檔或使用平衡模式。

## 靠邊放，也能看清楚

<table>
<tr>
<td width="48%"><img src="docs/images/rc6/compact-ja.png" alt="日文窄版，兩行排行與獨立搜尋列"></td>
<td valign="top">
<h3>左右縮放自動重排</h3>
<p>視窗最小可縮至 560 × 400 點。窄版把工具列改為圖示，搜尋和篩選移到下一列。高度不足時，右側會出現捲軸。</p>
<p>每筆排行第一行顯示名稱和寫入量，第二行顯示尖峰速率、時間和活躍占比。按排序選單選欄位，按箭頭切換順序。</p>
<h3>三種語言，切換立即生效</h3>
<p>設定 → 一般設定 → 介面語言</p>
<p>Settings → General → Language<br>設定 → 一般 → 言語</p>
<img src="docs/images/rc5/settings-general-en.png" alt="介面語言和登入啟動設定">
</td>
</tr>
</table>

## 純 RAM 模式由你決定何時存檔

<img src="docs/images/rc6/ram-monitoring-zh-Hant.png" width="450" alt="純 RAM 模式與儲存歷史紀錄按鈕">

選「純 RAM」後，最多保留 24 小時的摘要。定時、用量門檻與結束時自動存檔都會暫停。按「儲存歷史紀錄」只存這一次。正常結束時，可選「儲存歷史紀錄並結束」、「捨棄未存紀錄並結束」或「取消」。已存檔案不會因為捨棄而被刪除。

在「設定 → 監控」分別選擇取樣頻率和儲存方式。預設為一般取樣與極低寫入。

| 儲存方式 | 一般 · 每 5 秒 | 詳細 · 每 1 秒 |
| --- | --- | --- |
| 純 RAM | 手動保存，結束時詢問 | 手動保存，結束時詢問 |
| 極低寫入 | 在記憶體保留摘要 | 更密集捕捉尖峰，摘要仍留在記憶體 |
| 平衡 | 約每 30 分鐘批次存檔 | 每秒取樣，維持相同的批次存檔週期 |

極低寫入與平衡模式的 RAM 門檻可設 1 至 256 MB，依待存摘要的估計用量觸發。整個 App 另有視窗、圖表和讀檔快取的用量。手動、達門檻、正常結束或平衡模式批次存檔會寫入磁碟。偏好設定和 macOS 快取也可能產生寫入。

### 自己決定存在哪裡

<img src="docs/images/rc6/settings-history-zh-Hant.png" width="450" alt="歷史資料夾和預設開啟的結束儲存設定">

- **手動儲存**　開啟詳細視窗，按右下角「儲存歷史紀錄」。
- **結束時自動儲存歷史紀錄**　極低寫入模式預設開啟。取消勾選後，每次正常結束前都能選擇儲存、取消或捨棄尚未保存的記憶體紀錄。平衡模式的待存紀錄仍會保存。
- **指定位置**　在「設定 → 歷史紀錄」選擇專用資料夾。新存檔和統計改用該位置，舊檔留在原處。成功存檔後會定期清理超過 90 天的歷史批次。

預設資料夾為 `~/Library/Application Support/DiskUsageMonitor/History/`。若選擇雲端同步資料夾，檔案會受該服務的同步設定影響。

## 從一次尖峰，看到一週的變化

![七日統計，顯示有紀錄天數、日均、最高日和程序排行](docs/images/rc6/history-zh-Hant.png)

**哪一天寫入最多？** 圖中一週共記錄 64.5 GB，8 月 18 日最高，約 15.9 GB。點選當天的長條，即可縮小排行範圍。選取連續七天還能複製週報，查看每日監控時數與前五名 App。

- 「按日查看」包含已存檔與記憶體中的紀錄，月曆的小圓點標出有資料的日期。
- 「歷史統計」可選近 7、30、90 天或自訂期間。只計入已存檔資料，無裝置紀錄的日期不列入日均。
- 「載入歷史紀錄」可唯讀開啟單一 `.dwm` 檔案，背景監控照常運作。

[更多功能與解讀限制](docs/GUIDE.md)涵蓋每日預算、持續高寫入提醒、可寫入檔案查詢、外接磁碟與選用的 SMART 健康資訊。

## 檢查更新與支持開發

在「設定 → 關於 DiskWhisper」也可以檢查更新。只有按下「檢查更新…」才會連線，版本比對在本機完成。App 不會自動下載或安裝。點選贊助方式會在瀏覽器開啟對應網站。

<img src="docs/images/rc7/about.png" width="380" alt="DiskWhisper 關於頁的檢查更新按鈕與四種贊助方式">

[PayPal](https://www.paypal.com/paypalme/oilstuck)　·　[Ko-fi](https://ko-fi.com/kcayut)　·　[歐付寶](https://payment.opay.tw/Broadcaster/Donate/6CF8CF9E519E0ED13E244399607ADDD7)（會員編號 2218408）　·　[綠界科技](https://p.ecpay.com.tw/A2FA21C)

## 開發與驗收

執行 `./scripts/test.sh` 驗證 Rust 核心、Swift 整合與 macOS 視窗。請在有桌面工作階段的 Mac 上執行。[建置、介面截圖與發行驗收](docs/RELEASE.md)
