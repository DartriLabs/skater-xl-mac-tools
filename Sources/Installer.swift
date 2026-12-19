import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class Installer: ObservableObject {
    @Published var selected: GameCopy?
    @Published var ready = false
    @Published var busy = ""
    @Published var error = ""
    @Published var launch: Task<Void, Never>?
    private let preference = "selectedGameURL"

    func restore() {
        guard selected == nil && busy.isEmpty else { return }
        if let previous = UserDefaults.standard.url(forKey: preference) {
            verify(previous, remember: true)
        }
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.title = "Select your native Skater XL app"
        panel.prompt = "Check app"
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let file = panel.url { verify(file) }
    }

    func verify(_ url: URL, remember: Bool = false) {
        guard busy.isEmpty else { return }
        error = ""
        busy = "Checking the app, signature and content…"
        Task {
            defer { busy = "" }
            do {
                let checked = try await Task.detached(priority: .userInitiated) {
                    try GameCopy.inspect(url)
                }.value
                selected = checked
                ready = remember
                if remember { useHere() }
            } catch {
                if remember { UserDefaults.standard.removeObject(forKey: preference) }
                show(error)
            }
        }
    }

    func useHere() {
        guard let game = selected else { return }
        UserDefaults.standard.set(game.url, forKey: preference)
        ready = true
        error = ""
    }

    func forget() {
        UserDefaults.standard.removeObject(forKey: preference)
        selected = nil
        ready = false
        error = ""
    }

    func install() {
        guard let game = selected, busy.isEmpty else { return }
        error = ""
        busy = "Copying and checking your game…"
        Task {
            defer { busy = "" }
            do {
                selected = try await Task.detached(priority: .userInitiated) {
                    try game.install()
                }.value
                useHere()
            } catch { show(error) }
        }
    }

    func play() {
        guard let game = selected, busy.isEmpty else { return }
        busy = "Checking your game and waiting for Steam…"
        error = ""
        launch = Task {
            defer { busy = ""; launch = nil }
            do {
                let checked = try await Task.detached(priority: .userInitiated) {
                    try GameCopy.inspect(game.url)
                }.value
                try Task.checkCancellation()
                try await SteamClient.play(checked)
            } catch is CancellationError { return }
            catch { show(error) }
        }
    }

    func show(_ problem: Error) {
        if let failure = problem as? SetupFailure { error = failure.message }
        else if (problem as NSError).code == NSFileWriteOutOfSpaceError {
            error = "There isn’t enough free space. Try using the app in place."
        } else { error = "The app couldn’t be read or copied. Check access and available storage, then try again." }
    }
}

@main struct MacTools: App {
    @StateObject private var installer = Installer()
    var body: some Scene {
        Window("Skater XL Mac Tools", id: "setup") {
            SetupView(model: installer)
                .frame(width: 600, height: 520)
                .preferredColorScheme(.dark)
                .onAppear { NSApp.activate(ignoringOtherApps: true); installer.restore() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

struct SetupView: View {
    @ObservedObject var model: Installer
    @State private var tab = 0
    @State private var targeted = false
    static let orange = Color(red: 1, green: 0.46, blue: 0.23)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Skater XL Mac Tools").font(.system(size: 25, weight: .bold))
                    Text("Unofficial  ·  Apple silicon").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Tool", selection: $tab) {
                    Text("Setup").tag(0)
                    Text("Controller").tag(1)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 166)
            }
            Divider()
            if tab == 0 {
                setup
            } else {
                ControllerPanel()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 30).padding(.top, 34).padding(.bottom, 20)
        .background(LinearGradient(colors: [Color(red: 0.11, green: 0.14, blue: 0.19),
                                            Color(red: 0.055, green: 0.065, blue: 0.09)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea())
        .tint(Self.orange)
    }

    @ViewBuilder private var setup: some View {
        let waiting = !model.busy.isEmpty
        VStack(alignment: .leading, spacing: 7) {
            Text(model.ready ? "Ready to skate" : model.selected == nil ? "Choose your Mac build" : "Choose where to play")
                .font(.system(size: 21, weight: .semibold))
            Text(model.ready ? "Keep Steam open and sign in with the account that owns Skater XL." :
                 model.selected == nil ? "Bring your own native Skater XL app. The game isn’t included, and this tool can’t convert a Windows installation." :
                 "Install a separate copy in your user Applications folder, or launch the game from its current location.")
                .font(.system(size: 14)).foregroundStyle(.secondary).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        if let game = model.selected {
            HStack(spacing: 16) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 32)).foregroundStyle(.mint)
                VStack(alignment: .leading, spacing: 6) {
                    Text(game.url.lastPathComponent).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text("v\(game.version)   ·   ARM64   ·   \(game.bundleCount) bundles   ·   \(ByteCountFormatter.string(fromByteCount: game.bytes, countStyle: .file))")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button { NSWorkspace.shared.activateFileViewerSelecting([game.url]) } label: {
                    Image(systemName: "folder")
                }.help("Show in Finder").accessibilityLabel("Show game in Finder")
            }.padding(20).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
        } else if !waiting {
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.app").font(.system(size: 31, weight: .medium)).foregroundStyle(Self.orange)
                Text("Drop your Skater XL .app here").font(.headline)
                Button("Choose App…") { model.choose() }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity).frame(height: 164)
            .background(Self.orange.opacity(targeted ? 0.14 : 0.035))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Self.orange.opacity(targeted ? 1 : 0.58),
                                                                     style: StrokeStyle(lineWidth: 1.5, dash: [7, 5])))
            .dropDestination(for: URL.self) { urls, _ in
                guard urls.count == 1, let item = urls.first, item.isFileURL else { return false }
                model.verify(item)
                return true
            } isTargeted: { targeted = $0 }
        }
        if waiting {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text(model.busy)
                Spacer()
                if model.launch != nil { Button("Cancel") { model.launch?.cancel() } }
            }
        } else if model.selected != nil {
            HStack {
                if model.ready {
                    Button("Play with Steam") { model.play() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                } else {
                    Button("Install a Copy") { model.install() }.buttonStyle(.borderedProminent)
                    Button("Use in Place") { model.useHere() }
                }
                Spacer()
                Button("Change App…") { model.choose() }
                if model.ready { Button("Forget") { model.forget() }.help("Forget this location without deleting any files") }
            }.controlSize(.large)
        }
        if !model.error.isEmpty {
            Label(model.error, systemImage: "exclamationmark.triangle").foregroundStyle(.yellow)
                .font(.callout).fixedSize(horizontal: false, vertical: true)
        } else if !waiting {
            Label(model.ready ? "Forget removes the saved location only. Your game and saves stay on disk." :
                  "Only choose an app you trust. A valid signature checks integrity, not who created the build.",
                  systemImage: "info.circle").foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}
