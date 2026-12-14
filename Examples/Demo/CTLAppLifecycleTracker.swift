import Foundation

/// Quyết định KHI NÀO gửi `app_open` (event 1) và `resume_app` (event 12), và gắn deeplink vào đúng event.
///
/// giá trị thật do hai closure `makeOpen` / `makeResume` cung cấp, việc gọi SDK
/// do `sendOpen` / `sendResume` làm.
///
/// Quy tắc:
/// - Lần `active` đầu tiên → `app_open`. Lần `active` sau khi đã vào background → `resume_app` (kèm thời gian ở nền).
///   Chuyển `inactive ↔ active` (kéo Control Center, cuộc gọi đến) KHÔNG sinh event.
/// - Link mở app (universal link hoặc deep link) thường đến SAU khi scene active vài chục ms, nên event chờ
///   `linkWindow` rồi mới gửi: link đến trong khoảng đó được gắn vào chính event đang chờ (mở app từ link =
///   một `app_open` có deeplink, không phải hai event).
/// - Link đến khi không có event nào đang chờ (app đang chạy) → gửi ngay một `resume_app` kèm link.
/// - Chưa `markSDKReady()` thì event giữ lại, SDK start xong mới gửi.
@MainActor
final class CTLAppLifecycleTracker {

    private enum Pending {
        case open
        case resume(backgroundMs: Int64)
    }

    let linkWindow: Duration
    let linkPolicy: CTLDeepLink.Policy
    private let now: () -> Date
    private let makeOpen: (CTLDeepLink?) -> CTLAppOpenValues
    private let makeResume: (Int64?, CTLDeepLink?) -> CTLResumeValues
    private let sendOpen: (CTLAppOpenValues) -> Void
    private let sendResume: (CTLResumeValues) -> Void

    private var hasOpened = false
    private var backgroundedAt: Date?
    private var pending: Pending?
    private var pendingLink: CTLDeepLink?
    private var isReady = false
    private var windowElapsed = false
    private var lastLink: (url: String, at: Date)?
    private var windowTask: Task<Void, Never>?

    init(
        linkWindow: Duration = .milliseconds(400),
        linkPolicy: CTLDeepLink.Policy = .demo,
        now: @escaping () -> Date = Date.init,
        makeOpen: @escaping (CTLDeepLink?) -> CTLAppOpenValues,
        makeResume: @escaping (Int64?, CTLDeepLink?) -> CTLResumeValues,
        sendOpen: @escaping (CTLAppOpenValues) -> Void,
        sendResume: @escaping (CTLResumeValues) -> Void
    ) {
        self.linkWindow = linkWindow
        self.linkPolicy = linkPolicy
        self.now = now
        self.makeOpen = makeOpen
        self.makeResume = makeResume
        self.sendOpen = sendOpen
        self.sendResume = sendResume
    }

    // MARK: - Tín hiệu từ app

    /// Scene chuyển sang `active` (gọi cả lúc app vừa khởi động).
    func sceneDidBecomeActive() {
        if !hasOpened {
            hasOpened = true
            schedule(.open)
        } else if let backgroundedAt {
            self.backgroundedAt = nil
            let milliseconds = Int64(max(0, now().timeIntervalSince(backgroundedAt)) * 1000)
            schedule(.resume(backgroundMs: milliseconds))
        }
    }

    func sceneDidEnterBackground() {
        backgroundedAt = now()
    }

    /// App được mở / đưa lên tiền cảnh bằng link (cả `onOpenURL` lẫn `onContinueUserActivity` đều gọi vào đây).
    ///
    /// Link ngoài `CTLDeepLink.Policy` (scheme/host lạ) bị bỏ qua hoàn toàn: không gắn vào `app_open` và không sinh
    /// `resume_app`, để app khác không chèn được URL / mã click giả vào event.
    func receive(url: URL) {
        guard let link = CTLDeepLink(url: url, policy: linkPolicy) else { return }
        // SwiftUI có thể báo cùng một link qua cả hai đường: bỏ qua bản trùng trong 1 giây.
        let time = now()
        if let lastLink, lastLink.url == url.absoluteString, time.timeIntervalSince(lastLink.at) < 1 { return }
        lastLink = (url.absoluteString, time)

        if pending != nil || !hasOpened {
            pendingLink = link        // gắn vào app_open/resume_app đang chờ (hoặc sắp có)
            if pending != nil, windowElapsed { fire() }
        } else if isReady {
            sendResume(makeResume(0, link))
        } else {
            // App đang chạy nhưng SDK chưa start: giữ lại, gửi khi `markSDKReady()`.
            pending = .resume(backgroundMs: 0)
            pendingLink = link
            windowElapsed = true
        }
    }

    /// SDK đã start xong: gửi nốt event đang giữ.
    func markSDKReady() {
        isReady = true
        if pending != nil, windowElapsed { fire() }
    }

    // MARK: - Nội bộ

    private func schedule(_ kind: Pending) {
        windowTask?.cancel()
        pending = kind
        windowElapsed = false
        let window = linkWindow
        windowTask = Task { [weak self] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled, let self else { return }
            self.windowElapsed = true
            self.fire()
        }
    }

    private func fire() {
        guard let kind = pending, windowElapsed, isReady else { return }
        pending = nil
        let link = pendingLink
        pendingLink = nil
        switch kind {
        case .open: sendOpen(makeOpen(link))
        case .resume(let milliseconds): sendResume(makeResume(milliseconds, link))
        }
    }
}
