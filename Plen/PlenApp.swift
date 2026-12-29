import SwiftUI

@main
struct PlenApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            PanelView().environment(FlightStore.shared)
        } label: {
            MenuBarLabel().environment(FlightStore.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

/// A plane, plus the callsign of whatever is nearest when something is in range.
private struct MenuBarLabel: View {
    @Environment(FlightStore.self) private var store

    var body: some View {
        if let nearest = store.aircraft.first {
            if nearest.isHelicopter { Image(nsImage: CraftGlyph.menuBarHelicopter) } else { Image(systemName: "airplane") }
            Text(nearest.displayName)
        } else {
            Image(systemName: "airplane")
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var debugWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        FlightStore.shared.start()
        Updater.shared.start()

        // `--window` shows the panel in an ordinary window, which is easier to inspect than a popover.
        if CommandLine.arguments.contains("--window") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 700),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = NSHostingView(rootView: PanelView().environment(FlightStore.shared))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            debugWindow = window
        }
    }
}
