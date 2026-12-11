import SwiftUI

@main
struct CTLDemoApp: App {
    @StateObject private var model = CTLDemoViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            CTLContentView(model: model)
                // Khởi động: hỏi Keychain (first open?), gửi app_open, tự start SDK, hoặc chạy kịch bản tự động.
                .task { model.bootstrap() }
                // Deep link (ctldemo://…). SwiftUI cũng báo universal link qua đây; tracker bỏ bản trùng.
                .onOpenURL { model.handleIncomingURL($0) }
                // Universal link (https://…) khi app đã cấu hình Associated Domains.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    if let url = activity.webpageURL { model.handleIncomingURL(url) }
                }
                .onChange(of: scenePhase) { _, phase in model.scenePhaseChanged(phase) }
        }
    }
}
