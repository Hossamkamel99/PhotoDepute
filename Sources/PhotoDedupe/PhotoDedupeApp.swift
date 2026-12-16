import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Behave as a regular foreground app even when launched as a bare executable
        // (swift run / running the package from Xcode) instead of from a .app bundle.
        NSApp.setActivationPolicy(.regular)
        // Show the Photo Dedupe icon in the Dock in every launch mode.
        if let icon = Branding.appIcon {
            NSApp.applicationIconImage = icon
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct PhotoDedupeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Photo Dedupe") {
            ContentView()
                .themed()
                .environmentObject(model)
                .preferredColorScheme(model.appearance.colorScheme)
                .frame(minWidth: 1020, minHeight: 680)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Show Dashboard") { model.selection = .dashboard }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Scan Single Folder") { model.selection = .singleFolder }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Compare Two Folders") { model.selection = .twoFolders }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Show Results") { model.selection = .results }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Version History") { model.selection = .versionHistory }
                    .keyboardShortcut("5", modifiers: .command)

                Divider()

                Button("Zoom In") { model.zoomIn() }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom Out") { model.zoomOut() }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Actual Size") { model.resetZoom() }
                    .keyboardShortcut("0", modifiers: .command)

                Divider()

                Menu("Appearance") {
                    Picker("Appearance", selection: $model.appearance) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                }
            }
        }
    }
}
