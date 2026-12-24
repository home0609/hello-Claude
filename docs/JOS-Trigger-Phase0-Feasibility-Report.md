# JOS Trigger — Phase 0 可行性報告

- 日期：2026-12-16
- 範圍：用 Apple 公開 API，讓 iPhone 的 Camera Control 按鍵啟動一個指定名稱的 Apple Shortcut
- 參考：Dual Actions（只參考功能概念，沒有使用它的程式碼、品牌或介面）
- 執行環境限制：這次研究在 Linux 雲端環境進行，**沒有 Xcode，也沒有真機**。程式碼**還沒編譯過**，所有「行為」結論都要靠真機 Checklist 確認。

---

## 1. 結論（Go / No-Go）

**建議：Conditional Go。可以進入 Phase 1 真機驗證，花約 1–2 小時，費用 0 元。目前還不應投入正式開發。**

| 判斷 | 依據 |
|---|---|
| 技術路徑存在 | 只用公開 API（LockedCameraCapture + CameraCaptureIntent + `shortcuts://` URL scheme）就能組出「按下 Camera Control → 開啟 App → 執行捷徑」。Dual Actions 已上架，代表這種用法能通過 App Review（推論）。 |
| 沒有付費 blocker | 不需要特殊 entitlement。Apple DTS 已確認 locked-camera-capture 不是受限權限。免費 Personal Team 理論上就夠用。 |
| 鎖定狀態一定要解鎖 | 這是 iOS 的安全設計，不能繞過，也不應該繞過：鎖定時按下按鍵，一定要先通過 Face ID 或密碼，捷徑才會執行。 |
| 相機一定會啟動 | Extension 必須顯示「作用中的相機畫面」，否則系統會終止它。綠色相機指示燈會亮。這點與 Governance 的關係見 §5。 |
| 最大風險 | ① iOS 26 之後有「openApplication 之後 framework 狀態異常」的回報，Apple 尚未回應；② 解鎖狀態下 App 能否知道「這次是 Camera Control 啟動的」還沒確認；③ 公司管理（Intune）的 iPhone 可能不允許側載。 |

**一句話：** 做得出來，但體驗是「按鍵 → Face ID → 跳到捷徑」，不會是「按下就無聲執行」。真正要決定的問題是：這個體驗比 Action Button 或背面輕點（Back Tap）好多少，值不值得每 7 天重簽一次。

---

## 2. 事實與推論分級

### 已確認事實（Apple 官方文件或 Apple 工程師公開回覆）

1. LockedCameraCapture 支援 iOS 18.0 以上。核心型別包括 `LockedCameraCaptureExtension`、`LockedCameraCaptureUIScene`、`LockedCameraCaptureSession`、`NSUserActivityTypeLockedCameraCapture`。
2. Apple Frameworks Engineer 的說法：「Camera Control 的設計目的就是啟動 Locked Capture Extension。只有在 Extension 無法啟動，或裝置已解鎖時，才會改為啟動 App。」
3. 文件原文：沒有作用中、並以 `AVCaptureEventInteraction` 處理硬體按鍵的相機畫面，或尚未取得相機權限時，「The app extension terminates shortly after launch」。
4. 在 Extension 裡呼叫 `LockedCameraCaptureSession.openApplication(for:)` 可以開啟主 App。如果裝置還沒解鎖，系統會先要求驗證。驗證失敗時會拋出 `ApplicationLaunchError`。
5. Extension 執行時不能連網，也不能讀寫 App Group 的共用容器；被暫停時，它自己的容器會被清空。
6. Extension 的相機權限是從主 App 繼承來的。如果還沒授權，系統會要求解鎖並開啟 App，由 App 來詢問權限。
7. 主 App 和 Extension 的 Info.plist 都要有 `NSCameraUsageDescription`。Extension point 是 `com.apple.securecapture`。
8. Apple DTS（2026 年 2 月）說明：`com.apple.developer.locked-camera-capture`「不是受限權限，這個 entitlement 並不存在」，問題出在設定。
9. 已知問題：iOS 26 起有開發者回報，呼叫 `openApplication(for:)` 之後，從鎖定畫面再次啟動 Extension 會失敗（FB21966835）。到 2026 年 9 月仍沒有 Apple 回覆。
10. iOS 27.3：從 2026 年 11 月起進入 beta，到 12/1 已推出 beta 3。**今天（12/16）還沒查到正式版的發布紀錄。**

### 高可信推論

- 只要 App 內有 Locked Capture Extension，就會出現在「設定 > 相機 > 相機控制 > 啟動相機」的清單裡。Halide、Kino 等 App 的表現符合這個推論，但這次讀到的 Apple 文件**沒有明文寫出清單的條件** → Checklist T2 要驗證。
- iOS 27.x 沿用 iOS 18 的 API，因為文件沒有標示 deprecated。但 iOS 26 的回報顯示行為可能已經改變 → 一定要用真機在 iOS 27.3 上驗證。
- 免費 Personal Team 可以簽 ExtensionKit 類型的 Extension，因為不需要任何受限 capability；這個 PoC 也刻意**不使用 App Group**。

### 一般推論或待驗證

- 解鎖狀態下按 Camera Control 時，系統是否會在 App 行程裡執行 `CameraCaptureIntent.perform()`，讓 App 知道是 Camera Control 啟動的？還沒確認。程式準備了備援：「進入前景就執行」的開關（T4）。
- 用 `UIImagePickerController` 只顯示預覽（隱藏快門），能否滿足「作用中相機畫面」的條件？論壇有人回報這樣可以避免被終止 → T3。

---

## 3. 架構（最小 PoC）

```
[Camera Control 按下]
   │
   ├─ 鎖定狀態 ──► Capture Extension（相機預覽，無快門）
   │                 └─ openApplication(for: NSUserActivity)
   │                      └─ 系統要求 Face ID／密碼（不繞過）
   │                           └─ 主 App onContinueUserActivity
   │                                └─ 開啟 shortcuts://run-shortcut?name=<名稱>
   │
   └─ 解鎖狀態 ──► 系統直接開啟主 App
                     └─ (CameraCaptureIntent.perform?) → 前景時執行捷徑
                     └─ 備援：「每次進入前景都執行」開關（預設關閉）
```

專案位置：`JOSTrigger/`
- `project.yml`：XcodeGen 規格，負責產生 `.xcodeproj`
- `App/JOSTriggerApp.swift`：設定捷徑名稱、檢查相機權限、接收觸發、開啟 Shortcuts
- `CaptureExtension/JOSTriggerCaptureExtension.swift`：只顯示預覽，並立即交給主 App
- `Shared/TriggerCaptureIntent.swift`：CameraCaptureIntent，兩個 target 都會編入

### 在 Mac 上建置

```bash
brew install xcodegen
```
```bash
cd JOSTrigger && xcodegen generate && open JOSTrigger.xcodeproj
```
在 Xcode 裡，把兩個 target 的 Team 都設為 Personal Team，並把 `PRODUCT_BUNDLE_PREFIX` 改成獨一無二的值，然後執行到真機。

如果 XcodeGen 產生的 Extension 有問題，可以手動建立：在 Xcode 新增 App 專案，再加入 target「Locked Camera Capture Extension」（Xcode 16 以上內建這個範本），然後把上面三個 Swift 檔放進對應的 target（`Shared` 兩個 target 都要勾選）。

---

## 4. 簽署、權限與 Personal Team 評估

| 項目 | 需求 | 免費 Personal Team |
|---|---|---|
| App + ExtensionKit Extension | 標準簽署 | ✅ 支援（推論） |
| 特殊 entitlement | 不需要（Apple DTS 確認） | ✅ |
| App Group | 不需要（Extension 本來就不能用） | ✅ 不受影響 |
| 相機權限 | `NSCameraUsageDescription`，兩個 target 都要 | ✅ |
| 描述檔效期 | — | ⚠️ **7 天**到期，到期要用 Xcode 重新安裝 |
| 安裝數量 | — | ⚠️ 每台裝置最多 3 個免費簽署的 App；每 7 天最多 10 個 App ID |
| 裝置設定 | 開發者模式（Developer Mode）＋信任開發者 | ⚠️ MDM 可能禁止 |
| Xcode 版本 | 要能部署到 iOS 27.3 | ⚠️ 需要支援 iOS 27.3 的 Xcode 27.x（beta 裝置就需要 beta Xcode） |

**結論：Phase 0 和 Phase 1 不需要購買 Apple Developer Program。** 只有在以下情況才需要考慮付費（USD 99/年，需 Joseph 核准）：受不了每 7 天重簽、要用 TestFlight 給別人用，或要上架。

---

## 5. Governance 對照

| 規範 | 狀態 | 說明 |
|---|---|---|
| 只用公開 API | ✅ | 全部是公開 SDK 與官方 URL scheme |
| 不繞過 iOS 安全機制 | ✅ | 鎖定狀態一律走系統的 Face ID／密碼流程 |
| 不拍照、不錄影、不儲存影像 | ✅（DR-01） | 沒有快門，從不呼叫 `takePicture()`，不寫入任何檔案。系統要求的相機預覽已經由 Joseph 核准為可接受（見 §9 DR-01）。 |
| 不建立外部伺服器、不傳送資料 | ✅ | 沒有任何網路程式碼；Extension 也被系統禁止連網 |
| 不修改既有捷徑 | ✅ | 只透過 `run-shortcut` 執行，不建立也不修改 |
| 不碰公司資料或 Intune | ✅（程式面）⚠️（裝置面） | 如果測試機是 Intune 管理的公司 iPhone，**不要**為了測試去改 MDM 設定，請改用個人裝置 |
| 不購買會員 | ✅ | Personal Team 就夠 |

---

## 6. 已知限制與維護成本

**使用體驗上的限制**
1. 鎖定時一定要先 Face ID，而且畫面會切換三次：相機預覽 → 主 App → Shortcuts App。
2. 捷徑是由 Shortcuts App 在前景開啟後執行，不是背景無聲執行。
3. Camera Control 只能綁定一個 App。設定之後，按下按鍵就不會再開啟原生相機（要從鎖定畫面或控制中心開相機）。
4. 捷徑名稱必須完全一致；捷徑改名後，App 裡的名稱也要跟著改。

**技術風險**
5. iOS 26 以後的 `openApplication` 狀態異常（FB21966835）可能導致「第二次按就沒有反應」，要等 Apple 修正。
6. 解鎖狀態下能否辨識觸發來源還不確定；如果不行，只能開啟備援開關，副作用是每次手動開啟 App 也會執行捷徑。

**維護成本（Personal Team）**
7. 每 7 天要接上 Mac 用 Xcode 重新安裝一次（每次約 5 分鐘），約等於每年 4–5 小時。
8. 每次 iOS 大改版（x.0）都要重新跑一次 Checklist；beta 系統還要配 beta Xcode。
9. Apple 文件把這個框架定位為「相機體驗」用途。如果之後收緊規則（例如偵測沒有拍攝行為），這種用法可能失效。目前**沒有證據**顯示會這樣做，但屬於結構性風險。

---

## 7. 不同觀點（降低盲點）

- **使用者／第一線觀點：** Action Button 加上「執行捷徑」本來就是 iOS 原生功能，零維護、不用解鎖跳轉。如果 Action Button 已經空著，JOS Trigger 的邊際價值可能很低。**建議在 Phase 1 之前先問一個問題：為什麼一定要用 Camera Control？**
- **專案負責人觀點：** 第 7 點的維護成本是長期稅，開發只是一次性成本，小心 Planning Fallacy。
- **偏誤提醒：** 「Dual Actions 做得到，所以我們也行」屬於 Availability Bias。它是用付費帳號上架的 App，而我們的條件（Personal Team、iOS 27.3、可能是受管裝置）不同。

---

## 8. 建議的下一步

1. ~~(a) 開啟相機預覽是否符合規範~~ → 已核准（DR-01）；~~(b) 測試機~~ → 個人 iPhone（DR-02）。
2. 在 Mac 上建置，依照 `docs/JOS-Trigger-Phase0-Device-Test-Checklist.md` 跑 T1–T9，目標 60 分鐘以內。
3. 根據結果決定：
   - T2、T3、T5 都通過 → Go，進入 Phase 1：體驗優化，並評估付費帳號。
   - T2 或 T3 失敗 → **No-Go**，改用 Action Button 或 Back Tap。
   - 只有 T6（重複觸發）失敗 → 暫緩，等 iOS 修正，並追蹤 FB21966835。

---

## 9. Decision Record

### DR-01 — 相機預覽視為符合 Governance
- 日期：2026-12-23
- 決策者：Joseph
- 背景：Locked Capture Extension 必須顯示作用中的相機畫面，否則會被系統終止。
- 決策：允許「只預覽」：按下按鍵時鏡頭會短暫開啟，綠燈會亮。
- 邊界（仍然有效）：不提供快門 UI，不呼叫拍照或錄影 API，不寫入影像，Extension 不連網。
- 驗證方式：Checklist T8。相簿沒有新增任何項目，Extension 的程式碼裡也沒有 `takePicture`、`startVideoCapture` 或任何檔案寫入。
- 重新檢視的條件：如果之後要加入任何影像處理，或 Apple 要求必須實際拍攝，就要重新決策。

### DR-02 — 測試機使用個人 iPhone
- 日期：2026-12-24
- 決策者：Joseph
- 決策：Phase 0 與 Phase 1 的真機測試只在個人 iPhone 上進行。不使用 Intune 管理的公司裝置，也不修改任何 MDM 設定。
- 影響：開發者模式與 Personal Team 側載不受 MDM 限制；在 Apple ID 下使用免費簽署也不會碰到公司資料。

---

## Sources

- [LockedCameraCapture framework](https://developer.apple.com/documentation/lockedcameracapture)
- [LockedCameraCaptureSession](https://developer.apple.com/documentation/lockedcameracapture/lockedcameracapturesession)
- [Creating a camera experience for the Lock Screen](https://developer.apple.com/documentation/LockedCameraCapture/Creating-a-camera-experience-for-the-Lock-Screen)
- [WWDC24 — Build a great Lock Screen camera capture experience](https://developer.apple.com/wwdc24/10204)
- [Forum: Launching an app with Camera Control](https://developer.apple.com/forums/thread/764148)
- [Forum: locked-camera-capture entitlement (DTS)](https://developer.apple.com/forums/thread/815656)
- [Forum: LockedCameraCaptureManager unusable since iOS 26](https://developer.apple.com/forums/thread/822735)
- [Forum: Is a Locked Capture Extension allowed to just "open the app"?](https://developer.apple.com/forums/thread/793365)（讀取時遇到 429，內容未確認）
- [Apple Developer Releases — iOS 27.3 beta](https://developer.apple.com/news/releases/release-20261130f/)
- [MacRumors — First iOS 27.3 beta](https://macrumors.com/2026/11/03/apple-seeds-first-ios-27-3-beta)
