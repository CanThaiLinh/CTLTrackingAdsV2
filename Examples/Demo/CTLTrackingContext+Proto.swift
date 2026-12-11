import CTLTrackingAdsV2
import Foundation

// PHẦN CODE CỦA APP HOST gắn với file proto (`AppInstall.proto` → `Generated/AppInstall.pb.swift`).
//
// SDK KHÔNG biết schema. Khi server gửi file proto mới:
//   1. Sinh lại file `.pb.swift` (`protoc --swift_out=. AppInstall.proto`).
//   2. Sửa ĐÚNG các file host này cho khớp proto mới: file này (điền context vào event/device context),
//      `CTLBatchBuilder.swift` (đóng gói batch) và `CTLSampleEvents.swift` (các event cụ thể).
//   3. Nếu đổi proto theo cách KHÔNG tương thích (đổi số tag/kiểu), tăng `CTLProtoSchema.version`.
// SDK (CTLTrackingAdsV2) không phải đổi gì.

/// Phiên bản proto mà app host đang dùng. Truyền cho `CTLTrackingConfig.schemaVersion`.
/// Event lưu trong database từ bản app cũ mang phiên bản cũ; `CTLBatchBuilder` nhận ra và xử lý riêng.
enum CTLProtoSchema {
    /// 1 = `AppNews.proto` (đã bỏ). 2 = `AppInstall.proto` (LogBatch / DeviceContext / TrackingEvent).
    static let version = 2
}

/// Thông tin do CHÍNH app host quản lý (SDK không biết): người dùng đăng nhập và IDFA.
/// Giá trị được chụp tại thời điểm gọi `track` (trước khi vào closure) nên event luôn mang đúng user/IDFA lúc phát sinh.
struct CTLHostIdentity: Sendable, Equatable {
    /// Rỗng khi chưa đăng nhập.
    var userID = ""
    /// IDFA. Rỗng khi người dùng từ chối ATT.
    var advertisingID = ""
    /// `true` khi người dùng tắt theo dõi quảng cáo. iOS: chỉ `false` khi ATT = authorized.
    var limitAdTracking = true
}

/// Nơi app host giữ `CTLHostIdentity` hiện tại. Thread-safe.
enum CTLHostIdentityStore {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var value = CTLHostIdentity()

    static var current: CTLHostIdentity { lock.withLock { value } }

    static func update(_ change: (inout CTLHostIdentity) -> Void) {
        lock.withLock { change(&value) }
    }
}

extension CTLDeviceContext {
    /// Điền thông tin thiết bị/app do SDK cung cấp (`CTLTrackingContext`) và định danh do app host quản lý.
    init(_ context: CTLTrackingContext, identity: CTLHostIdentity) {
        self.init()
        deviceID = context.deviceID ?? ""
        advertisingID = identity.advertisingID
        limitAdTracking = identity.limitAdTracking
        userID = identity.userID
        appID = context.appID
        appVersion = context.appVersion
        sdkVersion = context.sdkVersion
        osType = UInt32(clamping: context.osType)
        osVersion = context.osVersion
        manufacturer = context.manufacturer
        deviceModel = context.deviceModel
        deviceName = context.deviceName
        screenWidth = UInt32(clamping: context.screenWidth)
        screenHeight = UInt32(clamping: context.screenHeight)
        isVirtual = context.isVirtual
        language = context.language
        timezone = context.timezone
        carrier = context.carrier ?? ""
        deviceBuildNumber = context.deviceBuildNumber
    }
}

extension CTLTrackingEvent {
    /// Điền các trường cốt lõi do SDK/host biết: UUID, thời điểm add event, mạng, IP.
    ///
    /// `event_uuid` sinh MỘT lần ở đây; payload được SDK lưu nguyên byte nên retry luôn gửi lại đúng UUID.
    /// Chỉ điền khi đang để trống để event nào tự đặt sẵn (ví dụ `localIp`) vẫn được ưu tiên.
    mutating func applyCTLContext(_ context: CTLTrackingContext) {
        if eventUuid.isEmpty { eventUuid = UUID().uuidString }
        // Thời điểm add event: bắt buộc điền để server nhận đúng thời gian phát sinh, kể cả khi event phải gửi lại.
        clientTimeMs = context.timestamp
        networkStatus = UInt32(clamping: context.networkStatus)
        if localIp.isEmpty, let ip = context.ip { localIp = ip }
    }
}

/// Dựng `CTLTrackedEvent` (payload + context) từ một `CTLTrackingEvent` và context SDK cung cấp.
func ctlMakeTrackedEvent(
    _ event: CTLTrackingEvent,
    context: CTLTrackingContext,
    identity: CTLHostIdentity
) throws -> CTLTrackedEvent {
    var event = event
    event.applyCTLContext(context)
    return CTLTrackedEvent(
        payload: try event.serializedData(),
        context: try CTLDeviceContext(context, identity: identity).serializedData()
    )
}
