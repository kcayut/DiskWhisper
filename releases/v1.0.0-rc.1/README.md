# DiskWhisper 1.0.0 RC 1

此為 macOS 14 以上的內部測試包，對應原始碼版本 9dbb519。採用本機 ad hoc 簽署，尚未完成 Developer ID 簽署及 Apple 公證，Gatekeeper 評估為拒絕。請勿作為公開發行版散布。可從原始碼本機建置，無需關閉系統安全功能。

## 檢查下載內容

將 ZIP 和同名 .sha256 放在一起，在該目錄執行

```sh
shasum -a 256 -c DiskWhisper-1.0.0-rc.1-universal-adhoc.zip.sha256
```

若經由未加密的網路下載，請另以可信任的管道核對下列摘要。

```text
123271c549aca2d886f7a9f9554f955bbe5d0d432436beed722cd6a5c04ca50e
```

## 本版驗證

| 項目 | 結果 |
| --- | --- |
| XCTest | 40 項通過，包含實際舊檔讀取、模擬登入項目、SwiftUI 版面、手動儲存與結束儲存 |
| 內建磁碟 | 已讀取 disk0 計數器及本機 smartctl 健康欄位 |
| App 封裝 | 兩個架構均包含 Hardened Runtime，最低 macOS 14。解壓後通過本機簽章及檔案比對 |
| 本機升級 | Apple Silicon 啟動成功，沿用 0.5.0 設定及歷史目錄 |
| 尚待實機驗收 | Intel、macOS 14、外接裝置熱插拔、登入自啟、長時間運行、已公證的網路下載安裝 |

[隱私說明](../../docs/PRIVACY.md) · [正式發行程序](../../docs/RELEASE.md)
