import Foundation

public enum LegacyGhostInspection {
    public static func message(root: URL, module: String? = nil, version: String? = nil, isArchive: Bool = false) -> String? {
        let base = root.resolvingSymlinksInPath().standardizedFileURL
        let master = base.appending(path: "ghost/master")
        let fm = FileManager.default
        func safe(_ url: URL) -> Bool {
            url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(base.path + "/")
        }
        func names(_ url: URL) -> Set<String> {
            guard url == base || safe(url) else { return [] }
            return Set(((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).map { $0.lowercased() })
        }
        let files = names(base)
        let contents = names(master)
        let all = files.union(contents)
        let missing = !contents.contains("descript.txt")
        var evidence = all.intersection(["piro.dll", "script.txt", "profile.txt", "script.ddt", "profile.ddt", "shiori2.dll"])
        let folders = files.intersection(["persona", "skin", "surface"])
        evidence.formUnion(folders.map { $0 + "/" })
        var strong = false
        if let version, ["1.0", "1.1"].contains(version) {
            evidence.insert("shiori.version," + version)
            strong = true
        }
        for directory in [master, base] {
            for name in Set([module ?? "shiori.dll", "shiori2.dll", "piro.dll"]) where name.lowercased().hasSuffix(".dll") {
                let url = directory.appending(path: name.replacingOccurrences(of: "\\", with: "/"))
                guard safe(url), let attrs = try? fm.attributesOfItem(atPath: url.path),
                      attrs[.type] as? FileAttributeType == .typeRegular,
                      let size = attrs[.size] as? NSNumber, size.int64Value <= 32 * 1024 * 1024,
                      let data = try? Data(contentsOf: url, options: .mappedIfSafe),
                      let exports = PortableExecutable(data)?.exportNames,
                      !exports.contains("request") else { continue }
                let legacy = exports.intersection(["getversion", "getresponse", "getaistringrandom", "getaistringfromtargetword", "getaistate", "getmatchword", "getword", "getdms", "response", "impression", "setupnametable", "construct", "destruct"])
                // Generic names such as response are only hints when the standard layout is missing.
                if !legacy.isDisjoint(with: ["getresponse", "getaistringrandom", "getaistringfromtargetword", "getaistate", "getmatchword", "getword", "getdms"]) || legacy.count >= 2 || (missing && !legacy.isEmpty) {
                    strong = true
                    evidence.insert("DLL export " + legacy.sorted().joined(separator: ", ") + " (request なし)")
                }
            }
        }
        let images = names(base.appending(path: "shell/master")).union(names(base.appending(path: "surface")))
        if images.contains(where: { $0.hasSuffix(".ddp") }) {
            evidence.insert(".ddp")
        }
        if !images.contains("descript.txt"), !images.contains("surfaces.txt"),
           images.contains(where: { ["png", "bmp", "jpg", "jpeg"].contains(($0 as NSString).pathExtension) })
        {
            evidence.insert("画像のみのシェル")
        }
        guard strong || (missing && !evidence.isEmpty) else { return nil }
        if isArchive, !files.contains("install.txt") {
            evidence.insert("install.txt 欠落")
        }
        if missing {
            evidence.insert("ghost/master/descript.txt 欠落")
        }
        return "SHIORI/1.x / 旧仕様ゴーストの可能性（" + evidence.sorted().joined(separator: "、") + "）。構成と公開関数名の静的検査のみ。1.x の直接呼び出し、.ddt / .ddp の復号・自動変換は未対応です。"
    }
}
