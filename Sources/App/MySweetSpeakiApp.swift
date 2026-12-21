import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct MySweetSpeakiApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var viewModel = GameViewModel()

    var body: some Scene {
        WindowGroup("My Sweet Speaki") {
            MainWindowView(vm: viewModel)
                .frame(minWidth: 1024, minHeight: 680)
        }
        .defaultSize(width: 1280, height: 800)
    }
}
