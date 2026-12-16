import AdSupport
import AppTrackingTransparency
import Combine
import CTLTrackingAdsV2
import Foundation
import SwiftUI
import SwiftProtobuf

/// ViewModel của app Demo. Đây cũng là ví dụ cách một APP HOST tích hợp SDK.
@MainActor
final class CTLDemoViewModel: ObservableObject {

    // Cấu hình hiển thị trên UI
    /// Server thử cục bộ (HTTP server bất kỳ lắng nghe cổng 8080 và trả 2xx). Demo KHÔNG trỏ sẵn server production để dữ liệu
    /// thử không lẫn vào dữ liệu thật. Để trống = URL mặc định của SDK (production): Demo không tự start với URL đó.
    @Published var serverURL = CTLDemoViewModel.mockServerURL
    @Published var isServerDebugEnabled = false
    @Published var numberLimit = CTLTrackingConfig.defaultNumberLimit
    @Published var timeInterval = Int(CTLTrackingConfig.defaultTimeInterval)
    /// Mặc định -1: không giới hạn theo số lần thất bại của từng event (backoff + 5 retry/chu kỳ vẫn luôn áp dụng).
    @Published var maxRetryCount = CTLTrackingConfig.defaultMaxRetryCount
    @Published var maxBatchSize = 200
    @Published var isLoggingEnabled = true
    /// Định danh thiết bị (IDFV lưu Keychain) → `CTLTrackingConfig.deviceID` → trường `device_id` của proto.
    @Published var deviceID = ""
    /// IDFA do app host quản lý (SDK không biết) → trường `advertising_id` của proto. Rỗng khi người dùng từ chối ATT.
    @Published var advertisingID = ""
    /// User đang đăng nhập (rỗng = chưa đăng nhập) → trường `user_id` của proto.
    @Published private(set) var userID = ""
    @Published var hostIP = ""
    /// Mặc định không tự lấy IP (giống mặc định của SDK): Demo không gọi dịch vụ bên thứ ba nếu chưa chọn "IP public".
    @Published var ipMode: IPModeOption = .disabled
    /// URL dịch vụ trả IP public do APP HOST tự chọn (chỉ dùng khi chọn "IP public"). SDK không có dịch vụ mặc định:
    /// để trống thì chế độ "IP public" không gọi gì.
    @Published var publicIPServiceURL = ""
    /// Tự start SDK khi mở app (để `app_open` / `resume_app` được gửi). Tắt nếu muốn chỉnh cấu hình rồi bấm Start.
    /// Chỉ có hiệu lực khi URL không phải production (xem `isProductionURL`).
    @Published var autoStartSDK = true

    static let mockServerURL = "http://localhost:8080/aptklin"
    /// Host production (thêm host thật của bạn nếu có server riêng). Demo cảnh báo và không tự start khi trỏ vào đây hoặc
    /// để trống URL (= URL mặc định của SDK, cũng là production).
    static let productionHosts: Set<String> = ["lg.lotus.vn", "lg1.logging.admicro.vn"]

    /// `true` nếu URL đang cấu hình sẽ gửi lên production (để trống = URL mặc định của SDK, cũng là production).
    var isProductionURL: Bool {
        let trimmed = serverURL.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return true }
        guard let host = URL(string: trimmed)?.host?.lowercased() else { return false }
        return Self.productionHosts.contains(host)
    }
    /// Kết quả Keychain của lần mở này (nil trước `bootstrap()`).
    @Published private(set) var launchInfo: CTLDeviceIDStore.Resolution?

    // Trạng thái
    @Published private(set) var isStarted = false
    @Published private(set) var pendingCount = 0
    @Published private(set) var logLines: [String] = []
    private var eventCounter: UInt32 = 0
    private var lifecycle: CTLAppLifecycleTracker?

    enum IPModeOption: String, CaseIterable, Identifiable {
        case publicIP = "IP public"
        case localInterface = "IP cục bộ"
        case disabled = "Không tự lấy"
        var id: String { rawValue }
        var sdkValue: CTLIPResolution {
            switch self {
            case .publicIP: return .publicIP
            case .localInterface: return .localInterface
            case .disabled: return .disabled
            }
        }
    }

    // MARK: - SDK

    func start() {
        var config = CTLTrackingConfig()   // không truyền url = SDK dùng URL mặc định
        let trimmed = serverURL.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            guard let url = URL(string: trimmed) else {
                appendLog("URL không hợp lệ")
                return
            }
            config.url = url
            // App demo là công cụ dev: cho phép mock server
            if url.scheme?.lowercased() == "http" {
                config.allowsInsecureHTTP = true
                appendLog("⚠️ URL http:// (không mã hoá): chỉ dùng cho mock server khi dev")
            }
        }
        if isProductionURL {
            appendLog("⚠️ Đang gửi lên server PRODUCTION. Dữ liệu demo sẽ lẫn vào dữ liệu thật.")
        }
        config.isServerDebugEnabled = isServerDebugEnabled   // true: SDK thêm ?debug=true vào URL
        config.numberLimit = numberLimit
        config.timeInterval = TimeInterval(timeInterval)
        config.maxRetryCount = maxRetryCount
        config.maxBatchSize = maxBatchSize
        config.isLoggingEnabled = isLoggingEnabled
        config.deviceID = deviceID.isEmpty ? nil : deviceID   // định danh thiết bị do app host truyền
        config.schemaVersion = CTLProtoSchema.version          // phiên bản proto của app host
        config.httpHeaders = CTLBatchBuilderFactory.contentType // server yêu cầu application/octet-stream, không gzip
        config.ip = hostIP.isEmpty ? nil : hostIP             // nil → SDK tự lấy theo ipResolution
        config.ipResolution = ipMode.sdkValue
        if let ipService = URL(string: publicIPServiceURL.trimmingCharacters(in: .whitespaces)), ipService.host != nil {
            config.publicIPServiceURL = ipService          // dịch vụ IP do app host tự chỉ định
        } else if ipMode == .publicIP {
            appendLog("⚠️ Chọn \"IP public\" nhưng chưa nhập URL dịch vụ IP: SDK sẽ không lấy IP.")
        }

        CTLTrackingAds.shared.logHandler = { [weak self] line in
            Task { @MainActor in self?.appendLog(line) }
        }
        // `CTLBatchBuilderFactory.make` đóng gói batch theo proto (LogBatch): chỗ duy nhất host phụ thuộc cấu trúc message gốc.
        CTLTrackingAds.shared.start(with: config, batchBuilder: CTLBatchBuilderFactory.make)
        isStarted = true
        lifecycle?.markSDKReady()      // gửi nốt app_open / resume_app đang chờ SDK start
        refreshPending()
    }

    // MARK: - Mở app, resume, universal link, deep link

    /// Gọi MỘT lần khi app khởi động (từ `CTLDemoApp`), trước khi chạy kịch bản tự động.
    ///
    /// 1. Hỏi Keychain: chưa có `deviceID` → lần đầu mở app; có rồi → dùng luôn giá trị đó làm `deviceID`.
    /// 2. Dựng `CTLAppLifecycleTracker` và báo scene đã active → sinh `app_open` (event 1).
    /// 3. Tự start SDK (trừ khi đang chạy kịch bản tự động hoặc người dùng tắt `autoStartSDK`).
    func bootstrap() {
        guard launchInfo == nil else { return }
        let launch = CTLDeviceIDStore.resolve()
        launchInfo = launch
        deviceID = launch.deviceID
        if !launch.isPersisted {
            // Keychain ghi lỗi: deviceID lần này chưa được lưu, lần mở sau có thể khác. App thật nên gửi lên hệ thống giám sát.
            appendLog("⚠️ Không lưu được deviceID vào Keychain (xem OSStatus trong Console): deviceID có thể đổi ở lần mở sau.")
        }
        CTLAppEnvironment.prefetchAdServicesToken()

        // Kịch bản tự động cũ (basic, retry, …) đếm chính xác số event nên không được có thêm app_open.
        let scenario = UserDefaults.standard.string(forKey: "CTLAutoScenario")
        if scenario == nil || scenario == "open" {
            lifecycle = CTLAppLifecycleTracker(
                makeOpen: { CTLAppEnvironment.openValues(launch: launch, deeplink: $0) },
                makeResume: { CTLAppEnvironment.resumeValues(launch: launch, backgroundMs: $0, deeplink: $1) },
                sendOpen: { [weak self] values in
                    self?.appendLog("app_open first=\(values.isFirstOpen) reinstall=\(values.isReinstall) link=\(values.deeplink?.url ?? "-")")
                    CTLSampleEvents.trackAppOpen(values)
                    self?.scheduleRefreshPending()
                },
                sendResume: { [weak self] values in
                    self?.appendLog("resume_app bg=\(values.backgroundDurationMs.map(String.init) ?? "-")ms link=\(values.deeplink?.url ?? "-")")
                    CTLSampleEvents.trackResumeApp(values)
                    self?.scheduleRefreshPending()
                }
            )
            lifecycle?.sceneDidBecomeActive()
            if let raw = UserDefaults.standard.string(forKey: "CTLLaunchURL"), let url = URL(string: raw) {
                handleIncomingURL(url)
            }
        }
        if scenario == nil {
            // Cho phép trỏ server bằng launch argument ngay cả khi không chạy kịch bản.
            if let url = UserDefaults.standard.string(forKey: "CTLServerURL") { serverURL = url }
            if autoStartSDK && isProductionURL {
                appendLog("Không tự start: URL đang trỏ production. Đổi sang mock/staging, hoặc bấm Start nếu chắc chắn.")
            } else if autoStartSDK {
                start()
            }
        } else {
            runAutoScenarioIfRequested()
        }
    }

    func scenePhaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active: lifecycle?.sceneDidBecomeActive()
        case .background: lifecycle?.sceneDidEnterBackground()
        default: break
        }
    }

    /// Link mở app: universal link (`https://…`) hoặc deep link (`ctldemo://…`).
    ///
    /// Link là input không tin cậy: chỉ link thuộc `CTLDeepLink.Policy.demo` mới được đưa vào event (tracker tự lọc lại).
    func handleIncomingURL(_ url: URL) {
        guard let link = CTLDeepLink(url: url) else {
            appendLog("Bỏ qua link ngoài allowlist (không đưa vào event): \(url.scheme ?? "?")://\(url.host ?? "")")
            return
        }
        appendLog("Nhận link: \(link.url)")
        lifecycle?.receive(url: url)
    }

    /// Xoá `deviceID` trong Keychain và marker: lần mở app sau sẽ là lần đầu hoàn toàn (dùng để thử `isFirstOpen`).
    func resetInstallState() {
        CTLDeviceIDStore.resetForTesting()
        appendLog("Đã xoá deviceID trong Keychain. Tắt hẳn app rồi mở lại để thấy isFirstOpen = true.")
    }

    func stop() {
        CTLTrackingAds.shared.stop()
        isStarted = false
    }

    /// Dựng event bằng `CTLTrackingEvent` do APP HOST sinh từ AppInstall.proto (Demo/Generated/AppInstall.pb.swift).
    func addEvent(force: Bool = false) {
        eventCounter += 1
        let counter = eventCounter
        let identity = CTLHostIdentityStore.current        // chụp user/IDFA NGAY lúc add event
        CTLTrackingAds.shared.track(isForceSend: force) { context in
            var event = CTLTrackingEvent()
            event.eventID = counter
            event.logType = CTLSampleLogType.appBehavior.rawValue
            event.content.itemID = "item-\(counter)"
            event.content.pageID = "demo"
            return try ctlMakeTrackedEvent(event, context: context, identity: identity)
        }
        scheduleRefreshPending()
    }

    /// Đăng nhập / đăng xuất (`userID` rỗng). Event cũ giữ user cũ, event mới mang user mới; SDK tự tách batch.
    func login(userID newUserID: String) {
        userID = newUserID
        CTLSampleEvents.trackLogin(userID: newUserID)
        scheduleRefreshPending()
    }

    func addEvents(_ count: Int) {
        for _ in 0..<count { addEvent() }
    }

    /// Xoá toàn bộ event đang lưu (database + list precache), ví dụ khi người dùng đăng xuất / yêu cầu xoá dữ liệu.
    func clearUserEvents() {
        CTLTrackingAds.shared.clearUserEvent { [weak self] result in
            Task { @MainActor in
                switch result {
                case .success(let count): self?.appendLog("Đã xoá \(count) event")
                case .failure(let error): self?.appendLog("Xoá dữ liệu lỗi: \(error)")
                }
                self?.refreshPending()
            }
        }
    }

    func flush() {
        CTLTrackingAds.shared.flush()
        scheduleRefreshPending()
    }

    func refreshPending() {
        CTLTrackingAds.shared.pendingEventCount { [weak self] count in
            Task { @MainActor in self?.pendingCount = count }
        }
    }

    private func scheduleRefreshPending() {
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            refreshPending()
        }
    }

    /// Ví dụ APP HOST lấy IDFA: xin quyền ATT. `device_id` luôn là IDFV (Keychain, ổn định qua cài lại app);
    /// IDFA chỉ có khi ATT = authorized, ngược lại `advertising_id` để trống và `limit_ad_tracking = true`.
    func requestIDFA() {
        ATTrackingManager.requestTrackingAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                let authorized = status == .authorized
                self.advertisingID = authorized ? ASIdentifierManager.shared().advertisingIdentifier.uuidString : ""
                self.deviceID = CTLDeviceIDStore.persistentIDFV()
                CTLHostIdentityStore.update {
                    $0.advertisingID = self.advertisingID
                    $0.limitAdTracking = !authorized
                }
                CTLAppEnvironment.prefetchAdServicesToken()
                self.appendLog("ATT status=\(status.rawValue) deviceID=\(self.deviceID) idfa=\(self.advertisingID)")
                if self.isStarted {
                    CTLTrackingAds.shared.setDeviceID(self.deviceID.isEmpty ? nil : self.deviceID)
                }
            }
        }
    }

    func clearLog() { logLines.removeAll() }

    private func appendLog(_ line: String) {
        logLines.append(line)
        if logLines.count > 500 { logLines.removeFirst(logLines.count - 500) }
        refreshPending()
    }

    // MARK: - Chạy tự động để test E2E bằng launch argument

    /// `xcrun simctl launch --console booted <bundle id> -CTLAutoScenario basic -CTLServerURL http://localhost:8080/aptklin`
    func runAutoScenarioIfRequested() {
        let defaults = UserDefaults.standard
        guard let scenario = defaults.string(forKey: "CTLAutoScenario") else { return }
        if let url = defaults.string(forKey: "CTLServerURL") { serverURL = url }
        isServerDebugEnabled = defaults.bool(forKey: "CTLServerDebug")
        if defaults.object(forKey: "CTLInterval") != nil { timeInterval = defaults.integer(forKey: "CTLInterval") }
        if let ip = defaults.string(forKey: "CTLHostIP") { hostIP = ip }
        if defaults.object(forKey: "CTLMaxRetry") != nil { maxRetryCount = defaults.integer(forKey: "CTLMaxRetry") }
        if defaults.bool(forKey: "CTLUnlimitedRetry") { maxRetryCount = CTLTrackingConfig.unlimitedRetryCount }
        deviceID = defaults.string(forKey: "CTLDeviceID") ?? (scenario == "open" ? deviceID : "test-AUTO-DEMO-DEVICE")
        advertisingID = defaults.string(forKey: "CTLAdvertisingID") ?? ""
        CTLHostIdentityStore.update {
            $0.advertisingID = advertisingID
            $0.limitAdTracking = advertisingID.isEmpty
        }
        start()

        Task {
            switch scenario {
            case "basic":
                // 1) 25 event: đủ 20 thì gửi ngay (count trigger)
                addEvents(25)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                // 2) 3 event lẻ: chờ timer
                addEvents(3)
                try? await Task.sleep(nanoseconds: UInt64(timeInterval + 3) * 1_000_000_000)
                // 3) force send
                addEvent(force: true)
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            case "retry":
                // Chạy cùng mock server trả lỗi. Gửi 1 lần rồi để SDK tự retry, KHÔNG gọi flush() (flush huỷ backoff và
                // mở chu kỳ mới). Kết quả mong đợi theo mã server trả:
                //   --status 500           → 1 lần gửi + 5 retry sau ~2s, 4s, 8s, 16s, 32s (jitter ±20%), rồi dừng;
                //                            2 event vẫn nằm trong offline queue, chờ trigger kế tiếp (timer / có mạng lại).
                //   --status 429 --retry-after 5 → mỗi lần retry chờ đúng 5s theo header Retry-After.
                //   --status 400 (401/403/413…)  → bỏ batch ngay, không retry; còn chờ gửi = 0.
                // Timer bắn trong lúc chờ backoff được gộp vào lần retry nên không làm hỏng chuỗi chờ.
                // Chạy với -CTLInterval lớn (VD 120) để timer không mở chu kỳ mới ngay sau khi hết lượt.
                addEvents(2)
                flush()
                // Tổng thời gian chờ tối đa: (2+4+8+16+32) × 1.2 ≈ 75s, cộng thời gian của 6 request.
                for second in stride(from: 10, through: 90, by: 10) {
                    try? await Task.sleep(nanoseconds: 10_000_000_000)
                    refreshPending()
                    appendLog("RETRY scenario: \(second)s, còn chờ gửi \(pendingCount)")
                }
            case "errors":
                // Event lỗi có trường dài: SDK nhận bản đã cắt ≤ 4 KB mỗi trường (CTLPayloadLimit). Mock server in ra
                // độ dài từng trường để kiểm tra.
                let longStack = (1...400).map { "\($0)   CTLDemo   0x0000000100abcdef closure #\($0) in CTLScreen.load() + 123" }
                    .joined(separator: "\n")
                CTLSampleEvents.trackError(code: 500, message: "crash khi tải màn hình", stacktrace: longStack)
                CTLSampleEvents.trackAPIError(
                    code: 502,
                    request: "POST https://api.example.com/feed\n" + String(repeating: "{\"page\":1,\"note\":\"Tiếng Việt\"}", count: 300),
                    response: "HTTP 502\n" + String(repeating: "<html>Bad Gateway</html>", count: 400))
                flush()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            case "samples":
                // Gửi đủ 8 event mẫu (CTLSampleEvents). 7 event đầu chưa đăng nhập (user_id rỗng); event cuối (login)
                // đổi user nên SDK gửi 2 batch: 7 event với user cũ, rồi event login với user mới (isForceSend → gửi ngay).
                CTLSampleEvents.trackAppOpen(CTLAppOpenValues(
                    isFirstOpen: false, isReinstall: false, keychainInstallID: deviceID, idfv: deviceID,
                    languages: ["vi-vn"]))
                CTLSampleEvents.trackPageView(pageID: "home", postID: "123", categoryID: "news")
                CTLSampleEvents.trackFlipTopic(itemID: "123", pageID: "2", durationMs: 1000)
                CTLSampleEvents.trackVideoPlay(videoID: "v1", videoPlayID: "play-1", positionMs: 12_000, durationMs: 95_000)
                CTLSampleEvents.trackAdImpression(requestID: "req-1", bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
                CTLSampleEvents.trackAdClick(requestID: "req-1", bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
                CTLSampleEvents.trackError(code: 500, message: "timeout")
                login(userID: "user-1")
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            case "open":
                // app_open đã được bootstrap() xếp hàng. Chờ qua cửa sổ nhận link (400ms) và SDK gửi (force), rồi giả lập
                // vào nền → tiền cảnh (resume_app) và một deep link khi app đang chạy.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                scenePhaseChanged(.background)
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                scenePhaseChanged(.active)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                handleIncomingURL(URL(string: "https://promo.example.com/voucher?click_id=clk_772631&target=/checkout")!)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                handleIncomingURL(URL(string: "ctldemo://product?id=7&click_id=clk_deep")!)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            case "clear":
                // Chạy với -CTLInterval lớn để event nằm yên trong database; kiểm tra file SQLite trước/sau khi xoá.
                addEvents(5)
                appendLog("CLEAR scenario: đã add 5 event, chờ 10s rồi xoá")
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                clearUserEvents()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            case "bg":
                // Chạy cùng mock server có --delay: gửi 1 event force, rồi (script ngoài) đưa app xuống background
                // trong lúc request đang bay, sau đó app add thêm 30 event khi đang ở background.
                // Mong đợi: lúc xuống nền SDK chỉ chờ task đang bay xong (không tạo task mới); 30 event mới nằm trong
                // database và được gửi khi quay lại foreground. Nếu xuống nền lúc KHÔNG có task đang bay thì SDK flush
                // ngay 1 batch event đang chờ (app_pause).
                addEvents(3)
                addEvent(force: true)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                addEvents(30)
                appendLog("BG scenario: đã add 30 event sau khi xuống background")
            case "burst":
                addEvents(450)
                flush()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            default:
                break
            }
            appendLog("AUTO SCENARIO '\(scenario)' xong. Còn chờ gửi: \(pendingCount)")
            refreshPending()
        }
    }
}
