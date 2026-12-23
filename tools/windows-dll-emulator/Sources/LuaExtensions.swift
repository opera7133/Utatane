import Foundation

/// Lua's C modules share the interpreter and its pointers. Only paths in
/// this session's approved manifest may acquire a guest mapping.
final class LuaExtensions {
    private var candidates: [String: () throws -> Data] = [:]
    private var loaded: [String: Word] = [:]
    private(set) var images: [PEImage] = []

    func register(_ name: String, image: @escaping () throws -> Data) throws {
        guard candidates.count < 16, let key = VirtualFiles.path(name),
              key.hasSuffix(".dll"), key != "lua54.dll", candidates[key] == nil,
              !name.contains("\\"), !name.contains(":"), !name.hasPrefix("/"),
              name.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ VirtualFiles.valid(String($0)) })
        else { throw HostError("invalid or ambiguous Lua extension approval") }
        candidates[key] = image
    }

    func contains(_ path: String) -> Bool {
        candidates[path] != nil
    }

    func handle(_ path: String) -> Word? {
        loaded[path]
    }

    func owns(_ address: Word) -> Bool {
        loaded.values.contains(address)
    }

    func export(_ address: Word, _ name: String) -> Word? {
        guard name.hasPrefix("luaopen_") else { return nil }
        return images.first { $0.base == address }?.exports[name]
    }

    func load(_ path: String, in vm: VM, argumentCount: Int) throws -> Word {
        if let address = loaded[path] {
            return address
        }
        guard let source = candidates[path], let runtime = vm.dependency else { throw HostError("unapproved Lua extension") }
        let slot = Word(images.count)
        var image = try PEImage(source(), dependency: true, extensionSlot: slot)
        guard !image.wide, image.exports.keys.contains(where: { $0.hasPrefix("luaopen_") }) else {
            throw HostError("expected an x86 Lua extension")
        }
        var linked = false
        try image.bind { library, name in
            if library == "lua54.dll" {
                guard let function = runtime.exports[name] else { throw HostError("missing Lua API") }
                linked = true
                return function
            }
            return try vm.thunk(library, name)
        }
        guard linked else { throw HostError("expected a lua54.dll import") }
        let length = aligned(Word(image.image.count))
        try check(cpu_map(vm.cpu, image.base, Int(length), 1))
        try vm.write(image.base, image.image)
        for (range, access) in image.sections {
            try check(cpu_protect(vm.cpu, image.base + range.lowerBound, range.count, access))
        }
        if let template = image.template {
            try vm.put32(vm.tlsVector + (slot + 1) * 4, vm.copy(template))
        }
        images.append(image)
        loaded[path] = image.base
        try vm.attach(image, argumentCount: argumentCount)
        return image.base
    }
}

extension VM {
    /// LuaSocket can initialize, but all lookups and connections report offline.
    /// There are no host sockets and no DNS or environment access.
    static let offlineSockets: [String: UInt8] = [
        "#115": 2, "#116": 0, "#111": 0, "#23": 3, "#4": 3, "getaddrinfo": 4, "freeaddrinfo": 1, "#57": 2
    ]
    func offlineSocket(_ name: String, _ a: [Word]) throws -> Word {
        switch name {
        case "#115":
            guard a[1] != 0 else { return 10014 }
            try write(a[1], bytes(a[0], 2) + bytes(0x202, 2) + Data(count: 396))
            return 0
        case "#116", "freeaddrinfo": return 0
        case "#111": return lastError
        case "getaddrinfo":
            if a[3] != 0 {
                try put32(a[3], 0)
            }
            return fail(10050, 10050)
        default: return fail(10050, .max)
        }
    }
}
