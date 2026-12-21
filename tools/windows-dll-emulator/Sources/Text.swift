import Foundation

func utf16(_ text: String) -> Data {
    text.data(using: .utf16LittleEndian) ?? Data()
}

private let japanese: [Word: String] = [
    1: "0411", 2: "日本語 (日本)", 3: "JPN", 4: "日本語", 5: "81", 6: "日本", 7: "JPN", 8: "日本", 9: "0411", 10: "81", 11: "932", 12: ";",
    14: ".", 15: ",", 16: "3;0", 17: "2", 18: "1", 19: "0123456789", 20: "¥", 21: "JPY", 22: ".", 23: ",", 24: "3;0", 25: "0",
    26: "0", 27: "0", 28: "/", 29: ":", 30: "yyyy/MM/dd", 0x50: "", 0x51: "-", 0x52: "1", 0x53: "1", 0x54: "0", 0x55: "0",
    0x56: "0", 0x57: "0", 0x1001: "Japanese", 0x1002: "Japan", 0x1004: "932", 0x1005: "H:mm:ss"
]
let sjis = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
private let codecs: [Word: String.Encoding] = [0: sjis, 1: sjis, 932: sjis, 1252: .windowsCP1252, 65001: .utf8]

/// A CRT can probe every byte, including incomplete CP932 lead bytes. Without
/// MB_ERR_INVALID_CHARS, Windows replaces invalid sequences and keeps decoding.
private func decodeBytes(_ data: Data, codec: String.Encoding, strict: Bool = false) -> String? {
    if let text = String(data: data, encoding: codec) {
        return text
    }
    if strict {
        return nil
    }
    if codec == .utf8 {
        return String(decoding: data, as: UTF8.self)
    }
    var result = ""
    var i = data.startIndex
    while i < data.endIndex {
        let byte = data[i]
        let lead = codec == sjis && ((0x81 ... 0x9F).contains(byte) || (0xE0 ... 0xFC).contains(byte))
        let end = min(i + (lead ? 2 : 1), data.endIndex)
        if let text = String(data: data[i ..< end], encoding: codec) {
            result += text
            i = end
        } else {
            result += "\u{fffd}"
            i += 1
        }
    }
    return result
}

private func classify(_ scalar: Unicode.Scalar) -> Word {
    let props = scalar.properties
    var bits: Word = 0
    if props.isUppercase {
        bits |= 1
    }
    if props.isLowercase {
        bits |= 2
    }
    if props.generalCategory == .decimalNumber {
        bits |= 4
    }
    if props.isWhitespace {
        bits |= 8
    }
    if CharacterSet.punctuationCharacters.contains(scalar) {
        bits |= 16
    }
    if props.generalCategory == .control {
        bits |= 32
    }
    if scalar == "\t" || props.generalCategory == .spaceSeparator {
        bits |= 64
    }
    if props.isASCIIHexDigit {
        bits |= 128
    }
    if props.isAlphabetic {
        bits |= 256
    }
    if props.generalCategory != .unassigned {
        bits |= 512
    }
    return bits
}

extension VM {
    private func input(_ source: Word, _ length: Word, _ unit: Word) throws -> Data? {
        let count = length & 0xFFFF_FFFF
        if count == 0xFFFF_FFFF {
            return try stringBytes(source, unit: unit) + Data(count: Int(unit))
        }
        guard count > 0, count <= maxFrame / unit else { return nil }
        return try read(source, count * unit)
    }

    private func output(_ dest: Word, _ capacity: Word, _ data: Data, _ unit: Word) throws -> Word {
        let count = Word(data.count) / unit
        if capacity != 0 {
            guard dest != 0, count <= capacity else { return fail(122) }
            try write(dest, data)
        }
        return count
    }

    func textAPI(_ api: WinAPI, _ a: [Word]) throws -> Word {
        switch api {
        case .GetACP, .GetOEMCP: return 932
        case .IsValidCodePage: return [932, 1252, 65001].contains(a[0]) ? 1 : 0
        case .GetCPInfo:
            guard let encoding = codecs[a[0]] else { return 0 }
            let lead: [UInt8] = encoding == sjis ? [0x81, 0x9F, 0xE0, 0xFC] : []
            let width: Word = encoding == sjis ? 2 : encoding == .utf8 ? 4 : 1
            try write(a[1], bytes(width, 4) + Data([63, 0] + lead) + Data(count: 14 - lead.count))
            return 1
        case .GetUserDefaultLCID: return 0x411
        case .IsValidLocale: return [0, 0x411, 0x400, 0x800].contains(a[0]) ? 1 : 0
        case .GetLocaleInfoA, .GetLocaleInfoW:
            let unicode = api == .GetLocaleInfoW
            guard try textAPI(.IsValidLocale, a) == 1, let text = japanese[a[1] & 0x7FFF_FFFF],
                  let data = (text + "\0").data(using: unicode ? .utf16LittleEndian : sjis, allowLossyConversion: true) else { return fail(87) }
            return try output(a[2], a[3], data, unicode ? 2 : 1)
        case .GetStringTypeA, .GetStringTypeW, .LCMapStringA, .LCMapStringW:
            // Legacy CRTs fold ASCII one byte at a time during dictionary parsing.
            if api == .LCMapStringA, a[3] == 1, a[1] == 0x100 || a[1] == 0x200 {
                let value = try number(a[2], 1)
                if value < 128 {
                    let lower = a[1] == 0x100
                    let mapped = lower && (65 ... 90).contains(value) ? value + 32 :
                        !lower && (97 ... 122).contains(value) ? value - 32 : value
                    return try output(a[4], a[5], Data([UInt8(mapped)]), 1)
                }
            }
            let unicode = api == .GetStringTypeW || api == .LCMapStringW
            let encoding: String.Encoding = unicode ? .utf16LittleEndian : sjis
            let unit: Word = unicode ? 2 : 1
            let i = api == .GetStringTypeW ? 0 : 1
            guard let data = try input(a[i + 1], a[i + 2], unit), let text = decodeBytes(data, codec: encoding, strict: unicode) else { return fail(87) }
            if api == .GetStringTypeW || api == .GetStringTypeA {
                guard a[i] == 1 else { return fail(87) }
                var result = Data()
                for scalar in text.unicodeScalars {
                    result.append(bytes(classify(scalar), scalar.value > 65535 ? 4 : 2))
                }
                try write(a[i + 3], result)
                return 1
            }
            guard [0x100, 0x200].contains(a[1]) else { return fail(87) }
            let mapped = a[1] == 0x100 ? text.lowercased() : text.uppercased()
            guard let result = mapped.data(using: encoding, allowLossyConversion: true) else { return fail(1113) }
            return try output(a[4], a[5], result, unit)
        case .MultiByteToWideChar, .WideCharToMultiByte:
            let toWide = api == .MultiByteToWideChar
            guard let codec = codecs[a[0]], a[1] & ~(toWide ? 9 : 0x6A0) == 0,
                  let data = try input(a[2], a[3], toWide ? 1 : 2) else { return fail(87) }
            let text: String
            if toWide, let decoded = decodeBytes(data, codec: codec, strict: a[1] & 8 != 0) {
                text = decoded
            } else if !toWide, let decoded = String(data: data, encoding: .utf16LittleEndian) {
                text = decoded
            } else if !toWide, a[1] & 128 == 0 {
                text = data.withUnsafeBytes { String(decoding: $0.bindMemory(to: UInt16.self), as: UTF16.self) }
            } else {
                return fail(1113)
            }
            if toWide {
                return try output(a[4], a[5], utf16(text), 2)
            }
            var result = text.data(using: codec)
            if a[7] != 0 {
                try put32(a[7], result == nil ? 1 : 0)
            }
            if result == nil {
                let fallback = try a[6] == 0 ? Data([63]) : read(a[6], 1)
                var converted = Data()
                for scalar in text.unicodeScalars {
                    converted.append(String(scalar).data(using: codec) ?? fallback)
                }
                result = converted
            }
            return try output(a[4], a[5], result ?? Data(), 1)
        default: throw HostError("unsupported text API")
        }
    }
}
