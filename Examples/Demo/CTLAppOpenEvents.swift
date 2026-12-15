import CTLTrackingAdsV2
import Foundation

// DỮ LIỆU THUẦN cho event mở app (event_id 1) và resume app (event_id 12), theo quy chuẩn logType & eventId
// cho luồng Mở app & Resume app của team data.
//
// Hai event này không có trường riêng trong proto: mọi thông số đi qua `TrackingEvent.extra` (map<string,string>), nên
// MỌI giá trị đều là chuỗi: bool = "true"/"false", số = chuỗi số, danh sách (languages) = nối bằng dấu phẩy.
// File này không phụ thuộc UIKit/ATT để test được; giá trị thật được gom ở `CTLAppEnvironment.swift`.

/// Link đưa người dùng vào app (universal link hoặc deep link/custom scheme), đã LỌC và bóc tách sẵn.
///
/// Link là input KHÔNG TIN CẬY: app hay trang web nào cũng mở được custom scheme của bạn, nên URL / mã click có thể bị giả
/// để chèn attribution sai hoặc nhồi dữ liệu rất lớn vào event. Vì vậy `init?(url:policy:)`:
/// - chỉ nhận scheme/host trong `Policy` (link lạ → `nil`, không đưa gì vào event);
/// - cắt `url` còn `maxURLBytes`, `targetPath` còn `maxTargetPathBytes`;
/// - chỉ nhận mã click đúng dạng `[A-Za-z0-9_-]`, dài tối đa `maxClickIDLength`.
/// Phía server vẫn phải đối chiếu `parsedClickId` với dữ liệu click của mình trước khi coi là attribution.
struct CTLDeepLink: Equatable, Sendable {

    /// Link nào được phép đi vào event. ĐỔI theo app của bạn.
    struct Policy: Equatable, Sendable {
        /// Custom scheme của app (chữ thường), ví dụ `ctldemo`.
        var allowedSchemes: Set<String>
        /// Host của universal link (chữ thường, khớp chính xác), tức các domain trong Associated Domains của app.
        var allowedHosts: Set<String>

        /// Giá trị của app Demo.
        static let demo = Policy(allowedSchemes: ["ctldemo"], allowedHosts: ["promo.example.com"])
    }

    /// Độ dài tối đa của `deeplinkUrl` trong event (byte UTF-8).
    static let maxURLBytes = 2 * 1024
    static let maxTargetPathBytes = 256
    static let maxClickIDLength = 128
    private static let clickIDCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")

    enum Kind: String, Sendable {
        /// `https://…` (cần cấu hình Associated Domains).
        case universalLink = "universal_link"
        /// Custom scheme, ví dụ `ctldemo://checkout?click_id=abc`.
        case deepLink = "deep_link"
    }

    /// Tên các tham số query có thể chứa mã click (kiểm tra theo thứ tự).
    static let clickIDKeys = ["click_id", "clickid", "clickId"]

    /// URL gốc, cắt còn tối đa `maxURLBytes` (gửi ở `deeplinkUrl`).
    let url: String
    let kind: Kind
    /// Mã click bóc từ query, rỗng nếu không có.
    let parsedClickID: String
    /// Đích điều hướng trong app, rỗng nếu không có: ưu tiên tham số `target`, sau đó là path (với custom scheme,
    /// `ctldemo://checkout` có host `checkout` nên đích là `/checkout`).
    let targetPath: String

    /// `nil` nếu link không thuộc `policy` (scheme/host lạ): link đó KHÔNG được đưa vào event.
    init?(url: URL, policy: Policy = .demo) {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "https" {
            // Universal link chỉ có https; `http://` hay host ngoài danh sách đều bị từ chối.
            guard let host = url.host?.lowercased(), policy.allowedHosts.contains(host) else { return nil }
            kind = .universalLink
        } else {
            guard policy.allowedSchemes.contains(scheme) else { return nil }
            kind = .deepLink
        }
        self.url = CTLPayloadLimit.truncate(url.absoluteString, maxBytes: Self.maxURLBytes)

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = components?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }

        // Mã click sai dạng hoặc quá dài thì bỏ (để rỗng), không cắt: mã bị cắt sẽ khớp nhầm với click khác.
        let clickID = Self.clickIDKeys.lazy.compactMap(value).first ?? ""
        parsedClickID = Self.isValidClickID(clickID) ? clickID : ""

        var path: String
        if let target = value("target") {
            // Đích điều hướng phải là đường dẫn trong app, không nhận URL đầy đủ.
            path = target.hasPrefix("/") && !target.hasPrefix("//") ? target : ""
        } else {
            path = components?.path ?? ""
            if kind == .deepLink, let host = components?.host, !host.isEmpty { path = "/" + host + path }
            if path == "/" { path = "" }
        }
        targetPath = CTLPayloadLimit.truncate(path, maxBytes: Self.maxTargetPathBytes)
    }

    static func isValidClickID(_ value: String) -> Bool {
        !value.isEmpty && value.count <= maxClickIDLength
            && value.unicodeScalars.allSatisfy(clickIDCharacters.contains)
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
    /// Apple Search Ads attribution token (AdServices). Chỉ gửi khi `attStatus == attAuthorized`; trạng thái khác
    /// thì `app_open` gửi chuỗi rỗng dù trường này có giá trị.
    var adservicesToken = ""
    var pasteboardClickID = ""
    var deeplink: CTLDeepLink?

    /// `ATTrackingManager.AuthorizationStatus.authorized.rawValue`.
    static let attAuthorized = 3
}

/// Thông số của event `resume_app` (event_id 12).
struct CTLResumeValues: Equatable, Sendable {
    var sessionID: String
    var keychainInstallID: String
    /// Thời gian app nằm ở nền (ms). `nil` = không biết (không gửi khoá).
    var backgroundDurationMs: Int64?
    var deeplink: CTLDeepLink?
}
