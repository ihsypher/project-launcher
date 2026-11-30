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
        MenuBarExtra {
            MenuPanel()
                .environmentObject(store)
        } label: {
            if store.problems.isEmpty {
                Image(nsImage: MenuBarIcon.image)
                    .accessibilityLabel("Project Launcher")
            } else {
                Image(systemName: "exclamationmark.triangle")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu-bar icon: the app icon's window with a rocket leaving through its open corner,
/// drawn as a template image so macOS colours it for light and dark menu bars.
enum MenuBarIcon {
    static let image: NSImage = {
        let size: CGFloat = 18
        let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            // Drawn on a 24-unit grid, y pointing down (like the SVG it comes from).
            ctx.scaleBy(x: size / 24, y: size / 24)
            NSColor.black.set()

            // The window, then its top-right corner cleared away where the rocket leaves.
            let window = NSBezierPath(roundedRect: NSRect(x: 3.5, y: 4, width: 17, height: 16.5), xRadius: 3.3, yRadius: 3.3)
            window.lineWidth = 2.3
            window.stroke()
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.fill(CGRect(x: 11.5, y: 0, width: 13, height: 12.5))
            ctx.restoreGState()
            // Round ends where the outline was cut.
            NSBezierPath(ovalIn: NSRect(x: 11.5 - 1.15, y: 4 - 1.15, width: 2.3, height: 2.3)).fill()
            NSBezierPath(ovalIn: NSRect(x: 20.5 - 1.15, y: 12.5 - 1.15, width: 2.3, height: 2.3)).fill()

            // The trail.
            let trail = NSBezierPath()
            trail.move(to: NSPoint(x: 8, y: 16.5))
            trail.curve(to: NSPoint(x: 14.4, y: 8.6), controlPoint1: NSPoint(x: 9, y: 12.8), controlPoint2: NSPoint(x: 11.3, y: 10.3))
            trail.lineWidth = 2.3
            trail.lineCapStyle = .round
            trail.stroke()

            // The rocket, pointing along the trail.
            let rocket = NSBezierPath()
            rocket.move(to: NSPoint(x: 0, y: -3.9))
            rocket.curve(to: NSPoint(x: 1.7, y: 2.4), controlPoint1: NSPoint(x: 1.9, y: -2.5), controlPoint2: NSPoint(x: 2.2, y: 0))
            rocket.line(to: NSPoint(x: -1.7, y: 2.4))
            rocket.curve(to: NSPoint(x: 0, y: -3.9), controlPoint1: NSPoint(x: -2.2, y: 0), controlPoint2: NSPoint(x: -1.9, y: -2.5))
            rocket.close()
            // Two fins.
            for side: CGFloat in [-1, 1] {
                rocket.move(to: NSPoint(x: 1.1 * side, y: 0.6))
                rocket.line(to: NSPoint(x: 2.5 * side, y: 2.5))
                rocket.line(to: NSPoint(x: 2.5 * side, y: 3.3))
                rocket.line(to: NSPoint(x: 1.1 * side, y: 2.4))
                rocket.close()
            }
            var place = AffineTransform(translationByX: 18.9, byY: 5.4)
            place.rotate(byDegrees: 60)
            place.scale(1.25)
            rocket.transform(using: place)
            rocket.fill()
            // Its porthole.
            let porthole = NSBezierPath(ovalIn: NSRect(x: -0.75, y: -1.95, width: 1.5, height: 1.5))
            porthole.transform(using: place)
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            porthole.fill()
            ctx.restoreGState()
            return true
        }
        image.isTemplate = true
        return image
    }()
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The window doesn't ask SwiftUI for its size: measuring the whole page on every
            // change made switching projects slow. Its smallest size is set here instead.
            let host = NSHostingController(rootView: root)
            host.sizingOptions = []
            let w = ShortcutWindow(contentViewController: host)
            w.contentMinSize = NSSize(width: 720, height: 480)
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
