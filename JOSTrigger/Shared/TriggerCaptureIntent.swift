import AppIntents
import LockedCameraCapture

/// CameraCaptureIntent 是系統辨識「此 App 提供相機體驗」的入口之一。
/// 必須同時編進 App target 與 Capture Extension target（Shared 資料夾兩邊都有）。
/// 本 PoC 不傳遞任何資料，AppContext 為空結構。
struct TriggerCaptureIntent: CameraCaptureIntent {
    struct Context: Codable, Sendable {}
    typealias AppContext = Context

    static let title: LocalizedStringResource = "JOS Trigger"
    static let description = IntentDescription("從 Camera Control 啟動 JOS Trigger，並執行指定的 Apple Shortcut。")

    @MainActor
    func perform() async throws -> some IntentResult {
        // 在 App 行程內被執行時，標記「這次啟動來自相機入口」。
        // 是否在解鎖狀態按 Camera Control 時被呼叫，需真機驗證（Checklist T4）。
        TriggerSignal.markPending(source: "CameraCaptureIntent")
        return .result()
    }
}

/// 極簡跨入口訊號。只存在於單一行程的 UserDefaults；
/// Capture Extension 無法寫入 App 的容器（Apple 文件明載），因此 Extension 端不依賴它。
enum TriggerSignal {
    static let key = "jos.trigger.pending"
    static let sourceKey = "jos.trigger.source"

    static func markPending(source: String) {
        UserDefaults.standard.set(true, forKey: key)
        UserDefaults.standard.set(source, forKey: sourceKey)
    }

    /// 取出並清除；回傳觸發來源（nil 代表沒有待處理觸發）。
    static func consume() -> String? {
        guard UserDefaults.standard.bool(forKey: key) else { return nil }
        UserDefaults.standard.set(false, forKey: key)
        return UserDefaults.standard.string(forKey: sourceKey) ?? "unknown"
    }
}
