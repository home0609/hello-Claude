import AVFoundation
import LockedCameraCapture
import SwiftUI

@main
struct JOSTriggerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("shortcutName") private var shortcutName = ""
    @AppStorage("runOnForeground") private var runOnForeground = false
    @State private var log: [String] = []

    var body: some Scene {
        WindowGroup {
            SettingsView(shortcutName: $shortcutName,
                         runOnForeground: $runOnForeground,
                         log: log)
                // 路徑 A：鎖定狀態 → Extension → openApplication(for:) 帶入此 activity
                .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { _ in
                    fire(source: "LockedCameraCapture handoff")
                }
                .onChange(of: scenePhase) { _, phase in
                    guard phase == .active else { return }
                    // 路徑 B：解鎖狀態 → 系統直接啟動 App，可能伴隨 CameraCaptureIntent.perform()
                    if let source = TriggerSignal.consume() {
                        fire(source: source)
                    } else if runOnForeground {
                        // 路徑 C（備援，預設關閉）：只要 App 進入前景就執行。
                        fire(source: "Foreground fallback")
                    }
                }
        }
    }

    @MainActor
    private func fire(source: String) {
        // 防止 handoff 與 intent 兩條路徑在同一次按壓中重複執行捷徑
        guard Date.now.timeIntervalSince(FireGate.last) > 3 else { return }
        FireGate.last = .now
        let stamp = Date.now.formatted(date: .omitted, time: .standard)
        guard let url = ShortcutLauncher.url(for: shortcutName) else {
            log.insert("\(stamp) [\(source)] 未設定捷徑名稱，略過", at: 0)
            return
        }
        UIApplication.shared.open(url) { ok in
            log.insert("\(stamp) [\(source)] 開啟 Shortcuts：\(ok ? "成功" : "失敗")", at: 0)
        }
    }
}

@MainActor
enum FireGate {
    static var last = Date.distantPast
}

enum ShortcutLauncher {
    /// 官方 URL scheme：shortcuts://run-shortcut?name=<名稱>
    /// 只「執行」既有捷徑，不建立、不修改。
    static func url(for name: String) -> URL? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var c = URLComponents()
        c.scheme = "shortcuts"
        c.host = "run-shortcut"
        c.queryItems = [URLQueryItem(name: "name", value: trimmed)]
        return c.url
    }
}

struct SettingsView: View {
    @Binding var shortcutName: String
    @Binding var runOnForeground: Bool
    let log: [String]
    @State private var cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        NavigationStack {
            Form {
                Section("要執行的 Apple Shortcut") {
                    TextField("捷徑名稱（需與捷徑 App 完全相同）", text: $shortcutName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("立即測試執行") {
                        if let url = ShortcutLauncher.url(for: shortcutName) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .disabled(shortcutName.trimmingCharacters(in: .whitespaces).isEmpty)
                }

                Section {
                    LabeledContent("相機權限", value: label(for: cameraStatus))
                    if cameraStatus == .notDetermined {
                        Button("要求相機權限") {
                            Task {
                                _ = await AVCaptureDevice.requestAccess(for: .video)
                                cameraStatus = AVCaptureDevice.authorizationStatus(for: .video)
                            }
                        }
                    }
                } header: {
                    Text("系統條件")
                } footer: {
                    Text("未授權相機時，系統不會啟動鎖定畫面 Extension，而是改為要求解鎖並開啟 App。本 App 不拍照、不錄影、不儲存影像。")
                }

                Section {
                    Toggle("每次進入前景都執行（備援）", isOn: $runOnForeground)
                } footer: {
                    Text("僅在真機測試發現『解鎖狀態下無法辨識 Camera Control 啟動』時開啟。")
                }

                Section("觸發紀錄（僅存在記憶體）") {
                    if log.isEmpty { Text("尚無").foregroundStyle(.secondary) }
                    ForEach(log, id: \.self) { Text($0).font(.caption.monospaced()) }
                }
            }
            .navigationTitle("JOS Trigger")
        }
    }

    private func label(for s: AVAuthorizationStatus) -> String {
        switch s {
        case .authorized: "已允許"
        case .denied: "已拒絕（請至設定開啟）"
        case .restricted: "受限制（可能為 MDM 管理）"
        case .notDetermined: "尚未詢問"
        @unknown default: "未知"
        }
    }
}
