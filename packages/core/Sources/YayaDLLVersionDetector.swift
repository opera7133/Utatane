import Foundation

/// Reads the Windows VERSIONINFO resource without loading or executing the DLL.
public enum YayaDLLVersionDetector {
    public enum MajorVersion: Equatable, Sendable {
        case five
        case six
        case unknown
    }

    public static func detect(at url: URL) -> MajorVersion {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber, size.int64Value <= 256 * 1024 * 1024,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe)
        else { return .unknown }
        return detect(in: data)
    }

    public static func detect(in data: Data) -> MajorVersion {
        guard let image = PortableExecutable(data),
              let (resourceRVA, resourceSize) = image.directory(2), resourceSize >= 24
        else { return .unknown }
        let u16 = image.u16
        let u32 = image.u32
        let fileOffset = { image.offset($0) }
        guard let root = fileOffset(resourceRVA) else { return .unknown }
        func directoryChild(_ directory: Int, id: Int?) -> (Int, Bool)? {
            guard let named = u16(directory + 12), let numbered = u16(directory + 14),
                  named + numbered <= 4096
            else { return nil }
            for index in 0 ..< named + numbered {
                let entry = directory + 16 + index * 8
                guard let name = u32(entry), let value = u32(entry + 4) else { return nil }
                if let id, name != id {
                    continue
                }
                if id == nil, name & 0x8000_0000 != 0 {
                    continue
                }
                let relative = value & 0x7FFF_FFFF
                guard relative < resourceSize,
                      let offset = fileOffset(resourceRVA + relative)
                else {
                    return nil
                }
                return (offset, value & 0x8000_0000 != 0)
            }
            return nil
        }
        guard let type = directoryChild(root, id: 16), type.1,
              let name = directoryChild(type.0, id: nil), name.1,
              let language = directoryChild(name.0, id: nil), !language.1,
              let versionRVA = u32(language.0), let versionSize = u32(language.0 + 4),
              versionSize >= 92, let version = fileOffset(versionRVA),
              versionSize <= image.bytes.count - version,
              let blockLength = u16(version), blockLength <= versionSize,
              let valueLength = u16(version + 2), valueLength >= 52
        else { return .unknown }
        let key = Array("VS_VERSION_INFO".utf16)
        for (index, unit) in key.enumerated() where u16(version + 6 + index * 2) != Int(unit) {
            return .unknown
        }
        let value = (version + 6 + (key.count + 1) * 2 + 3) & ~3
        guard value + 52 <= version + blockLength,
              u32(value) == 0xFEEF_04BD, u32(value + 4) == 0x0001_0000,
              let fileVersion = u32(value + 8)
        else { return .unknown }
        switch fileVersion >> 16 {
        case 5: return .five
        case 6: return .six
        default: return .unknown
        }
    }
}
