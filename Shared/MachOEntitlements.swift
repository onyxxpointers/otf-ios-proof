import Foundation

/// Reads the entitlements out of a signed Mach-O's code signature, which is what the
/// installed binary actually carries after re-signing.
enum MachOEntitlements {
    static func read(_ data: Data) -> [String: Any]? {
        let bytes = [UInt8](data)
        func be32(_ o: Int) -> Int? {
            guard o >= 0, o + 4 <= bytes.count else { return nil }
            return bytes[o..<o + 4].reduce(0) { $0 << 8 | Int($1) }
        }
        func le32(_ o: Int) -> Int? {
            guard o >= 0, o + 4 <= bytes.count else { return nil }
            return bytes[o..<o + 4].reversed().reduce(0) { $0 << 8 | Int($1) }
        }
        var base = 0
        if be32(0) == 0xcafebabe {
            // Universal binary: take the first slice.
            guard let offset = be32(16) else { return nil }
            base = offset
        }
        guard le32(base) == 0xfeedfacf, let ncmds = le32(base + 16) else { return nil }
        var cmd = base + 32
        var signature: Int?
        for _ in 0..<ncmds {
            guard let kind = le32(cmd), let size = le32(cmd + 4), size >= 8 else { return nil }
            if kind == 0x1d, let off = le32(cmd + 8) { signature = base + off }
            cmd += size
        }
        guard let sig = signature, be32(sig) == 0xfade0cc0, let count = be32(sig + 8) else { return nil }
        for i in 0..<count {
            guard let rel = be32(sig + 16 + i * 8), be32(sig + rel) == 0xfade7171, let length = be32(sig + rel + 4),
                  length >= 8, sig + rel + length <= bytes.count else { continue }
            let plist = Data(bytes[(sig + rel + 8)..<(sig + rel + length)])
            return (try? PropertyListSerialization.propertyList(from: plist, options: [], format: nil)) as? [String: Any]
        }
        return nil
    }

    /// What decides whether HealthKit may be used. Simulator builds are not re-signed and
    /// keep their entitlements outside the signature, so there is nothing to judge there.
    static func ofInstalledApp() -> [String: Any]? {
        #if targetEnvironment(simulator)
        return nil
        #else
        return ofRunningExecutable()
        #endif
    }

    static func ofRunningExecutable() -> [String: Any]? {
        guard let url = Bundle.main.executableURL, let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        return read(data)
    }
}
