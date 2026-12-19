import CommonCrypto
import CryptoKit
import Foundation

struct InternalCryptoOperation {
    typealias Failure = InternalSaoriService.Failure
    let args: [String]
    let options: [String: String]
    let charset: String
    let now: Date
    let invalid = Failure("invalid parameter")
    let badKey = Failure("invalid key")
    let unsupported = Failure("unsupported algorithm")
    let auth = Failure("authentication failed", status: 500)

    func input(_ text: String, _ name: String, _ fallback: String = "text") throws -> Data {
        try InternalSaoriData.decode(text, as: options[name + "-in"] ?? fallback, charset: charset)
    }

    func output(_ bytes: Data, _ fallback: String) throws -> String {
        try InternalSaoriData.format(bytes, as: options["out"] ?? fallback, charset: charset)
    }

    func number(_ key: String, _ fallback: Int, _ range: ClosedRange<Int>) throws -> Int {
        guard let n = Int(options[key] ?? String(fallback)), range.contains(n) else { throw Failure("out of range") }
        return n
    }

    func timestamp() throws -> Double {
        try InternalSaoriTime.parse(options["time"] ?? "now", zone: .current, now: now, local: true).timeIntervalSince1970
    }

    func run(module: String, function: String) throws -> (String, [String]) {
        guard (args + Array(options.values)).allSatisfy({ $0.utf8.count <= 1024 * 1024 }) else { throw Failure("too large") }
        if module == "internal_jwt" {
            return try (jwt(signing: function == "Sign"), [])
        }
        let algorithm = args[0].lowercased().filter { $0 != "-" && $0 != "_" }
        switch function {
        case "GenerateKeyPair": return try generate(algorithm)
        case "Sign":
            let bytes = try signature(algorithm, key: args[1], data: input(args[2], "data"))
            return try (output(bytes, "base64url"), [])
        case "Verify":
            let ok = try verify(algorithm, key: args[1], data: input(args[2], "data"), signature: input(args[3], "signature", "base64url"))
            return (ok ? "1" : "0", [])
        case "Encrypt", "Decrypt": return try (cipher(algorithm, decrypt: function == "Decrypt"), [])
        default:
            let digest = (options["digest"] ?? (function == "TOTP" ? "sha1" : "sha256")).lowercased().replacingOccurrences(of: "-", with: "")
            switch digest {
            case "sha1": return try (derive(function, algorithm, Insecure.SHA1.self, kCCPRFHmacAlgSHA1), [])
            case "sha256": return try (derive(function, algorithm, SHA256.self, kCCPRFHmacAlgSHA256), [])
            case "sha384": return try (derive(function, algorithm, SHA384.self, kCCPRFHmacAlgSHA384), [])
            case "sha512": return try (derive(function, algorithm, SHA512.self, kCCPRFHmacAlgSHA512), [])
            default: throw unsupported
            }
        }
    }

    private func cipher(_ alg: String, decrypt: Bool) throws -> String {
        guard ["aes128gcm", "aes256gcm", "chacha20poly1305"].contains(alg) else { throw unsupported }
        let bytes = try input(args[1], "key")
        guard bytes.count == (alg == "aes128gcm" ? 16 : 32) else { throw badKey }
        let key = SymmetricKey(data: bytes)
        let data = try input(args[2], decrypt ? "ciphertext" : "data", decrypt ? "base64" : "text")
        let aad = try input(options["aad"] ?? "", "aad")
        let iv = try options["iv"].map { try input($0, "iv", "hex") }
        let detached = options["pack"] == "none"
        guard options["pack"] == nil || detached, iv == nil || iv?.count == 12,
              !detached || iv != nil, !decrypt || detached == (iv != nil) else { throw invalid }
        let result: Data
        do {
            if decrypt {
                let combined = (iv ?? Data()) + data
                if alg == "chacha20poly1305" {
                    result = try ChaChaPoly.open(.init(combined: combined), using: key, authenticating: aad)
                } else {
                    result = try AES.GCM.open(.init(combined: combined), using: key, authenticating: aad)
                }
            } else {
                let sealed: Data
                if alg == "chacha20poly1305" {
                    sealed = try ChaChaPoly.seal(data, using: key, nonce: iv.map { try .init(data: $0) }, authenticating: aad).combined
                } else {
                    guard let combined = try AES.GCM.seal(data, using: key, nonce: iv.map { try .init(data: $0) }, authenticating: aad).combined else { throw invalid }
                    sealed = combined
                }
                result = Data(sealed.dropFirst(detached ? 12 : 0))
            }
        } catch { throw auth }
        return try output(result, decrypt ? "text" : "base64")
    }

    private func derive<H: HashFunction>(_ function: String, _ alg: String, _ hash: H.Type, _ prf: Int) throws -> String {
        if function == "TOTP" {
            let digits = try number("digits", 6, 6 ... 10)
            let period = try number("period", 30, 1 ... 86400)
            let seconds = try timestamp()
            let key = try input(args[0], "key", "base32")
            guard seconds >= 0,!key.isEmpty else { throw invalid }
            var counter = (UInt64(seconds) / UInt64(period)).bigEndian
            let mac = withUnsafeBytes(of: &counter) { Array(HMAC<H>.authenticationCode(for: Data($0), using: SymmetricKey(data: key))) }
            let start = Int(mac[mac.count - 1] & 15)
            let code = mac[start ..< start + 4].reduce(0) { ($0 << 8) | Int($1) } & 0x7FFF_FFFF
            return String(String(format: "%010d", code).suffix(digits))
        }
        guard let length = Int(args[3]), (1 ... 1024).contains(length) else { throw Failure("out of range") }
        let password = try input(args[1], "password")
        let salt = try input(args[2], "salt")
        let info = try input(options["info"] ?? "", "info")
        let usesInfo = options["info"] != nil || options["info-in"] != nil
        guard alg == "pbkdf2" || options["iterations"] == nil else { throw invalid }
        if alg == "pbkdf2" {
            guard !password.isEmpty, !usesInfo else { throw invalid }
            let rounds = try number("iterations", 600_000, 1 ... 10_000_000)
            var result = [UInt8](repeating: 0, count: length)
            let rc = password.withUnsafeBytes { p in salt.withUnsafeBytes { s in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p.bindMemory(to: Int8.self).baseAddress, password.count, s.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(prf), UInt32(rounds), &result, length)
            }}
            guard rc == kCCSuccess else { throw invalid }
            return try output(Data(result), "hex")
        }
        guard !password.isEmpty else { throw invalid }
        let key = SymmetricKey(data: password)
        let result: SymmetricKey
        switch alg {
        case "hkdf": result = HKDF<H>.deriveKey(inputKeyMaterial: key, salt: salt, info: info, outputByteCount: length)
        case "hkdfextract":
            guard !usesInfo else { throw invalid }
            guard length == H.Digest.byteCount else { throw Failure("out of range") }
            return try output(Data(HKDF<H>.extract(inputKeyMaterial: key, salt: salt)), "hex")
        case "hkdfexpand":
            guard salt.isEmpty else { throw invalid }
            result = HKDF<H>.expand(pseudoRandomKey: key, info: info, outputByteCount: length)
        default: throw unsupported
        }
        return try output(result.withUnsafeBytes { Data($0) }, "hex")
    }
}
