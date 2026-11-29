import SwiftUI
import AppKit

@main
struct LauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = ProjectStore()

    init() {
        MainActor.assumeIsolated {
            ClaudeApp.prepareAccessibility()
            ClaudeApp.resumeWaitingForReset()
        }
    }

    var body: some Scene {
        // The icon turns into a warning while something didn't open or close properly.
        MenuBarExtra("Project Launcher",
                     systemImage: store.problems.isEmpty ? "square.stack.3d.up" : "exclamationmark.triangle") {
            MenuPanel()
                .environmentObject(store)
        }
        .menuBarExtraStyle(.window)
    }
}

/// e.g. "Word" for com.microsoft.Word.
@MainActor
func appDisplayName(_ appID: String) -> String {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: appID) else { return appID }
    let name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
    return name.replacingOccurrences(of: "Microsoft ", with: "")
}

/// Hosts the SwiftUI editor in a normal AppKit window, so it reliably comes
/// to the front even though this is a menu-bar-only app.
@MainActor
final class EditorWindow: NSObject {
    static let shared = EditorWindow()
    private var window: NSWindow?

    func show(store: ProjectStore) {
        if window == nil {
            let root = EditorView()
                .environmentObject(store)
                .frame(minWidth: 720, minHeight: 480)
            let w = ShortcutWindow(contentViewController: NSHostingController(rootView: root))
            w.title = "Project Launcher"
            w.setContentSize(NSSize(width: 860, height: 600))
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        // Stays menu-bar only (no Dock icon) while editing.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Menu-bar-only apps have no Edit menu, and without one the standard
/// copy/paste shortcuts do nothing. This window handles them itself.
final class ShortcutWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard mods == .command || mods == [.command, .shift],
              let key = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        let shift = mods.contains(.shift)
        let action: Selector?
        switch (key, shift) {
        case ("x", false): action = #selector(NSText.cut(_:))
        case ("c", false): action = #selector(NSText.copy(_:))
        case ("v", false): action = #selector(NSText.paste(_:))
        case ("a", false): action = #selector(NSText.selectAll(_:))
        case ("z", false): action = Selector(("undo:"))
        case ("z", true): action = Selector(("redo:"))
        case ("w", false): performClose(nil); return true
        default: action = nil
        }
        if let action, NSApp.sendAction(action, to: nil, from: self) { return true }
        return super.performKeyEquivalent(with: event)
    }
}
