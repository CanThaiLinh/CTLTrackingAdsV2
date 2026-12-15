import CTLTrackingAdsV2
import SwiftUI

struct CTLContentView: View {
    @ObservedObject var model: CTLDemoViewModel

    private var launchDescription: String {
        guard let launch = model.launchInfo else { return "…" }
        if launch.isFirstOpen { return "lần đầu (Keychain chưa có deviceID)" }
        return launch.isReinstall ? "cài lại (Keychain còn deviceID cũ)" : "đã mở trước đó"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("URL (để trống = URL mặc định của SDK)", text: $model.serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("serverURL")
                    Toggle("Server debug (thêm ?debug=true)", isOn: $model.isServerDebugEnabled)
                } header: {
                    Text("Server")
                } footer: {
                    Text("Để trống = SDK dùng URL mặc định của nó.")
                }
                Section("Cấu hình") {
                    Stepper("Gửi khi đủ \(model.numberLimit) event", value: $model.numberLimit, in: 1...500)
                    Stepper("Gửi mỗi \(model.timeInterval) giây", value: $model.timeInterval, in: 1...120)
                    Stepper(model.maxRetryCount < 0 ? "Retry vô hạn (-1)" : "Retry tối đa \(model.maxRetryCount) lần",
                            value: $model.maxRetryCount, in: -1...10)
                    Stepper("Tối đa \(model.maxBatchSize) event/lần", value: $model.maxBatchSize, in: 1...500, step: 10)
                    Toggle("Bật log (CTLTrackingAdsLog)", isOn: $model.isLoggingEnabled)
                }
                Section("Do app host cung cấp") {
                    TextField("Device ID (IDFV → device_id)", text: $model.deviceID)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("IDFA (advertising_id)", text: $model.advertisingID)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(true)
                    Button("Xin quyền ATT & lấy IDFA") { model.requestIDFA() }
                    TextField("IP (để trống = SDK tự lấy)", text: $model.hostIP)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Picker("SDK tự lấy IP", selection: $model.ipMode) {
                        ForEach(CTLDemoViewModel.IPModeOption.allCases) { Text($0.rawValue).tag($0) }
                    }
                    if model.ipMode == .publicIP {
                        TextField("URL dịch vụ IP public (app tự cấu hình)", text: $model.publicIPServiceURL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.URL)
                    }
                }
                Section("Điều khiển SDK") {
                    if model.isStarted {
                        Button("Stop SDK", role: .destructive) { model.stop() }
                    } else {
                        Button("Start SDK") { model.start() }
                            .accessibilityIdentifier("startButton")
                    }
                    Button("Add 1 event") { model.addEvent() }
                    Button("Add 5 event") { model.addEvents(5) }
                    Button("Add 25 event") { model.addEvents(25) }
                    Button("Add 250 event") { model.addEvents(250) }
                    Button("Add 1 event FORCE SEND") { model.addEvent(force: true) }
                    Button("Flush") { model.flush() }
                    Button("Xoá dữ liệu (clearUserEvent)", role: .destructive) { model.clearUserEvents() }
                }
                Section {
                    Toggle("Tự start SDK khi mở app", isOn: $model.autoStartSDK)
                    LabeledContent("Lần mở này", value: launchDescription)
                    Button("Giả lập: vào nền rồi quay lại (resume_app)") {
                        model.scenePhaseChanged(.background)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { model.scenePhaseChanged(.active) }
                    }
                    Button("Giả lập universal link (https)") {
                        model.handleIncomingURL(URL(string: "https://promo.example.com/voucher?click_id=clk_\(Int.random(in: 100_000...999_999))&target=/checkout")!)
                    }
                    Button("Giả lập deep link (ctldemo://)") {
                        model.handleIncomingURL(URL(string: "ctldemo://product?id=7&click_id=clk_\(Int.random(in: 100_000...999_999))")!)
                    }
                    Button("Xoá deviceID Keychain (thử first open)", role: .destructive) { model.resetInstallState() }
                } header: {
                    Text("Mở app / resume / link")
                } footer: {
                    Text("app_open (event 1) gửi ngay khi mở; resume_app (event 12) khi quay lại từ nền. Link đến khi app đang chạy → resume_app kèm deeplink; link làm app khởi động → gắn vào app_open. Thử thật: xcrun simctl openurl booted \"ctldemo://checkout?click_id=abc\".")
                }
                Section("Event mẫu (CTLSampleEvents)") {
                    Button("Xem trang") { CTLSampleEvents.trackPageView(pageID: "home", postID: "123", categoryID: "news") }
                    Button("Lật chủ đề") { CTLSampleEvents.trackFlipTopic(itemID: "123", pageID: "2", durationMs: 1000) }
                    Button("Xem video") {
                        CTLSampleEvents.trackVideoPlay(videoID: "v1", videoPlayID: UUID().uuidString, positionMs: 12_000, durationMs: 95_000)
                    }
                    Button("Quảng cáo hiển thị") {
                        CTLSampleEvents.trackAdImpression(requestID: "req-1", bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
                    }
                    Button("Quảng cáo nhấn") {
                        CTLSampleEvents.trackAdClick(requestID: "req-1", bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
                    }
                    Button("Lỗi (kèm stacktrace, cắt 4 KB)") {
                        CTLSampleEvents.trackError(
                            code: 500, message: "timeout", stacktrace: Thread.callStackSymbols.joined(separator: "\n"))
                    }
                    Button("Lỗi API (request/response, cắt 4 KB)") {
                        CTLSampleEvents.trackAPIError(
                            code: 502, request: "GET https://api.example.com/feed?page=1",
                            response: "HTTP 502\n" + String(repeating: "<html>Bad Gateway</html>", count: 400))
                    }
                    Button("Đăng nhập user-1 (gửi ngay)") { model.login(userID: "user-1") }
                    Button("Đăng nhập user-2 (gửi ngay)") { model.login(userID: "user-2") }
                    Button("Đăng xuất (gửi ngay)") { model.login(userID: "") }
                }
                Section("Trạng thái") {
                    LabeledContent("SDK", value: model.isStarted ? "đang chạy" : "đã dừng")
                    LabeledContent("User", value: model.userID.isEmpty ? "(chưa đăng nhập)" : model.userID)
                    LabeledContent("Event đang chờ gửi", value: "\(model.pendingCount)")
                }
                Section {
                    ForEach(Array(model.logLines.enumerated().reversed()), id: \.offset) { _, line in
                        Text(line).font(.system(size: 10, design: .monospaced))
                    }
                } header: {
                    HStack {
                        Text("Log (\(model.logLines.count))")
                        Spacer()
                        Button("Xoá") { model.clearLog() }.font(.caption)
                    }
                }
            }
            .navigationTitle("CTL Tracking Demo")
        }
    }
}
