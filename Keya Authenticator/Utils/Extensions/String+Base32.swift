import Foundation

// MARK: - Base32 Decoding (RFC 4648)

extension String {
    var base32DecodedData: Data? {
        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
        let compact = uppercased().filter { !$0.isWhitespace }
        var cleaned = Substring(compact)
        if let padStart = cleaned.firstIndex(of: "=") {
            guard cleaned[padStart...].allSatisfy({ $0 == "=" }) else { return nil }
            cleaned = cleaned[..<padStart]
        }
        guard !cleaned.isEmpty else { return Data() }
        guard ![1, 3, 6].contains(cleaned.count % 8) else { return nil }

        var bits = 0
        var value = 0
        var bytes = [UInt8]()

        for char in cleaned {
            guard let index = alphabet.firstIndex(of: char) else { return nil }
            let position = alphabet.distance(from: alphabet.startIndex, to: index)
            value = (value << 5) | position
            bits += 5
            while bits >= 8 {
                bytes.append(UInt8((value >> (bits - 8)) & 0xFF))
                bits -= 8
            }
        }
        return Data(bytes)
    }
}
