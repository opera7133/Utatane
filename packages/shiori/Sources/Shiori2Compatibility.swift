import Foundation

public enum Shiori2Compatibility {
    /// Converts a SHIORI/3 event request to the SHIORI/2.6 event form used by old engines.
    public static func eventRequest(from request: ShioriRequest) -> ShioriRequest? {
        guard request.method.caseInsensitiveCompare("GET") == .orderedSame,
              let id = request.id
        else { return nil }

        var headers = ShioriHeaders()
        for header in request.headers.entries
            where header.name.caseInsensitiveCompare("ID") != .orderedSame
            && !(header.name.lowercased().hasPrefix("reference") && header.value.isEmpty)
        {
            headers.append(name: header.name, value: header.value)
        }
        let legacyEvent = id.caseInsensitiveCompare("OnAITalk") == .orderedSame
            ? "OnRandomTalk"
            : id
        headers.append(name: "Event", value: legacyEvent)
        return ShioriRequest(method: "GET Sentence", version: "SHIORI/2.6", headers: headers)
    }

    public static func shouldRetry(_ response: ShioriResponse) -> Bool {
        response.statusCode == 400 && response.version.uppercased().hasPrefix("SHIORI/2.")
    }
}

public extension Shiori2Compatibility {
    enum Mode: Equatable, Sendable {
        case automatic, modern, legacy(Int)

        public init(declaration: String?) {
            guard let declaration, !declaration.isEmpty else { self = .automatic; return }
            let version = declaration.uppercased().replacingOccurrences(of: "SHIORI/", with: "").trimmingCharacters(in: .whitespaces)
            if version.hasPrefix("2."), let minor = Int(version.dropFirst(2)), (0 ... 6).contains(minor) {
                self = .legacy(minor)
            } else {
                self = .modern
            }
        }

        /// Send the real request first. Probing can consume a dictionary event or close a 3.x host.
        public mutating func observe(_ response: ShioriResponse) {
            guard self == .automatic, Shiori2Compatibility.shouldRetry(response),
                  case let .legacy(minor) = Mode(declaration: response.version) else { return }
            self = .legacy(minor)
        }
    }

    struct Conversation: Sendable {
        public let age: Int
        public let surface: String?
        public let external: Bool
        public init(age: Int = 0, surface: String? = nil, external: Bool = false) {
            self.age = age
            self.surface = surface
            self.external = external
        }
    }

    static func versionRequest(charset: String) -> ShioriRequest {
        ShioriRequest(method: "GET Version", version: "SHIORI/2.0", headers: .init([
            .init(name: "Sender", value: "Utatane"), .init(name: "Charset", value: charset), .init(name: "SecurityLevel", value: "local")
        ]))
    }

    /// 2.x introduced separate methods incrementally. The minor is the server's ceiling.
    static func convert(_ request: ShioriRequest, minor: Int,
                        surfaces: [String: String] = [:], conversation: Conversation = .init()) -> ShioriRequest?
    {
        guard let id = request.id else { return nil }
        let key = id.lowercased()
        var headers = ShioriHeaders()
        func add(_ name: String, _ value: String?) {
            guard let value, !value.contains("\r"), !value.contains("\n"), !value.contains("\0") else { return }
            headers.append(name: name, value: value)
        }
        func build(_ method: String, _ level: Int) -> ShioriRequest? {
            guard minor >= level else { return nil }
            return ShioriRequest(method: method, version: "SHIORI/2.\(level)", headers: headers)
        }
        func references(start: Int) {
            for index in 0 ..< 8 {
                add("Reference\(index)", request.reference(index + start))
            }
        }
        add("Charset", request.headers["Charset"] ?? "Shift_JIS")
        add("SecurityLevel", conversation.external ? "external" : request.headers["SecurityLevel"] ?? "local")
        if key != "oncommunicate" {
            add("Sender", request.headers["Sender"] ?? "Utatane")
        }
        switch key {
        case "ownerghostname":
            add("Ghost", request.reference(0))
            return build("NOTIFY OwnerGhostName", minor >= 3 ? 3 : 0)
        case "otherghostname":
            for header in request.headers.entries where header.name.lowercased().hasPrefix("reference") {
                let name = header.value
                if name.contains("\u{1}") {
                    add("GhostEx", name)
                } else if let pair = surfaces[name] {
                    add("GhostEx", name + "\u{1}" + pair.replacingOccurrences(of: ",", with: "\u{1}"))
                } else {
                    add("Ghost", name)
                }
            }
            return build("NOTIFY OtherGhostName", 3)
        case "oncommunicate":
            guard let who = request.reference(0), let sentence = request.reference(1) else { return nil }
            let user = who.lowercased() == "user" && !conversation.external
            add("Sender", user ? "User" : who)
            add("Sentence", sentence)
            if user {
                return build("GET Sentence", 0)
            }
            add("Age", String(conversation.age))
            add("Surface", conversation.surface ?? surfaces[who])
            references(start: 2)
            return build("GET Sentence", 3)
        case "onteach":
            add("Word", request.reference(0))
            references(start: 1)
            return build("TEACH", 4)
        case "ontranslate":
            add("Sentence", request.reference(0))
            return build("TRANSLATE Sentence", 6)
        case "word":
            add("Type", request.reference(0))
            return build("GET Word", 0)
        case "status":
            return build("GET Status", 0)
        default:
            guard request.method == "GET" else { return nil }
            if !key.hasPrefix("on") {
                add("ID", id)
                return build("GET String", 5)
            }
            if minor < 2 {
                return key == "onaitalk" || key == "onrandomtalk" ? build("GET Sentence", 0) : nil
            }
            add("Event", key == "onaitalk" ? "OnRandomTalk" : id)
            references(start: 0)
            return build("GET Sentence", 2)
        }
    }

    struct Result: Sendable {
        public let value: String?
        public let offsets: [Int: [Int]]
        public let destination: String?
        public let age: Int?
        public enum Teach: Sendable { case more, advice, accepted }
        public let teach: Teach?
        public init?(_ response: ShioriResponse, for request: ShioriRequest) {
            let silent = [204, 310].contains(response.statusCode)
            let teaching = request.method == "TEACH"
            guard silent || response.statusCode == 200 || (teaching && [311, 312].contains(response.statusCode)) else { return nil }
            teach = !teaching || silent ? nil : response.statusCode == 311 ? .more : response.statusCode == 312 ? .advice : .accepted
            let h = silent ? ShioriHeaders() : response.headers
            switch request.method {
            case "GET String": value = h["String"]
            case "GET Word": value = h["Word"]
            case "GET Status": value = h["Status"]
            default: value = h["Sentence"] ?? h["Value"]
            }
            var pairs = [Int: [Int]]()
            if let offset = h["BalloonOffset"] {
                for (scope, xy) in offset.components(separatedBy: "\u{1}").prefix(2).enumerated() {
                    let fields = xy.components(separatedBy: ",")
                    if fields.count == 2, let x = Int16(fields[0]), let y = Int16(fields[1]) {
                        pairs[scope] = [Int(x), Int(y)]
                    }
                }
            }
            offsets = pairs
            age = h["Age"].flatMap(Int.init).flatMap { (0 ..< 32).contains($0) ? $0 : nil }
            destination = age != nil && request.method == "GET Sentence" ? h["To"] : nil
        }
    }
}
