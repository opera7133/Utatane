import AppKit

@MainActor
public enum MacOSPropertySnapshot {
    public static var network: NetworkStatusSnapshot?
    public static var battery: BatterySnapshot?

    static func systemValues(battery: BatterySnapshot?, network: NetworkStatusSnapshot?) -> [String: String] {
        let hasBattery = battery?.hasBattery == true
        var values = [
            "system.power.source": hasBattery ? (battery?.powerSource == "offline" ? "battery" : "ac") : "unknown",
            "system.power.battery.percent": String(hasBattery ? battery?.percentage ?? -1 : -1),
            "system.power.battery.flag": battery?.references[3] ?? "",
            "system.power.battery.lifetime": "-1"
        ]
        if let battery, hasBattery, battery.minutesRemaining >= 0, battery.minutesRemaining <= Int.max / 60 {
            values["system.power.battery.lifetime"] = String(battery.minutesRemaining * 60)
        }
        if let network {
            values["system.network.status"] = network.references[0]
            values["system.network.type"] = network.references[2]
            values["system.network.ipaddress"] = network.addresses.first(where: { !$0.isEmpty && $0.rangeOfCharacter(from: .controlCharacters) == nil }) ?? ""
            values["system.network.cost"] = network.references[5]
        }
        return values
    }

    private static let loadSampler = MacOSSystemLoadSampler()
    private static var lastLoadSampleTime: TimeInterval = -.infinity
    private static var loadValues: [String: String] = [:]

    private static func systemLoadValues() -> [String: String] {
        let now = ProcessInfo.processInfo.systemUptime
        if now - lastLoadSampleTime >= 1 {
            loadValues = loadSampler.propertyValues()
            lastLoadSampleTime = now
        }
        return loadValues
    }

    public static func values(
        geometryProvider: any PresentationGeometryProviding = SystemPresentationGeometryProvider()
    ) -> [String: String] {
        let screens = geometryProvider.screens
        var values: [String: String] = [
            "system.monitor.count": String(screens.count),
            "system.cursor.pos": point(geometryProvider.pointerPosition),
            "system.theme.os.mode": NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? "dark" : "light",
            "system.theme.app.mode": NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? "dark" : "light",
            "system.os.type": "MacOS",
            "system.os.arch": architectureName,
            "system.os.name": ProcessInfo.processInfo.operatingSystemVersionString,
            "system.os.version": operatingSystemVersion,
            "system.os.parenttype": "",
            "system.os.parentname": "",
            "system.os.locale": Locale.current.identifier.replacingOccurrences(of: "_", with: "-"),
            "system.os.locale.language": Locale.current.language.languageCode?.identifier ?? "",
            "system.os.locale.country": Locale.current.region?.identifier ?? "",
            "system.os.timezone.offset": String(-TimeZone.current.secondsFromGMT() / 60),
            "system.os.dst": TimeZone.current.isDaylightSavingTime() ? "1" : "0",
            "system.os.uptime": String(Int(ProcessInfo.processInfo.systemUptime)),
            "system.os.unixtime": String(Int(Date().timeIntervalSince1970)),
            "system.os.idletime": String(Int(CGEventSource.secondsSinceLastEventType(
                .combinedSessionState,
                eventType: .null
            ))),
            "system.cpu.num": String(ProcessInfo.processInfo.processorCount),
            "system.memory.phyt": String(ProcessInfo.processInfo.physicalMemory / 1_048_576),
            "system.dnd.mode": "normal"
        ]

        values.merge(systemValues(battery: battery, network: network)) { _, new in new }
        values.merge(systemLoadValues()) { _, new in new }

        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey],
            options: [.skipHiddenVolumes]
        ) ?? []
        values["system.disk.count"] = String(volumes.count)
        for (index, volume) in volumes.enumerated() {
            let prefix = "system.disk.index(\(index))"
            let resourceValues = try? volume.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityKey
            ])
            values["\(prefix).mountpoint"] = volume.path
            values["\(prefix).type"] = "fixed"
            values["\(prefix).total"] = resourceValues?.volumeTotalCapacity
                .map { String($0 / 1_048_576) } ?? "-1"
            values["\(prefix).free"] = resourceValues?.volumeAvailableCapacity
                .map { String($0 / 1_048_576) } ?? "-1"
        }

        for (index, screen) in screens.enumerated() {
            let prefix = "system.monitor.index(\(index))"
            values["\(prefix).rect"] = rect(screen.frame)
            values["\(prefix).work"] = rect(screen.visibleFrame)
            values["\(prefix).bpp"] = String(screen.bitsPerPixel)
            values["\(prefix).dpi"] = String(Int((72 * screen.scale).rounded()))
            values["\(prefix).primary"] = screen.isPrimary ? "1" : "0"
        }
        return values
    }

    private static func point(_ point: NSPoint) -> String {
        "\(Int(point.x)),\(Int(point.y))"
    }

    private static func rect(_ rect: NSRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.maxX)),\(Int(rect.maxY))"
    }

    private static var architectureName: String {
        #if arch(arm64)
            "arm64"
        #elseif arch(x86_64)
            "x64"
        #else
            "unknown"
        #endif
    }

    private static var operatingSystemVersion: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }
}
