import Foundation
import UtataneCore
import UtataneNativeSaori
import UtataneShiori

public final class WindowsEmulatedSaori: ExternalSaoriStatusReporting, Sendable {
    public static let backendName = "Windows DLL (emulated)"
    private let transport: WindowsEmulatedDLLTransport
    private let charset: String

    public var diagnosticBackend: String? {
        Self.backendName
    }

    init(transport: WindowsEmulatedDLLTransport) throws {
        self.transport = transport
        let version = try transport.request(Data("GET Version SAORI/1.0\r\nSender: Utatane\r\nCharset: Shift_JIS\r\n\r\n".utf8))
        if let advertised = WindowsEmulatedDLLTransport.advertisedCharset(in: version),
           LegacyTextDecoder.encoding(named: advertised) != nil
        {
            charset = advertised
        } else {
            charset = "Shift_JIS"
        }
    }

    public func call(arguments: [String]) -> String {
        callReport(arguments: arguments).output
    }

    public func callReport(arguments: [String]) -> NativeSaoriCallReport {
        guard arguments.allSatisfy({ !$0.utf8.contains(0) && !$0.utf8.contains(10) && !$0.utf8.contains(13) }) else {
            return .init(output: "", status: 400, responseBytes: 0)
        }
        let lines = ["EXECUTE SAORI/1.0", "Charset: \(charset)", "Sender: Utatane", "SecurityLevel: local"]
            + arguments.enumerated().map { "Argument\($0.offset): \($0.element)" }
        guard let request = LegacyTextDecoder.encode(lines.joined(separator: "\r\n") + "\r\n\r\n", charset: charset),
              request.count <= WindowsEmulatedDLLTransport.maximumFrame
        else { return .init(output: "", status: 400, responseBytes: 0, detail: "Request cannot be encoded or exceeds the helper limit") }
        do {
            let data = try transport.request(request)
            if data.isEmpty {
                return .init(output: "", status: 204, responseBytes: 0)
            }
            let responseCharset = WindowsEmulatedDLLTransport.advertisedCharset(in: data) ?? charset
            guard let raw = LegacyTextDecoder.decode(data, strictlyUsing: responseCharset),
                  let response = try? ShioriMessageParser.parseResponse(raw)
            else { return .init(output: "", status: 0, responseBytes: data.count, detail: "Invalid SAORI reply or charset") }
            guard (200 ..< 300).contains(response.statusCode) else {
                return .init(output: "", status: response.statusCode, responseBytes: data.count)
            }
            var values = [response.headers["Result"] ?? ""]
            while let value = response.headers["Value\(values.count - 1)"] {
                values.append(value)
            }
            return .init(output: values.joined(separator: "\u{1}"), status: response.statusCode, responseBytes: data.count)
        } catch {
            return .init(output: "", status: 0, responseBytes: 0, detail: error.localizedDescription)
        }
    }
}
