import Accessibility
import UIKit

@Observable
final class MigrationQRExportViewModel {
    nonisolated deinit {}

    private let tokenStore: TokenStore

    var qrImages: [UIImage] = []
    var isLoading = true
    var errorMessage: String?
    var excludedCount = 0

    init(tokenStore: TokenStore) {
        self.tokenStore = tokenStore
    }

    var excludedNote: String {
        String(
            localized: "Tokens with a time period other than 30 seconds aren't included (\(excludedCount)). Use JSON export for them."
        )
    }

    func generate() {
        let allTokens = tokenStore.tokens
        guard !allTokens.isEmpty else {
            errorMessage = String(localized: "Nothing to export")
            AccessibilityNotification.Announcement(String(localized: "Nothing to export")).post()
            isLoading = false
            return
        }
        let tokens = allTokens.filter { $0.type == .hotp || $0.period == 30 }
        excludedCount = allTokens.count - tokens.count
        guard !tokens.isEmpty else {
            errorMessage = excludedNote
            AccessibilityNotification.Announcement(excludedNote).post()
            isLoading = false
            return
        }

        let batchSize = 10
        let batches = stride(from: 0, to: tokens.count, by: batchSize).map {
            Array(tokens[$0 ..< min($0 + batchSize, tokens.count)])
        }

        let batchId = Int32.random(in: 0 ... Int32.max)
        var images: [UIImage] = []

        for (index, batch) in batches.enumerated() {
            let payload = buildMigrationPayload(
                tokens: batch,
                batchIndex: index,
                batchSize: batches.count,
                batchId: batchId
            )
            let b64 = payload.base64EncodedString()
            let urlEncoded = b64
                .replacingOccurrences(of: "+", with: "%2B")
                .replacingOccurrences(of: "/", with: "%2F")
                .replacingOccurrences(of: "=", with: "%3D")
            let uriString = "otpauth-migration://offline?data=\(urlEncoded)"
            guard let img = QRCodeGenerator.generateQRCode(from: uriString, correctionLevel: "M") else {
                errorMessage =
                    String(localized: "QR codes couldn't be created for all tokens. Use JSON export instead.")
                isLoading = false
                return
            }
            images.append(img)
        }

        qrImages = images
        isLoading = false
    }

    // MARK: - Minimal protobuf encoder for Google Authenticator Migration format

    private func buildMigrationPayload(tokens: [Token], batchIndex: Int, batchSize: Int, batchId: Int32) -> Data {
        var data = Data()
        for token in tokens {
            var params = Data()
            appendBytes(&params, fieldNumber: 1, value: token.secret)
            appendBytes(&params, fieldNumber: 2, value: Data(token.name.utf8))
            if let issuer = token.issuer, !issuer.isEmpty {
                appendBytes(&params, fieldNumber: 3, value: Data(issuer.utf8))
            }
            let algoVal: UInt64 = token.algorithm == .sha256 ? 2 : token.algorithm == .sha512 ? 3 : 1
            appendVarint(&params, fieldNumber: 4, value: algoVal)
            appendVarint(&params, fieldNumber: 5, value: token.digits == 8 ? 2 : 1)
            appendVarint(&params, fieldNumber: 6, value: token.type == .hotp ? 1 : 2)
            if token.type == .hotp, let counter = token.counter {
                appendVarint(&params, fieldNumber: 7, value: counter)
            }
            appendBytes(&data, fieldNumber: 1, value: params)
        }
        appendVarint(&data, fieldNumber: 2, value: 1)
        appendVarint(&data, fieldNumber: 3, value: UInt64(batchSize))
        appendVarint(&data, fieldNumber: 4, value: UInt64(batchIndex))
        appendVarint(&data, fieldNumber: 5, value: UInt64(bitPattern: Int64(batchId)))
        return data
    }

    private func appendVarint(_ data: inout Data, fieldNumber: Int, value: UInt64) {
        encodeVarint(&data, value: UInt64(fieldNumber << 3))
        encodeVarint(&data, value: value)
    }

    private func appendBytes(_ data: inout Data, fieldNumber: Int, value: Data) {
        encodeVarint(&data, value: UInt64((fieldNumber << 3) | 2))
        encodeVarint(&data, value: UInt64(value.count))
        data.append(value)
    }

    private func encodeVarint(_ data: inout Data, value: UInt64) {
        var v = value
        repeat {
            var byte = UInt8(v & 0x7F)
            v >>= 7
            if v != 0 {
                byte |= 0x80
            }
            data.append(byte)
        } while v != 0
    }
}
