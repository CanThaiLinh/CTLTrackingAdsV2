# CTLTrackingAdsV2 — Hướng dẫn cài đặt

> Dành cho developer của **app sử dụng SDK**. Làm theo thứ tự các mục 1 → 3 là chạy được; mục 4–5 là tham chiếu config và event mẫu.
>
> App demo chạy được nằm ở [`Examples/`](Examples): mở `Examples/CTLTrackingAdsDemo.xcodeproj`, chọn simulator rồi Run. Demo dùng chính package SPM ở thư mục gốc repo này (binary tải từ Release) và `swift-protobuf`. File proto và code mẫu cần copy vào app cũng nằm ở đây. SPM không build thư mục `Examples/`.

## Tổng quan

| | |
|---|---|
| **Tên SDK** | **CTLTrackingAdsV2** (`import CTLTrackingAdsV2`) |
| **Phiên bản hiện tại** | 1.2.2 |
| **Dạng phân phối** | `CTLTrackingAdsV2.xcframework` (binary, không có source), qua Swift Package Manager |
| **Yêu cầu** | Swift, **iOS 17.0+**, Xcode hỗ trợ iOS 17 SDK. Gói SPM khai `platforms: [.iOS(.v17)]` và xcframework build với deployment target iOS 17, nên app có deployment target thấp hơn sẽ **không** thêm được SDK (không có cách hạ ngưỡng ở phía app). Chỉ iOS (device arm64 + simulator arm64) |
| **Điểm vào** | `CTLTrackingAds.shared` (một instance duy nhất) |

---

## 1. Cài đặt bằng Swift Package Manager

Repo SDK: **https://github.com/CanThaiLinh/CTLTrackingAdsV2**

### Cách 1 — Trong Xcode

1. Mở project app, chọn `File ▸ Add Package Dependencies…`
2. Dán `https://github.com/CanThaiLinh/CTLTrackingAdsV2` vào ô tìm kiếm.
3. **Dependency Rule**: `Up to Next Major Version`, bắt đầu từ `1.2.2`.
4. `Add Package` → tick product **`CTLTrackingAdsV2`** → chọn target app → `Add Package`.
5. Kiểm tra: trong code app, `import CTLTrackingAdsV2` biên dịch được.

### Cách 2 — Trong `Package.swift`

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MyApp",
    platforms: [.iOS(.v17)],
    dependencies: [
        .package(url: "https://github.com/CanThaiLinh/CTLTrackingAdsV2", from: "1.2.2"),
    ],
    targets: [
        .target(name: "MyApp", dependencies: [
            .product(name: "CTLTrackingAdsV2", package: "CTLTrackingAdsV2"),
        ]),
    ]
)
```

### Lưu ý khi cài

- **Chỉ dùng SDK từ `1.2.2` trở lên.** Mọi bản dưới `1.2.2` (`1.0.0`, `1.0.1`, `1.1.0`, `1.1.1`, `1.2.0`, `1.2.1`) đã deprecated và không còn được hỗ trợ. Riêng `1.0.0` / `1.0.1`: URL mặc định của hai bản này là `http://` (không mã hoá), nên deviceID, IP, nhà mạng và event có thể bị đọc hoặc sửa trên đường truyền. Nếu `Package.swift` / `Package.resolved` đang ghim bản dưới `1.2.2`, nâng lên bản mới nhất.

- **Nâng lên `1.2.2`: SDK chỉ gửi qua `https://`.** Nếu `config.url` đang là `http://` (không phải `localhost`/`127.0.0.1`), SDK sẽ không gửi và giữ event trong queue. Đổi URL sang `https://`; chỉ môi trường dev mới bật `config.allowsInsecureHTTP = true`.

- SDK **không phụ thuộc thư viện protobuf nào**. Gói SPM có khai báo `swift-protobuf` (từ `1.42.1`) chỉ để app có sẵn runtime cho file `AppInstall.pb.swift` trong `Examples/` (mục 2.1). Không dùng bản thấp hơn `1.42.0`: các bản đó dính lỗi GHSA-pqw5-vq4g-q5x4 (giải mã chậm bậc hai với input cố ý lặp trường). Nên thêm `swift-protobuf` **trực tiếp** vào target app để tự quản lý phiên bản.

---

## 2. Chuẩn bị app

### 2.1. Thêm các file mẫu

Lấy **4 file** (3 file code + file proto) trong thư mục [`Examples/`](Examples):

| File | Công dụng |
|---|---|
| `AppInstall.proto` | Hợp đồng dữ liệu với server (`LogBatch` / `DeviceContext` / `TrackingEvent`); chi tiết cách gửi: tài liệu tracking do team data cung cấp |
| `Demo/Generated/AppInstall.pb.swift` | Code sinh từ `AppInstall.proto` (`CTLLogBatch`, `CTLDeviceContext`, `CTLTrackingEvent`, …) |
| `Demo/CTLTrackingContext+Proto.swift` | Điền thời điểm add event, mạng, IP và thông tin thiết bị do SDK cung cấp vào `CTLTrackingEvent` / `CTLDeviceContext` (`applyCTLContext(_:)`, `ctlMakeTrackedEvent`); chứa `CTLProtoSchema.version` và `CTLHostIdentity` (user + IDFA của app) |
| `Demo/CTLBatchBuilder.swift` | Đóng gói một lô event thành body `LogBatch` gửi server; truyền vào `start(with:batchBuilder:)` |

Các bước:

1. Kéo các file `.swift` vào project và đảm bảo chúng thuộc **target app**.
2. Thêm package **`swift-protobuf`** vào target app (`File ▸ Add Package Dependencies…` → `https://github.com/apple/swift-protobuf`, từ `1.42.1` trở lên). Đây là thư viện mà `AppInstall.pb.swift` cần để biên dịch.
3. Kiểm tra: `CTLTrackingEvent()` biên dịch được và `CTLBatchBuilderFactory.make` có sẵn.
4. Khai báo secret ký event (`extra["sig"]` cho `app_open` và `login_success`, spec 2.5). Secret do team data cấp riêng, **không commit vào repo**:
   - Tạo file `.xcconfig` không commit (thêm vào `.gitignore`), ví dụ `CTL_SIG_SECRET = <secret_key>`, và gắn vào target app (Demo: `Examples/Config/Demo.xcconfig` include tuỳ chọn `Examples/Config/Secrets.xcconfig`; mẫu ở `Examples/Config/Secrets.example.xcconfig`).
   - Thêm vào `Info.plist` của app: key `CTLSigSecret`, giá trị `$(CTL_SIG_SECRET)`.
   - Hoặc cấp lúc chạy: `CTLEventSigner.configure(secretKey:)`.
   - Thiếu secret thì event vẫn gửi nhưng **không có** `sig` (log lỗi qua `os.Logger`, category `EventSigner`).

> ⚠️ `ad_viewability` là `double` trong khoảng 0.0 → 1.0. **Không** gửi NaN/Inf: server trả HTTP 500 cho **cả** batch. Bản mẫu kẹp giá trị bằng `CTLSampleEvents.sanitizedViewability(_:)`.

> **SDK không biết schema.** Khi server gửi file `.proto` mới: sinh lại `.pb.swift` (`protoc --swift_out=. AppInstall.proto`, cần plugin `protoc-gen-swift` của swift-protobuf), rồi sửa `CTLTrackingContext+Proto.swift`, `CTLBatchBuilder.swift` và các hàm dựng event cho khớp. **Không cần cập nhật SDK.** Nếu đổi không tương thích (đổi số tag/kiểu), tăng `CTLProtoSchema.version`.

### 2.2. `deviceID` (IDFV) và IDFA

> Theo `AppInstall.proto`: `device_id` = **IDFV** (SDK: `config.deviceID`), còn **IDFA** là trường riêng `advertising_id` (cùng `limit_ad_tracking`) do **app tự quản lý** trong `CTLHostIdentity` (SDK không đọc, không xin ATT). Không có ATT thì để `advertising_id` rỗng và `limit_ad_tracking = true`. Phần dưới mô tả hai loại định danh và nghĩa vụ khai báo Privacy.


SDK không tự đọc định danh nào và không xin quyền ATT. App truyền **IDFV** vào SDK (`config.deviceID` hoặc `setDeviceID(_:)`); **IDFA không bao giờ đi vào `deviceID`**, nếu app có dùng thì đặt ở `advertising_id`. Hai loại định danh kéo theo nghĩa vụ khai báo Privacy khác nhau (mục 2.3):

| | IDFA | IDFV (`identifierForVendor`) |
|---|---|---|
| Nhận diện | thiết bị **xuyên nhiều app** (quảng cáo/đo lường) | thiết bị trong phạm vi các app **của cùng nhà phát hành** |
| Theo Apple | là **tracking** | **không** tracking |
| Quyền ATT | **bắt buộc** (`NSUserTrackingUsageDescription` + hộp thoại ATT) | không cần |
| Khi bị từ chối / chưa cho phép | trả về toàn số 0 | luôn có giá trị |

Luồng khuyến nghị: `device_id` luôn là IDFV (Keychain); xin ATT chỉ để điền thêm `advertising_id`.

```swift
import AdSupport
import AppTrackingTransparency

// device_id LUÔN là IDFV lưu Keychain (ổn định, không đổi theo ATT). Đặt một lần khi start:
config.deviceID = CTLDeviceIDStore.persistentIDFV()

// IDFA KHÔNG đi vào device_id: chỉ vào advertising_id + limit_ad_tracking (CTLHostIdentity do app quản lý).
ATTrackingManager.requestTrackingAuthorization { status in
    Task { @MainActor in
        let authorized = status == .authorized
        CTLHostIdentityStore.update {
            $0.advertisingID = authorized ? ASIdentifierManager.shared().advertisingIdentifier.uuidString : ""
            $0.limitAdTracking = !authorized
        }
    }
}
```

> ⚠️ **Không** đổi `device_id` giữa IDFA và IDFV theo trạng thái ATT (VD `setDeviceID(IDFA)` khi được cấp, `setDeviceID(IDFV)` khi bị từ chối). Mỗi lần ATT đổi, server sẽ thấy một "thiết bị mới" và các chỉ số new device / retention / attribution bị sai mà không có cảnh báo nào. Demo (`CTLDemoViewModel.requestIDFA`) làm đúng cách trên.

Có thể gọi `setDeviceID` bất cứ lúc nào sau `start`; chỉ các event `track` **sau đó** mới mang giá trị mới.

#### Nếu dùng IDFV: BẮT BUỘC lưu vào Keychain

`identifierForVendor` **đổi giá trị** khi người dùng xoá **tất cả** app của cùng nhà phát hành rồi cài lại. Nếu đọc IDFV trực tiếp mỗi lần, người dùng đó sẽ thành "thiết bị mới" trên server và dữ liệu bị đứt đoạn. Vì vậy:

- **Lần đầu** lấy IDFV rồi **lưu vào Keychain**.
- **Các lần sau** luôn đọc giá trị từ Keychain, không đọc lại `identifierForVendor`.

Item Keychain thường còn nguyên sau khi gỡ và cài lại app, nên giá trị ổn định. Đoạn mã dưới đây làm đúng việc đó (đổi `service` theo app của bạn):

```swift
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
    private static let service = "com.yourcompany.myapp.ctl.deviceid" //giá trị theo app của bạn quy định
    private static let account = "idfv" //giá trị theo app của bạn quy định

    /// IDFV đã lưu trong Keychain. Chưa có thì lấy IDFV hiện tại (hoặc UUID mới nếu hệ thống chưa trả IDFV) rồi lưu lại.
    /// Gọi trên main thread (`UIDevice` yêu cầu).
    @MainActor
    static func persistentIDFV() -> String {
        if let saved = read() { return saved }
        let value = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        save(value)
        return value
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

    /// Trả `false` nếu ghi thất bại (thiếu entitlement, Keychain chưa mở khoá…): nên log `OSStatus` để chẩn đoán.
    @discardableResult
    private static func save(_ value: String) -> Bool {
        delete()
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(value.utf8)
        // Đọc được sau lần mở khoá đầu tiên (app vẫn đọc được khi được đánh thức nền); không chuyển sang máy khác khi restore.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess { print("CTLDeviceIDStore: ghi Keychain lỗi OSStatus=\(status)") }  // thay bằng logger của app
        return status == errSecSuccess
    }
}
```

Đoạn trên là bản rút gọn. Bản đầy đủ ở `Examples/Demo/CTLDeviceIDStore.swift` (nên copy nguyên file) có thêm `resolve()` cho `isFirstOpen` / `isReinstall` (mục 5.1), và khi ghi Keychain lỗi thì giữ `deviceID` trong bộ nhớ để mọi event của lần chạy đó dùng cùng một giá trị (nếu không, IDFV nil + Keychain lỗi sẽ sinh UUID mới ở mỗi lần gọi).

### 2.3. Khai báo Privacy (manifest và App Store Connect)

Bắt buộc với app đưa lên App Store. Đây là **tờ khai pháp lý**: nội dung dưới đây là hướng dẫn kỹ thuật, quyết định cuối cùng (có "tracking" hay không, mục đích sử dụng) phải do chủ sản phẩm và pháp lý của app xác nhận.

#### a) Thu thập (Collect) khác theo dõi (Track)

- **Collect**: dữ liệu **rời khỏi máy** gắn với thiết bị/người dùng. SDK này luôn gửi dữ liệu lên server nên **luôn phải khai**, kể cả khi không tracking.
- **Track**: dùng định danh để nhận ra cùng một thiết bị **xuyên nhiều app** cho quảng cáo/đo lường. Đây là khái niệm hẹp hơn và gắn với ATT. Dùng IDFA = tracking; dùng IDFV = không tracking.

#### b) SDK đã khai sẵn gì

SDK đóng gói sẵn file `PrivacyInfo.xcprivacy` (Xcode gom vào Privacy Report khi bạn archive app). Nó khai các loại dữ liệu SDK gửi ra server, đều **liên kết với thiết bị** và **không** ở trạng thái tracking:

| Loại dữ liệu (theo Apple) | Dữ liệu SDK gửi |
|---|---|
| **Device ID** | `deviceID` (IDFV do app truyền) |
| **Product Interaction** | thời điểm và nội dung event |
| **Other Data Types** | model máy, tên máy, hệ điều hành + phiên bản, hãng, ngôn ngữ, múi giờ, kích thước màn hình, máy ảo hay không, phiên bản SDK, loại mạng (wifi/cellular), nhà mạng (nếu app truyền), bundle id + version + build của app |
| **Coarse Location** | địa chỉ IP (app truyền, hoặc SDK tự lấy khi app bật `ipResolution`; mặc định tắt). IP cho phép suy ra vị trí xấp xỉ |

Manifest của SDK: `NSPrivacyTracking = false`, không có tracking domain, không dùng API thuộc nhóm "required reason". **Có tracking hay không do app quyết định** (dùng IDFA hay IDFV), nên SDK không tự bật cờ tracking để không gắn tracking oan cho những app chỉ dùng IDFV.

> Tờ khai không tracking chỉ đúng khi phía server không ghép `deviceID` + IP + thuộc tính thiết bị với dữ liệu của bên khác cho mục đích quảng cáo; chủ sản phẩm và pháp lý của app cần xác nhận điều này với bên vận hành server.
>
> SDK không phân biệt được IDFA với IDFV (cùng là UUID). SDK chỉ chặn được một trường hợp: `deviceID` là IDFA toàn số 0 (ATT bị từ chối) thì bị bỏ qua và ghi log lỗi. Việc truyền đúng IDFV là trách nhiệm của app.

#### c) App phải làm gì theo lựa chọn `deviceID`

**Phương án A — dùng IDFA (có tracking):**

1. Xin ATT; thêm vào `Info.plist`:
   ```xml
   <key>NSUserTrackingUsageDescription</key>
   <string>Dùng để xác minh thiết bị phục vụ đo lường quảng cáo.</string>
   ```
2. Trong `PrivacyInfo.xcprivacy` **của app**:
   ```xml
   <key>NSPrivacyTracking</key>
   <true/>
   <key>NSPrivacyTrackingDomains</key>
   <array>
       <string>&lt;domain-tracking&gt;</string>   <!-- domain nhận IDFA, do bên cung cấp SDK thông báo -->
   </array>
   ```
   và khai `DeviceID` với `NSPrivacyCollectedDataTypeTracking = true`, purpose gồm `NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising`.
3. **Lưu ý quy tắc chặn của Apple**: domain nằm trong `NSPrivacyTrackingDomains` **chỉ kết nối được khi người dùng đã cấp quyền ATT**. Nếu người dùng từ chối hoặc chưa được hỏi, mọi kết nối tới domain đó **bị hệ thống chặn** (kể cả gói dữ liệu IDFV vô hại, vì chặn tính theo domain chứ không theo nội dung). Vì vậy nếu app muốn rơi về IDFV khi bị từ chối ATT, hãy dùng **hai endpoint riêng** (một cho IDFA nằm trong danh sách tracking domain, một cho IDFV không nằm trong danh sách) và đặt `config.url` tương ứng với trạng thái ATT. Hỏi bên cung cấp SDK về endpoint cho từng trường hợp.

**Phương án B — chỉ dùng IDFV (không tracking):**

- **Không** gọi ATT, **không** cần `NSUserTrackingUsageDescription`, **không** import `AdSupport`.
- **Không** đặt `NSPrivacyTracking = true` và không liệt kê tracking domain trong manifest của app.
- Manifest của SDK đã khai bốn loại dữ liệu ở bảng trên, app không phải khai lại trong manifest.

#### d) App Store Connect → App Privacy

| Loại dữ liệu | Phương án A (IDFA) | Phương án B (IDFV) |
|---|---|---|
| Device ID | **Linked to the user** + **Used to Track You** | **Linked to the user** (không đánh dấu tracking) |
| Product Interaction | Linked to the user | Linked to the user |
| Coarse Location (do IP) | Linked to the user | Linked to the user |
| Other Data Types (model máy, OS, ngôn ngữ, nhà mạng, loại mạng, thông tin app) | Linked to the user | Linked to the user |

"Không tracking" **không có nghĩa** là "không khai gì": app vẫn phải khai các loại dữ liệu trên ở mục **Data Linked to You**. Nhãn **Coarse Location** xuất hiện trên trang App Store của app là do SDK gửi địa chỉ IP.

#### e) Dữ liệu do chính app đặt vào event

SDK chỉ khai những gì **SDK tự đưa vào** event và việc gửi nội dung event. Mọi trường **app tự gán** vào event/context (ví dụ `user_id`, `advertising_id`, `campaign_id`, `banner_id`, `price_micros`, `referer`, `extra`…) là dữ liệu **app thu thập**: app phải tự khai trong manifest và App Privacy của mình (ví dụ `User ID`, `Advertising Data`, `Browsing History` tuỳ nội dung).

#### f) Những lỗi hay gặp

- **Bật `NSPrivacyTracking = true` mà không làm ATT**: tracking domain bị chặn khi chưa có quyền, SDK không gửi được event; IDFA toàn số 0; app có nguy cơ bị Apple từ chối. Đã tracking thì ATT là bắt buộc.
- **Dùng một domain cho cả IDFA và IDFV**: nhánh IDFV bị chặn đúng lúc người dùng từ chối ATT.
- **Nghĩ "không tracking" nên không phải khai**: vẫn phải khai ở **Data Linked to You**.
- **Dùng IDFA chỉ để phân biệt thiết bị trong app của mình**: chọn sai công cụ; dùng IDFV (kèm Keychain) để tránh nghĩa vụ tracking và ATT.

---

## 3. Cách sử dụng

### 3.1. Khởi động SDK (một lần, khi app khởi động)

Event `track` **trước khi** `start` sẽ bị bỏ qua. SDK tự theo dõi background/foreground, không cần xử lý thêm.

> ⚠️ **`CTLTrackingConfig()` không truyền `url` sẽ gửi thẳng lên server production.** Khi phát triển, chạy thử hoặc chạy test tự động, hãy truyền `url` của server thử (`CTLTrackingConfig(url: …)`, có thể là một HTTP server cục bộ trả 2xx), nếu không dữ liệu thử sẽ lẫn vào dữ liệu thật. Chỉ để trống `url` ở bản phát hành. App demo mặc định trỏ `http://localhost:8080/aptklin`, và không tự start khi `url` trống hoặc trỏ production.

**SwiftUI:**

```swift
import SwiftUI
import CTLTrackingAdsV2

@main
struct MyApp: App {
    init() {
        var config = CTLTrackingConfig()          // không truyền url = dùng URL mặc định của SDK
        config.isLoggingEnabled = true            // chỉ bật khi debug
        config.schemaVersion = CTLProtoSchema.version              // phiên bản proto của app
        config.httpHeaders = CTLBatchBuilderFactory.contentType    // Content-Type: application/octet-stream
        CTLTrackingAds.shared.start(with: config, batchBuilder: CTLBatchBuilderFactory.make)
    }
    var body: some Scene { WindowGroup { ContentView() } }
}
```

**UIKit:**

```swift
func application(_ application: UIApplication,
                 didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    var config = CTLTrackingConfig()
    config.isLoggingEnabled = true
    config.schemaVersion = CTLProtoSchema.version
    config.httpHeaders = CTLBatchBuilderFactory.contentType
    CTLTrackingAds.shared.start(with: config, batchBuilder: CTLBatchBuilderFactory.make)
    return true
}
```

### 3.2. Gửi event

```swift
let identity = CTLHostIdentityStore.current       // user/IDFA lúc phát sinh event (chụp TRƯỚC closure)
CTLTrackingAds.shared.track { context in          // context: thời điểm add + thông tin thiết bị do SDK cung cấp
    var event = CTLTrackingEvent()                // cấu trúc event (AppInstall.pb.swift)
    event.eventID = 3                             // mã event do team data quy định
    event.logType = 1
    event.content.postID = "123"
    // Điền event_uuid + thời gian + mạng + IP, dựng context thiết bị/user, trả về 2 khối byte protobuf đã serialize.
    return try ctlMakeTrackedEvent(event, context: context, identity: identity)
}
```

Context (thiết bị + user) đi kèm từng event: SDK gom các event có **cùng context** vào một batch và tự tách batch khi context đổi (ví dụ user đăng nhập/đăng xuất).

- Closure chạy **bất đồng bộ** trên queue của SDK: giữ ngắn, **không gọi ngược vào SDK** trong closure.
- `throw` trong closure, hoặc trả về payload/context không phải protobuf hợp lệ → event bị bỏ (có log nếu bật log).
- Thời điểm add (`context.timestamp`) được ghi ngay lúc gọi `track`, giữ nguyên khi gửi lại hoặc khi app khởi động lại.
- Mẫu cho từng loại event: mục 5.

### 3.3. Khi nào SDK gửi

| Trigger | Mặc định |
|---|---|
| Đủ số event đang chờ | 20 event (`numberLimit`) |
| Định kỳ | mỗi 15 giây (`timeInterval`) |
| Event gửi ngay: `track(isForceSend: true) { … }` hoặc `flush()` | ngay lập tức |
| Vừa có mạng lại | ngay lập tức |

- Một lần chỉ có một task gửi; trigger đến lúc đang gửi được hoãn đến khi xong. Mỗi task tối đa 200 event (`maxBatchSize`).
- Mọi mã **HTTP 2xx** (200, 201, 202, 204…) là thành công. 5xx / 429 / lỗi mạng khi vẫn online → retry theo exponential backoff 2s→32s (trần 60s, jitter ±20%, 429 theo `Retry-After`), tối đa 5 retry mỗi chu kỳ rồi giữ event lại offline queue (2.000 event / 7 ngày). 4xx khác 429 (400, 401, 403, 413…) → bỏ batch ngay.
- **Không có mạng thì không gửi**; event nằm yên trong SQLite và gửi khi có mạng lại. Không mất khi app bị kill.
- **Database nội bộ**: nâng cấp SDK có đổi cấu trúc bảng thì SDK **migrate** và giữ event chưa gửi. Người dùng hạ phiên bản app (database do SDK mới hơn tạo) mà cấu trúc vẫn đọc được thì SDK cũ dùng tiếp, không mất event. Chỉ khi cấu trúc bảng không đọc được (ví dụ database của `1.0.x`) SDK mới tạo lại bảng và bỏ event chưa gửi: SDK ghi một dòng mức error vào unified log và báo qua `onEventsDropped` (`.databaseReset`). SDK không backup file database cũ (bản sao sẽ giữ dữ liệu quá 7 ngày và `clearUserEvent` không xoá được).
- **Chỉ gửi qua HTTPS**: URL không phải `https://` (kể cả `config.url` lẫn `publicIPServiceURL`) thì SDK **không gửi**, event nằm lại offline queue và SDK ghi log lỗi. Ngoại lệ: host loopback (`localhost`, `127.0.0.1`, `::1`) cho mock server trên máy. Môi trường dev cần `http://` trong LAN thì bật `config.allowsInsecureHTTP = true` (và tự khai ATS exception); không bật ở bản phát hành.
- **`batchBuilder` lỗi**: SDK dựng thử từng event để cô lập event hỏng; event hỏng được giữ lại và thử lại ở các lần gửi sau (cách nhau ít nhất `timeInterval`), chỉ bị bỏ sau 3 lần lỗi (`.unbuildable`). Nhóm event chỉ lỗi khi gộp chung (ví dụ builder giới hạn kích thước) được chia nhỏ, không bỏ event nào.
- **Redirect**: SDK chỉ đi theo redirect **cùng origin** (cùng scheme, host và port). Redirect sang origin khác, kể cả `https` → `http`, bị từ chối: batch không bị gửi lại sang host đó, lần gửi tính là lỗi tạm và được retry như 5xx. Khi đổi domain server, hãy cập nhật `config.url` thay vì dựa vào redirect. Request lấy IP public (`ipResolution = .publicIP`) theo cùng quy tắc.
- App xuống **background**: SDK flush event đang chờ (nếu có mạng), hoàn tất task đang gửi dở rồi tạm dừng; quay lại foreground thì chạy tiếp.

### 3.4. Các hàm khác

```swift
CTLTrackingAds.shared.flush()                         // gửi ngay các event đang chờ
CTLTrackingAds.shared.setDeviceID("…")                // cập nhật deviceID = IDFV Keychain (nil để xoá); KHÔNG truyền IDFA
CTLTrackingAds.shared.setIP("1.2.3.4")                // IP do app cung cấp (nil: theo ipResolution, mặc định không có IP)
CTLTrackingAds.shared.updateConfig(newConfig)         // đổi cấu hình khi đang chạy
CTLTrackingAds.shared.pendingEventCount { print($0) } // số event đang chờ (debug)
CTLTrackingAds.shared.logHandler = { print($0) }      // nhận từng dòng log (cần isLoggingEnabled)
CTLTrackingAds.shared.onEventsDropped = { report in   // SDK bỏ event: lý do + số lượng (gán TRƯỚC start)
    Analytics.log("tracking_drop", ["reason": "\(report.reason)", "count": report.count])
}
CTLTrackingAds.shared.stop()                          // dừng hẳn; event chưa gửi vẫn còn trong database

// Xoá toàn bộ dữ liệu đang lưu (đăng xuất / người dùng yêu cầu xoá dữ liệu)
CTLTrackingAds.shared.clearUserEvent { result in
    if case .success(let count) = result { print("Đã xoá \(count) event") }
}
```

`clearUserEvent` xoá database và list event đang chờ (ghi đè nội dung, không còn đọc lại được từ file) và huỷ request đang gửi dở. Dữ liệu **đã gửi lên server** thì SDK không thu hồi được.

#### `onEventsDropped`: biết khi nào SDK bỏ event

Gán **trước** `start(with:)` (database phải tạo lại bảng được phát hiện ngay trong `start`). Callback chạy trên queue riêng của SDK (không phải main, gọi lại SDK trong callback không bị deadlock), không phụ thuộc `isLoggingEnabled`, và chỉ chứa lý do + số lượng + `schemaVersion`, **không** chứa nội dung event. `clearUserEvent` và gửi thành công không được báo.

| `CTLDropReason` | Khi nào |
|---|---|
| `.databaseReset(storedVersion:)` | Lúc `start`: cấu trúc bảng trong database không đọc được, phải tạo lại |
| `.notStarted` | `track` khi SDK chưa `start` / đã `stop` |
| `.trackFailed` | Closure `build` throw, trả byte không phải protobuf, hoặc ghi database lỗi |
| `.malformedPayload` / `.missingContext` | Dữ liệu trong database bị hỏng |
| `.unbuildable` | `batchBuilder` không dựng được event sau 3 lần thử |
| `.rejectedByServer(statusCode:)` | Server trả 4xx (khác 429) |
| `.retryLimitExceeded` | Quá `maxRetryCount` (chỉ khi app đặt số dương) |
| `.expired` / `.storageFull` | Quá `maxEventAge` / vượt `maxStoredEvents` |

---

## 4. Config của SDK — `CTLTrackingConfig`

Mọi giá trị đều có mặc định; `CTLTrackingConfig()` không truyền gì vẫn chạy được. Giá trị không hợp lệ (âm, bằng 0) được SDK tự ép về giá trị hợp lệ gần nhất.

| Thuộc tính | Mặc định | Ý nghĩa |
|---|---|---|
| **Server** | | |
| `url: URL?` | `nil` → URL mặc định của SDK | URL server nhận log (POST body protobuf). URL mặc định là server **production**: khi thử nghiệm phải truyền URL server thử (mục 3.1) |
| `isServerDebugEnabled` | `false` | `true`: thêm `?debug=true` vào URL (hoặc `&debug=true` nếu URL đã có query); server trả response debug để log. `false`: SDK **xoá** mọi query `debug` khỏi URL, kể cả khi app tự viết vào `url`. Tắt ở bản phát hành |
| `allowsInsecureHTTP` | `false` | Cho phép gửi qua `http://` (áp dụng cho `url` và `publicIPServiceURL`). Mặc định chỉ `https://` (và host loopback) được dùng; URL khác thì SDK không gửi, event nằm lại queue. Chỉ bật cho môi trường dev |
| `requestTimeout` | `30` (giây) | Timeout mỗi request |
| `httpHeaders` | `[:]` | Header bổ sung. SDK không tự set `Content-Type` |
| **Cơ chế gửi** | | |
| `numberLimit` | `20` | Gửi khi đủ bấy nhiêu event chờ |
| `timeInterval` | `15` (giây) | Gửi định kỳ |
| `maxBatchSize` | `200` | Tối đa event mỗi task gửi |
| `maxRetryCount` | `-1` | Giới hạn tuỳ chọn số lần **retry** của mỗi event: **số âm (`-1`, `CTLTrackingConfig.unlimitedRetryCount`) = không giới hạn**; `3` = tối đa 4 lần thử rồi xoá; `0` = không retry |
| `maxStoredEvents` | `2_000` | Giới hạn offline queue; vượt thì xoá event cũ nhất (FIFO) |
| `maxEventAge` | `604_800` (7 ngày, giây) | Tuổi tối đa của event trong queue; `<= 0` = không giới hạn |
| **Thông tin do app cung cấp** | | |
| `deviceID` | `nil` | IDFV lưu Keychain (có thể cập nhật sau bằng `setDeviceID`). Không đặt IDFA ở đây, xem mục 2.2. IDFA toàn số 0 (`00000000-…`, ATT bị từ chối) bị SDK bỏ qua và ghi log lỗi |
| `carrier` | `nil` | Tên nhà mạng (SDK không tự lấy vì `CTCarrier` đã deprecated) |
| `ip` | `nil` | IP do app cung cấp; có giá trị thì luôn dùng, SDK không tự lấy |
| `ipResolution` | `.disabled` | Cách SDK tự lấy IP khi `ip == nil`. `.disabled` (mặc định): không tự lấy, SDK **không gọi dịch vụ nào bên ngoài**. `.localInterface`: IP của interface mạng, không request. `.publicIP`: hỏi dịch vụ do **app tự chỉ định** ở `publicIPServiceURL`, **phát sinh request GET** tới đó (chỉ bật khi đã thẩm định và whitelist domain đó); chưa đặt `publicIPServiceURL` thì không gọi gì |
| `publicIPServiceURL` | `nil` | Dịch vụ trả IP public dạng text, **do app tự cấu hình**. Chỉ được gọi khi `ipResolution = .publicIP`; SDK đọc tối đa 64 byte và bỏ kết quả là IP private/loopback. SDK không có dịch vụ mặc định và không nhúng địa chỉ bên thứ ba nào: để `nil` thì `.publicIP` không gọi gì |
| **Log** | | |
| `isLoggingEnabled` | `false` | Bật log, mọi dòng có tiền tố `[CTLTrackingAdsLog]` |

Hằng số: `CTLTrackingConfig.defaultNumberLimit` (20), `defaultTimeInterval` (15), `defaultMaxRetryCount` (-1), `unlimitedRetryCount` (-1), `defaultMaxBatchSize` (200), `defaultMaxStoredEvents` (2.000), `defaultMaxEventAge` (7 ngày), `defaultRequestTimeout` (30). Hằng `defaultPublicIPServiceURL` đã bị **xoá**: không dùng trong code của app.

### Ví dụ config đầy đủ

```swift
var config = CTLTrackingConfig()                   // hoặc CTLTrackingConfig(url: URL(string: "https://…")!)

// Server
config.isServerDebugEnabled = false
config.requestTimeout = 30
config.httpHeaders = ["X-App": "MyApp"]

// Cơ chế gửi
config.numberLimit = 20
config.timeInterval = 15
config.maxBatchSize = 200
config.maxRetryCount = -1                          // mặc định: không giới hạn theo số lần (backoff + 5 retry/chu kỳ luôn áp dụng)
config.maxStoredEvents = 2_000
config.maxEventAge = 7 * 24 * 3600

// Thông tin do app cung cấp
config.deviceID = nil                              // cập nhật sau bằng setDeviceID(_:)
config.carrier = "Viettel"
config.ip = nil
config.ipResolution = .disabled                    // mặc định: SDK không tự lấy IP, không gọi dịch vụ ngoài
// Muốn SDK tự lấy IP public: app tự chỉ định dịch vụ (SDK không có dịch vụ mặc định, để nil thì không gọi gì)
// config.ipResolution = .publicIP
// config.publicIPServiceURL = URL(string: "https://<dịch-vụ-IP-của-bạn>")

// Log
config.isLoggingEnabled = true

// Proto + gửi
config.schemaVersion = CTLProtoSchema.version              // phiên bản proto của app (tăng khi đổi proto không tương thích)
config.httpHeaders = CTLBatchBuilderFactory.contentType    // server yêu cầu application/octet-stream, không gzip

CTLTrackingAds.shared.start(with: config, batchBuilder: CTLBatchBuilderFactory.make)
```

Thứ tự ưu tiên của `ip`: `config.ip` / `setIP(_:)` → IP SDK tự lấy theo `ipResolution` (mặc định `.disabled`, tức `context.ip == nil`; server vẫn thấy IP public của request qua HTTP header).

---

## 5. Event mẫu

> **Mã `event_id` / `log_type` do team data quy định**. Hai event mở app và resume dùng mã **chính thức** (`log_type = 1`: `event_id = 1` là `app_open`, `event_id = 12` là `resume_app`). `login_success` dùng mã `3004` (event được ký `extra["sig"]` theo spec 2.5), mẫu dùng `3005` cho đăng xuất. Các mã còn lại trong mẫu chỉ là ví dụ: hãy thay bằng mã thật. Toàn bộ code mẫu nằm ở file **`Examples/Demo/CTLSampleEvents.swift`**, có thể copy vào project.

| # | Event | Hàm mẫu | Trường chính | Gửi |
|---|---|---|---|---|
| 1 | Mở app (`event_id 1`) | `trackAppOpen(_ values:)` | toàn bộ trong `extra` (xem 5.1, cuối mục này) | **gửi ngay** |
| 1b | Resume app (`event_id 12`) | `trackResumeApp(_ values:)` | `extra`: `sessionId`, `backgroundDurationMs`, deeplink | thường; **gửi ngay** nếu kèm deeplink |
| 2 | Xem trang / bài viết | `trackPageView(pageID:postID:categoryID:boxID:referer:)` | `content.*` | thường |
| 3 | Lật chủ đề / thời gian đọc | `trackFlipTopic(itemID:pageID:durationMs:)` | `content.itemID`, `content.pageID`, `extra["duration_ms"]` | thường |
| 4 | Xem video | `trackVideoPlay(videoID:videoPlayID:positionMs:durationMs:)` | `video.videoID`, `video.videoPlayID`, `video.videoTimestamp`, `video.duration` | thường |
| 5 | Quảng cáo hiển thị | `trackAdImpression(requestID:bannerID:campaignID:zoneID:dspID:priceMicros:viewability:)` | `ad.*`, `ad.adsTimestampMs`, `ad.adViewability` (kẹp 0…1, NaN → 0), `ad.currency` khi có giá | thường |
| 6 | Quảng cáo nhấn | `trackAdClick(requestID:bannerID:campaignID:zoneID:dspID:priceMicros:)` | như trên (không có `adsTimestampMs` / `adViewability`; cùng `requestID` với impression) | thường |
| 7 | Lỗi (`event_id 13`) | `trackError(code:message:stacktrace:)` | `video.errorCode`, `extra["message"]`, `extra["stacktrace"]` (cắt ≤ 4 KB bằng `CTLPayloadLimit`) | thường |
| 7b | Lỗi API (`event_id 29`) | `trackAPIError(code:request:response:)` | `video.errorCode`, `extra["request"]`, `extra["response"]` (mỗi trường cắt ≤ 4 KB) | thường |
| 8 | Đăng nhập (`event_id 3004`) / đăng xuất (`event_id 3005`) | `trackLogin(userID:)` | đổi `user_id` trong context; `login_success` có `extra["sig"]`, đăng xuất không ký | **gửi ngay** (`isForceSend: true`) |

Cách gọi:

```swift
// app_open / resume_app: không gọi tay, để CTLAppLifecycleTracker gọi (xem 5.1, cuối mục này)
CTLSampleEvents.trackPageView(pageID: "home", postID: "123", categoryID: "news")
CTLSampleEvents.trackFlipTopic(itemID: "123", pageID: "2", durationMs: 1000)
CTLSampleEvents.trackVideoPlay(videoID: "v1", videoPlayID: UUID().uuidString, positionMs: 12_000, durationMs: 95_000)
CTLSampleEvents.trackAdImpression(requestID: "req-1", bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
CTLSampleEvents.trackAdClick(requestID: "req-1", bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
CTLSampleEvents.trackError(code: 500, message: "timeout", stacktrace: Thread.callStackSymbols.joined(separator: "\n"))
CTLSampleEvents.trackAPIError(code: 502, request: requestText, response: responseText)   // tự cắt 4 KB mỗi trường
CTLSampleEvents.trackLogin(userID: "user-1")            // đổi user rồi gửi ngay ("" = đăng xuất)
```

**Đăng nhập / đăng xuất:** event đã add trước đó giữ `user_id` cũ (SDK lưu context kèm từng event), event mới mang `user_id` mới; SDK tự tách thành 2 batch và gửi nối tiếp ngay (đúng yêu cầu của server: không trộn user trong một batch).

Các trường thiết bị (`device_id`, `os_*`, `device_*`, `screen_*`, `language`, `timezone`, …) nằm trong `DeviceContext`; `event_uuid`, `client_time_ms`, `network_status`, `local_ip` được `applyCTLContext(_:)` điền tự động từ context của SDK, nên không cần gán trong từng event. `event_uuid` sinh một lần lúc add và giữ nguyên khi retry; `send_time_ms` do SDK tính lại mỗi lần gửi.

**Gợi ý:** gói các event riêng của app thành một lớp tiện ích như `CTLSampleEvents` (một hàm cho mỗi loại event), thay vì dựng `CTLTrackingEvent` rải rác trong code giao diện.

### 5.1. Mở app lần đầu, resume app, universal link và deep link

Code mẫu: `Examples/Demo/CTLDeviceIDStore.swift`, `Examples/Demo/CTLAppOpenEvents.swift`, `Examples/Demo/CTLAppLifecycleTracker.swift`, `Examples/Demo/CTLAppEnvironment.swift` và phần "bootstrap" trong `Examples/Demo/CTLDemoViewModel.swift`.

**`deviceID` và mở app lần đầu (Keychain).** Khi app khởi động, gọi `CTLDeviceIDStore.resolve()` một lần:

| Keychain | UserDefaults marker | Kết quả |
|---|---|---|
| chưa có `deviceID` | chưa có | `isFirstOpen = true`; lấy IDFV (hoặc UUID mới), lưu vào Keychain |
| chưa có `deviceID` | đã có (Keychain từng ghi lỗi, hoặc đã `delete()`) | `isFirstOpen = false`, `isReinstall = false`; lấy IDFV (hoặc UUID mới) và thử lưu lại. Lỗi Keychain không làm `isFirstOpen` lặp lại ở mọi lần mở |
| đã có | chưa có (vừa cài lại) | `isFirstOpen = false`, `isReinstall = true`; **dùng luôn** giá trị trong Keychain |
| đã có | đã có | `isFirstOpen = false`, `isReinstall = false` |

`deviceID` trả về được gán cho `config.deviceID` (trường `device_id`) và cũng là `keychainInstallId` trong `extra`. Kết quả còn có `isPersisted`: `false` nghĩa là ghi Keychain thất bại (`OSStatus` được log), `deviceID` lần này chưa được lưu và lần mở sau có thể khác; app nên log/giám sát trường hợp này (demo in cảnh báo trong `bootstrap()`). Marker dùng `UserDefaults` nên app cần khai lý do `CA92.1` trong privacy manifest của chính app.

**Khi nào gửi gì** (`CTLAppLifecycleTracker`, thuần logic, có test):

| Tình huống | Event |
|---|---|
| Lần `active` đầu tiên sau khi khởi động | `app_open` (kèm deeplink nếu app được mở bằng link) |
| Quay lại từ background | `resume_app` (kèm `backgroundDurationMs`; kèm deeplink nếu có) |
| Link đến khi app đang chạy | `resume_app` kèm deeplink, gửi ngay |
| `inactive ↔ active` (Control Center, cuộc gọi) | không có event |

Link làm app khởi động đến sau scene `active` vài chục ms, nên tracker chờ **400 ms** để gắn link vào đúng `app_open`/`resume_app` (một lần mở app là **một** event có deeplink, không phải hai).

**`extra` của `app_open`** (mọi giá trị là chuỗi vì proto chỉ có `map<string,string>`): `isFirstOpen`, `isReinstall`, `keychainInstallId`, `idfv`, `ifa`, `attStatus` (0 Not Determined, 1 Restricted, 2 Denied, 3 Authorized), `screenScale`, `languages` (nối bằng dấu phẩy, chữ thường), `adservicesToken`, `pasteboardClickId`, 4 khoá deeplink `hasDeeplink`, `deeplinkUrl`, `parsedClickId`, `targetPath`, và `sig` (chữ ký, chỉ có khi đã khai secret ở mục 2.1). `resume_app`: `sessionId`, `keychainInstallId`, `backgroundDurationMs` và 4 khoá deeplink.

**Universal link và deep link.** Cùng một luồng, cùng 4 khoá deeplink; demo thêm khoá `linkType` (`universal_link` / `deep_link`, tài liệu chưa có khoá này, xoá ở `CTLDeepLink.extras(for:)` nếu server không cần). `parsedClickId` bóc từ query `click_id` / `clickid` / `clickId`; `targetPath` lấy từ query `target`, nếu không có thì từ path (custom scheme: `ctldemo://checkout` → `/checkout`).

```swift
WindowGroup {
    ContentView()
        .task { model.bootstrap() }                       // Keychain → app_open → start SDK
        .onOpenURL { model.handleIncomingURL($0) }        // deep link (và cả universal link)
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            // `webpageURL` có thể nil: KHÔNG force-unwrap (app sẽ crash).
            if let url = activity.webpageURL { model.handleIncomingURL(url) }
        }
        .onChange(of: scenePhase) { _, phase in model.scenePhaseChanged(phase) }   // resume_app
}
```

> 🔒 **Dữ liệu từ link là input không tin cậy.** Bất kỳ app hay trang web nào cũng mở được custom scheme (`ctldemo://…`), nên `deeplinkUrl` / `parsedClickId` có thể bị giả để chèn attribution sai. Trước khi đưa vào event: chỉ nhận scheme/host của chính bạn, chỉ lấy các query param cần thiết (whitelist), giới hạn độ dài. `CTLDeepLink` (file `CTLAppOpenEvents.swift` gửi kèm) đã làm sẵn: `init?(url:policy:)` trả `nil` với link ngoài `CTLDeepLink.Policy`, cắt `deeplinkUrl` còn 2 KB và `targetPath` còn 256 byte, chỉ nhận mã click dạng `[A-Za-z0-9_-]` dài tối đa 128 ký tự. **Hãy đổi `CTLDeepLink.Policy.demo` thành scheme và domain của app bạn.** Phía server không nên coi `click_id` từ app là bằng chứng attribution nếu chưa đối chiếu với dữ liệu click phía server.

Để deep link chạy cần khai scheme trong Info.plist (`CFBundleURLTypes`; demo dùng `ctldemo`). **Universal link thật cần thêm** Associated Domains (`applinks:<domain của bạn>`) và file `apple-app-site-association` trên domain đó; demo không bật sẵn vì cần domain và provisioning profile của bạn, nên chỉ có nút "Giả lập universal link". Thử deep link: `xcrun simctl openurl booted "ctldemo://checkout?click_id=abc"`.

Lưu ý: `pasteboardClickId` để rỗng vì đọc `UIPasteboard` làm iOS 16+ hiện hộp thoại "Allow Paste"; `adservicesToken` chỉ có trên máy thật và **chỉ lấy, chỉ gửi khi ATT = Authorized** (`attStatus` 3): demo không gọi `AAAttribution.attributionToken()` trước khi người dùng cấp ATT, và `makeAppOpen` gửi chuỗi rỗng nếu `attStatus` khác 3. Thông số `app_open` được quy định trong tài liệu tracking do team data cung cấp.

---

## 6. Lỗi thường gặp

| Triệu chứng | Nguyên nhân / cách xử lý |
|---|---|
| `No such module 'CTLTrackingAdsV2'` | Chưa thêm product `CTLTrackingAdsV2` vào đúng target, hoặc chạy trên Mac Intel + simulator (xcframework chỉ có slice simulator arm64) |
| `cannot find type 'CTLTrackingEvent'` | Chưa thêm file `Examples/Demo/Generated/AppInstall.pb.swift` vào target app |
| `No such module 'SwiftProtobuf'` hoặc lỗi biên dịch ở `AppInstall.pb.swift` về phiên bản | Chưa thêm package `swift-protobuf` vào target app, hoặc phiên bản cũ hơn `1.42.1`. Thêm/nâng phiên bản |
| Không có request nào ra server, log báo `Bỏ qua event vì SDK chưa start` | Gọi `track` trước `start(with:)` |
| Không có request nào ra server, unified log báo `URL gửi không phải https` | `config.url` là `http://`: đổi sang `https://`, hoặc (chỉ môi trường dev) bật `allowsInsecureHTTP` |
| Log `Gửi THẤT BẠI … server trả HTTP …` | Chỉ mã HTTP **2xx** là thành công. 5xx / 429 được retry, 4xx khác 429 làm batch bị bỏ ngay (mục 3.3): kiểm tra mã server trả về |
| `device_id` rỗng trong context | Chưa gọi `setDeviceID` / chưa truyền `config.deviceID` (IDFV) |
| Server trả 400 / không có event nào lên server | Kiểm tra `Content-Type` (cần `application/octet-stream`), body `LogBatch` có event, không gzip; bật `isServerDebugEnabled` để xem server giải mã gì |
| `deviceID` đổi sau khi người dùng cài lại app | Đang đọc IDFV trực tiếp thay vì lấy từ Keychain (mục 2.2) |
| Event không có `ip` | Mặc định `ipResolution = .disabled` nên SDK không tự lấy IP: truyền `config.ip`, hoặc chọn `.localInterface` / `.publicIP` (kèm `publicIPServiceURL` của bạn). Với `.publicIP`, event đầu sau `start` có thể chưa có IP vì cần một request mạng |
