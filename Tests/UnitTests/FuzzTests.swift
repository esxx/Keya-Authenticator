import XCTest
@testable import Keya_Authenticator

final class FuzzTests: XCTestCase {

    // MARK: - Helpers

    private struct SeededGenerator: RandomNumberGenerator {
        private var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private let iterations = 3000

    private func mutate(_ bytes: [UInt8], _ rng: inout SeededGenerator) -> [UInt8] {
        var out = bytes
        for _ in 0 ..< Int.random(in: 1 ... 4, using: &rng) {
            let operation = Int.random(in: 0 ..< 4, using: &rng)
            if out.isEmpty || operation == 2 {
                out.insert(UInt8.random(in: 0 ... 255, using: &rng), at: Int.random(in: 0 ... out.count, using: &rng))
                continue
            }
            let index = Int.random(in: 0 ..< out.count, using: &rng)
            switch operation {
            case 0: out[index] = UInt8.random(in: 0 ... 255, using: &rng)
            case 1: out.remove(at: index)
            default: out.insert(contentsOf: out[index ..< min(index + 8, out.count)], at: index)
            }
        }
        return out
    }

    private func assertUsable(_ token: Token, from input: String, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(token.secret.count, 10, input, line: line)
        XCTAssertTrue([6, 8].contains(token.digits), input, line: line)
        if token.type == .totp {
            XCTAssertTrue((15 ... 300).contains(token.period ?? 0), input, line: line)
        } else {
            XCTAssertNotNil(token.counter, input, line: line)
        }
        XCTAssertNoThrow(try token.generateCode(), input, line: line)
    }

    // MARK: - otpauth://

    func testOTPAuthMutationsNeverCrashAndOnlyYieldUsableTokens() {
        let seeds = [
            "otpauth://totp/GitHub:me@example.com?secret=JBSWY3DPEHPK3PXP&issuer=GitHub&digits=6&period=30&algorithm=SHA256",
            "otpauth://hotp/Acme:me?secret=HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ&counter=5&digits=8",
        ].map { Array($0.utf8) }
        var rng = SeededGenerator(seed: 0xF022)
        for _ in 0 ..< iterations {
            let bytes = mutate(seeds[Int.random(in: 0 ..< seeds.count, using: &rng)], &rng)
            guard let input = String(bytes: bytes, encoding: .utf8) else { continue }
            if let token = try? TokenIntake.token(fromOTPAuth: input) {
                assertUsable(token, from: input)
            }
        }
    }

    // MARK: - otpauth-migration://

    private func field(_ number: UInt8, bytes: [UInt8]) -> [UInt8] {
        [number << 3 | 2, UInt8(bytes.count)] + bytes
    }

    private func field(_ number: UInt8, varint: UInt8) -> [UInt8] {
        [number << 3, varint]
    }

    private var validMigrationPayload: [UInt8] {
        let secret = Array("12345678901234567890".utf8)
        let parameters = field(1, bytes: secret) + field(2, bytes: Array("me".utf8)) + field(3, bytes: Array("Acme".utf8))
            + field(4, varint: 1) + field(5, varint: 1) + field(6, varint: 2)
        return field(1, bytes: parameters) + field(2, varint: 1) + field(3, varint: 1) + field(4, varint: 0)
    }

    func testMigrationMutationsNeverCrashAndOnlyYieldUsableTokens() {
        let valid = validMigrationPayload
        XCTAssertEqual(
            TokenIntake.tokens(fromMigration: "otpauth-migration://offline?data=\(Data(valid).base64EncodedString())")?
                .tokens.count,
            1,
            "The seed payload must be valid, or the fuzz proves nothing"
        )
        var rng = SeededGenerator(seed: 0x316)
        for _ in 0 ..< iterations {
            let data = Data(mutate(valid, &rng)).base64EncodedString()
                .replacingOccurrences(of: "+", with: "%2B")
                .replacingOccurrences(of: "/", with: "%2F")
                .replacingOccurrences(of: "=", with: "%3D")
            let input = "otpauth-migration://offline?data=\(data)"
            for token in TokenIntake.tokens(fromMigration: input)?.tokens ?? [] {
                assertUsable(token, from: input)
            }
        }
    }

    // MARK: - Backup files

    func testImportFileMutationsNeverCrashAndOnlyYieldUsableTokens() {
        let seeds = [
            #"{"db":{"entries":[{"type":"totp","name":"n","issuer":"A","info":{"secret":"JBSWY3DPEHPK3PXP","digits":6,"period":30,"algo":"SHA1"}}]}}"#,
            #"{"uris":["otpauth://totp/A:n?secret=JBSWY3DPEHPK3PXP","otpauth://hotp/B:m?secret=HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ&counter=1"]}"#,
            #"{"services":[{"name":"n","secret":"HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ","otp":{"digits":6,"period":30,"tokenType":"TOTP"}}]}"#,
        ].map { Array($0.utf8) }
        let manager = ExportImportManager(tokenStore: TokenStore())
        var rng = SeededGenerator(seed: 0xB4C)
        for _ in 0 ..< iterations {
            let bytes = mutate(seeds[Int.random(in: 0 ..< seeds.count, using: &rng)], &rng)
            guard let result = try? manager.parseTokens(from: Data(bytes)) else { continue }
            let input = String(bytes: bytes, encoding: .utf8) ?? "binary input"
            for token in result.tokens {
                assertUsable(token, from: input)
            }
        }
    }
}
