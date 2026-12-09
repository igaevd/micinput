import AppKit
import MicinputCore
import SwiftUI

/// The micinput app is only the settings window and the pop-up; the rules run in micinputd.
/// It runs while one of them is on screen and quits when both are gone.
@main
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = Store()
    private let hud = HUD()
    private var window: NSWindow?

    static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        store.migrate()
        hud.onHidden = { [weak self] in self?.quitIfIdle() }

        // The helper asks a running app to show the pop-up.
        DistributedNotificationCenter.default().addObserver(forName: Shared.showHUD, object: nil, queue: .main) {
            let event = ($0.object as? String).flatMap(HUDEvent.init(json:))
            MainActor.assumeIsolated { if let event { self.hud.show(event) } }
        }

        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: Shared.hudArgument), index + 1 < arguments.count {
            // Started by the helper just for the pop-up.
            if let event = HUDEvent(json: arguments[index + 1]) { hud.show(event) } else { NSApp.terminate(nil) }
        } else if launchedAsLoginItem {
            // A login item left over from micinput 1.0: migrate() has replaced it, nothing to show.
            NSApp.terminate(nil)
        } else {
            showWindow()
        }
    }

    /// Opening the app while it shows the pop-up brings up the window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) {
        // The helper may have been allowed or turned off in System Settings meanwhile.
        store.objectWillChange.send()
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        // Let the window finish closing, then quit unless a pop-up is still up.
        DispatchQueue.main.async { self.quitIfIdle() }
    }

    private func quitIfIdle() {
        if window == nil, !hud.isVisible { NSApp.terminate(nil) }
    }

    private var launchedAsLoginItem: Bool {
        let event = NSAppleEventManager.shared().currentAppleEvent
        return event?.eventID == kAEOpenApplication
            && event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    private func showWindow() {
        if window == nil {
            store.start()
            let content = NSHostingController(rootView: SettingsView(store: store))
            content.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: content)
            window.title = "micinput"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }
        // A Dock icon and menu bar only while the window is open.
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeMenu() -> NSMenu {
        let app = NSMenu()
        app.addItem(withTitle: "About micinput",
                    action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide micinput", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(.separator())
        // Quitting only closes the settings; the rules keep running in the helper.
        app.addItem(withTitle: "Quit micinput", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let main = NSMenu()
        main.addItem(withTitle: "micinput", action: nil, keyEquivalent: "").submenu = app
        main.addItem(withTitle: "Window", action: nil, keyEquivalent: "").submenu = window
        NSApp.windowsMenu = window
        return main
    }
}
