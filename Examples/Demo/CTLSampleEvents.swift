import CTLTrackingAdsV2
import Foundation
import SwiftProtobuf

// CÁC EVENT MẪU cho app host (Install Guide, mục "Event mẫu").
//
// - `CTLTrackingEvent` / `CTLDeviceContext` nằm trong `AppInstall.pb.swift`.
//   `ctlMakeTrackedEvent` và `applyCTLContext(_:)` nằm trong `CTLTrackingContext+Proto.swift` (cũng được gửi kèm).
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
    case login = 14
    case adImpression = 20
    case adClick = 21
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
        _ fill: (inout CTLTrackingEvent) -> Void = { _ in }
    ) throws -> CTLTrackedEvent {
        var event = CTLTrackingEvent()
        event.eventID = id.rawValue
        event.logType = logType.rawValue
        fill(&event)
        return try ctlMakeTrackedEvent(event, context: context, identity: identity)
    }

    // MARK: - 1. Mở app (event_id 1, log_type 1) và 1b. Resume app (event_id 12)

    /// `app_open`: thông số nằm hết trong `extra` (xem `CTLAppOpenValues`). Priority HIGH: gửi ngay.
    static func makeAppOpen(
        _ values: CTLAppOpenValues, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.appOpen, .appBehavior, context, identity) {
            $0.extra = [
                "isFirstOpen": String(values.isFirstOpen),
                "isReinstall": String(values.isReinstall),
                "keychainInstallId": values.keychainInstallID,
                "idfv": values.idfv,
                "ifa": values.ifa,
                "attStatus": String(values.attStatus),
                "screenScale": String(values.screenScale),
                "languages": values.languages.joined(separator: ","),   // extra phẳng: nối bằng dấu phẩy
                "adservicesToken": values.adservicesToken,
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
        videoID: String, videoPlayID: String, positionMs: UInt32, durationMs: UInt64,
        _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.videoPlay, .video, context, identity) {
            $0.video.videoID = videoID
            $0.video.videoPlayID = videoPlayID
            $0.video.videoPositionMs = positionMs
            $0.video.duration = durationMs
        }
    }

    static func trackVideoPlay(videoID: String, videoPlayID: String, positionMs: UInt32, durationMs: UInt64) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track {
            try makeVideoPlay(videoID: videoID, videoPlayID: videoPlayID, positionMs: positionMs, durationMs: durationMs, $0, identity)
        }
    }

    // MARK: - 5 & 6. Quảng cáo hiển thị / nhấn

    /// `price` theo đơn vị thực (VD 1500 VND); proto lưu `price_micros` = giá × 1.000.000.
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
    }

    static func makeAdImpression(
        requestID: String, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, priceMicros: Int64 = 0,
        _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.adImpression, .ad, context, identity) {
            fillAd(&$0, requestID: requestID, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, priceMicros: priceMicros)
            $0.ad.adsTimestampMs = context.timestamp     // thời điểm quảng cáo hiển thị
            $0.ad.adViewability = 1.0                    // 0.0 → 1.0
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
        requestID: String, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, priceMicros: Int64 = 0
    ) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track {
            try makeAdImpression(
                requestID: requestID, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID,
                priceMicros: priceMicros, $0, identity)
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

    // MARK: - 7. Lỗi

    static func makeError(
        code: Int32, message: String, _ context: CTLTrackingContext, _ identity: CTLHostIdentity
    ) throws -> CTLTrackedEvent {
        try build(.error, .error, context, identity) {
            $0.video.errorCode = code
            $0.extra["message"] = message
        }
    }

    static func trackError(code: Int32, message: String) {
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track { try makeError(code: code, message: message, $0, identity) }
    }

    // MARK: - 8. Đăng nhập / đăng xuất (đổi user → gửi ngay)

    /// Event đăng nhập mang context của user MỚI.
    static func makeLogin(_ context: CTLTrackingContext, _ identity: CTLHostIdentity) throws -> CTLTrackedEvent {
        try build(.login, .appBehavior, context, identity)
    }

    /// Đổi user (rỗng = đăng xuất) rồi ghi event đăng nhập.
    ///
    /// Các event đã add trước đó giữ nguyên context của user cũ (SDK lưu context kèm từng event) nên được gửi với
    /// đúng `user_id` cũ; event mới mang `user_id` mới. `isForceSend: true` → SDK gửi gấp cả hai nhóm, không đợi
    /// đủ số lượng hay hết thời gian.
    static func trackLogin(userID: String) {
        CTLHostIdentityStore.update { $0.userID = userID }
        let identity = CTLHostIdentityStore.current
        CTLTrackingAds.shared.track(isForceSend: true) { try makeLogin($0, identity) }
    }
}
