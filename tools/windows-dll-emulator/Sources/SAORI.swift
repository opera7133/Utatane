import Foundation

/// Guest paths are lookup keys only. The parent supplies exact, independently
/// approved paths. The open operation uses the original spelling and digest.
final class SAORIBridge {
    private typealias Image = () throws -> Data

    private final class Library {
        let key: String
        let vm: VM
        var references = 1
        init(_ key: String, _ vm: VM) {
            self.key = key
            self.vm = vm
        }
    }

    private var candidates = [String: Image]()
    private var loaded = [Word: Library]()
    private var nextHandle: Word = 0x20000
    private var procedures = [Word: (Word, String)]()

    func register(_ name: String, image: @escaping () throws -> Data) throws {
        guard candidates.count < 8, let key = VirtualFiles.path(name),
              key.hasSuffix(".dll"), candidates[key] == nil,
              !name.contains("\\"), !name.hasPrefix("/"), !name.contains(":"),
              name.split(separator: "/").allSatisfy({ VirtualFiles.valid(String($0)) })
        else { throw HostError("invalid or ambiguous SAORI approval") }
        candidates[key] = image
    }

    private(set) var deniedLoad = false

    func load(_ name: String, lookupOnly: Bool, wide: Bool, siblingDLLs: Set<String>) throws -> Word? {
        guard let key = VirtualFiles.path(name) else { return nil }
        guard let candidate = candidates[key] else {
            // Optional system DLL probes and GetModuleHandle are normal during startup.
            if !lookupOnly, key.hasSuffix(".dll"), key.hasPrefix("saori\\") || siblingDLLs.contains(key) {
                deniedLoad = true
            }
            return nil
        }
        if let (handle, library) = loaded.first(where: { $0.value.key == key }) {
            if !lookupOnly {
                library.references += 1
            }
            return handle
        }
        guard !lookupOnly else { return nil }
        guard loaded.count < 2, nextHandle < 0x20100 else { throw HostError("SAORI module limit exceeded") }
        let child: VM
        do {
            child = try VM(candidate())
            guard child.wide == wide else { throw HostError("architecture mismatch") }
            try child.start(performLoad: false)
        } catch {
            let reason = (error as? HostError)?.description ?? "cannot read approved image"
            throw HostError("SAORI load failed: " + reason)
        }
        let handle = nextHandle
        nextHandle += 1
        loaded[handle] = Library(key, child)
        return handle
    }

    func free(_ handle: Word) throws -> Bool {
        guard let library = loaded[handle] else { return false }
        library.references -= 1
        if library.references == 0 {
            loaded[handle] = nil
            try library.vm.close(performUnload: false)
        }
        return true
    }

    func close() throws {
        for library in loaded.values {
            try library.vm.close(performUnload: false)
        }
        loaded.removeAll()
    }

    func procedure(_ handle: Word, name: String, caller: VM) throws -> Word? {
        guard loaded[handle]?.vm.exports[name] != nil else { return nil }
        let address = try caller.saoriThunk(handle, name)
        procedures[address] = (handle, name)
        return address
    }

    func invoke(_ address: Word, caller: VM, arguments: (Int) throws -> [Word]) throws -> Word? {
        guard let (handle, name) = procedures[address] else { return nil }
        guard let vm = loaded[handle]?.vm, let export = vm.exports[name] else { throw HostError("unloaded SAORI") }
        if name == "unload" {
            return try vm.call(export)
        }
        let args = try arguments(2)
        let input = args[0]
        let count = try name == "request" ? caller.number(args[1]) : (args[1] & 0xFFFF_FFFF)
        guard let capacity = caller.memory[input], count <= maxFrame, count <= capacity,
              name != "request" || count > 0 else { throw HostError("invalid SAORI input") }
        let data = try caller.read(input, count)
        caller.release(input)
        if name == "request" {
            let response = try vm.request(data)
            try caller.put32(args[1], Word(response.count))
            return try response.isEmpty ? 0 : caller.copy(response + Data([0]))
        }
        // SAORI has a private virtual root. A guest-provided folder never becomes a host path.
        return try vm.call(export, [vm.copy(Data((directory + "\0").utf8)), Word(directory.utf8.count)])
    }
}
