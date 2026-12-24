import CryptoKit
import Darwin
import Foundation

func approved(_ path: String, _ digest: String, relativeTo root: Int32, singleLink: Bool = false) throws -> Data {
    let fd = openat(root, path, O_RDONLY | (root == AT_FDCWD ? O_NOFOLLOW : O_NOFOLLOW_ANY) | O_NONBLOCK | O_CLOEXEC)
    guard fd >= 0 else { throw HostError("cannot open approved DLL") }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    let limit = 16 << 20
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          !singleLink || info.st_nlink == 1, info.st_size > 0, info.st_size <= limit,
          let data = try handle.read(upToCount: limit + 1), data.count == info.st_size
    else {
        throw HostError("approved DLL is not a regular file of supported size")
    }
    guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest else {
        throw HostError("DLL SHA-256 changed; approve the new file before retrying")
    }
    return data
}

func receive() throws -> Data? {
    let input = FileHandle.standardInput
    func exact(_ count: Int) throws -> Data {
        var data = Data()
        while data.count < count, let more = try input.read(upToCount: count - data.count), !more.isEmpty {
            data += more
        }
        return data
    }
    let header = try exact(4)
    if header.isEmpty {
        return nil
    }
    guard header.count == 4 else { throw HostError("truncated host request header") }
    let size = try header.number(0)
    guard size > 0, size <= maxFrame else { throw HostError("invalid host request length") }
    let payload = try exact(Int(size))
    guard payload.count == size else { throw HostError("truncated host request") }
    return payload
}

func send(_ data: Data) throws {
    try FileHandle.standardOutput.write(contentsOf: bytes(Word(data.count), 4) + data)
}

private func loadVM(_ path: String, digest: String, luaDigest: String?, includeContent: Bool, contentDigest: String?) throws -> VM {
    guard includeContent else { return try VM(approved(path, digest, relativeTo: AT_FDCWD)) }
    let dll = URL(filePath: path)
    let root = try VirtualFiles.openRoot(dll.deletingLastPathComponent())
    defer { close(root) }
    let data = try approved(dll.lastPathComponent, digest, relativeTo: root)
    let lua = try luaDigest.map { try approved("lua54.dll", $0, relativeTo: root, singleLink: true) }
    let vm = try VM(data, filename: dll.lastPathComponent, lua: lua)
    try vm.files.mount(root, shioriName: dll.lastPathComponent, expectedDigest: contentDigest)
    return vm
}

func serve(_ args: [String]) throws {
    var flags = Array(args.dropFirst(3))
    var contentDigest: String?
    if flags.count >= 2, flags[flags.count - 2] == "--content-sha256" {
        contentDigest = flags.removeLast()
        flags.removeLast()
        guard flags.contains("--content") else { throw HostError("Missing content directory") }
    }
    var luaDigest: String?
    if flags.count >= 2, flags[flags.count - 2] == "--lua54" {
        luaDigest = flags.removeLast()
        flags.removeLast()
        guard flags.contains("--content") else { throw HostError("Lua requires a content directory") }
    }
    let hasExtensions = flags.last == "--lua-extensions"
    if hasExtensions {
        flags.removeLast()
    }
    var diagnostics = flags.last == "--diagnostics"
    if diagnostics {
        flags.removeLast()
    }
    let bridge = flags.last == "--saori"
    if bridge {
        flags.removeLast()
    }
    guard args.count >= 3, flags == [] || flags == ["--state"] || flags == ["--content"] || flags == ["--state", "--content"] else {
        throw HostError("the helper requires a DLL path and approved SHA-256")
    }
    let vm = try loadVM(args[1], digest: args[2], luaDigest: luaDigest, includeContent: flags.contains("--content"), contentDigest: contentDigest)
    if flags.contains("--state") {
        guard let snapshot = try receive() else { throw HostError("missing virtual state") }
        try vm.files.restore(snapshot)
    }
    if hasExtensions {
        guard luaDigest != nil, let payload = try receive(), payload.count <= 65536,
              let grants = try? JSONDecoder().decode([String: String].self, from: payload),
              !grants.isEmpty, grants.count <= 16 else { throw HostError("invalid Lua extension manifest") }
        let directory = URL(filePath: args[1]).deletingLastPathComponent()
        for (name, digest) in grants {
            try vm.extensions.register(name) {
                let root = try VirtualFiles.openRoot(directory)
                defer { close(root) }
                return try approved(name, digest, relativeTo: root, singleLink: true)
            }
        }
    }
    if bridge {
        guard flags.contains("--content"), let payload = try receive(), payload.count <= 65536,
              let grants = try? JSONDecoder().decode([String: String].self, from: payload),
              !grants.isEmpty, grants.count <= 8 else { throw HostError("invalid SAORI manifest") }
        let directory = URL(filePath: args[1]).deletingLastPathComponent()
        for (name, digest) in grants {
            try vm.saori.register(name) {
                let root = try VirtualFiles.openRoot(directory)
                defer { close(root) }
                return try approved(name, digest, relativeTo: root)
            }
        }
    }
    /// One optional marker before a normal frame. Preserve the guest's LoadLibrary result.
    func reply(_ data: Data) throws {
        if diagnostics, vm.saori.deniedLoad {
            try FileHandle.standardOutput.write(contentsOf: bytes(0xFFFF_FFFE, 4))
            diagnostics = false
        }
        try send(data)
    }
    try vm.start(loadingContent: flags.contains("--content"))
    try reply(Data())
    while let message = try receive() {
        try VM.checkFootprint()
        try autoreleasepool { try reply(vm.request(message)) }
    }
    try vm.close()
    if flags.contains("--state") {
        try send(vm.files.snapshot())
    }
}

do { try serve(CommandLine.arguments) }
catch {
    let message = (error as? HostError)?.description ?? "unable to read or run approved PE image"
    try? FileHandle.standardOutput.write(contentsOf: bytes(0xFFFF_FFFF, 4))
    try? send(Data(message.utf8.prefix(512)))
    exit(1)
}
