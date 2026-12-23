import Foundation

/// FILETIME counts 100 ns intervals since 1601 UTC. SYSTEMTIME carries whole milliseconds.
enum WindowsTime {
    static let epoch: Int64 = 11_644_473_600
    static let utc = TimeZone.gmt

    static func systemTime(_ seconds: Int64, milliseconds: Word, zone: TimeZone) -> Data? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let date = Date(timeIntervalSince1970: Double(seconds))
        let fields: [Calendar.Component] = [.year, .month, .weekday, .day, .hour, .minute, .second]
        var parts = fields.map { calendar.component($0, from: date) }
        guard (1601 ... 30827).contains(parts[0]) else { return nil }
        parts[2] -= 1
        return Data(parts.flatMap { bytes(Word($0), 2) }) + bytes(milliseconds, 2)
    }

    static func parse(_ data: Data) throws -> (Int64, Word)? {
        let parts = try (0 ..< 8).map { try Int(data.number(Word($0 * 2), 2)) }
        guard (1601 ... 30827).contains(parts[0]), parts[7] < 1000 else { return nil }
        let components = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: utc, year: parts[0], month: parts[1], day: parts[3], hour: parts[4], minute: parts[5], second: parts[6])
        guard components.isValidDate, let date = components.date else { return nil }
        return (Int64(date.timeIntervalSince1970), Word(parts[7]))
    }
}

extension VM {
    func timeAPI(_ api: WinAPI, _ a: [Word]) throws -> Word {
        switch api {
        case .GetTimeZoneInformation:
            // Fixed offset at the time of the query, with no recurring DST rules.
            let bias = -TimeZone.current.secondsFromGMT() / 60
            try write(a[0], bytes(Word(bitPattern: Int64(bias)), 4) + Data(count: 168))
            return 0
        case .FileTimeToLocalFileTime, .LocalFileTimeToFileTime:
            let ticks = try number(a[0], 8)
            guard ticks <= Int64.max else { return fail(87) }
            let bias = Int64(TimeZone.current.secondsFromGMT()) * 10_000_000
            let (value, overflow) = Int64(ticks).addingReportingOverflow(api == .FileTimeToLocalFileTime ? bias : -bias)
            guard !overflow, value >= 0 else { return fail(87) }
            try write(a[1], bytes(Word(value), 8))
        case .FileTimeToSystemTime:
            let ticks = try number(a[0], 8)
            guard ticks <= Int64.max,
                  let result = WindowsTime.systemTime(Int64(ticks / 10_000_000) - WindowsTime.epoch,
                                                      milliseconds: ticks / 10000 % 1000, zone: WindowsTime.utc) else { return fail(87) }
            try write(a[1], result)
        case .SystemTimeToFileTime:
            guard let (seconds, ms) = try WindowsTime.parse(read(a[0], 16)) else { return fail(87) }
            let ticks = Word(seconds + WindowsTime.epoch) * 10_000_000 + ms * 10000
            try write(a[1], bytes(ticks, 8))
        case .SystemTimeToTzSpecificLocalTime:
            guard let (seconds, ms) = try WindowsTime.parse(read(a[1], 16)) else { return fail(87) }
            var zone = TimeZone.current
            if a[0] != 0 {
                let info = try read(a[0], 172)
                let minutes = try Int(Int32(truncatingIfNeeded: info.number(0)))
                guard try info.number(70, 2) == 0, try info.number(154, 2) == 0,
                      let supplied = TimeZone(secondsFromGMT: -minutes * 60) else { return fail(87) }
                zone = supplied
            }
            guard let result = WindowsTime.systemTime(seconds, milliseconds: ms, zone: zone) else { return fail(87) }
            try write(a[2], result)
        default: throw HostError("unsupported time API")
        }
        return 1
    }
}
