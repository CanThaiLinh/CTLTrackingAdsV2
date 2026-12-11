import Foundation

// DỮ LIỆU THUẦN cho event mở app (event_id 1) và resume app (event_id 12), theo quy chuẩn logType & eventId
// cho luồng Mở app & Resume app của team data.
//
// Hai event này không có trường riêng trong proto: mọi thông số đi qua `TrackingEvent.extra` (map<string,string>), nên
// MỌI giá trị đều là chuỗi: bool = "true"/"false", số = chuỗi số, danh sách (languages) = nối bằng dấu phẩy.
// File này không phụ thuộc UIKit/ATT để test được; giá trị thật được gom ở `CTLAppEnvironment.swift`.

/// Link đưa người dùng vào app (universal link hoặc deep link/custom scheme), đã bóc tách sẵn.
struct CTLDeepLink: Equatable, Sendable {

    enum Kind: String, Sendable {
        /// `https://…` (cần cấu hình Associated Domains).
        case universalLink = "universal_link"
        /// Custom scheme, ví dụ `ctldemo://checkout?click_id=abc`.
        case deepLink = "deep_link"
    }

    /// Tên các tham số query có thể chứa mã click (kiểm tra theo thứ tự).
    static let clickIDKeys = ["click_id", "clickid", "clickId"]

    /// URL gốc, giữ nguyên (gửi ở `deeplinkUrl`).
    let url: String
    let kind: Kind
    /// Mã click bóc từ query, rỗng nếu không có.
    let parsedClickID: String
    /// Đích điều hướng trong app, rỗng nếu không có: ưu tiên tham số `target`, sau đó là path (với custom scheme,
    /// `ctldemo://checkout` có host `checkout` nên đích là `/checkout`).
    let targetPath: String

    init(url: URL) {
        self.url = url.absoluteString
        let scheme = url.scheme?.lowercased() ?? ""
        kind = (scheme == "http" || scheme == "https") ? .universalLink : .deepLink

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = components?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }

        parsedClickID = Self.clickIDKeys.lazy.compactMap(value).first ?? ""

        if let target = value("target") {
            targetPath = target
        } else {
            var path = components?.path ?? ""
            if kind == .deepLink, let host = components?.host, !host.isEmpty { path = "/" + host + path }
            targetPath = (path == "/" ? "" : path)
        }
    }

    /// Các khoá deeplink trong `extra` (event 1 và 12). Không có link thì đủ khoá, giá trị rỗng như ví dụ của tài liệu.
    static func extras(for link: CTLDeepLink?) -> [String: String] {
        guard let link else {
            return ["hasDeeplink": "false", "deeplinkUrl": "", "parsedClickId": "", "targetPath": ""]
        }
        return [
            "hasDeeplink": "true",
            "deeplinkUrl": link.url,
            "parsedClickId": link.parsedClickID,
            "targetPath": link.targetPath,
            //phân biệt universal link với deep link
            "linkType": link.kind.rawValue,
        ]
    }
}

/// Thông số của event `app_open` (event_id 1).
struct CTLAppOpenValues: Equatable, Sendable {
    /// `true` nếu Keychain chưa có `deviceID` (lần đầu mở app trên thiết bị).
    var isFirstOpen: Bool
    /// `true` nếu Keychain còn dấu vết cũ sau khi gỡ và cài lại app.
    var isReinstall: Bool
    /// Chuỗi bền vững trong Keychain. Chính là `deviceID` mà SDK gửi (xem `CTLDeviceIDStore`).
    var keychainInstallID: String
    var idfv: String
    /// IDFA, rỗng nếu chưa/không được cấp quyền.
    var ifa = ""
    /// 0: Not Determined, 1: Restricted, 2: Denied, 3: Authorized.
    var attStatus = 0
    var screenScale = 1.0
    var languages: [String] = []
    var adservicesToken = ""
    var pasteboardClickID = ""
    var deeplink: CTLDeepLink?
}

/// Thông số của event `resume_app` (event_id 12).
struct CTLResumeValues: Equatable, Sendable {
    var sessionID: String
    var keychainInstallID: String
    /// Thời gian app nằm ở nền (ms). `nil` = không biết (không gửi khoá).
    var backgroundDurationMs: Int64?
    var deeplink: CTLDeepLink?
}
