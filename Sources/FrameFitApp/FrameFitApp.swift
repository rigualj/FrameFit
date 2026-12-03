import AppKit
import SwiftUI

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
struct FrameFitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    private let viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("FrameFit") {
            ContentView(viewModel: viewModel)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1120, height: 740)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open Photo Folder…") {
                    viewModel.openFolderPicker()
                }
                .keyboardShortcut("o", modifiers: .command)

                Divider()

                Button("Export Folder") {
                    viewModel.startExport()
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(viewModel.photos.isEmpty || viewModel.isExporting)

                Button("Reveal Output in Finder") {
                    viewModel.revealOutputInFinder()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(viewModel.outputFolderURL == nil)
            }
        }
    }
}
