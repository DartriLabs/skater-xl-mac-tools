import AppKit
import Foundation

enum SteamClient {
    static let id = "com.valvesoftware.steam"

    static func running(_ identifier: String) -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first { !$0.isTerminated }
    }

    // Use recent client status only to avoid launching during Steam's updater.
    // The selected game handles its own license checks. No account data is saved.
    static func signedIn(since start: Date) -> Bool {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Steam/logs/connection_log.txt")
        guard let stream = try? FileHandle(forReadingFrom: path) else { return false }
        defer { try? stream.close() }
        guard let length = try? stream.seekToEnd() else { return false }
        do { try stream.seek(toOffset: length > 131072 ? length - 131072 : 0) }
        catch { return false }
        guard let data = try? stream.readToEnd() else { return false }
        return sawLogin(in: String(decoding: data, as: UTF8.self), since: start)
    }

    static func sawLogin(in text: String, since start: Date) -> Bool {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm:ss"
        for line in text.components(separatedBy: "\n").reversed() {
            if line.contains("LogOff()") { return false }
            if line.contains("LogOnResponse") && line.contains("OK"),
               let timestamp = format.date(from: String(line.dropFirst().prefix(19))) {
                return timestamp >= start.addingTimeInterval(-2)
            }
        }
        return false
    }

    @MainActor static func play(_ game: GameCopy) async throws {
        if let active = running(GameCopy.bundleID) {
            active.activate(options: [.activateAllWindows])
            return
        }
        let workspace = NSWorkspace.shared
        if running(id) == nil {
            guard let steam = workspace.urlForApplication(withBundleIdentifier: id) else {
                throw SetupFailure("Install Steam for Mac, then sign in with the account that owns Skater XL.")
            }
            _ = try await workspace.openApplication(at: steam, configuration: .init())
        }
        for attempt in 0...60 {
            try Task.checkCancellation()
            if let steam = running(id), let launch = steam.launchDate, signedIn(since: launch) { break }
            if attempt == 60 {
                guard running(id) != nil else { throw SetupFailure("Steam didn’t start. Open Steam for Mac and try again.") }
                let alert = NSAlert()
                alert.messageText = "Is Steam ready?"
                alert.informativeText = "Automatic sign-in detection timed out. If you are signed in, you can continue to the game."
                alert.addButton(withTitle: "Continue")
                alert.addButton(withTitle: "Cancel")
                NSApp.activate(ignoringOtherApps: true)
                guard alert.runModal() == .alertFirstButtonReturn else { throw CancellationError() }
                break
            }
            try await Task.sleep(nanoseconds: 1_000_000_000)
        }
        try Task.checkCancellation()
        guard running(id) != nil else { throw SetupFailure("Keep Steam running while you play.") }
        let options = NSWorkspace.OpenConfiguration()
        options.arguments = ["-skaterxlPlay"]
        _ = try await workspace.openApplication(at: game.url, configuration: options)
    }
}
