import SwiftUI
import AppKit

/// The panel shown from the menu-bar icon: an optional search box, the open project with its
/// timer and actions, then every project (grouped), and a row of buttons at the bottom.
/// Opens and closes projects with one click; keyboard: type to search, ↑↓, Return, Esc,
/// and ⌘1–9 for the first nine projects.
struct MenuPanel: View {
    @EnvironmentObject var store: ProjectStore
    @AppStorage(MenuPanel.searchKey) private var showSearch = true
    @State private var query = ""
    @State private var selection: UUID?
    @State private var keyMonitor: Any?
    @FocusState private var searchFocused: Bool

    /// Settings key: the search box at the top of the menu.
    static let searchKey = "menuSearch"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showSearch { searchBox }
            problemsList
            if query.isEmpty {
                ForEach(openProjects) { p in
                    NowCard(project: p, close: { closing in run { store.toggle(closing) } }, run: run)
                }
            }
            projectList
            footer
        }
        .padding(8)
        .frame(width: 320, alignment: .top)
        .fixedSize(horizontal: false, vertical: true)
        // The content's own height, measured here: macOS reports 0 for the window's content,
        // so the window used to keep its old height (and hang below the menu bar) after shrinking.
        .background(GeometryReader { geo in FitWindow(height: geo.size.height) })
        .onAppear {
            query = ""
            selection = nil
            if showSearch { DispatchQueue.main.async { searchFocused = true } }
            installKeys()
        }
        .onDisappear(perform: removeKeys)
    }

    // MARK: Parts

    private var searchBox: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Open a project…", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { if let p = selected ?? visible.first { run { store.toggle(p) } } }
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
        .onChange(of: query) { _ in selection = nil }
    }

    /// Anything the check after opening or closing found wrong.
    @ViewBuilder private var problemsList: some View {
        ForEach(store.projects.filter { store.problems[$0.id] != nil }) { p in
            if let problem = store.problems[p.id] {
                Menu {
                    ForEach(problem.issues, id: \.self) { Text($0.text) }
                    Divider()
                    Button("Try Again") { store.tryAgain(p.id) }
                    if !problem.opened {
                        ForEach(Array(problem.stuckApps).sorted(), id: \.self) { appID in
                            Button("Quit \(appDisplayName(appID))") { store.quitStuckApp(appID, for: p.id) }
                        }
                    }
                    Button("Show Log") { NSWorkspace.shared.activateFileViewerSelecting([Log.url]) }
                    Button("Dismiss") { store.dismissProblem(p.id) }
                } label: {
                    Label("\(p.name): \(problem.summary)", systemImage: "exclamationmark.triangle.fill")
                }
                .menuStyle(.borderlessButton)
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
            }
        }
    }

    private var projectList: some View {
        let sections = self.sections
        return VStack(alignment: .leading, spacing: 1) {
            if store.projects.isEmpty {
                Text("No projects yet. Open the windows you want, then press +.")
                    .font(.callout).foregroundStyle(.secondary).padding(8)
            } else if sections.isEmpty {
                Text("No project matches “\(query)”.")
                    .font(.callout).foregroundStyle(.secondary).padding(8)
            }
            ForEach(sections, id: \.title) { section in
                if !section.title.isEmpty {
                    Text(section.title.uppercased())
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.top, 6)
                        .padding(.bottom, 1)
                }
                ForEach(section.projects) { p in
                    ProjectRow(project: p,
                               isOpen: store.isOpen(p),
                               selected: selection == p.id,
                               shortcut: shortcutNumber(p)) {
                        run { store.toggle(p) }
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 2) {
            FooterButton("plus", "New Project from Open Windows") { run { store.captureNewProject() } }
            if !openProjects.isEmpty {
                FooterButton("macwindow.badge.plus", "Save Window Positions") { run { store.saveLayoutsForOpenProjects() } }
            }
            FooterButton("gearshape", "Edit Projects and Settings") { run { EditorWindow.shared.show(store: store) } }
            Spacer()
            if store.updateAvailable {
                Button("Update") { run { Updater.run() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .help("Install the new version")
            }
            if openProjects.count > 1 {
                FooterButton("xmark.square", "Close All Projects") { run { store.closeAll() } }
            }
            FooterButton("power", "Quit Project Launcher") {
                store.prepareToQuit()
                NSApp.terminate(nil)
            }
        }
        .padding(.top, 6)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: What's shown

    /// Changes whenever the panel's height might, so its window is refitted.
    private struct Section { var title: String; var projects: [Project] }

    private var openProjects: [Project] { store.projects.filter { store.isOpen($0) } }

    private var sections: [Section] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        func keep(_ p: Project, in group: String) -> Bool {
            q.isEmpty || p.name.lowercased().contains(q) || group.lowercased().contains(q)
        }
        var out: [Section] = []
        let loose = store.menuProjects(in: nil).filter { keep($0, in: "") }
        if !loose.isEmpty { out.append(Section(title: "", projects: loose)) }
        for g in store.menuGroups {
            let ps = store.menuProjects(in: g.id).filter { keep($0, in: g.name) }
            if !ps.isEmpty { out.append(Section(title: g.name, projects: ps)) }
        }
        return out
    }

    private var visible: [Project] { sections.flatMap(\.projects) }

    private var selected: Project? { visible.first { $0.id == selection } }

    /// ⌘1–9 for the first nine projects, shown while the search box is off.
    private func shortcutNumber(_ p: Project) -> Int? {
        guard !showSearch, let i = visible.firstIndex(where: { $0.id == p.id }), i < 9 else { return nil }
        return i + 1
    }

    // MARK: Actions

    /// Closes the panel first, then does the action, so alerts and windows aren't behind it.
    private func run(_ action: @escaping () -> Void) {
        MenuPanel.dismiss()
        DispatchQueue.main.async(execute: action)
    }

    static func dismiss() {
        for w in NSApp.windows where w.isVisible && isPanel(w) { w.close() }
    }

    /// The menu-bar panel's own window (not Edit Projects, Settings or an alert).
    static func isPanel(_ w: NSWindow?) -> Bool {
        guard let w else { return false }
        return String(describing: type(of: w)).contains("MenuBarExtra")
            || (w is NSPanel && !(w is ShortcutWindow) && w.level != .modalPanel && w.styleMask.contains(.nonactivatingPanel))
    }

    private func installKeys() {
        removeKeys()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Only keys typed in the panel; Edit Projects and Settings keep theirs.
            guard MenuPanel.isPanel(event.window) else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let list = visible
            switch event.keyCode {
            case 125, 126: // down, up
                guard !list.isEmpty else { return nil }
                let i = list.firstIndex { $0.id == selection } ?? (event.keyCode == 125 ? -1 : list.count)
                let next = min(max(i + (event.keyCode == 125 ? 1 : -1), 0), list.count - 1)
                selection = list[next].id
                return nil
            case 36, 76: // return
                if let p = selected ?? (query.isEmpty ? nil : list.first) { run { store.toggle(p) }; return nil }
                return event
            case 53: // escape
                if !query.isEmpty { query = "" } else { MenuPanel.dismiss() }
                return nil
            default:
                if mods == .command, let n = Int(event.charactersIgnoringModifiers ?? ""), (1...9).contains(n), n <= list.count {
                    let p = list[n - 1]
                    run { store.toggle(p) }
                    return nil
                }
                return event
            }
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}

// MARK: - Rows

/// One project: its icon, name and due date. Open shows as a bar and a tick in the
/// project's own colour. Pointing at it shows what clicking does.
private struct ProjectRow: View {
    let project: Project
    let isOpen: Bool
    let selected: Bool
    let shortcut: Int?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let tint = ProjectColor.named(project.color)
        Button(action: action) {
            HStack(spacing: 8) {
                ProjectIcon(icon: project.icon, color: project.color, size: 20)
                Text(project.name)
                    .fontWeight(isOpen ? .semibold : .regular)
                    .lineLimit(1)
                Spacer(minLength: 6)
                if hovering || selected {
                    Text(isOpen ? "Close" : "Open")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.1)))
                } else {
                    if let d = project.deadline {
                        Text(shortDue(d))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(dueColor(d))
                    }
                    if let shortcut {
                        Text("⌘\(shortcut)").font(.system(size: 11)).foregroundStyle(.tertiary)
                    }
                    if isOpen {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(tint)
                    }
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.primary.opacity(hovering || selected ? 0.08 : 0))
            )
            .overlay(alignment: .leading) {
                if isOpen {
                    Capsule().fill(tint).frame(width: 3).padding(.vertical, 7).padding(.leading, 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(project.deadline.map { deadlineText($0).capitalizedFirst } ?? "")
    }

    /// "12d", "Today", "Tomorrow", "2d late".
    private func shortDue(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
        switch days {
        case ..<0: return "\(-days)d late"
        case 0: return "Today"
        case 1: return "Tomorrow"
        default: return "\(days)d"
        }
    }

    private func dueColor(_ d: Date) -> Color {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day ?? 0
        return days <= 2 ? .red : (days <= 7 ? .orange : .secondary)
    }
}

/// The open project, on top: its timer and the things you do while working on it.
private struct NowCard: View {
    @EnvironmentObject var store: ProjectStore
    let project: Project
    let close: (Project) -> Void
    let run: (@escaping () -> Void) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                ProjectIcon(icon: project.icon, color: project.color, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(project.name).fontWeight(.semibold).lineLimit(1)
                    subtitle.font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(clock(project.timeSpent(since: Calendar.current.startOfDay(for: context.date), now: context.date)))
                        .font(.system(size: 15, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(store.isPaused(project) ? .secondary : .primary)
                }
                .help("Time today")
            }
            HStack(spacing: 6) {
                CardButton("Save Positions") { run { store.saveLayoutsForOpenProjects() } }
                CardButton("Add Windows") { run { store.updateFromOpenWindows(project.id) } }
                CardButton("Close") { close(project) }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }

    /// "4th Year Project · Due in 3 days". The due date always shows in full; the group name
    /// gives way first if space is short. "Paused" leads when the timer is paused.
    private var subtitle: some View {
        var lead: [String] = []
        if store.isPaused(project) { lead.append("Paused") }
        if let g = store.group(of: project) { lead.append(g.name.titleCased) }
        let due = project.deadline.map { deadlineText($0).capitalizedFirst }
        return HStack(spacing: 0) {
            if !lead.isEmpty {
                Text(lead.joined(separator: " · ")).lineLimit(1).truncationMode(.tail)
                if due != nil { Text(" · ").fixedSize() }
            }
            if let due { Text(due).lineLimit(1).fixedSize().layoutPriority(1) }
        }
    }

    /// "1:24:07"
    private func clock(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
    }
}

private struct CardButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.12 : 0.07)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct FooterButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    init(_ symbol: String, _ help: String, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .frame(width: 28, height: 24)
                .foregroundStyle(hovering ? .primary : .secondary)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Keeps the panel's window exactly as tall as its content, with its top edge where it is,
/// so turning the search box off (or a project closing) doesn't leave empty space.
private struct FitWindow: NSViewRepresentable {
    let height: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = WindowWatcher()
        view.coordinator = context.coordinator
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.height = height
        DispatchQueue.main.async { context.coordinator.attach(view.window) }
    }

    /// Tells the coordinator whenever the panel's window appears or is replaced: macOS can
    /// give the menu a new window when it reopens, which the old observers never saw.
    final class WindowWatcher: NSView {
        weak var coordinator: Coordinator?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let window = self.window
            DispatchQueue.main.async { [weak self] in self?.coordinator?.attach(window) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// Sizes the panel to its content and pins its top edge under the menu bar. macOS resizes
    /// the panel from the bottom when it reopens, which left it hanging part way down the screen.
    @MainActor
    final class Coordinator {
        private weak var window: NSWindow?
        var height: CGFloat = 0
        private var observers: [NSObjectProtocol] = []

        func attach(_ window: NSWindow?) {
            guard let window else { return }
            if window !== self.window {
                observers.forEach(NotificationCenter.default.removeObserver)
                self.window = window
                observers = [NSWindow.didResizeNotification, NSWindow.didMoveNotification, NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification].map {
                    NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.fit() }
                    }
                }
            }
            fit()
            // The menu settles its own size just after opening; check again once it has.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.fit() }
        }

        private func fit() {
            guard let window, let content = window.contentView, let screen = window.screen ?? NSScreen.main else { return }
            _ = content
            if UserDefaults.standard.bool(forKey: "debugPanel") {
                Log.write(String(format: "panel fit: window %d frame y=%.0f h=%.0f top=%.0f fitting=%.0f bar=%.0f screen=%@ visible=%d",
                                 window.windowNumber, window.frame.minY, window.frame.height, window.frame.maxY, height,
                                 menuBarBottom(on: screen), screen.localizedName, window.isVisible ? 1 : 0))
            }
            guard height > 0 else { return }
            var frame = window.frame
            frame.size.height = height
            frame.origin.y = menuBarBottom(on: screen) - height
            guard abs(frame.origin.y - window.frame.origin.y) > 0.5 || abs(frame.height - window.frame.height) > 0.5 else { return }
            if abs(frame.origin.y - window.frame.origin.y) > 20 {
                Log.write(String(format: "panel moved back under the menu bar (top was %.0f, now %.0f)", window.frame.maxY, frame.maxY))
            }
            window.setFrame(frame, display: true)
        }

        /// The bottom of the menu bar on this screen.
        private func menuBarBottom(on screen: NSScreen) -> CGFloat {
            let bar = NSApp.windows.first {
                String(describing: type(of: $0)).contains("StatusBarWindow") && screen.frame.intersects($0.frame)
            }
            return bar?.frame.minY ?? screen.visibleFrame.maxY
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
