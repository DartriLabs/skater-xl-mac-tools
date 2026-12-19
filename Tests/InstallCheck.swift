import Foundation

// Optional integration test with a local, signed Mac game. Does not launch it.
@main enum InstallCheck {
    static func main() throws {
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: scratch) }
        let other = scratch.appendingPathComponent("Unrelated.app")
        try fm.createDirectory(at: other, withIntermediateDirectories: false)
        do {
            _ = try GameCopy.inspect(other)
            fatalError("Unrelated bundle was accepted")
        } catch is SetupFailure {}
        print("Rejected unrelated app.")
        guard CommandLine.arguments.count == 2 else { return }
        let source = try GameCopy.inspect(URL(fileURLWithPath: CommandLine.arguments[1]))
        print("Verified source, \(source.bundleCount) Mac bundles, \(source.bytes) bytes.")
        let copy = try source.install(in: scratch)
        let reopened = try GameCopy.inspect(copy.url)
        precondition(reopened.bytes == source.bytes && reopened.url != source.url)
        do {
            _ = try source.install(in: scratch)
            fatalError("An existing copy was overwritten")
        } catch is SetupFailure {}
        let partial = scratch.appendingPathComponent("Partial.app")
        try fm.moveItem(at: copy.url, to: partial)
        try fm.removeItem(at: partial.appendingPathComponent("Contents/Resources/Data/StreamingAssets/aa/catalog.bin"))
        do {
            _ = try GameCopy.inspect(partial)
            fatalError("Incomplete game was accepted")
        } catch is SetupFailure {}
        precondition(fm.fileExists(atPath: source.url.appendingPathComponent("Contents/Resources/Data/StreamingAssets/aa/catalog.bin").path))
        print("Verified the staged install, protected an existing app, rejected an incomplete copy and preserved the source.")
    }
}
