import SwiftUI
import UniformTypeIdentifiers
import AppKit

struct EditorView: View {
    @EnvironmentObject var store: ProjectStore
    /// Project or group waiting for "Delete?" to be confirmed.
    @State private var pendingDelete: UUID?
    @State private var search = ""
    /// The sidebar's highlight. It changes at once; the page follows a moment later, so a click
    /// shows straight away instead of waiting for the page to be laid out.
    @State private var listSelection: UUID?

    private func matches(_ p: Project) -> Bool {
        search.isEmpty || p.name.localizedCaseInsensitiveContains(search)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $listSelection) {
                ForEach(store.activeProjects(in: nil).filter(matches)) { p in
                    projectRow(p)
                }
                .onMove { store.moveProjects(in: nil, from: $0, to: $1) }

                ForEach(store.groups.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || !store.activeProjects(in: $0.id).filter(matches).isEmpty }) { g in
                    groupRow(g)
                    ForEach(store.activeProjects(in: g.id).filter { matches($0) || g.name.localizedCaseInsensitiveContains(search) }) { p in
                        projectRow(p)
                    }
                    .onMove { store.moveProjects(in: g.id, from: $0, to: $1) }
                }

                if !store.archivedProjects.filter(matches).isEmpty {
                    Section("Archived") {
                        ForEach(store.archivedProjects.filter(matches)) { p in
                            projectRow(p).opacity(0.6)
                        }
                    }
                }
            }

            .onDeleteCommand { pendingDelete = store.editorSelection }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button {
                        store.editorSelection = store.addProject(group: selectedGroupID)
                    } label: { Image(systemName: "plus") }
                    .help("New project (in the selected group, if any)")

                    Button {
                        store.editorSelection = store.addGroup()
                    } label: { Image(systemName: "folder.badge.plus") }
                    .help("New group")

                    Button {
                        pendingDelete = store.editorSelection
                    } label: { Image(systemName: "minus") }
                    .disabled(store.editorSelection == nil)
                    .help("Delete the selected project or group")

                    Spacer()

                    Button {
                        SettingsWindow.shared.show(store: store)
                    } label: { Image(systemName: "gearshape") }
                    .help("Settings")
                }
                .buttonStyle(.borderless)
                .padding(8)
            }
        } detail: {
            if UserDefaults.standard.bool(forKey: "debugBlankDetail") {
                Text(store.editorSelection?.uuidString ?? "")
            } else if let id = store.editorSelection, store.projects.contains(where: { $0.id == id }) {
                // Not rebuilt for each project (no .id): switching just swaps the contents, which is quicker.
                ProjectDetail(project: binding(for: id))
            } else if let id = store.editorSelection, store.groups.contains(where: { $0.id == id }) {
                GroupDetail(group: groupBinding(for: id))
                    .id(id)
            } else {
                Text("No Selection")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
            }
        }
        .onAppear { listSelection = store.editorSelection }
        .onChange(of: listSelection) { id in
            guard id != store.editorSelection else { return }
            DispatchQueue.main.async { store.editorSelection = id }
        }
        .onChange(of: store.editorSelection) { id in
            if listSelection != id { listSelection = id }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let id = pendingDelete { delete(id) }
                pendingDelete = nil
            }
        } message: {
            Text(deleteMessage)
        }
    }

    // MARK: Rows

    private func projectRow(_ p: Project) -> some View {
        HStack(spacing: 8) {
            ProjectIcon(icon: p.icon, color: p.color, size: 18)
            Text(p.name).lineLimit(1)
            Spacer()
            if let d = p.deadline, !p.archived {
                Text(shortDue(d))
                    .font(.caption).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .help(deadlineText(d).capitalizedFirst)
            }
            if store.isOpen(p) {
                Circle().fill(.green).frame(width: 6, height: 6)
                    .help("Open")
            }
        }
        .padding(.vertical, 1)
        .tag(p.id)
        .contextMenu {
            Button(store.isOpen(p) ? "Close Project" : "Open Project") { store.toggle(p) }
            Divider()
            Menu("Move to Group") {
                Button("No Group") { store.moveProject(p.id, toGroup: nil) }
                    .disabled(p.groupID == nil)
                Divider()
                ForEach(store.groups) { g in
                    Button(g.name) { store.moveProject(p.id, toGroup: g.id) }
                        .disabled(p.groupID == g.id)
                }
                Divider()
                Button("New Group…") {
                    let g = store.addGroup()
                    store.moveProject(p.id, toGroup: g)
                    store.editorSelection = g
                }
            }
            Divider()
            Button("Duplicate") { store.editorSelection = store.duplicate(p.id) }
            Button(p.archived ? "Unarchive" : "Archive") { store.setArchived(p.id, !p.archived) }
            Button("Delete Project…", role: .destructive) { pendingDelete = p.id }
        }
    }

    private func groupRow(_ g: ProjectGroup) -> some View {
        let index = store.groups.firstIndex(of: g) ?? 0
        return HStack(spacing: 8) {
            Text(g.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            Text(formatDuration(store.groupTime(g.id)))
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(.tertiary)
        }
        .padding(.top, 8)
        .tag(g.id)
        .contextMenu {
            Button("New Project in Group") { store.editorSelection = store.addProject(group: g.id) }
            Divider()
            Button("Move Group Up") { store.moveGroup(g.id, by: -1) }
                .disabled(index == 0)
            Button("Move Group Down") { store.moveGroup(g.id, by: 1) }
                .disabled(index == store.groups.count - 1)
            Divider()
            Button("Delete Group…", role: .destructive) { pendingDelete = g.id }
        }
    }

    /// "12d", "Today", "2d late".
    private func shortDue(_ d: Date) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: d)).day ?? 0
        switch days {
        case ..<0: return "\(-days)d late"
        case 0: return "Today"
        default: return "\(days)d"
        }
    }

    // MARK: Deleting

    private var deleteTitle: String {
        guard let id = pendingDelete else { return "Delete?" }
        if let g = store.groups.first(where: { $0.id == id }) { return "Delete the group \"\(g.name)\"?" }
        if let p = store.projects.first(where: { $0.id == id }) { return "Delete \"\(p.name)\"?" }
        return "Delete?"
    }

    private var deleteMessage: String {
        guard let id = pendingDelete else { return "" }
        if store.groups.contains(where: { $0.id == id }) {
            return "Its projects are kept and become ungrouped."
        }
        return "Its settings and time are removed. Your files aren't touched."
    }

    /// Deletes, then selects whatever was next in the list so the selection doesn't vanish.
    private func delete(_ id: UUID) {
        let before = store.sidebarOrder()
        let index = before.firstIndex(of: id) ?? 0
        store.delete(id: id)
        let after = store.sidebarOrder()
        store.editorSelection = after.isEmpty ? nil : after[min(index, after.count - 1)]
    }

    // MARK: Bindings

    /// The selected group, or the group of the selected project.
    private var selectedGroupID: UUID? {
        guard let id = store.editorSelection else { return nil }
        if store.groups.contains(where: { $0.id == id }) { return id }
        return store.projects.first(where: { $0.id == id })?.groupID
    }

    private func groupBinding(for id: UUID) -> Binding<ProjectGroup> {
        Binding(
            get: { store.groups.first(where: { $0.id == id }) ?? ProjectGroup() },
            set: { updated in
                if let i = store.groups.firstIndex(where: { $0.id == id }) {
                    store.groups[i] = updated
                }
            }
        )
    }

    /// Binding by id (safe if the project is deleted while shown).
    private func binding(for id: UUID) -> Binding<Project> {
        Binding(
            get: { store.projects.first(where: { $0.id == id }) ?? Project() },
            set: { updated in
                if let i = store.projects.firstIndex(where: { $0.id == id }) {
                    store.projects[i] = updated
                }
            }
        )
    }
}

/// Reordering (Array.move comes from SwiftUI).
extension ProjectStore {
    /// Reorders the projects shown in one part of the sidebar (a group, or ungrouped).
    func moveProjects(in groupID: UUID?, from source: IndexSet, to destination: Int) {
        var subset = activeProjects(in: groupID)
        subset.move(fromOffsets: source, toOffset: destination)
        let ids = Set(subset.map(\.id))
        var next = subset.makeIterator()
        projects = projects.map { ids.contains($0.id) ? next.next()! : $0 }
    }

    /// Moves a project into a group (or out, with nil), at the end of it.
    func moveProject(_ id: UUID, toGroup groupID: UUID?) {
        var copy = projects
        guard let i = copy.firstIndex(where: { $0.id == id }) else { return }
        var p = copy.remove(at: i)
        p.groupID = groupID
        copy.append(p)
        projects = copy
    }

    func moveGroup(_ id: UUID, by offset: Int) {
        guard let i = groups.firstIndex(where: { $0.id == id }) else { return }
        let j = i + offset
        guard groups.indices.contains(j) else { return }
        groups.swapAt(i, j)
    }

    /// Everything in the sidebar, top to bottom.
    func sidebarOrder() -> [UUID] {
        activeProjects(in: nil).map(\.id)
            + groups.flatMap { [$0.id] + activeProjects(in: $0.id).map(\.id) }
            + archivedProjects.map(\.id)
    }
}

struct GroupDetail: View {
    @EnvironmentObject var store: ProjectStore
    @Binding var group: ProjectGroup
    @FocusState private var nameFocused: Bool

    var body: some View {
        let members = store.projects(in: group.id)
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Group", text: $group.name)
                            .textFieldStyle(.plain)
                            .font(.title2.weight(.semibold))
                            .focused($nameFocused)
                        Text("\(members.count) project\(members.count == 1 ? "" : "s")")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }

            Section("Projects") {
                if members.isEmpty {
                    Text("Right-click a project and choose Move to Group.")
                        .foregroundStyle(.secondary)
                }
                ForEach(members) { p in
                    HStack(spacing: 8) {
                        ProjectIcon(icon: p.icon, color: p.color, size: 18)
                        Text(p.name)
                        if p.archived {
                            Text("Archived").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(formatDuration(p.timeSpent())).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { store.editorSelection = p.id }
                }
            }

            Section("Time") {
                LabeledContent("Today", value: formatDuration(store.groupTime(group.id, since: Calendar.current.startOfDay(for: Date()))))
                LabeledContent("Last 7 days", value: formatDuration(store.groupTime(group.id, since: Date().addingTimeInterval(-7 * 24 * 3600))))
                LabeledContent("Total", value: formatDuration(store.groupTime(group.id)))
            }
        }
        .formStyle(.grouped)
        .onAppear {
            // A new group: ready to type its name.
            if group.name == ProjectGroup().name { DispatchQueue.main.async { nameFocused = true } }
        }
    }
}

struct ProjectDetail: View {
    @EnvironmentObject var store: ProjectStore
    @Binding var project: Project
    @State private var newURL = ""
    @State private var braveNames: [String] = ProjectDetail.lastBraveNames
    /// Brave's window names from the last time they were asked, shown straight away next time.
    @MainActor private static var lastBraveNames: [String] = []
    @State private var braveMessage: String?
    @State private var layoutMessage: String?
    @State private var confirmReset = false
    @State private var showIconPicker = false
    @AppStorage("showAdvanced") private var showAdvanced = false
    @State private var editingClaudeLink = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        Page {
            Card {
                HStack(spacing: 12) {
                    Button { showIconPicker = true } label: {
                        ProjectIcon(icon: project.icon, color: project.color, size: 40)
                    }
                    .buttonStyle(.plain)
                    .help("Change icon")
                    .popover(isPresented: $showIconPicker, arrowEdge: .bottom) {
                        IconPicker(icon: $project.icon, color: $project.color)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        TextField("Name", text: $project.name, prompt: Text("Project name"))
                            .labelsHidden()
                            .textFieldStyle(.plain)
                            .font(.title2.weight(.bold))
                            .focused($nameFocused)
                        Text(subtitle.isEmpty ? "Not open" : subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button(isOpen ? "Close" : "Open") {
                        if let p = store.projects.first(where: { $0.id == project.id }) { store.toggle(p) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isOpen ? .secondary : .accentColor)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help(isOpen ? "Close the project (⌘↩)" : "Open the project (⌘↩)")
                }
                .padding(.vertical, 2)
            }

            Card {
                Row("Group") {
                    Picker("Group", selection: $project.groupID) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.groups) { g in
                            Text(g.name).tag(UUID?.some(g.id))
                        }
                    }
                }
                SwitchRow("Deadline", isOn: hasDeadline)
                if project.deadline != nil {
                    Row("Due") {
                        DatePicker("Due", selection: deadlineDate, displayedComponents: [.date, .hourAndMinute])
                    }
                }
                SwitchRow("Archived", "Hidden from the menu and Raycast.", isOn: Binding(
                    get: { project.archived },
                    set: { store.setArchived(project.id, $0) }
                ))
            }

            Card("Files") {
                if project.files.isEmpty {
                    Text("Drop files here, or add the windows you have open.")
                        .foregroundStyle(.secondary)
                }
                let groups = filesByApp
                ForEach(groups, id: \.id) { group in
                    if groups.count > 1 && group.paths.count > 1 {
                        HStack(spacing: 6) {
                            if let icon = group.icon {
                                Image(nsImage: icon).resizable().frame(width: 16, height: 16)
                            }
                            Text(group.name)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, group.id == groups.first?.id ? 0 : 6)
                    }
                    ForEach(group.paths, id: \.self) { path in
                        fileRow(path)
                    }
                }
                HStack {
                    Button("Add Files…", action: addFiles)
                    Button("Add Open Windows") { store.updateFromOpenWindows(project.id) }
                    Spacer()
                }
            }

            Card("Claude") {
                let hasLink = !project.claudeLink.trimmingCharacters(in: .whitespaces).isEmpty
                if hasLink && !editingClaudeLink {
                    Row("Chat") {
                        HStack(spacing: 8) {
                            Text(project.claudeTitle ?? "Name shows after the project next opens")
                                .foregroundStyle(project.claudeTitle == nil ? .secondary : .primary)
                                .lineLimit(1)
                                .help(project.claudeLink)
                            Button("Change…") { editingClaudeLink = true }
                                .controlSize(.small)
                        }
                    }
                } else {
                    TextField("Chat link", text: Binding(
                        get: { project.claudeLink },
                        set: { project.claudeLink = $0; project.claudeTitle = nil }
                    ), prompt: Text("Paste a claude.ai chat link"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { editingClaudeLink = false }
                    if hasLink && ClaudeApp.deepLink(from: project.claudeLink) == nil {
                        Text("Use a claude.ai chat or project link, not a share link.")
                            .font(.caption).foregroundStyle(.red)
                    }
                    HStack {
                        Button("Use Chat Open in Claude") {
                            if let chat = ClaudeApp.currentChat() {
                                project.claudeLink = chat.link
                                project.claudeTitle = chat.title
                                editingClaudeLink = false
                            } else {
                                Alerts.show("No chat found", "Open the chat in the Claude app, then try again.")
                            }
                        }
                        if editingClaudeLink {
                            Button("Done") { editingClaudeLink = false }
                        }
                        Spacer()
                    }
                }
                Row("On close") {
                    Picker("On close", selection: $project.claudeOnClose) {
                        Text("Minimise").tag("minimise")
                        Text("Hide").tag("hide")
                        Text("Quit").tag("quit")
                        Text("Leave open").tag("leave")
                    }
                }
            }

            Card("Brave") {
                if project.braveWindowNames.isEmpty {
                    Text("Name a window in Brave (Window › Name Window), then add it here.")
                        .foregroundStyle(.secondary)
                }
                ForEach(project.braveWindowNames, id: \.self) { name in
                    HStack {
                        Image(systemName: "macwindow").foregroundStyle(.secondary)
                        Text(name)
                        Spacer()
                        if !braveNames.isEmpty && !braveNames.contains(name) {
                            Text("Not open").font(.caption).foregroundStyle(.secondary)
                        }
                        RemoveButton {
                            project.braveWindowNames.removeAll { $0 == name }
                        }
                    }
                    .modifier(HoverReveal())
                    .contextMenu {
                        Button("Remove") { project.braveWindowNames.removeAll { $0 == name } }
                    }
                }
                HStack {
                    Menu("Add Window") {
                        let available = braveNames.filter { !project.braveWindowNames.contains($0) }
                        if available.isEmpty {
                            Text("No other named windows")
                        }
                        ForEach(available, id: \.self) { name in
                            Button(name) { project.braveWindowNames.append(name) }
                        }
                    }
                    .fixedSize()
                    Button(action: refreshBraveWindows) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh")
                    Spacer()
                }
                if let braveMessage {
                    Text(braveMessage).font(.caption).foregroundStyle(.secondary)
                }
            }

            Card("Time") {
                Row("Today", formatDuration(project.timeSpent(since: Calendar.current.startOfDay(for: Date()))))
                Row("Last 7 days", formatDuration(project.timeSpent(since: Date().addingTimeInterval(-7 * 24 * 3600))))
                Row("Total", formatDuration(project.timeSpent()))
            }

            if showAdvanced {
                Card("Backup pages", footer: "Opened in Brave if the project's first window has been closed.") {
                    ForEach(project.urls, id: \.self) { url in
                        HStack {
                            Text(url).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            RemoveButton {
                                project.urls.removeAll { $0 == url }
                            }
                        }
                        .modifier(HoverReveal())
                    }
                    HStack {
                        TextField("Page", text: $newURL, prompt: Text("https://…"))
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(addURL)
                        Button("Add", action: addURL)
                            .disabled(newURL.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }

                Card("Window positions") {
                    ForEach(layoutKeys, id: \.self) { key in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ScreenSetup.label(key))
                                Text("\(project.layouts[key]?.count ?? 0) windows" + (key == currentScreens ? " · Connected" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            RemoveButton { project.layouts[key] = nil }
                        }
                        .modifier(HoverReveal())
                    }
                    HStack {
                        Button("Save Positions Now", action: saveLayoutNow)
                        if let layoutMessage {
                            Text(layoutMessage).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Card {
                    Button("Reset Time…", role: .destructive) { confirmReset = true }
                }
            }

            Button(showAdvanced ? "Fewer Options" : "More Options") {
                showAdvanced.toggle()
            }
            .buttonStyle(.link)
            .frame(maxWidth: .infinity)
        }
        // Drop files from Finder anywhere on the project to add them.
        .dropDestination(for: URL.self) { urls, _ in
            let paths = urls.filter(\.isFileURL).map { ($0.path as NSString).abbreviatingWithTildeInPath }
            paths.forEach(add)
            return !paths.isEmpty
        }
        .confirmationDialog("Reset the time for \(project.name)?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive) {
                project.timeLog = []
                if project.activeSession != nil {
                    project.activeSession = ActiveSession(start: Date(), lastBeat: Date())
                }
            }
        }
        .onAppear(perform: showing)
        .onChange(of: project.id) { _ in
            // Another project in the same view: start it fresh.
            newURL = ""
            layoutMessage = nil
            editingClaudeLink = false
            showIconPicker = false
            confirmReset = false
            showing()
        }
    }

    private var isOpen: Bool { store.projects.first(where: { $0.id == project.id }).map(store.isOpen) == true }

    /// The project's files grouped by the app they open in (Word, Preview, MATLAB…),
    /// with an app and its own documents together. Groups keep the order of their first file.
    private struct AppGroup { var id: String; var name: String; var icon: NSImage?; var paths: [String] }

    private var filesByApp: [AppGroup] {
        var groups: [AppGroup] = []
        for path in project.files {
            let (id, appURL) = owningApp(path)
            if let i = groups.firstIndex(where: { $0.id == id }) {
                groups[i].paths.append(path)
            } else {
                let name = id == "other" ? "Other"
                    : appURL.map { (FileManager.default.displayName(atPath: $0.path) as NSString).deletingPathExtension
                        .replacingOccurrences(of: "Microsoft ", with: "") } ?? id
                groups.append(AppGroup(id: id, name: name.hasPrefix("MATLAB") ? "MATLAB" : name,
                                       icon: appURL.map { FileIcons.icon(for: $0.path) }, paths: [path]))
            }
        }
        return groups
    }

    /// The app a file opens in: the app itself for a .app, its default app, or for a missing
    /// file the app that opens its kind of file.
    private func owningApp(_ path: String) -> (id: String, url: URL?) {
        if let hit = FileIcons.owners[path] { return hit }
        let result = lookUpOwningApp(path)
        FileIcons.owners[path] = result
        return result
    }

    private func lookUpOwningApp(_ path: String) -> (id: String, url: URL?) {
        if let id = appBundleID(path) {
            return (id, NSWorkspace.shared.urlForApplication(withBundleIdentifier: id))
        }
        let ext = (path as NSString).pathExtension
        if let type = UTType(filenameExtension: ext), let url = NSWorkspace.shared.urlForApplication(toOpen: type),
           let id = Bundle(url: url)?.bundleIdentifier {
            return (id, url)
        }
        return ("other", nil)
    }

    // MARK: Rows

    /// A file or app: its icon, name and folder, what happens to it on close,
    /// and a remove button when the pointer is over it.
    private func fileRow(_ path: String) -> some View {
        let missing = !isCloudDocument(path) && !FileManager.default.fileExists(atPath: expandPath(path))
        return HStack(spacing: 8) {
            Image(nsImage: FileIcons.icon(for: path))
                .resizable()
                .frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(displayName(path)).lineLimit(1).truncationMode(.middle)
                Text(location(path))
                    .font(.caption)
                    .foregroundStyle(missing ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    .lineLimit(1).truncationMode(.head)
            }
            if missing {
                Button("Find…") { relink(path) }
                    .controlSize(.small)
            }
            Spacer()
            closeModePicker(path)
            RemoveButton { remove(path) }
        }
        .help(path)
        .modifier(HoverReveal())
        .contextMenu {
            if !isCloudDocument(path) && !missing {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: expandPath(path))])
                }
            }
            if missing { Button("Find…") { relink(path) } }
            Divider()
            Button("Remove") { remove(path) }
        }
    }

    /// What closing the project does with this entry, as quiet grey text that opens a menu.
    @ViewBuilder private func closeModePicker(_ path: String) -> some View {
        if isApp(path) || closesWholeApp(path) {
            quietPicker(appCloseMode(for: path), [("minimise", "Minimise"), ("hide", "Hide"), ("quit", "Quit")],
                        help: closesWholeApp(path) ? "\(appName(for: path)) can't close one file, so the app quits, hides or minimises" : "When the project closes")
        } else if appBundleID(path) != nil {
            quietPicker(documentCloseMode(for: path), [("minimise", "Minimise"), ("file", "Close"), ("quit", "Quit")],
                        help: "When the project closes")
        }
    }

    private func quietPicker(_ selection: Binding<String>, _ options: [(tag: String, label: String)], help: String) -> some View {
        Menu {
            Picker("On close", selection: selection) {
                ForEach(options, id: \.tag) { Text($0.label).tag($0.tag) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Text(options.first { $0.tag == selection.wrappedValue }?.label ?? "")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(.secondary)
        .font(.callout)
        .help(help)
    }

    private func remove(_ path: String) {
        project.files.removeAll { $0 == path }
        project.hideAppsOnClose.removeAll { $0 == path }
        project.minimiseAppsOnClose.removeAll { $0 == path }
        project.quitAppsOnClose.removeAll { $0 == path }
    }

    /// "Case Study Paper.docx", or "Word" for an app.
    private func displayName(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return isApp(path) ? (name as NSString).deletingPathExtension : name
    }

    /// Where it is, kept short: "Application", "OneDrive (online)", "Missing", or its folder.
    private func location(_ path: String) -> String {
        if isCloudDocument(path) { return "Online" }
        if !FileManager.default.fileExists(atPath: expandPath(path)) { return "Missing" }
        if MATLAB.isEntry(path), let folder = project.matlabFolder {
            return "Starts in " + (folder as NSString).lastPathComponent
        }
        if isApp(path) { return "App" }
        var folder = ((path as NSString).deletingLastPathComponent as NSString).abbreviatingWithTildeInPath
        if let range = folder.range(of: "~/Library/CloudStorage/OneDrive-") {
            // "~/Library/CloudStorage/OneDrive-Uni/Year 4/..." -> "OneDrive › Year 4 › ..."
            let rest = folder[range.upperBound...].split(separator: "/").dropFirst()
            folder = (["OneDrive"] + rest.map(String.init)).joined(separator: " › ")
        } else if folder.hasPrefix("~/Library/Mobile Documents/com~apple~CloudDocs") {
            let rest = folder.dropFirst("~/Library/Mobile Documents/com~apple~CloudDocs".count).split(separator: "/")
            folder = (["iCloud Drive"] + rest.map(String.init)).joined(separator: " › ")
        } else {
            folder = folder.split(separator: "/").map(String.init).joined(separator: " › ")
        }
        return folder
    }

    /// e.g. "Radiation · Open now · 1h 20m today · due in 3 days"
    private var subtitle: String {
        var parts: [String] = []
        if let g = store.group(of: project) { parts.append(g.name) }
        if project.archived { parts.append("Archived") }
        if store.projects.first(where: { $0.id == project.id }).map(store.isOpen) == true {
            parts.append(store.isPaused(project) ? "Paused" : "Open")
        }
        let today = project.timeSpent(since: Calendar.current.startOfDay(for: Date()))
        if today >= 60 { parts.append("\(formatDuration(today)) today") }
        if let d = project.deadline { parts.append(deadlineText(d)) }
        return parts.joined(separator: " · ")
    }

    private var currentScreens: String { ScreenSetup.activeKey() }

    private var layoutKeys: [String] {
        project.layouts.keys.sorted { a, b in
            // Current setup first
            if a == currentScreens { return true }
            if b == currentScreens { return false }
            return a < b
        }
    }

    private func saveLayoutNow() {
        let frames = Layouts.capture(project)
        if frames.isEmpty {
            layoutMessage = "No windows found. Open the project first."
        } else {
            ScreenSetup.nameCurrentIfNeeded()
            project.layouts[currentScreens] = frames
            ScreenSetup.remember(currentScreens)
            layoutMessage = "Saved \(frames.count) window\(frames.count == 1 ? "" : "s") for \(ScreenSetup.label(currentScreens))."
        }
    }

    private var hasDeadline: Binding<Bool> {
        Binding(
            get: { project.deadline != nil },
            set: { on in
                if on {
                    if project.deadline == nil {
                        // Default: a week from now at 5pm
                        let week = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
                        project.deadline = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: week) ?? week
                    }
                } else {
                    project.deadline = nil
                }
            }
        )
    }

    private var deadlineDate: Binding<Date> {
        Binding(
            get: { project.deadline ?? Date() },
            set: { project.deadline = $0 }
        )
    }

    /// e.g. "MATLAB" for a .m file.
    private func appName(for path: String) -> String {
        guard let url = isCloudDocument(path)
                ? appBundleID(path).flatMap(NSWorkspace.shared.urlForApplication(withBundleIdentifier:))
                : defaultApp(for: URL(fileURLWithPath: expandPath(path))) else { return "App" }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasPrefix("MATLAB") ? "MATLAB" : (name as NSString).deletingPathExtension
    }

    /// For documents: "file" (close it), "minimise" (its window) or "quit" (close it, then the app).
    private func documentCloseMode(for path: String) -> Binding<String> {
        Binding(
            get: {
                project.quitAppsOnClose.contains(path) ? "quit"
                    : project.minimiseAppsOnClose.contains(path) ? "minimise" : "file"
            },
            set: { mode in
                project.quitAppsOnClose.removeAll { $0 == path }
                project.minimiseAppsOnClose.removeAll { $0 == path }
                if mode == "quit" { project.quitAppsOnClose.append(path) }
                if mode == "minimise" { project.minimiseAppsOnClose.append(path) }
            }
        )
    }

    private func appCloseMode(for path: String) -> Binding<String> {
        Binding(
            get: {
                project.minimiseAppsOnClose.contains(path) ? "minimise"
                    : project.hideAppsOnClose.contains(path) ? "hide" : "quit"
            },
            set: { mode in
                project.hideAppsOnClose.removeAll { $0 == path }
                project.minimiseAppsOnClose.removeAll { $0 == path }
                if mode == "hide" { project.hideAppsOnClose.append(path) }
                if mode == "minimise" { project.minimiseAppsOnClose.append(path) }
            }
        )
    }

    private func showing() {
        // After the project shows: asking Brave takes a moment.
        DispatchQueue.main.async { refreshBraveWindows() }
        // A new project: ready to type its name.
        if project.name == Project().name { DispatchQueue.main.async { nameFocused = true } }
    }

    /// Asks Brave for its window names in the background, so showing a project never waits on Brave.
    private func refreshBraveWindows() {
        guard Brave.isRunning else {
            braveNames = []
            braveMessage = "Brave isn't open. Open it, then press refresh."
            return
        }
        Brave.windowNamesInBackground { names in
            let sorted = names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            ProjectDetail.lastBraveNames = sorted
            braveNames = sorted
            braveMessage = nil
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        panel.urls.map { ($0.path as NSString).abbreviatingWithTildeInPath }.forEach(add)
    }

    /// Adds a file. Apps (and MATLAB files) minimise their window on close unless changed.
    private func add(_ path: String) {
        guard !project.files.contains(path) else { return }
        project.files.append(path)
        if isApp(path) || closesWholeApp(path) { project.minimiseAppsOnClose.append(path) }
    }

    /// A file that's been moved or renamed: look for one with the same name (Spotlight),
    /// otherwise let the user pick it. Its settings and saved positions move with it.
    private func relink(_ old: String) {
        let name = (old as NSString).lastPathComponent
        var found: String?
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        task.arguments = ["-onlyin", NSHomeDirectory(), "-name", name]
        let pipe = Pipe()
        task.standardOutput = pipe
        if (try? task.run()) != nil {
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            task.waitUntilExit()
            let matches = out.split(separator: "\n").map(String.init)
                .filter { ($0 as NSString).lastPathComponent == name && !$0.contains("/.Trash/") }
            if matches.count == 1,
               Alerts.confirm("Found \(name)", "Use this file?\n\n\((matches[0] as NSString).abbreviatingWithTildeInPath)", ok: "Use It") {
                found = matches[0]
            }
        }
        if found == nil {
            let panel = NSOpenPanel()
            panel.message = "Where is \(name) now?"
            panel.prompt = "Use"
            var dir = URL(fileURLWithPath: expandPath(old)).deletingLastPathComponent()
            while !FileManager.default.fileExists(atPath: dir.path) && dir.path != "/" { dir.deleteLastPathComponent() }
            panel.directoryURL = dir
            guard panel.runModal() == .OK, let url = panel.url else { return }
            found = url.path
        }
        guard let newPath = found.map({ ($0 as NSString).abbreviatingWithTildeInPath }), newPath != old else { return }
        func swap(_ list: inout [String]) { list = list.map { $0 == old ? newPath : $0 } }
        swap(&project.files)
        swap(&project.hideAppsOnClose)
        swap(&project.minimiseAppsOnClose)
        swap(&project.quitAppsOnClose)
        for key in project.layouts.keys {
            project.layouts[key] = project.layouts[key]?.map { f in
                var f = f
                if f.kind == "file" && f.key == old { f.key = newPath }
                return f
            }
        }
    }

    private func addURL() {
        var url = newURL.trimmingCharacters(in: .whitespaces)
        guard !url.isEmpty else { return }
        if !url.contains("://") { url = "https://" + url }
        if !project.urls.contains(url) { project.urls.append(url) }
        newURL = ""
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    /// "4th year project" → "4th Year Project" (unlike .capitalized, which gives "4Th").
    var titleCased: String {
        split(separator: " ", omittingEmptySubsequences: false)
            .map { $0.first?.isLetter == true ? $0.prefix(1).uppercased() + $0.dropFirst() : String($0) }
            .joined(separator: " ")
    }
}

/// File and app icons, looked up once: asking macOS for an icon on every redraw made the editor slow.
@MainActor
enum FileIcons {
    private static var cache: [String: NSImage] = [:]
    /// The app each file opens in, for grouping the Files list.
    static var owners: [String: (id: String, url: URL?)] = [:]

    static func icon(for path: String) -> NSImage {
        if let hit = cache[path] { return hit }
        let image = isCloudDocument(path)
            ? NSWorkspace.shared.icon(for: UTType(filenameExtension: (path as NSString).pathExtension) ?? .data)
            : NSWorkspace.shared.icon(forFile: expandPath(path))
        cache[path] = image
        return image
    }
}

// MARK: - Page layout

/// The project page's layout: the look of a grouped Form, drawn as one plain view.
/// A Form builds a table with a separate view per row, which made switching projects lag.
struct Page<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) { content }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A rounded box of rows with lines between them, with an optional title above and note below.
struct Card<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let title {
                Text(title).font(.headline).padding(.leading, 10)
            }
            _VariadicView.Tree(DividedRows()) { content }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            if let footer {
                Text(footer).font(.caption).foregroundStyle(.secondary).padding(.leading, 10)
            }
        }
    }
}

private struct DividedRows: _VariadicView_MultiViewRoot {
    func body(children: _VariadicView.Children) -> some View {
        VStack(spacing: 0) {
            ForEach(children) { child in
                child
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                if child.id != children.last?.id {
                    Divider().padding(.horizontal, 10)
                }
            }
        }
    }
}

/// A title on the left and its control or value on the right.
struct Row<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            content.labelsHidden().fixedSize()
        }
    }
}

extension Row where Content == Text {
    init(_ title: String, _ value: String) {
        self.init(title) { Text(value).foregroundColor(.secondary) }
    }
}

/// A title (and grey note) on the left with a switch on the right.
struct SwitchRow: View {
    let title: String
    var detail: String? = nil
    @Binding var isOn: Bool

    init(_ title: String, _ detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 12)
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

// MARK: - Remove buttons that show on hover

private struct RowHoveredKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var rowHovered: Bool {
        get { self[RowHoveredKey.self] }
        set { self[RowHoveredKey.self] = newValue }
    }
}

/// Tracks the pointer over one row, so moving the mouse only redraws that row, not the page.
struct HoverReveal: ViewModifier {
    @State private var on = false
    func body(content: Content) -> some View {
        content
            .environment(\.rowHovered, on)
            .onHover { on = $0 }
    }
}

/// A row's remove button, shown while the pointer is over the row.
struct RemoveButton: View {
    @Environment(\.rowHovered) private var shown
    let action: () -> Void

    init(_ action: @escaping () -> Void) { self.action = action }

    var body: some View {
        Button(action: action) { Image(systemName: "minus.circle.fill") }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .opacity(shown ? 1 : 0)
            .help("Remove")
    }
}
