import AppTrackingTransparency
import Foundation
import UIKit
#if canImport(AdServices)
import AdServices
#endif

/// Gom các giá trị thật của app/thiết bị để dựng `CTLAppOpenValues` / `CTLResumeValues`.
/// Phần này của APP HOST (cần UIKit, ATT, AdServices): SDK không đọc những thứ này.
@MainActor
enum CTLAppEnvironment {

    /// Mã phiên: sinh khi app khởi động, giữ nguyên qua các lần resume trong cùng một lần chạy.
    static let sessionID = "sess_" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "_")

    static func openValues(launch: CTLDeviceIDStore.Resolution, deeplink: CTLDeepLink?) -> CTLAppOpenValues {
        CTLAppOpenValues(
            isFirstOpen: launch.isFirstOpen,
            isReinstall: launch.isReinstall,
            keychainInstallID: launch.deviceID,
            idfv: UIDevice.current.identifierForVendor?.uuidString ?? "",
            ifa: CTLHostIdentityStore.current.advertisingID,
            attStatus: Int(ATTrackingManager.trackingAuthorizationStatus.rawValue),
            screenScale: Double(UIScreen.main.scale),
            // Chuẩn hoá chữ thường như ví dụ của tài liệu: "vi-VN" → "vi-vn".
            languages: Locale.preferredLanguages.map { $0.lowercased() },
            adservicesToken: adServicesToken.value,
            // Đọc UIPasteboard làm hiện hộp thoại "Allow Paste" từ iOS 16, nên demo KHÔNG tự đọc. Nếu app của bạn
            // dùng luồng pasteboard attribution, hãy tự đọc đúng lúc và truyền mã click vào đây.
            pasteboardClickID: "",
            deeplink: deeplink
        )
    }

    static func resumeValues(
        launch: CTLDeviceIDStore.Resolution, backgroundMs: Int64?, deeplink: CTLDeepLink?
    ) -> CTLResumeValues {
        CTLResumeValues(
            sessionID: sessionID, keychainInstallID: launch.deviceID, backgroundDurationMs: backgroundMs, deeplink: deeplink)
    }

    // MARK: - AdServices token (Apple Search Ads attribution)

    /// Token chỉ lấy được trên máy thật (simulator: để rỗng). Lấy ngoài main thread vì API đồng bộ có thể chậm.
    final class TokenBox: @unchecked Sendable {
        private let lock = NSLock()
        private var token = ""
        var value: String { lock.withLock { token } }
        func set(_ newValue: String) { lock.withLock { token = newValue } }
    }
    nonisolated static let adServicesToken = TokenBox()

    static func prefetchAdServicesToken() {
        let box = adServicesToken
        guard ATTrackingManager.trackingAuthorizationStatus == .authorized else {
            box.set("")
            return
        }
        #if canImport(AdServices)
        Task.detached(priority: .utility) {
            if let token = try? AAAttribution.attributionToken() { box.set(token) }
        }
        #endif
    }
}
