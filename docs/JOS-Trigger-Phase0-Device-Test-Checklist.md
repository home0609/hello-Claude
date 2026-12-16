# JOS Trigger — 真機測試 Checklist（Phase 0）

**時間上限：** 60 分鐘。T2 或 T3 任一失敗就停止，直接回報 No-Go。

## 測試前準備

- [ ] 測試機是**個人裝置**，不是 Intune 管理的公司 iPhone（受管裝置不要測，也不要修改 MDM）
- [ ] iPhone 16 以上（有 Camera Control），已記錄 iOS 版本：`27.3 ____（beta 幾 / 正式版）`
- [ ] Xcode 版本支援這個 iOS 版本：`Xcode ____`
- [ ] 已開啟開發者模式（設定 > 隱私權與安全性 > 開發者模式）
- [ ] 在捷徑 App 建立一個**新的**測試捷徑 `JOS Test`（例如「顯示通知：JOS OK」），不要動既有捷徑
- [ ] 用 `xcodegen generate` 產生專案，兩個 target 的 Team 都設為 Personal Team

## 測試項目

| # | 項目 | 步驟 | 預期 | 結果 |
|---|---|---|---|---|
| T1 | 編譯與簽署 | 在 Xcode 執行到真機 | 沒有簽署錯誤；第一次要到 設定 > 一般 > VPN 與裝置管理 信任開發者 | ☐ Pass ☐ Fail |
| T2 | **出現在 Camera Control 清單** | 設定 > 相機 > 相機控制 > 啟動相機 | 清單裡有「JOS Trigger」 | ☐ Pass ☐ Fail |
| T3 | **鎖定狀態：Extension 存活並交接** | 先在 App 授權相機並輸入 `JOS Test` → 鎖定 → 按下 Camera Control | 看到相機預覽，接著跳出 Face ID → 開啟 App → 執行捷徑 | ☐ Pass ☐ Fail |
| T4 | **解鎖狀態** | 解鎖並停在主畫面 → 按下 Camera Control | App 開啟並**自動**執行捷徑（看 App 裡的觸發紀錄寫的是哪個來源） | ☐ 自動 ☐ 要開備援開關 ☐ Fail |
| T5 | 取消驗證 | 鎖定 → 按下 → Face ID 時按取消 | 不會執行捷徑；Extension 顯示錯誤，可以重試 | ☐ Pass ☐ Fail |
| T6 | 重複觸發（iOS 26 已知問題） | T3 完成後重新鎖定，再按 2–3 次 | 每次都能啟動 | ☐ Pass ☐ Fail（第 __ 次失敗） |
| T7 | 未授權相機 | 刪除 App 後重新安裝，不授權相機 → 鎖定 → 按下 | 系統要求解鎖並開啟 App 詢問權限（符合文件） | ☐ Pass ☐ Fail |
| T8 | 不能拍照／錄影 | 在預覽畫面點按、輕壓、長按 Camera Control | 沒有任何照片或影片產生（到相簿確認） | ☐ Pass ☐ Fail |
| T9 | 捷徑名稱錯誤 | 名稱改成不存在的 `XYZ` → 觸發 | Shortcuts 顯示找不到捷徑；沒有其他副作用 | ☐ Pass ☐ Fail |

## 要記錄的觀察

- T3 從按下到捷徑執行的總時間：____ 秒
- 綠色相機指示燈亮了多久：____ 秒
- 有沒有被系統終止或閃退（到 設定 > 隱私權與安全性 > 分析與改進 > 分析資料 查看）：____
- 第 7 天：描述檔過期後 App 是否無法開啟（用來確認維護成本）：____

## 判定

- T1–T3、T5、T8 全部 Pass → **Go**（進入 Phase 1）
- T2 或 T3 Fail → **No-Go**，改用 Action Button 或 Back Tap
- 只有 T6 Fail → **Hold**，追蹤 FB21966835
- T4 要開備援開關 → 可以接受，但列入已知限制
