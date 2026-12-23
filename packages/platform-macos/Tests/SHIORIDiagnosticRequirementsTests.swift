import Foundation
import Testing
@testable import UtatanePlatformMacOS

@Test func `module dependency diagnosis stays visible when the SHIORI path cannot be resolved`() async {
    let target = SHIORIDiagnosticTarget(id: "/ghost", name: "probe", selectedFilename: "unknown.dll", macOSOverride: nil, moduleURL: nil,
                                        runtimeResult: "not started", moduleRequirementsReport: "SAORI httpc: catalog not checked")
    let report = await SHIORIModuleInspector.inspect(target)
    #expect(report.contains("SAORI httpc: catalog not checked"))
    #expect(report.contains("not started"))
    #expect(report.contains("No external module path resolved"))
}

@Test func `additional preflight inspection is refreshed even without a resolved module`() async {
    let target = SHIORIDiagnosticTarget(id: "/ghost", name: "DNProxy", selectedFilename: "shiori.dll", macOSOverride: nil,
                                        moduleURL: nil, runtimeResult: "not started", additionalInspection: { "DNProxy: module not installed" })
    let report = await SHIORIModuleInspector.inspect(target)
    #expect(report.contains("DNProxy: module not installed"))
    #expect(report.contains("No external module path resolved"))
}

@Test func `missing selection shows recovery before technical details`() async throws {
    let path = "/tmp/\(UUID().uuidString).dylib"
    let target = SHIORIDiagnosticTarget(id: "/ghost", name: "probe", selectedFilename: "shiori.dll", macOSOverride: nil,
                                        moduleURL: URL(filePath: path), runtimeResult: "not started", selectionPath: path,
                                        guidance: ["Install required SAORI"])
    let report = await SHIORIModuleInspector.inspect(target)
    let recovery = try #require(report.range(of: String(localized: "手動選択したファイルが見つかりません。選び直すか「自動選択に戻す」を押してください。")))
    let requirements = try #require(report.range(of: "Install required SAORI"))
    let details = try #require(report.range(of: "SHIORI: probe"))
    #expect(recovery.lowerBound < requirements.lowerBound && requirements.lowerBound < details.lowerBound)
    #expect(report.contains("Module file does not exist"))
}

@Test func `Windows approval is available only for automatic module selection`() {
    func target(manual: String? = nil, override: String? = nil, available: Bool = true) -> SHIORIDiagnosticTarget {
        SHIORIDiagnosticTarget(id: "/ghost", name: "probe", selectedFilename: "unknown.dll", macOSOverride: override,
                               moduleURL: URL(filePath: "/shared/shiori.dylib"), runtimeResult: "not started",
                               selectionPath: manual, canApproveWindows: available)
    }
    #expect(target().canApproveWindows)
    #expect(!target(manual: "/manual.dylib").canApproveWindows)
    #expect(!target(override: "shiori.dylib").canApproveWindows)
    #expect(!target(available: false).canApproveWindows)
}
