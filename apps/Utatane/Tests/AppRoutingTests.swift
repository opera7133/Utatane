import Foundation
import Security
import Testing
import UtataneNetwork

@Test func `script selection uses the first matching pair or last default`() {
    let request = SSTPRequest(method: "SEND", version: "1.4", headers: [
        ("Script", "first"), ("IfGhost", "A,B"), ("Script", "pair"),
        ("ifghost", " a "), ("script", "single"), ("Script", "last")
    ])
    #expect(SSTPRequestRouting.script(in: request, sakuraName: "a", keroName: "b") == "pair")
    #expect(SSTPRequestRouting.script(in: request, sakuraName: "a", keroName: "") == "single")
    #expect(SSTPRequestRouting.script(in: request, sakuraName: "c", keroName: "b") == "last")
}

@Test func `command prefers inline parameters and otherwise uses ordered references`() {
    let request = SSTPRequest(method: "EXECUTE", version: "1.4", headers: [
        ("Reference2", "end"), ("Reference0", "start"), ("Reference256", "ignored")
    ])
    let inline = SSTPRequestRouting.command("Test[a,--EVENT=OnTest]", request: request)
    #expect(inline.name == "Test")
    #expect(inline.parameters == ["a", "--EVENT=OnTest"])
    #expect(SSTPRequestRouting.option("--event", in: inline.parameters) == "OnTest")
    #expect(SSTPRequestRouting.command("Test", request: request).parameters == ["start", "end"])
}

@Test func `keychain keys preserve existing services and accounts`() {
    let ai = KeychainPasswordStore.ai.key(account: "realtime")
    let mail = KeychainPasswordStore.mail.key(account: "default")
    #expect(ai[kSecAttrService as String] as? String == "dev.utatane.app.ai-provider")
    #expect(ai[kSecAttrAccount as String] as? String == "realtime")
    #expect(mail[kSecAttrService as String] as? String == "dev.utatane.app.mail")
    #expect(mail[kSecAttrAccount as String] as? String == "default")
}

@MainActor
@Test func `http approval is remembered only for the chosen origin`() throws {
    let suite = "dev.utatane.test.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let origin = "http://example.test:80"
    #expect(!HTTPUpdatePermissions.approve(origin, defaults: defaults) { false })
    #expect(HTTPUpdatePermissions.approve(origin, defaults: defaults) { true })
    #expect(HTTPUpdatePermissions.approve(origin, defaults: defaults) { false })
    #expect(!HTTPUpdatePermissions.approve("http://example.test:81", defaults: defaults) { false })
    defaults.removeObject(forKey: HTTPUpdatePermissions.preferenceKey)
    #expect(!HTTPUpdatePermissions.approve(origin, defaults: defaults) { false })
}

@Test func `app and module feeds keep transport and signature requirements`() throws {
    let path = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "Info.plist")
    let data = try Data(contentsOf: path)
    let info = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let ats = try #require(info["NSAppTransportSecurity"] as? [String: Any])
    let domains = try #require(ats["NSExceptionDomains"] as? [String: [String: Bool]])
    for key in ["SUFeedURL", "ModuleCatalogIndexURL"] {
        let url = try #require(URL(string: info[key] as? String ?? ""))
        #expect(url.scheme == "https")
        let host = try #require(url.host)
        #expect(domains[host] == ["NSIncludesSubdomains": true])
    }
    #expect(info["SURequireSignedFeed"] as? Bool == true)
    #expect(info["SUVerifyUpdateBeforeExtraction"] as? Bool == true)
    for key in ["SUPublicEDKey", "ModuleCatalogPublicKey"] {
        #expect(Data(base64Encoded: info[key] as? String ?? "")?.count == 32)
    }
}
