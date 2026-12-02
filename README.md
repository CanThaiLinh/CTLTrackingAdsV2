# CTLTrackingAdsV2 — Hướng dẫn cài đặt

> Dành cho developer của **app sử dụng SDK**. Làm theo thứ tự các mục 1 → 3 là chạy được; mục 4–5 là tham chiếu config và event mẫu.

## Tổng quan

| | |
|---|---|
| **Tên SDK** | **CTLTrackingAdsV2** (`import CTLTrackingAdsV2`) |
| **Phiên bản hiện tại** | 1.0.1 |
| **Dạng phân phối** | `CTLTrackingAdsV2.xcframework` (binary, không có source), qua Swift Package Manager |
| **Yêu cầu** | Swift, **iOS 17.0+**, Xcode hỗ trợ iOS 17 SDK(có thể giảm minium version). Chỉ iOS (device arm64 + simulator arm64) |
| **Điểm vào** | `CTLTrackingAds.shared` (một instance duy nhất) |

---

## 1. Cài đặt bằng Swift Package Manager

Repo SDK: **https://github.com/CanThaiLinh/CTLTrackingAdsV2**

### Cách 1 — Trong Xcode

1. Mở project app, chọn `File ▸ Add Package Dependencies…`
2. Dán `https://github.com/CanThaiLinh/CTLTrackingAdsV2` vào ô tìm kiếm.
3. **Dependency Rule**: `Up to Next Major Version`, bắt đầu từ `1.0.1`.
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
        .package(url: "https://github.com/CanThaiLinh/CTLTrackingAdsV2", from: "1.0.1"),
    ],
    targets: [
        .target(name: "MyApp", dependencies: [
            .product(name: "CTLTrackingAdsV2", package: "CTLTrackingAdsV2"),
        ]),
    ]
)
```

### Lưu ý khi cài

- SDK **không phụ thuộc thư viện protobuf nào**. Gói SPM có khai báo `swift-protobuf` (từ `1.41.0`) chỉ để app có sẵn runtime cho file `AppNews.pb.swift` được gửi kèm (mục 2.1). Nên thêm `swift-protobuf` **trực tiếp** vào target app để tự quản lý phiên bản.

---

## 2. Chuẩn bị app

### 2.1. Thêm các file được gửi kèm

Cùng với hướng dẫn này, bạn nhận **2 file**:

| File | Công dụng |
|---|---|
| `AppNews.pb.swift` | Cấu trúc các event (`CTLAdBase`, `CTLLog`), sinh từ `AppNews.proto` của server |
| `CTLAdBase+TrackingContext.swift` | Hàm `applyCTLContext(_:)`: điền thời điểm add event và thông tin thiết bị do SDK cung cấp vào `CTLAdBase` |

Các bước:

1. Kéo cả 2 file vào project và đảm bảo chúng thuộc **target app**.
2. Thêm package **`swift-protobuf`** vào target app (`File ▸ Add Package Dependencies…` → `https://github.com/apple/swift-protobuf`, từ `1.41.0` trở lên). Đây là thư viện mà `AppNews.pb.swift` cần để biên dịch.
3. Kiểm tra: `CTLAdBase()` biên dịch được và `CTLAdBase().applyCTLContext(...)` có sẵn.

> Khi server thêm trường mới vào event, bạn sẽ nhận `AppNews.pb.swift` mới: thay file cũ, rồi thêm dòng gán trường mới ở chỗ dựng event. **Không cần cập nhật SDK.**

### 2.2. `deviceID`: IDFA hoặc IDFV

SDK không tự đọc định danh nào và không xin quyền ATT: app tự quyết và truyền `deviceID` vào SDK (`config.deviceID` hoặc `setDeviceID(_:)`). Có hai lựa chọn, kéo theo nghĩa vụ khai báo Privacy khác nhau (mục 2.3):

| | IDFA | IDFV (`identifierForVendor`) |
|---|---|---|
| Nhận diện | thiết bị **xuyên nhiều app** (quảng cáo/đo lường) | thiết bị trong phạm vi các app **của cùng nhà phát hành** |
| Theo Apple | là **tracking** | **không** tracking |
| Quyền ATT | **bắt buộc** (`NSUserTrackingUsageDescription` + hộp thoại ATT) | không cần |
| Khi bị từ chối / chưa cho phép | trả về toàn số 0 | luôn có giá trị |

Luồng gợi ý: xin ATT; được cấp thì dùng IDFA, bị từ chối thì dùng IDFV.

```swift
import AdSupport
import AppTrackingTransparency

ATTrackingManager.requestTrackingAuthorization { status in
    Task { @MainActor in
        if status == .authorized {
            CTLTrackingAds.shared.setDeviceID(ASIdentifierManager.shared().advertisingIdentifier.uuidString)
        } else {
            CTLTrackingAds.shared.setDeviceID(CTLDeviceIDStore.persistentIDFV())   // IDFV lấy từ Keychain (bên dưới)
        }
    }
}
```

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

    private static func save(_ value: String) {
        delete()
        var attributes = baseQuery
        attributes[kSecValueData as String] = Data(value.utf8)
        // Đọc được sau lần mở khoá đầu tiên (app vẫn đọc được khi được đánh thức nền); không chuyển sang máy khác khi restore.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }
}
```

### 2.3. Khai báo Privacy (manifest và App Store Connect)

Bắt buộc với app đưa lên App Store. Đây là **tờ khai pháp lý**: nội dung dưới đây là hướng dẫn kỹ thuật, quyết định cuối cùng (có "tracking" hay không, mục đích sử dụng) phải do chủ sản phẩm và pháp lý của app xác nhận.

#### a) Thu thập (Collect) khác theo dõi (Track)

- **Collect**: dữ liệu **rời khỏi máy** gắn với thiết bị/người dùng. SDK này luôn gửi dữ liệu lên server nên **luôn phải khai**, kể cả khi không tracking.
- **Track**: dùng định danh để nhận ra cùng một thiết bị **xuyên nhiều app** cho quảng cáo/đo lường. Đây là khái niệm hẹp hơn và gắn với ATT. Dùng IDFA = tracking; dùng IDFV = không tracking.

#### b) SDK đã khai sẵn gì

SDK đóng gói sẵn file `PrivacyInfo.xcprivacy` (Xcode gom vào Privacy Report khi bạn archive app). Nó khai các loại dữ liệu SDK gửi ra server, đều **liên kết với thiết bị** và **không** ở trạng thái tracking:

| Loại dữ liệu (theo Apple) | Dữ liệu SDK gửi |
|---|---|
| **Device ID** | `deviceID` (IDFA/IDFV do app truyền) |
| **Product Interaction** | thời điểm và nội dung event |
| **Other Data Types** | model máy, hệ điều hành + phiên bản, hãng, ngôn ngữ, loại mạng (wifi/cellular), nhà mạng (nếu app truyền), bundle id + version + build của app |
| **Coarse Location** | địa chỉ IP (app truyền, hoặc SDK tự lấy). IP cho phép suy ra vị trí xấp xỉ |

Manifest của SDK: `NSPrivacyTracking = false`, không có tracking domain, không dùng API thuộc nhóm "required reason". **Có tracking hay không do app quyết định** (dùng IDFA hay IDFV), nên SDK không tự bật cờ tracking để không gắn tracking oan cho những app chỉ dùng IDFV.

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

SDK chỉ khai những gì **SDK tự đưa vào** event và việc gửi nội dung event. Mọi trường **app tự gán** vào `CTLAdBase` (ví dụ `userID`, `campaignID`, `bannerID`, `price`, `referer`, `extra`…) là dữ liệu **app thu thập**: app phải tự khai trong manifest và App Privacy của mình (ví dụ `User ID`, `Advertising Data`, `Browsing History` tuỳ nội dung).

#### f) Những lỗi hay gặp

- **Bật `NSPrivacyTracking = true` mà không làm ATT**: tracking domain bị chặn khi chưa có quyền, SDK không gửi được event; IDFA toàn số 0; app có nguy cơ bị Apple từ chối. Đã tracking thì ATT là bắt buộc.
- **Dùng một domain cho cả IDFA và IDFV**: nhánh IDFV bị chặn đúng lúc người dùng từ chối ATT.
- **Nghĩ "không tracking" nên không phải khai**: vẫn phải khai ở **Data Linked to You**.
- **Dùng IDFA chỉ để phân biệt thiết bị trong app của mình**: chọn sai công cụ; dùng IDFV (kèm Keychain) để tránh nghĩa vụ tracking và ATT.

---

## 3. Cách sử dụng

### 3.1. Khởi động SDK (một lần, khi app khởi động)

Event `track` **trước khi** `start` sẽ bị bỏ qua. SDK tự theo dõi background/foreground, không cần xử lý thêm.

**SwiftUI:**

```swift
import SwiftUI
import CTLTrackingAdsV2

@main
struct MyApp: App {
    init() {
        var config = CTLTrackingConfig()          // không truyền url = dùng URL mặc định của SDK
        config.isLoggingEnabled = true            // chỉ bật khi debug
        CTLTrackingAds.shared.start(with: config)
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
    CTLTrackingAds.shared.start(with: config)
    return true
}
```

### 3.2. Gửi event

```swift
CTLTrackingAds.shared.track { context in          // context: thời điểm add + thông tin thiết bị do SDK cung cấp
    var ad = CTLAdBase()                          // cấu trúc event (AppNews.pb.swift)
    ad.applyCTLContext(context)                   // điền time + thông tin thiết bị
    ad.eventID = 2                                // mã event do server quy định
    ad.itemID = "123"
    return try ad.serializedData()                // trả về khối byte protobuf đã serialize
}
```

- Closure chạy **bất đồng bộ** trên queue của SDK: giữ ngắn, **không gọi ngược vào SDK** trong closure.
- `throw` trong closure, hoặc trả về dữ liệu không phải protobuf hợp lệ → event bị bỏ (có log nếu bật log).
- Thời điểm add (`context.timestamp`) được ghi ngay lúc gọi `track`, giữ nguyên khi gửi lại hoặc khi app khởi động lại.
- Mẫu cho từng loại event: mục 5.

### 3.3. Khi nào SDK gửi

| Trigger | Mặc định |
|---|---|
| Đủ số event đang chờ | 20 event (`numberLimit`) |
| Định kỳ | mỗi 20 giây (`timeInterval`) |
| Event gửi ngay: `track(isForceSend: true) { … }` hoặc `flush()` | ngay lập tức |
| Vừa có mạng lại | ngay lập tức |

- Một lần chỉ có một task gửi; trigger đến lúc đang gửi được hoãn đến khi xong. Mỗi task tối đa 200 event (`maxBatchSize`).
- Chỉ **HTTP 200** là thành công. Lỗi → retry (mặc định 1 lần gửi + 3 lần retry, rồi xoá event).
- **Không có mạng thì không gửi**; event nằm yên trong SQLite và gửi khi có mạng lại. Không mất khi app bị kill.
- App xuống **background**: SDK chỉ hoàn tất task đang gửi dở rồi tạm dừng; quay lại foreground thì chạy tiếp.

### 3.4. Các hàm khác

```swift
CTLTrackingAds.shared.flush()                         // gửi ngay các event đang chờ
CTLTrackingAds.shared.setDeviceID("…")                // cập nhật IDFA/IDFV (nil để xoá)
CTLTrackingAds.shared.setIP("1.2.3.4")                // IP do app cung cấp (nil: để SDK tự lấy)
CTLTrackingAds.shared.updateConfig(newConfig)         // đổi cấu hình khi đang chạy
CTLTrackingAds.shared.pendingEventCount { print($0) } // số event đang chờ (debug)
CTLTrackingAds.shared.logHandler = { print($0) }      // nhận từng dòng log (cần isLoggingEnabled)
CTLTrackingAds.shared.stop()                          // dừng hẳn; event chưa gửi vẫn còn trong database

// Xoá toàn bộ dữ liệu đang lưu (đăng xuất / người dùng yêu cầu xoá dữ liệu)
CTLTrackingAds.shared.clearUserEvent { result in
    if case .success(let count) = result { print("Đã xoá \(count) event") }
}
```

`clearUserEvent` xoá database và list event đang chờ (ghi đè nội dung, không còn đọc lại được từ file) và huỷ request đang gửi dở. Dữ liệu **đã gửi lên server** thì SDK không thu hồi được.

---

## 4. Config của SDK — `CTLTrackingConfig`

Mọi giá trị đều có mặc định; `CTLTrackingConfig()` không truyền gì vẫn chạy được. Giá trị không hợp lệ (âm, bằng 0) được SDK tự ép về giá trị hợp lệ gần nhất.

| Thuộc tính | Mặc định | Ý nghĩa |
|---|---|---|
| **Server** | | |
| `url: URL?` | `nil` → URL mặc định của SDK | URL server nhận log (POST body protobuf) |
| `isServerDebugEnabled` | `false` | `true`: thêm `?debug=true` vào URL (hoặc `&debug=true` nếu URL đã có query); server trả response debug để log. Tắt ở bản phát hành |
| `requestTimeout` | `30` (giây) | Timeout mỗi request |
| `httpHeaders` | `[:]` | Header bổ sung. SDK không tự set `Content-Type` |
| **Cơ chế gửi** | | |
| `numberLimit` | `20` | Gửi khi đủ bấy nhiêu event chờ |
| `timeInterval` | `20` (giây) | Gửi định kỳ |
| `maxBatchSize` | `200` | Tối đa event mỗi task gửi |
| `maxRetryCount` | `3` | Số lần **retry** (không tính lần gửi đầu): `3` = tối đa 4 lần thử rồi xoá; `0` = không retry; **số âm (`-1`, hoặc `CTLTrackingConfig.unlimitedRetryCount`) = retry vô hạn**, event không bao giờ bị xoá vì thất bại |
| `maxStoredEvents` | `10_000` | Giới hạn database; vượt thì xoá event cũ nhất |
| **Thông tin do app cung cấp** | | |
| `deviceID` | `nil` | IDFA/IDFV (có thể cập nhật sau bằng `setDeviceID`) |
| `carrier` | `nil` | Tên nhà mạng (SDK không tự lấy vì `CTCarrier` đã deprecated) |
| `ip` | `nil` | IP do app cung cấp; có giá trị thì luôn dùng, SDK không tự lấy |
| `ipResolution` | `.publicIP` | Cách SDK tự lấy IP khi `ip == nil`: `.publicIP` (hỏi dịch vụ ngoài, **phát sinh một request GET**), `.localInterface` (IP của interface mạng, không request), `.disabled` |
| `publicIPServiceURL` | `https://api.ipify.org` | Dịch vụ trả IP public dạng text |
| **Log** | | |
| `isLoggingEnabled` | `false` | Bật log, mọi dòng có tiền tố `[CTLTrackingAdsLog]` |

Hằng số: `CTLTrackingConfig.defaultNumberLimit` (20), `defaultTimeInterval` (20), `defaultMaxRetryCount` (3), `unlimitedRetryCount` (-1), `defaultMaxBatchSize` (200), `defaultMaxStoredEvents` (10.000), `defaultRequestTimeout` (30), `defaultPublicIPServiceURL`.

### Ví dụ config đầy đủ

```swift
var config = CTLTrackingConfig()                   // hoặc CTLTrackingConfig(url: URL(string: "https://…")!)

// Server
config.isServerDebugEnabled = false
config.requestTimeout = 30
config.httpHeaders = ["X-App": "MyApp"]

// Cơ chế gửi
config.numberLimit = 20
config.timeInterval = 20
config.maxBatchSize = 200
config.maxRetryCount = 3                           // CTLTrackingConfig.unlimitedRetryCount (-1) = retry vô hạn
config.maxStoredEvents = 10_000

// Thông tin do app cung cấp
config.deviceID = nil                              // cập nhật sau bằng setDeviceID(_:)
config.carrier = "Viettel"
config.ip = nil
config.ipResolution = .localInterface              // không phát sinh request lấy IP

// Log
config.isLoggingEnabled = true

CTLTrackingAds.shared.start(with: config)
```

Thứ tự ưu tiên của `ip`: `config.ip` / `setIP(_:)` → IP SDK tự lấy theo `ipResolution`.

---

## 5. Event mẫu

> **Mã `eventID` và ý nghĩa/giá trị từng trường do server quy định.** Các số trong mẫu chỉ là ví dụ: hãy thay bằng mã thật theo đặc tả của server. Toàn bộ code mẫu nằm ở cuối mục này, có thể copy vào project (tên file gợi ý `CTLSampleEvents.swift`).

| # | Event | Hàm mẫu | Trường chính | Gửi |
|---|---|---|---|---|
| 1 | Mở app | `trackAppOpen(source:)` | `extra` (nguồn mở) | theo trigger thường |
| 2 | Xem trang / bài viết | `trackPageView(pageID:itemID:categoryID:boxID:referer:)` | `pageID`, `itemID`, `categoryID`, `boxID`, `referer` | thường |
| 3 | Lật chủ đề / thời gian đọc | `trackFlipTopic(itemID:pageID:durationMs:)` | `itemID`, `pageID`, `dur` | thường |
| 4 | Xem video | `trackVideoPlay(videoID:videoPlayID:positionSeconds:durationMs:)` | `videoID`, `videoPlayID`, `videoTimeStamp`, `dur` | thường |
| 5 | Quảng cáo hiển thị | `trackAdImpression(bannerID:campaignID:zoneID:dspID:price:)` | `bannerID`, `campaignID`, `zoneID`, `dspID`, `price`, `adsTimeStamp` | thường |
| 6 | Quảng cáo nhấn | `trackAdClick(bannerID:campaignID:zoneID:dspID:price:)` | như trên (không có `adsTimeStamp`) | thường |
| 7 | Lỗi | `trackError(code:message:)` | `error`, `extra` | thường |
| 8 | Đăng nhập | `trackLogin(userID:)` | `userID` | **gửi ngay** (`isForceSend: true`) |

Cách gọi:

```swift
CTLSampleEvents.trackAppOpen(source: "push")
CTLSampleEvents.trackPageView(pageID: "home", itemID: "123", categoryID: "news")
CTLSampleEvents.trackFlipTopic(itemID: "123", pageID: "2", durationMs: 1000)
CTLSampleEvents.trackVideoPlay(videoID: "v1", videoPlayID: UUID().uuidString, positionSeconds: 12, durationMs: 95_000)
CTLSampleEvents.trackAdImpression(bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
CTLSampleEvents.trackAdClick(bannerID: "b1", campaignID: "c1", zoneID: 10, dspID: "dsp1")
CTLSampleEvents.trackError(code: 500, message: "timeout")
CTLSampleEvents.trackLogin(userID: "user-1")            // gửi ngay
```

Các trường thiết bị (`osType`, `osVersion`, `manufacturer`, `deviceModel`, `deviceBuildNumber`, `deviceID`, `carrier`, `appID`, `appVersion`, `language`, `networkStatus`, `ip`) và `time` được `applyCTLContext(_:)` điền tự động từ context của SDK, nên không cần gán trong từng event.

**Gợi ý:** gói các event riêng của app thành một lớp tiện ích như `CTLSampleEvents` (một hàm cho mỗi loại event), thay vì dựng `CTLAdBase` rải rác trong code giao diện.

### Toàn bộ code mẫu (`CTLSampleEvents.swift`)

```swift
import CTLTrackingAdsV2
import Foundation
import SwiftProtobuf

// CÁC EVENT MẪU cho app host (Install Guide, mục "Event mẫu").
//
// - `CTLAdBase` nằm trong `AppNews.pb.swift` (được gửi kèm, SDK không chứa). `applyCTLContext(_:)` nằm trong
//   `CTLAdBase+TrackingContext.swift` (cũng được gửi kèm).
// - Mã `eventID` và ý nghĩa/giá trị từng trường do bên SERVER quy định. Các số dưới đây chỉ là VÍ DỤ, hãy thay
//   bằng mã thật theo đặc tả của server.
// - Mỗi event có 2 hàm: `make…` (thuần: dựng payload từ context, dễ test) và `track…` (gọi SDK).

/// Mã event ví dụ. THAY bằng mã thật của server.
enum CTLSampleEventID: Int32 {
    case appOpen = 1
    case pageView = 2
    case flipTopic = 3
    case videoPlay = 4
    case adImpression = 5
    case adClick = 6
    case error = 7
    case login = 8
}

enum CTLSampleEvents {

    // MARK: - Dựng payload dùng chung

    /// Tạo `CTLAdBase`, điền thời gian + thông tin thiết bị từ context, gán `eventID`, rồi cho phép điền trường riêng.
    private static func build(
        _ id: CTLSampleEventID,
        _ context: CTLTrackingContext,
        _ fill: (inout CTLAdBase) -> Void = { _ in }
    ) throws -> Data {
        var ad = CTLAdBase()
        ad.applyCTLContext(context)     // time, osVersion, deviceModel, deviceID, ip, networkStatus, ...
        ad.eventID = id.rawValue
        fill(&ad)
        return try ad.serializedData()  // SDK nhận về khối byte protobuf đã serialize
    }

    // MARK: - 1. Mở app (event thường)

    static func makeAppOpen(source: String, _ context: CTLTrackingContext) throws -> Data {
        try build(.appOpen, context) { $0.extra = source }
    }

    static func trackAppOpen(source: String = "icon") {
        CTLTrackingAds.shared.track { try makeAppOpen(source: source, $0) }
    }

    // MARK: - 2. Xem trang / bài viết

    static func makePageView(
        pageID: String, itemID: String, categoryID: String? = nil, boxID: String? = nil, referer: String? = nil,
        _ context: CTLTrackingContext
    ) throws -> Data {
        try build(.pageView, context) {
            $0.pageID = pageID
            $0.itemID = itemID
            if let categoryID { $0.categoryID = categoryID }
            if let boxID { $0.boxID = boxID }
            if let referer { $0.referer = referer }
        }
    }

    static func trackPageView(
        pageID: String, itemID: String, categoryID: String? = nil, boxID: String? = nil, referer: String? = nil
    ) {
        CTLTrackingAds.shared.track {
            try makePageView(pageID: pageID, itemID: itemID, categoryID: categoryID, boxID: boxID, referer: referer, $0)
        }
    }

    // MARK: - 3. Lật chủ đề / thời gian đọc (có dùng `dur`)

    static func makeFlipTopic(itemID: String, pageID: String, durationMs: Int64, _ context: CTLTrackingContext) throws -> Data {
        try build(.flipTopic, context) {
            $0.itemID = itemID
            $0.pageID = pageID
            $0.dur = durationMs
        }
    }

    static func trackFlipTopic(itemID: String, pageID: String, durationMs: Int64) {
        CTLTrackingAds.shared.track { try makeFlipTopic(itemID: itemID, pageID: pageID, durationMs: durationMs, $0) }
    }

    // MARK: - 4. Xem video

    static func makeVideoPlay(
        videoID: String, videoPlayID: String, positionSeconds: Int32, durationMs: Int64, _ context: CTLTrackingContext
    ) throws -> Data {
        try build(.videoPlay, context) {
            $0.videoID = videoID
            $0.videoPlayID = videoPlayID
            $0.videoTimeStamp = positionSeconds
            $0.dur = durationMs
        }
    }

    static func trackVideoPlay(videoID: String, videoPlayID: String, positionSeconds: Int32, durationMs: Int64) {
        CTLTrackingAds.shared.track {
            try makeVideoPlay(videoID: videoID, videoPlayID: videoPlayID, positionSeconds: positionSeconds, durationMs: durationMs, $0)
        }
    }

    // MARK: - 5 & 6. Quảng cáo hiển thị / nhấn

    private static func fillAd(_ ad: inout CTLAdBase, bannerID: String, campaignID: String, zoneID: Int64, dspID: String, price: Int64) {
        ad.bannerID = bannerID
        ad.campaignID = campaignID
        ad.zoneID = zoneID
        ad.dspID = dspID
        ad.price = price
    }

    static func makeAdImpression(
        bannerID: String, campaignID: String, zoneID: Int64, dspID: String, price: Int64, _ context: CTLTrackingContext
    ) throws -> Data {
        try build(.adImpression, context) {
            fillAd(&$0, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, price: price)
            $0.adsTimeStamp = context.timestamp     // thời điểm quảng cáo hiển thị
        }
    }

    static func makeAdClick(
        bannerID: String, campaignID: String, zoneID: Int64, dspID: String, price: Int64, _ context: CTLTrackingContext
    ) throws -> Data {
        try build(.adClick, context) {
            fillAd(&$0, bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, price: price)
        }
    }

    static func trackAdImpression(bannerID: String, campaignID: String, zoneID: Int64, dspID: String, price: Int64 = 0) {
        CTLTrackingAds.shared.track {
            try makeAdImpression(bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, price: price, $0)
        }
    }

    static func trackAdClick(bannerID: String, campaignID: String, zoneID: Int64, dspID: String, price: Int64 = 0) {
        CTLTrackingAds.shared.track {
            try makeAdClick(bannerID: bannerID, campaignID: campaignID, zoneID: zoneID, dspID: dspID, price: price, $0)
        }
    }

    // MARK: - 7. Lỗi

    static func makeError(code: Int32, message: String, _ context: CTLTrackingContext) throws -> Data {
        try build(.error, context) {
            $0.error = code
            $0.extra = message
        }
    }

    static func trackError(code: Int32, message: String) {
        CTLTrackingAds.shared.track { try makeError(code: code, message: message, $0) }
    }

    // MARK: - 8. Đăng nhập (event QUAN TRỌNG: gửi ngay bằng isForceSend)

    static func makeLogin(userID: String, _ context: CTLTrackingContext) throws -> Data {
        try build(.login, context) { $0.userID = userID }
    }

    static func trackLogin(userID: String) {
        // isForceSend: true → gửi ngay lập tức (cùng các event đang chờ), không đợi đủ 20 event hay đủ 20 giây.
        CTLTrackingAds.shared.track(isForceSend: true) { try makeLogin(userID: userID, $0) }
    }
}
```

---

## 6. Lỗi thường gặp

| Triệu chứng | Nguyên nhân / cách xử lý |
|---|---|
| `No such module 'CTLTrackingAdsV2'` | Chưa thêm product `CTLTrackingAdsV2` vào đúng target, hoặc chạy trên Mac Intel + simulator (xcframework chỉ có slice simulator arm64) |
| `cannot find type 'CTLAdBase'` | Chưa thêm file `AppNews.pb.swift` được gửi kèm vào target app |
| `No such module 'SwiftProtobuf'` hoặc lỗi biên dịch ở `AppNews.pb.swift` về phiên bản | Chưa thêm package `swift-protobuf` vào target app, hoặc phiên bản cũ hơn `1.41.0`. Thêm/nâng phiên bản |
| Không có request nào ra server, log báo `Bỏ qua event vì SDK chưa start` | Gọi `track` trước `start(with:)` |
| Log `Gửi THẤT BẠI … server trả HTTP …` | Server chỉ coi HTTP **200** là thành công; mọi mã khác là lỗi |
| Event có `deviceID` rỗng | Chưa gọi `setDeviceID` / chưa truyền `config.deviceID` (hoặc ATT bị từ chối mà chưa chuyển sang IDFV) |
| `deviceID` đổi sau khi người dùng cài lại app | Đang đọc IDFV trực tiếp thay vì lấy từ Keychain (mục 2.2) |
| Event đầu sau `start` thiếu `ip` | Với `.publicIP`, IP cần một request mạng; dùng `.localInterface` hoặc truyền `ip` |
