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
/// Drawn on the 18 pt grid itself with 2 pt lines centred on whole points, so edges land on
/// pixel boundaries at 1x and 2x and stay crisp (scaled-down drawings came out soft).
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            NSColor.black.set()

            // The window, then its top-right corner cleared away where the rocket leaves.
            let window = NSBezierPath(roundedRect: NSRect(x: 2, y: 3, width: 13, height: 13), xRadius: 3, yRadius: 3)
            window.lineWidth = 2
            window.stroke()
            ctx.saveGState()
            ctx.setBlendMode(.clear)
            ctx.fill(CGRect(x: 9, y: 0, width: 9, height: 9))
            ctx.restoreGState()
            // Round ends where the outline was cut.
            NSBezierPath(ovalIn: NSRect(x: 8, y: 2, width: 2, height: 2)).fill()
            NSBezierPath(ovalIn: NSRect(x: 14, y: 8, width: 2, height: 2)).fill()

            // The trail.
            let trail = NSBezierPath()
            trail.move(to: NSPoint(x: 6, y: 12.4))
            trail.curve(to: NSPoint(x: 11.3, y: 6.2), controlPoint1: NSPoint(x: 6.7, y: 9.6), controlPoint2: NSPoint(x: 8.7, y: 7.6))
            trail.lineWidth = 2
            trail.lineCapStyle = .round
            trail.stroke()

            // The rocket, pointing along the trail: one solid shape with two swept-back fins
            // and a notch for the nozzle between them (thin separate fins broke up into
            // stray pixels at this size).
            let rocket = NSBezierPath()
            rocket.move(to: NSPoint(x: 0, y: -3.9))
            rocket.curve(to: NSPoint(x: 1.4, y: 0.6), controlPoint1: NSPoint(x: 1.9, y: -2.5), controlPoint2: NSPoint(x: 2, y: -0.6))
            rocket.line(to: NSPoint(x: 2.8, y: 2.4))
            rocket.line(to: NSPoint(x: 2.6, y: 3.5))
            rocket.line(to: NSPoint(x: 1.1, y: 2.4))
            rocket.line(to: NSPoint(x: -1.1, y: 2.4))
            rocket.line(to: NSPoint(x: -2.6, y: 3.5))
            rocket.line(to: NSPoint(x: -2.8, y: 2.4))
            rocket.line(to: NSPoint(x: -1.4, y: 0.6))
            rocket.curve(to: NSPoint(x: 0, y: -3.9), controlPoint1: NSPoint(x: -2, y: -0.6), controlPoint2: NSPoint(x: -1.9, y: -2.5))
            rocket.close()
            var place = AffineTransform(translationByX: 14.6, byY: 3.9)
            place.rotate(byDegrees: 60)
            place.scale(0.94)
            rocket.transform(using: place)
            rocket.fill()
            // Its porthole.
            let porthole = NSBezierPath(ovalIn: NSRect(x: -0.8, y: -2, width: 1.6, height: 1.6))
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
