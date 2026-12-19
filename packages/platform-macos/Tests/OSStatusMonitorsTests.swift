import Testing
@testable import UtatanePlatformMacOS

@Test
func `network status references follow UKADOC shape`() {
    let snapshot = NetworkStatusSnapshot(
        isOnline: true,
        addresses: ["192.0.2.1", "2001:db8::1"],
        interfaceType: "wifi",
        isExpensive: false
    )
    #expect(snapshot.references == [
        0: "online", 1: "192.0.2.1\u{1}2001:db8::1", 2: "wifi",
        3: "0", 4: "0", 5: "unrestricted"
    ])
}

@Test
func `recycle bin references include deltas`() {
    let previous = RecycleBinSnapshot(itemCount: 3, totalBytes: 100)
    let current = RecycleBinSnapshot(itemCount: 1, totalBytes: 40)
    #expect(current.references(previous: previous) == [
        0: "1", 1: "40", 2: "-2", 3: "-60", 4: "1", 5: ""
    ])
}

@Test @MainActor func `network properties keep event separators out of addresses`() {
    for expensive in [true, false] {
        let network = NetworkStatusSnapshot(isOnline: true, addresses: ["192.0.2.1", "2001:db8::1"], interfaceType: "wifi", isExpensive: expensive)
        let values = MacOSPropertySnapshot.systemValues(battery: nil, network: network)
        #expect(values["system.network.ipaddress"] == "192.0.2.1")
        #expect(network.references[1] == "192.0.2.1\u{1}2001:db8::1")
        #expect(values["system.network.cost"] == (expensive ? "fixed" : "unrestricted"))
        #expect(values["system.network.cost"] == network.references[5])
    }
    let empty = NetworkStatusSnapshot(isOnline: false, addresses: [], interfaceType: "none", isExpensive: false)
    #expect(MacOSPropertySnapshot.systemValues(battery: nil, network: empty)["system.network.ipaddress"] == "")
}
