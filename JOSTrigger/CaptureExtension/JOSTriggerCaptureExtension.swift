import ExtensionKit
import LockedCameraCapture
import SwiftUI
import UIKit

/// Locked Camera Capture Extension（extension point: com.apple.securecapture）。
/// 鎖定狀態下按 Camera Control 時，系統啟動的是這個 Extension，而不是主 App。
///
/// 設計原則（Governance）：
/// - 只顯示相機「預覽」以滿足系統要求（沒有作用中的相機畫面，Extension 會被系統終止），
///   不提供快門、不拍照、不錄影、不寫檔。
/// - 立即呼叫 openApplication(for:)：系統會要求 Face ID / 密碼解鎖，再開啟主 App。
///   不繞過任何驗證。
@main
struct JOSTriggerCaptureExtension: LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            HandoffView(session: session)
        }
    }
}

struct HandoffView: View {
    let session: LockedCameraCaptureSession
    @State private var status = "正在請求解鎖並開啟 JOS Trigger…"
    @State private var attempted = false

    var body: some View {
        ZStack(alignment: .bottom) {
            PreviewOnlyCamera()
                .ignoresSafeArea()

            VStack(spacing: 12) {
                Text(status)
                    .font(.footnote)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                Button("解鎖並執行捷徑") { Task { await handoff() } }
                    .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
            .padding()
        }
        .task {
            guard !attempted else { return }
            attempted = true
            await handoff()
        }
    }

    @MainActor
    private func handoff() async {
        let activity = NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)
        do {
            try await session.openApplication(for: activity)
            status = "已交給主 App。"
        } catch {
            // 最常見原因：使用者取消或驗證失敗（ApplicationLaunchError）。
            status = "未能開啟主 App：\(error.localizedDescription)\n可再按一次按鈕重試。"
        }
    }
}

/// 用 UIImagePickerController 提供「作用中的相機畫面」。
/// 它內建 AVCaptureEventInteraction 支援，是滿足系統存活條件的最小實作。
/// showsCameraControls = false → 沒有快門 UI；本程式也從不呼叫 takePicture()。
struct PreviewOnlyCamera: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
            picker.showsCameraControls = false
        }
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
}
