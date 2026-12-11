import CTLTrackingAdsV2
import Foundation
import SwiftProtobuf

/// `LogBatch` (context = 1, events = 2, send_time_ms = 3).
/// Truyền vào `CTLTrackingAds.start(with:batchBuilder:)`.
///
/// Body gửi lên server là bytes của `LogBatch`. Server không giải nén gzip và
/// yêu cầu header `Content-Type: application/octet-stream` (đặt trong `CTLTrackingConfig.httpHeaders`).
enum CTLBatchBuilderFactory {

    static let contentType = ["Content-Type": "application/octet-stream"]

    /// Event còn trong database từ bản app dùng proto cũ (`schemaVersion` khác phiên bản hiện tại) không dựng được
    /// `LogBatch` mới: ném lỗi để SDK bỏ chúng thay vì gửi dữ liệu sai.
    struct UnsupportedSchemaError: Error, CustomStringConvertible {
        let version: Int
        var description: String { "event schemaVersion=\(version) không còn được hỗ trợ" }
    }

    static func make(_ batch: CTLBatch) throws -> Data {
        guard batch.schemaVersion == CTLProtoSchema.version else {
            throw UnsupportedSchemaError(version: batch.schemaVersion)
        }
        var message = CTLLogBatch()
        message.context = try CTLDeviceContext(serializedBytes: batch.context)
        message.events = try batch.events.map { try CTLTrackingEvent(serializedBytes: $0) }
        // SDK tính lại giá trị này MỖI LẦN gửi (kể cả retry) để server hiệu chỉnh độ lệch giờ.
        message.sendTimeMs = batch.sendTimeMs
        return try message.serializedData()
    }
}
