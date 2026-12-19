import CryptoKit
import Foundation

extension InternalCryptoOperation {
    // RFC 8410, Ed25519 PKCS#8 seed and SubjectPublicKeyInfo.
    private static let seed = Data([0x30, 0x2E, 2, 1, 0, 0x30, 5, 6, 3, 0x2B, 0x65, 0x70, 4, 0x22, 4, 0x20])
    private static let spki = Data([0x30, 0x2A, 0x30, 5, 6, 3, 0x2B, 0x65, 0x70, 3, 0x21, 0])
    func generate(_ alg: String) throws -> (String, [String]) {
        let secret: Data
        let pub: Data
        switch alg {
        case "ed25519":
            let key = Curve25519.Signing.PrivateKey()
            secret = Self.seed + key.rawRepresentation
            pub = Self.spki + key.publicKey.rawRepresentation
        case "es256":
            let key = P256.Signing.PrivateKey()
            secret = key.derRepresentation
            pub = key.publicKey.derRepresentation
        default: throw unsupported
        }
        let first = secret.base64EncodedString()
        return (first, [first, pub.base64EncodedString()])
    }

    private func der(_ key: String) throws -> Data {
        var value = key
        if key.hasPrefix("-----BEGIN ") {
            let fields = key.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "-----")
            guard fields.count == 5, fields[4].isEmpty, fields[3] == "END " + fields[1].dropFirst(6) else { throw badKey }
            value = fields[2].filter { !$0.isWhitespace }
        }
        guard value.utf8.count <= 16384, let data = Data(base64Encoded: value) else { throw badKey }
        return data
    }

    func signature(_ alg: String, key: String, data: Data) throws -> Data {
        guard ["ed25519", "es256"].contains(alg) else { throw unsupported }
        let bytes = try der(key)
        do {
            if alg == "ed25519" {
                guard bytes.starts(with: Self.seed) else { throw badKey }
                return try Curve25519.Signing.PrivateKey(rawRepresentation: bytes.dropFirst(Self.seed.count)).signature(for: data)
            }
            return try P256.Signing.PrivateKey(derRepresentation: bytes).signature(for: data).rawRepresentation
        } catch { throw badKey }
    }

    func verify(_ alg: String, key: String, data: Data, signature: Data) throws -> Bool {
        guard ["ed25519", "es256"].contains(alg) else { throw unsupported }
        let bytes = try der(key)
        do {
            if alg == "ed25519" {
                let pub: Curve25519.Signing.PublicKey
                if bytes.starts(with: Self.seed) {
                    pub = try Curve25519.Signing.PrivateKey(rawRepresentation: bytes.dropFirst(Self.seed.count)).publicKey
                } else {
                    guard bytes.starts(with: Self.spki) else { throw badKey }
                    pub = try Curve25519.Signing.PublicKey(rawRepresentation: bytes.dropFirst(Self.spki.count))
                }
                return pub.isValidSignature(signature, for: data)
            }
            let pub: P256.Signing.PublicKey = if let parsed = try? P256.Signing.PublicKey(derRepresentation: bytes) {
                parsed
            } else {
                try P256.Signing.PrivateKey(derRepresentation: bytes).publicKey
            }
            guard let sig = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
            return pub.isValidSignature(sig, for: data)
        } catch { throw badKey }
    }

    func jwt(signing: Bool) throws -> String {
        guard let raw = signing ? args[0] : options["alg"] else { throw invalid }
        let alg = raw.uppercased() == "EDDSA" ? "EdDSA" : raw.uppercased()
        let key = args[1]
        let asymmetric = alg == "EdDSA" ? "ed25519" : "es256"
        var shared: Data?
        if let minimum = ["HS256": 32, "HS384": 48, "HS512": 64][alg] {
            shared = try input(key, "key")
            guard (shared?.count ?? 0) >= minimum else { throw badKey }
        } else {
            guard ["EdDSA", "ES256"].contains(alg) else { throw unsupported }
            guard options["key-in"] == nil else { throw invalid }
        }
        func object(_ bytes: Data) -> [String: Any]? {
            guard String(data: bytes, encoding: .utf8) != nil,!bytes.contains(0) else { return nil }
            return (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any]
        }
        func encode(_ data: Data) throws -> String {
            try InternalSaoriData.format(data, as: "base64url")
        }
        func decode(_ part: Substring) throws -> Data {
            guard let data = try? InternalSaoriData.decode(String(part), as: "base64url"), try encode(data) == part else { throw auth }
            return data
        }
        func mac(_ data: Data, _ secret: Data) throws -> Data {
            try InternalSaoriCrypto.calculate(function: "HMAC", algorithm: "sha" + alg.suffix(3), input: .bytes(data), key: secret, isCancelled: { false })
        }
        if signing {
            let payload = Data(args[2].utf8)
            guard object(payload) != nil, var header = object(Data((options["header"] ?? "{}").utf8)),
                  header["alg"] == nil || header["alg"] as? String == alg, header["crit"] == nil else { throw invalid }
            header["alg"] = alg
            if header["typ"] == nil {
                header["typ"] = "JWT"
            }
            let wire = try encode(JSONSerialization.data(withJSONObject: header, options: .sortedKeys)) + "." + encode(payload)
            let bytes = Data(wire.utf8)
            let signed = try shared.map { try mac(bytes, $0) } ?? signature(asymmetric, key: key, data: bytes)
            return try wire + "." + encode(signed)
        }
        let leeway = try Double(number("leeway", 0, 0 ... 86400))
        let parts = args[0].split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, let header = try object(decode(parts[0])), header["alg"] as? String == alg, header["crit"] == nil else { throw auth }
        let bytes = Data((String(parts[0]) + "." + parts[1]).utf8)
        let sig = try decode(parts[2])
        let valid = try shared.map { try InternalSaoriCrypto.compare(mac(bytes, $0), sig) } ?? verify(asymmetric, key: key, data: bytes, signature: sig)
        guard valid else { throw auth }
        let payload = try decode(parts[1])
        guard let claims = object(payload) else { throw auth }
        let time = try timestamp()
        for name in ["exp", "nbf"] where claims[name] != nil {
            guard let n = claims[name] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { throw auth }
            if name == "exp", time >= n.doubleValue + leeway {
                throw Failure("expired", status: 500)
            }
            if name == "nbf", time + leeway < n.doubleValue {
                throw Failure("not yet valid", status: 500)
            }
        }
        return String(decoding: payload, as: UTF8.self).replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
}
