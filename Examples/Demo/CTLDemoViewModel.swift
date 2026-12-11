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
    /// Để trống = dùng URL mặc định của SDK.
    @Published var serverURL = ""   // rỗng = dùng URL mặc định của SDK
    @Published var isServerDebugEnabled = false
    @Published var numberLimit = 20
    @Published var timeInterval = 20
    @Published var maxRetryCount = 3
    @Published var maxBatchSize = 200
    @Published var isLoggingEnabled = true
    /// Định danh thiết bị (IDFV lưu Keychain) → `CTLTrackingConfig.deviceID` → trường `device_id` của proto.
    @Published var deviceID = ""
    /// IDFA do app host quản lý (SDK không biết) → trường `advertising_id` của proto. Rỗng khi người dùng từ chối ATT.
    @Published var advertisingID = ""
    /// User đang đăng nhập (rỗng = chưa đăng nhập) → trường `user_id` của proto.
    @Published private(set) var userID = ""
    @Published var hostIP = ""
    @Published var ipMode: IPModeOption = .publicIP
    /// Tự start SDK khi mở app (để `app_open` / `resume_app` được gửi). Tắt nếu muốn chỉnh cấu hình rồi bấm Start.
    @Published var autoStartSDK = true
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
            // Chỉ để test tự động: giả lập app khởi động bằng link (`-CTLLaunchURL <url>`), link đến ngay sau khi scene active
            // giống `onOpenURL` thật.
            if let raw = UserDefaults.standard.string(forKey: "CTLLaunchURL"), let url = URL(string: raw) {
                handleIncomingURL(url)
            }
        }
        if scenario == nil {
            // Cho phép trỏ server bằng launch argument ngay cả khi không chạy kịch bản.
            if let url = UserDefaults.standard.string(forKey: "CTLServerURL") { serverURL = url }
            if autoStartSDK { start() }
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
    func handleIncomingURL(_ url: URL) {
        appendLog("Nhận link: \(url.absoluteString)")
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
            event.extra["duration"] = "pageID"
            // Điền UUID + thời gian + mạng + IP (Demo/CTLTrackingContext+Proto.swift) và dựng context thiết bị/user.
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
        // `-CTLMaxRetry -1` không dùng được: NSUserDefaults coi "-1" là một cờ mới. Dùng cờ riêng cho retry vô hạn.
        if defaults.bool(forKey: "CTLUnlimitedRetry") { maxRetryCount = CTLTrackingConfig.unlimitedRetryCount }
        // tiền tố test- để team data lọc. Kịch bản "open" dùng deviceID của Keychain để thử đúng luồng thật.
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
                // Server trả lỗi: 1 lần gửi + 3 lần retry = 4 lần thử rồi event bị xoá.
                addEvents(2)
                for _ in 1...7 {
                    flush()
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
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
