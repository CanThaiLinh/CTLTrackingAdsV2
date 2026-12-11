import Foundation
import Security
import UIKit

/// Lưu IDFV vào KEYCHAIN để `deviceID` ổn định (Install Guide, mục "deviceID").
///
/// Vì sao phải lưu Keychain: `identifierForVendor` (IDFV) ĐỔI GIÁ TRỊ khi người dùng xoá TẤT CẢ app của cùng nhà phát hành
/// rồi cài lại, khiến server tưởng là một thiết bị mới. Item trong Keychain thường còn nguyên sau khi gỡ và cài lại app,
/// nên giá trị lưu lần đầu được dùng mãi về sau.
enum CTLDeviceIDStore {

    /// Đổi theo app của bạn (ví dụ dùng bundle id).
    private static let service = "com.yourcompany.myapp.ctl.deviceid"
    private static let account = "idfv"

    /// Kết quả của lần mở app này (xem `resolve`).
    struct Resolution: Equatable, Sendable {
        /// `deviceID` dùng cho SDK: giá trị đã lưu trong Keychain, hoặc IDFV hiện tại nếu Keychain chưa có.
        let deviceID: String
        /// `true` nếu Keychain CHƯA có `deviceID` → đây là lần đầu mở app trên thiết bị.
        let isFirstOpen: Bool
        /// `true` nếu Keychain đã có `deviceID` nhưng app chưa từng chạy từ lần cài này (dấu vết còn lại sau khi
        /// gỡ và cài lại app).
        let isReinstall: Bool
    }

    /// Khoá UserDefaults đánh dấu "bản cài này đã mở ít nhất một lần". UserDefaults bị xoá khi gỡ app còn Keychain thì
    /// không, nên "Keychain có mà marker không có" nghĩa là cài lại.
    /// (Host dùng UserDefaults phải khai lý do `CA92.1` trong privacy manifest của app.)
    static let launchMarkerKey = "ctl.install.launched"

    /// Gọi MỘT lần khi app khởi động và giữ kết quả (gọi lại sẽ coi là lần mở sau, `isFirstOpen = false`).
    ///
    /// - Keychain chưa có `deviceID` → lần đầu mở app: lấy IDFV (hoặc UUID mới) và lưu lại.
    /// - Keychain đã có → dùng luôn giá trị đó làm `deviceID`, kể cả khi IDFV hiện tại đã khác.
    /// Gọi trên main thread (`UIDevice` yêu cầu).
    @MainActor
    static func resolve(defaults: UserDefaults = .standard) -> Resolution {
        let hadLaunched = defaults.bool(forKey: launchMarkerKey)
        defaults.set(true, forKey: launchMarkerKey)
        if let saved = read() {
            return Resolution(deviceID: saved, isFirstOpen: false, isReinstall: !hadLaunched)
        }
        let value = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        save(value)
        return Resolution(deviceID: value, isFirstOpen: true, isReinstall: false)
    }

    /// IDFV đã lưu trong Keychain. Chưa có thì lấy IDFV hiện tại (hoặc UUID mới nếu hệ thống chưa trả IDFV) rồi lưu lại.
    /// Gọi trên main thread (`UIDevice` yêu cầu).
    @MainActor
    static func persistentIDFV() -> String {
        if let saved = read() { return saved }
        let value = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        save(value)
        return value
    }

    /// Xoá cả marker để lần mở sau coi như cài mới hoàn toàn (dùng cho demo/test).
    static func resetForTesting(defaults: UserDefaults = .standard) {
        delete()
        defaults.removeObject(forKey: launchMarkerKey)
    }

    /// Xoá giá trị đã lưu (ví dụ khi người dùng đăng xuất và bạn muốn cấp định danh mới).
    static func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    // MARK: - Keychain

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func save(_ value: String) {
        delete()
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(value.utf8)
        // Đọc được sau lần mở khoá đầu tiên (app vẫn đọc được khi được đánh thức nền); không chuyển sang máy khác khi restore.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
