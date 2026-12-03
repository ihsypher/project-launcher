import SwiftUI
import AppKit

// MARK: - Settings window

/// A standard Mac settings window: a row of tabs across the top, one short page each.
@MainActor
final class SettingsWindow: NSObject {
    static let shared = SettingsWindow()
    private var window: NSWindow?

    func show(store: ProjectStore) {
        if window == nil {
            let tabs = NSTabViewController()
            tabs.tabStyle = .toolbar
            func add<V: View>(_ title: String, _ symbol: String, _ view: V) {
                let host = NSHostingController(rootView: view.environmentObject(store))
                host.sizingOptions = .preferredContentSize
                host.title = title
                let item = NSTabViewItem(viewController: host)
                item.label = title
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
                tabs.addTabViewItem(item)
            }
            add("General", "gearshape", GeneralSettings())
            add("Screens", "display.2", ScreenSettings())
            add("Integrations", "puzzlepiece.extension", IntegrationSettings())
            add("Backups", "clock.arrow.circlepath", BackupSettings())
            add("About", "info.circle", AboutSettings())

            let w = ShortcutWindow(contentViewController: tabs)
            w.styleMask = [.titled, .closable]
            w.toolbarStyle = .preference
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

/// Every page is the same width; the window takes each page's height.
private extension View {
    func settingsPage(height: CGFloat) -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: 580, height: height + 60)
    }
}

/// A toggle with a line of grey text under its title.
private struct DescribedToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    init(_ title: String, _ detail: String, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
            Text(detail)
        }
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @AppStorage(ProjectStore.closeOthersKey) private var closeOthers = true
    @AppStorage(ProjectStore.saveLayoutOnCloseKey) private var saveLayoutOnClose = true
    @AppStorage(ProjectStore.menuOrderKey) private var menuOrder = "manual"
    @AppStorage(MenuPanel.searchKey) private var menuSearch = true
    @AppStorage(ProjectStore.idleMinutesKey) private var idleMinutes = 10
    @State private var openAtLogin = LoginItem.isEnabled

    var body: some View {
        Form {
            Section {
                DescribedToggle("Close other projects when opening one",
                                "Hold Option while opening to keep them open.", isOn: $closeOthers)
                DescribedToggle("Remember window positions",
                                "Saved for each screen setup when a project closes.", isOn: $saveLayoutOnClose)
            }
            Section {
                DescribedToggle("Search box in the menu",
                                "Type to find a project. When off, ⌘1–9 open the first nine.", isOn: $menuSearch)
                Picker("Menu order", selection: $menuOrder) {
                    Text("Manual").tag("manual")
                    Text("Recently used").tag("recent")
                    Text("Due date").tag("due")
                }
                Picker("Pause timer when idle for", selection: $idleMinutes) {
                    Text("Never").tag(0)
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) minutes").tag($0) }
                }
            }
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { openAtLogin },
                    set: { LoginItem.set($0); openAtLogin = LoginItem.isEnabled }
                ))
            }
        }
        .settingsPage(height: 390)
    }
}

// MARK: - Screens

private struct ScreenSettings: View {
    @EnvironmentObject var store: ProjectStore
    @State private var names: [String: String] = [:]

    var body: some View {
        let keys = ScreenSetup.known(in: store.projects)
        Form {
            Section {
                ForEach(keys, id: \.self) { key in
                    HStack(spacing: 10) {
                        Image(systemName: key.contains(" + ") ? "display.2" : (key.contains("Built-in") ? "laptopcomputer" : "display"))
                            .foregroundStyle(.secondary)
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            TextField("Name", text: Binding(
                                get: { names[key] ?? ScreenSetup.name(key) ?? "" },
                                set: { names[key] = $0; ScreenSetup.setName($0, for: key) }
                            ), prompt: Text("–"))
                            .textFieldStyle(.plain)
                            .labelsHidden()
                            .help("Click to rename")
                            Text(key).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        if key == ScreenSetup.activeKey() {
                            Text("Connected").font(.caption).foregroundStyle(.secondary)
                        }
                        Button { delete(key) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Delete")
                    }
                }
            } footer: {
                Text("Projects remember where their windows go for each setup. Desks with the same kind of monitor share one.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .settingsPage(height: min(520, CGFloat(110 + keys.count * 52)))
    }

    private func delete(_ key: String) {
        let count = store.projects.filter { $0.layouts[key] != nil }.count
        let detail = count == 0 ? "No projects use it."
            : "Its window positions are removed from \(count) project\(count == 1 ? "" : "s")."
        guard Alerts.confirm("Delete \(ScreenSetup.label(key))?", detail, ok: "Delete") else { return }
        var copy = store.projects
        for i in copy.indices { copy[i].layouts[key] = nil }
        store.projects = copy
        ScreenSetup.forget(key)
        names[key] = nil
    }
}

// MARK: - Integrations

private struct IntegrationSettings: View {
    @EnvironmentObject var store: ProjectStore
    @AppStorage(ClaudeApp.freshOnCloseKey) private var claudeFresh = true
    @AppStorage(RaycastScripts.enabledKey) private var raycast = true

    var body: some View {
        Form {
            Section("Claude") {
                DescribedToggle("New chat after a project closes",
                                "Opening Claude yourself starts a new chat, full screen.", isOn: $claudeFresh)
            }
            Section {
                DescribedToggle("Raycast commands",
                                "Open or close any project from Raycast.", isOn: Binding(
                                    get: { raycast },
                                    set: { raycast = $0; RaycastScripts.sync(projects: store.projects, groups: store.groups, force: true) }
                                ))
                if raycast {
                    LabeledContent("Script folder") {
                        HStack {
                            Button("Show") {
                                RaycastScripts.sync(projects: store.projects, groups: store.groups, force: true)
                                NSWorkspace.shared.activateFileViewerSelecting([RaycastScripts.folder])
                            }
                            Button("Copy Path") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(RaycastScripts.folder.path, forType: .string)
                            }
                        }
                    }
                }
            } header: {
                Text("Raycast")
            } footer: {
                if raycast {
                    Text("In Raycast: Settings › Extensions › + › Add Script Directory.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            calendarSection
        }
        .settingsPage(height: (raycast ? 330 : 250) + (calendar ? 230 : 150))
    }

    @AppStorage(CalendarSync.enabledKey) private var calendar = false
    @AppStorage(CalendarSync.calendarKey) private var calendarID = ""
    @State private var calendarNote = ""

    private var calendarSection: some View {
        Section {
            DescribedToggle("Deadlines in Calendar",
                            "Each project's deadline as an event, kept up to date as you change it.", isOn: Binding(
                                get: { calendar },
                                set: { on in
                                    if on {
                                        CalendarSync.requestAccess { granted in
                                            calendar = granted
                                            calendarNote = granted ? "" : "Project Launcher needs Calendar access: System Settings › Privacy & Security › Calendars."
                                            if granted { CalendarSync.sync(store.projects, groups: store.groups) }
                                        }
                                    } else {
                                        calendar = false
                                        CalendarSync.removeAll()
                                    }
                                }))
            if calendar {
                Picker("Calendar", selection: Binding(
                    get: { calendarID },
                    set: { calendarID = $0; CalendarSync.sync(store.projects, groups: store.groups) })) {
                    Text("\(CalendarSync.ownCalendarName) (its own)").tag("")
                    ForEach(CalendarSync.writableCalendars(), id: \.account) { group in
                        Section(group.account) {
                            ForEach(group.calendars, id: \.calendarIdentifier) { c in
                                Text(c.title).tag(c.calendarIdentifier)
                            }
                        }
                    }
                }
            }
            LabeledContent("One-off file") {
                Button("Export .ics…") { CalendarSync.exportFile(store.projects, groups: store.groups) }
            }
        } header: {
            Text("Calendar")
        } footer: {
            Text(calendarNote.isEmpty
                 ? "For Google Calendar, add your Google account in System Settings › Internet Accounts and pick one of its calendars here. Or export a file and import it at calendar.google.com › Settings › Import."
                 : calendarNote)
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Backups

private struct BackupSettings: View {
    @EnvironmentObject var store: ProjectStore
    @State private var status = Backups.lastBackupText()

    var body: some View {
        Form {
            Section {
                LabeledContent(status) {
                    Button("Back Up Now") {
                        store.flushSave()
                        Backups.make()
                        status = Backups.lastBackupText()
                    }
                }
                LabeledContent("Saved in", value: Backups.isInICloud ? "iCloud Drive" : "This Mac")
                HStack {
                    Button("Show in Finder") {
                        if Backups.all().isEmpty { Backups.make() }
                        NSWorkspace.shared.activateFileViewerSelecting([Backups.folder])
                    }
                    Button("Restore…", action: restore)
                }
            } footer: {
                Text("Projects, groups and time are backed up every day. The last \(Backups.keep) are kept.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .settingsPage(height: 220)
    }

    private func restore() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = Backups.folder
        panel.prompt = "Restore"
        panel.message = "Choose a backup to restore"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        store.restoreBackup(from: url)
        status = Backups.lastBackupText()
    }
}

// MARK: - About

private struct AboutSettings: View {
    @EnvironmentObject var store: ProjectStore
    @State private var status: String?

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Project Launcher").font(.headline)
                        Text("Version \(version)").font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.updateAvailable {
                        Button("Install Update…") { Updater.run() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        if let status {
                            Text(status).font(.caption).foregroundStyle(.secondary)
                        }
                        Button("Check for Updates") {
                            status = "Checking…"
                            Updater.checkForUpdates { available in
                                store.setUpdateAvailable(available)
                                status = available ? nil : "Up to date"
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
            Section {
                LabeledContent("Activity log") {
                    HStack {
                        Button("Show") {
                            if !FileManager.default.fileExists(atPath: Log.url.path) { Log.write("Log started") }
                            NSWorkspace.shared.activateFileViewerSelecting([Log.url])
                        }
                        Button("Clear") { Log.clear() }
                    }
                }
            } footer: {
                Text("What each open and close did, for when something goes wrong.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .settingsPage(height: 230)
    }
}
