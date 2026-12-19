import Foundation
import Security

struct SetupFailure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

struct GameCopy: Sendable {
    let url: URL
    let version: String
    let bundleCount: Int
    let bytes: Int64

    static let bundleID = "com.Easy-Day-Studios.SkaterXL"
    static let installName = "Skater XL Native.app"
    static var applications: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
    }

    // Verify the selected app as data. Never load its frameworks into this process.
    static func inspect(_ selection: URL) throws -> GameCopy {
        let root = selection.standardizedFileURL.resolvingSymlinksInPath()
        let fm = FileManager.default
        guard root.isFileURL, root.pathExtension.lowercased() == "app",
              let data = try? Data(contentsOf: root.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == bundleID,
              info["CFBundleExecutable"] as? String == "SkaterXL" else {
            throw SetupFailure("Choose a native Skater XL .app. A Windows installation, Steam shortcut or CrossOver wrapper won’t work here.")
        }
        let contents = root.appendingPathComponent("Contents")
        let resources = contents.appendingPathComponent("Resources")
        let gameID = try? String(contentsOf: resources.appendingPathComponent("steam_appid.txt"), encoding: .utf8)
        guard gameID?.trimmingCharacters(in: .whitespacesAndNewlines) == "962730" else {
            throw SetupFailure("This build is missing its Skater XL Steam configuration. Choose a complete Mac build.")
        }
        let executable = contents.appendingPathComponent("MacOS/SkaterXL")
        guard fm.isExecutableFile(atPath: executable.path),
              isARM64(executable),
              isARM64(contents.appendingPathComponent("Frameworks/UnityPlayer.dylib")) else {
            throw SetupFailure("The game and Unity player must be native Apple silicon executables.")
        }
        let required = [
            "PlugIns/ARM64/steam_api.bundle/Contents/MacOS/libsteam_api.dylib",
            "Resources/Data/Managed/SkaterXL.Gameplay.dll", "Resources/Data/Managed/Assembly-CSharp.dll",
            "Resources/Data/StreamingAssets/aa/catalog.bin", "Resources/Data/StreamingAssets/aa/settings.json"
        ]
        for name in required {
            let properties = try? contents.appendingPathComponent(name).resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard properties?.isRegularFile == true, (properties?.fileSize ?? 0) > 0 else {
                throw SetupFailure("The selected game is missing " + (name as NSString).lastPathComponent + ". Choose a complete Mac build.")
            }
        }
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        var failed = false
        guard let iterator = fm.enumerator(at: root, includingPropertiesForKeys: Array(keys),
            errorHandler: { _, _ in failed = true; return false }) else {
            throw SetupFailure("The game folder couldn’t be read.")
        }
        let assets = resources.appendingPathComponent("Data/StreamingAssets/aa/StandaloneOSX", isDirectory: true)
        let bundles = try fm.contentsOfDirectory(at: assets, includingPropertiesForKeys: Array(keys))
        let count = try bundles.filter { file in
            guard file.pathExtension == "bundle" else { return false }
            let entry = try file.resourceValues(forKeys: keys)
            return entry.isRegularFile == true && (entry.fileSize ?? 0) > 0
        }.count
        var size: Int64 = 0
        for case let file as URL in iterator {
            let entry = try file.resourceValues(forKeys: keys)
            if entry.isSymbolicLink == true {
                throw SetupFailure("This build contains linked files. Select a self-contained game app.")
            }
            if entry.isRegularFile == true {
                size += Int64(entry.fileSize ?? 0)
            }
        }
        guard !failed, count > 0 else { throw SetupFailure("The game’s Mac content bundles are missing or unreadable.") }
        var code: SecStaticCode?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures)
        guard SecStaticCodeCreateWithPath(root as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess else {
            throw SetupFailure("The game’s signature check failed. Select an intact, signed copy from a source you trust.")
        }
        return GameCopy(url: root, version: info["CFBundleShortVersionString"] as? String ?? "Unknown",
                        bundleCount: count, bytes: size)
    }

    // The supported native port is a thin, little-endian 64-bit Mach-O.
    private static func isARM64(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 8)) == Data([0xcf, 0xfa, 0xed, 0xfe, 0x0c, 0, 0, 1])
    }

    // Stage and verify before moving into view. An existing copy is never replaced.
    func install(in directory: URL = applications) throws -> GameCopy {
        let fm = FileManager.default
        let target = directory.appendingPathComponent(Self.installName, isDirectory: true)
        if target.resolvingSymlinksInPath().path == url.path { return try Self.inspect(url) }
        guard !fm.fileExists(atPath: target.path) else {
            throw SetupFailure("Skater XL Native.app already exists in Applications. Choose that copy or use the selected app in place.")
        }
        guard !directory.resolvingSymlinksInPath().path.hasPrefix(url.path + "/") else {
            throw SetupFailure("The destination must be outside the selected game.")
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let stage = directory.appendingPathComponent(".sxl-install-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        let copy = stage.appendingPathComponent(Self.installName, isDirectory: true)
        try fm.copyItem(at: url, to: copy)
        let checked = try Self.inspect(copy)
        guard checked.bytes == bytes, checked.bundleCount == bundleCount, checked.version == version else {
            throw SetupFailure("The source changed during installation. The incomplete copy was discarded.")
        }
        try fm.moveItem(at: copy, to: target)
        return GameCopy(url: target, version: version, bundleCount: bundleCount, bytes: bytes)
    }
}
