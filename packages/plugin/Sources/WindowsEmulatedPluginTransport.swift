import Foundation
import UtataneCore
import UtataneWindowsShiori

/// One approved PLUGIN/2.0 image per helper. A transport that fails after load
/// must not replace the last complete snapshot when the registry unloads it.
public actor WindowsEmulatedPluginTransport: PluginTransport {
    private var session: WindowsEmulatedDLLTransport?
    private let name: String

    public init?(plugin: InstalledPlugin, settings: WindowsEmulatedDLLSettings, stateDirectoryURL: URL) throws {
        let state = PluginStateStore(directoryURL: stateDirectoryURL).stateDirectoryURL(for: plugin)
        guard let session = try settings.openApprovedPlugin(plugin.moduleURL, directory: plugin.directory, stateDirectory: state) else { return nil }
        self.session = session
        name = plugin.name
    }

    public func request(_ request: PluginRequest) async throws -> PluginResponse {
        guard let session else { throw CocoaError(.fileReadUnknown) }
        do {
            let charset = request.headers["Charset"] ?? "Shift_JIS"
            let message = try session.requestText(request.serialized(), charset: charset, prefix: "PLUGIN/2.0 ")
            return try PluginResponse.parse(message)
        } catch {
            session.discard()
            self.session = nil
            AppLogStore.shared.error("Windows plugin \(name) stopped: \(error.localizedDescription)", category: "Plugin")
            throw error
        }
    }

    public func shutdown() async {
        guard let session else { return }
        self.session = nil
        do { try session.finish() }
        catch { AppLogStore.shared.error("Windows plugin \(name) save failed: \(error.localizedDescription)", category: "Plugin") }
    }
}
