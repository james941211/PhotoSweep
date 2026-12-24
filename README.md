# 相簿整理（iPhone App）

- 自動分類：類型、重複與相似、內容（人物、食物、動物、風景、建築、文件）
- 左滑放進待刪區，右滑保留，右上角可復原
- 待刪區一次看完所有左滑的照片，確認後才全部刪除
- 辨識都在手機上完成，照片不會上傳

需要 iOS 17 以上。

## 安裝（Windows，不需要 Mac）

### 1. 產生安裝檔

1. 在 github.com 建立一個新的 repository。選 Public 可免費使用 Mac 編譯；裡面只有程式碼，沒有你的照片。
2. 按 **uploading an existing file**，把這個資料夾「裡面」的所有東西拖進去，包含 `.github` 資料夾，再按 **Commit changes**。
3. 打開 **Actions** 分頁，等 **Build IPA** 出現綠色勾勾。
4. 點進去，在最下面的 **Artifacts** 下載 `PhotoSweep`，解壓縮得到 `PhotoSweep.ipa`。

如果出現紅色叉叉，把錯誤訊息貼給 Claude 修正。

### 2. 裝到 iPhone

1. 在電腦安裝 Sideloadly（sideloadly.io），並照它的說明裝好 iTunes 和 iCloud。
2. 用傳輸線接上 iPhone，把 `PhotoSweep.ipa` 拖進 Sideloadly，輸入 Apple ID，按 **Start**。
   Sideloadly 是第三方工具，建議另外申請一個 Apple ID 來用。
3. iPhone：**設定 > 一般 > VPN 與裝置管理**，信任你的 Apple ID。
4. iPhone：**設定 > 隱私權與安全性 > 開發者模式**，打開並重新開機。

免費 Apple ID 安裝的 App 7 天後會打不開，用同一個 Apple ID 再裝一次即可。不要先刪掉 App，否則滑過的紀錄會消失。

## 第一次使用

- 照片權限請選「允許完整取用」。
- 先用幾張不重要的照片試一次完整的刪除流程。
- 刪除後照片會在「最近刪除」保留約 30 天，可以救回；要立刻釋放空間，請到「照片」App 再清空一次。

## 微調

- 相似判斷：App 右上角選單，或改 `Sources/Models.swift` 的 `distance`
- 內容分類：改 `Sources/Analyzer.swift` 的 `labels`
