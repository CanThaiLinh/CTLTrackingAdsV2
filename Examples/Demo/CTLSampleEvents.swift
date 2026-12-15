import CTLTrackingAdsV2
import Foundation
import SwiftProtobuf

// CÁC EVENT MẪU cho app host (Install Guide, mục "Event mẫu").
//
// - `CTLTrackingEvent` / `CTLDeviceContext` nằm trong `AppInstall.pb.swift`.
//   `ctlMakeTrackedEvent` và `applyCTLContext(_:)` nằm trong `CTLTrackingContext+Proto.swift`.
// - Mã `event_id` / `log_type` do team data quy định. Các số dưới
//   đây chỉ là VÍ DỤ, hãy thay bằng mã thật.
// - Mỗi event có 2 hàm: `make…` (thuần: dựng từ context + identity, dễ test) và `track…` (gọi SDK).
// - User/IDFA là của app host: `track…` chụp `CTLHostIdentityStore.current` NGAY lúc gọi (trước khi vào closure chạy trên
//   queue của SDK) để event mang đúng user lúc phát sinh. Đổi user thì SDK tự tách batch.

/// Mã `event_id` ví dụ. THAY bằng mã thật.
enum CTLSampleEventID: UInt32 {
    // 1 = app_open, 12 = resume_app.
    case appOpen = 1
    case resumeApp = 12
    // Các mã còn lại chỉ là ví dụ
    case pageView = 3        // view_post
    case flipTopic = 11
    case error = 13
    case login = 3004        // login_success
    case logout = 3005
    case adImpression = 20
    case adClick = 21
    case apiError = 29
    case videoPlay = 30
}

/// Mã `log_type` ví dụ (theo comment trong proto).
enum CTLSampleLogType: UInt32 {
    case appBehavior = 1
    case ad = 2
    case video = 3
    case error = 4
}

enum CTLSampleEvents {

    // MARK: - Dựng event dùng chung

    private static func build(
        _ id: CTLSampleEventID,
        _ logType: CTLSampleLogType,
        _ context: CTLTrackingContext,
        _ identity: CTLHostIdentity,
        sign: Bool = false,
        _ fill: (inout CTLTrackingEvent) -> Void = { _ in }
    ) throws -> CTLTrackedEvent {
        var event = CTLTrackingEvent()
        event.eventID = id.rawValue
        event.logType = logType.rawValue
        fill(&event)
        return try ctlMakeTrackedEvent(event, context: context, identity: identity, sign: sign)
    }

    // MARK: - 1. Mở app (event_id 1, log_type 1) và 1b. Resume app (event_id 12)

    /// `app_open`: thông số nằm hết trong `extra` (xem `CTLAppOpenValues`). Priority HIGH: gửi ngay.
    static func makeAppOpen(
        _ values: CTLAppOpenValues, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.appOpen, .appBehavior, context, identity, sign: true) {
            $0.extra = [
                "isFirstOpen": String(values.isFirstOpen),
                "isReinstall": String(values.isReinstall),
                "keychainInstallId": values.keychainInstallID,
                "idfv": values.idfv,
                "ifa": values.ifa,
                "attStatus": String(values.attStatus),
                "screenScale": String(values.screenScale),
                "languages": values.languages.joined(separator: ","),
                "adservicesToken": values.attStatus == CTLAppOpenValues.attAuthorized ? values.adservicesToken : "",
                "pasteboardClickId": values.pasteboardClickID,
            ].merging(CTLDeepLink.extras(for: values.deeplink)) { _, new in new }
        }
    }

    /// `resume_app`: app từ nền về tiền cảnh. Priority MEDIUM (gom lô); kèm deeplink thì gửi sớm.
    static func makeResumeApp(
        _ values: CTLResumeValues, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.resumeApp, .appBehavior, context, identity) {
            var extra = [
                "sessionId": values.sessionID,
                "keychainInstallId": values.keychainInstallID,
            ]
            if let duration = values.backgroundDurationMs { extra["backgroundDurationMs"] = String(duration) }
            $0.extra = extra.merging(CTLDeepLink.extras(for: values.deeplink)) { _, new in new }
        }
    }

    static func trackAppOpen(_ values: CTLAppOpenValues) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track(isForceSend: true) { try makeAppOpen(values, $0, identity) }
    }

    static func trackResumeApp(_ values: CTLResumeValues) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track(isForceSend: values.deeplink != nil) { try makeResumeApp(values, $0, identity) }
    }

    // MARK: - 2. Xem trang / bài viết

    static func makePageView(
        pageID: String, postID: String, categoryID: String? = nil, boxID: String? = nil, referer: String? = nil,
        _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.pageView, .appBehavior, context, identity) {
            $0.content.pageID = pageID
            $0.content.postID = postID
            if let categoryID { $0.content.categoryID = categoryID }
            if let boxID { $0.content.boxID = boxID }
            if let referer { $0.content.referer = referer }
        }
    }

    static func trackPageView(
        pageID: String, postID: String, categoryID: String? = nil, boxID: String? = nil, referer: String? = nil
    ) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track {
            try makePageView(pageID: pageID, postID: postID, categoryID: categoryID, boxID: boxID, referer: referer, $0, identity)
        }
    }

    // MARK: - 3. Lật chủ đề (ghi thêm thông số vào `extra`)

    static func makeFlipTopic(
        itemID: String, pageID: String, durationMs: Int64, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.flipTopic, .appBehavior, context, identity) {
            $0.content.itemID = itemID
            $0.content.pageID = pageID
            $0.extra["duration_ms"] = String(durationMs)
        }
    }

    static func trackFlipTopic(itemID: String, pageID: String, durationMs: Int64) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track { try makeFlipTopic(itemID: itemID, pageID: pageID, durationMs: durationMs, $0, identity) }
    }

    // MARK: - 4. Xem video

    static func makeVideoPlay(
        videoID: String, videoPlayID: String, positionMs: Int32, durationMs: Int64,
        _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.videoPlay, .video, context, identity) {
            $0.video.videoID = videoID
            $0.video.videoPlayID = videoPlayID
            $0.video.videoTimestamp = positionMs     // vị trí đang phát (ms)
            $0.video.duration = durationMs
        }
    }

    static func trackVideoPlay(videoID: String, videoPlayID: String, positionMs: Int32, durationMs: Int64) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track {
            try makeVideoPlay(videoID: videoID, videoPlayID: videoPlayID, positionMs: positionMs, durationMs: durationMs, $0, identity)
        }
    }

    // MARK: - 5 & 6. Quảng cáo hiển thị / nhấn

    /// Đơn vị tiền mặc định đi kèm `price_micros` (spec: `price_micros` luôn kèm `currency`).
    static let defaultCurrency = "VND"

    /// `price_micros` = giá thực × 1.000.000 (VD 1500 VND → 1_500_000_000), luôn gửi kèm `currency`.
    private static func fillAd(
        _ event: inout CTLTrackingEvent, requestID: String, bannerID: String, campaignID: String, zoneID: Int64,
        dspID: String, priceMicros: Int64
    ) {
        event.ad.requestID = requestID            // CÙNG giá trị cho chuỗi Request → Impression → Click
        event.ad.bannerID = bannerID
        event.ad.campaignID = campaignID
        event.ad.zoneID = zoneID
        event.ad.dspID = dspID
        event.ad.priceMicros = priceMicros
        if priceMicros != 0 { event.ad.currency = defaultCurrency }
    }

    /// `ad_viewability` hợp lệ: số hữu hạn trong 0.0 → 1.0. NaN/Inf làm server trả 500 cho CẢ batch, nên quy về 0;
    /// giá trị ngoài khoảng được kẹp vào khoảng.
    static func sanitizedViewability(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    static func makeAdImpression(
        requestID: String, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, priceMicros: Int64 = 0,
        viewability: Double = 1.0, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.adImpression, .ad, context, identity) {
            fillAd(&$0, requestID: requestID, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, priceMicros: priceMicros)
            $0.ad.adsTimestampMs = context.timestamp     // thời điểm quảng cáo hiển thị
            $0.ad.adViewability = sanitizedViewability(viewability)
        }
    }

    static func makeAdClick(
        requestID: String, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, priceMicros: Int64 = 0,
        _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.adClick, .ad, context, identity) {
            fillAd(&$0, requestID: requestID, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, priceMicros: priceMicros)
        }
    }

    static func trackAdImpression(
        requestID: String, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, priceMicros: Int64 = 0,
        viewability: Double = 1.0
    ) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track {
            try makeAdImpression(
                requestID: requestID, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID,
                priceMicros: priceMicros, viewability: viewability, $0, identity)
        }
    }

    static func trackAdClick(
        requestID: String, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, priceMicros: Int64 = 0
    ) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track {
            try makeAdClick(
                requestID: requestID, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID,
                priceMicros: priceMicros, $0, identity)
        }
    }

    // MARK: - 7. Lỗi (event_id 13: stacktrace) và 7b. Lỗi API (event_id 29: request / response)
    //
    // Spec: các trường văn bản dài của event lỗi (`stacktrace`, `request`, `response`) cắt tối đa 4 KB mỗi trường để một
    // event không làm rớt cả `LogBatch`. SDK không biết schema nên app host tự cắt bằng `CTLPayloadLimit.truncate`.
    // Proto chưa có field riêng: tạm đặt vào `extra` (tên key là ví dụ, thay bằng key team data quy định).

    static func makeError(
        code: Int32, message: String, stacktrace: String = "", _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.error, .error, context, identity) {
            $0.video.errorCode = code
            $0.extra["message"] = CTLPayloadLimit.truncate(message)
            if !stacktrace.isEmpty { $0.extra["stacktrace"] = CTLPayloadLimit.truncate(stacktrace) }
        }
    }

    /// `stacktrace` nên chụp sẵn ở nơi phát sinh lỗi (VD `Thread.callStackSymbols.joined(separator: "\n")`).
    static func trackError(code: Int32, message: String, stacktrace: String = "") {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track { try makeError(code: code, message: message, stacktrace: stacktrace, $0, identity) }
    }

    static func makeAPIError(
        code: Int32, request: String, response: String, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.apiError, .error, context, identity) {
            $0.video.errorCode = code
            $0.extra["request"] = CTLPayloadLimit.truncate(request)
            $0.extra["response"] = CTLPayloadLimit.truncate(response)
        }
    }

    /// Lỗi khi gọi API của app: `request` / `response` là bản text (URL, header, body…) do app host tự dựng.
    static func trackAPIError(code: Int32, request: String, response: String) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track { try makeAPIError(code: code, request: request, response: response, $0, identity) }
    }

    // MARK: - 8. Đăng nhập / đăng xuất (đổi user → gửi ngay)

    /// `login_success` (3004): mang context của user MỚI, có chữ ký `extra["sig"]` (spec 2.5).
    static func makeLogin(_ context: CTLTrackingContext, _ identity: CTLHostIdentity) throws -> CTLTrackedEvent {
        try build(.login, .appBehavior, context, identity, sign: true)
    }

    /// `logout` (3005): mang `user_id` rỗng. Spec không yêu cầu chữ ký cho event này.
    static func makeLogout(_ context: CTLTrackingContext, _ identity: CTLHostIdentity) throws -> CTLTrackedEvent {
        try build(.logout, .appBehavior, context, identity)
    }

    /// Đổi user rồi ghi event: `userID` khác rỗng → `login_success` (3004), rỗng → `logout` (3005).
    ///
    /// Các event đã add trước đó giữ nguyên context của user cũ (SDK lưu context kèm từng event) nên được gửi với
    /// đúng `user_id` cũ; event mới mang `user_id` mới. `isForceSend: true` → SDK gửi gấp cả hai nhóm, không đợi
    /// đủ số lượng hay hết thời gian.
    static func trackLogin(userID: String) {
        CTLHostIdentityStore.update { $0.userID = userID }
        let identity = CTLHostIdentityStore.current
        if userID.isEmpty {
            CTLTrackingAds.shared.track(isForceSend: true) { try makeLogout($0, identity) }
        } else {
            CTLTrackingAds.shared.track(isForceSend: true) { try makeLogin($0, identity) }
        }
    }
}
