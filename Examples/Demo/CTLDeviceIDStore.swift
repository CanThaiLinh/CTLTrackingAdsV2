import Foundation
import os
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
        /// `false` nếu ghi Keychain thất bại: `deviceID` lần này chưa được lưu, lần mở sau có thể khác
        /// (đặc biệt khi IDFV nil và phải sinh UUID). Host nên log/giám sát trường hợp này.
        var isPersisted: Bool = true
    }

    private static let logger = Logger(subsystem: "CTLTrackingAdsDemo", category: "CTLDeviceIDStore")

    /// Khoá UserDefaults đánh dấu "bản cài này đã mở ít nhất một lần". UserDefaults bị xoá khi gỡ app còn Keychain thì
    /// không, nên "Keychain có mà marker không có" nghĩa là cài lại.
    /// (Host dùng UserDefaults phải khai lý do `CA92.1` trong privacy manifest của app.)
    static let launchMarkerKey = "ctl.install.launched"

    /// Gọi MỘT lần khi app khởi động và giữ kết quả (gọi lại sẽ coi là lần mở sau, `isFirstOpen = false`).
    ///
    /// - Keychain chưa có `deviceID` → lần đầu mở app: lấy IDFV (hoặc UUID mới) và lưu lại.
    /// - Keychain đã có → dùng luôn giá trị đó làm `deviceID`, kể cả khi IDFV hiện tại đã khác.
    /// Gọi trên main thread (`UIDevice` yêu cầu).
    ///
    /// Keychain trống nhưng marker đã có (Keychain từng ghi lỗi, hoặc đã `delete()`) thì KHÔNG coi là lần đầu mở app,
    /// để lỗi Keychain không làm `isFirstOpen = true` lặp lại ở mọi lần mở.
    /// - Parameter write: ghi Keychain, trả `true` khi thành công. Chỉ đổi trong test.
    /// - Parameter currentIDFV: IDFV hiện tại của hệ thống. Chỉ đổi trong test.
    @MainActor
    static func resolve(
        defaults: UserDefaults = .standard,
        currentIDFV: @MainActor () -> String? = { UIDevice.current.identifierForVendor?.uuidString },
        write: (String) -> Bool = { save($0) }
    ) -> Resolution {
        let hadLaunched = defaults.bool(forKey: launchMarkerKey)
        defer { defaults.set(true, forKey: launchMarkerKey) }
        if let saved = read() {
            unsaved.set(nil)
            return Resolution(deviceID: saved, isFirstOpen: false, isReinstall: !hadLaunched)
        }
        let value = unsaved.value ?? currentIDFV() ?? UUID().uuidString
        let persisted = write(value)
        unsaved.set(persisted ? nil : value)
        return Resolution(deviceID: value, isFirstOpen: !hadLaunched, isReinstall: false, isPersisted: persisted)
    }

    /// IDFV đã lưu trong Keychain. Chưa có thì lấy IDFV hiện tại (hoặc UUID mới nếu hệ thống chưa trả IDFV) rồi lưu lại.
    /// Gọi trên main thread (`UIDevice` yêu cầu).
    @MainActor
    static func persistentIDFV() -> String {
        if let saved = read() { return saved }
        let value = unsaved.value ?? UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        // Ghi lỗi (`save` đã log OSStatus): giữ giá trị trong bộ nhớ để các lần gọi sau trong lần chạy này không đổi.
        unsaved.set(save(value) ? nil : value)
        return value
    }

    /// Xoá cả marker để lần mở sau coi như cài mới hoàn toàn (dùng cho demo/test).
    static func resetForTesting(defaults: UserDefaults = .standard) {
        delete()
        defaults.removeObject(forKey: launchMarkerKey)
    }

    /// Xoá giá trị đã lưu (ví dụ khi người dùng đăng xuất và bạn muốn cấp định danh mới).
    static func delete() {
        unsaved.set(nil)
        SecItemDelete(baseQuery as CFDictionary)
    }

    private final class UnsavedValue: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: String?
        var value: String? { lock.withLock { stored } }
        func set(_ newValue: String?) { lock.withLock { stored = newValue } }
    }
    private static let unsaved = UnsavedValue()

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

    /// Ghi Keychain. Trả `false` (và log `OSStatus`) nếu thất bại, ví dụ thiếu entitlement hoặc Keychain chưa mở khoá.
    @discardableResult
    private static func save(_ value: String) -> Bool {
        delete()
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(value.utf8)
        // Đọc được sau lần mở khoá đầu tiên (app vẫn đọc được khi được đánh thức nền); không chuyển sang máy khác khi restore.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            logger.error("Không ghi được deviceID vào Keychain, OSStatus=\(status, privacy: .public)")
            return false
        }
        return true
    }
}
