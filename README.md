# Project Launcher

A menu-bar app. One click opens a project's files, its Brave window and its Claude chat, laid out how you left them. Click again to close just those windows.

## Menu

Clicking the menu-bar icon (a window with a rocket leaving through its corner; the app icon is full-bleed so macOS 26 shows it without a frame) shows a panel, sized to fit and always just under the menu bar: a search box (type a name, press Return; turn it off in Settings > General and ⌘1–9 open the first nine instead), the open project with its group, how long until it's due (always shown in full) and today's time, and **Save Positions**, **Add Windows** and **Close**, then every project under its group heading. An open project shows a bar and a tick in its own colour; pointing at a row shows Open or Close. Along the bottom: **+** (New Project from Open Windows), save positions for every open project, the gear (Edit Projects, where Settings lives too), **Update** when there's a new version, and Quit. ↑↓, Return and Esc work too.

- **Project names**: click to open or close. Opening a project closes the others first, so each starts fresh (hold **Option** to keep them open; anything both use stays open). Shows when it's due. Settings > **Menu order** lists them as in Edit Projects, most recently used first, or due soonest first.
- **Archive**: right-click a finished project (or use its Archived switch) to hide it from the menu and Raycast. Its time still counts towards its group.
- **Groups**: put projects in a named group (e.g. Radiation, holding Assignment 1 and Assignment 2). A group shows as a heading with its projects (and their due dates) under it. Select a group in Edit Projects to see its total time. Groups are just a name: files, links and deadlines belong to the projects.
- **Checks**: 5 seconds after opening or closing a project, Project Launcher checks everything opened or closed. If not, the menu-bar icon turns into a warning and the menu shows what's wrong, with **Try Again**, **Quit Word/Excel** (for documents that wouldn't close), **Show Log** and **Dismiss**. Windows asking to save don't count as problems.
- **Save Window Positions**: remembers where each open project's windows are, for the screens you have connected right now. Closing a project does this too (windows that are minimised or gone keep their saved place); turn it off in Settings.
- **New Project from Open Windows**: makes a project from the documents, apps (e.g. Terminal, MATLAB), named Brave window and Claude chat you have open, with their current layout. Files are found even in apps that don't report them (e.g. Bambu Studio), by the window's title. A pop-up asks for its name, its group (none, an existing one or a new one) and which apps belong; everyday apps like Messages and Spotify start unticked. Captured apps **minimise** the project's window when the project closes (other windows of the app are left alone); in Edit Projects each app can instead **Quit** or **Hide** (all its windows). Claude minimises its window by default too (or Hide, Quit, Leave it), and Brave windows always minimise.
- **Add Open Windows to [project]**: adds documents and apps you've opened since (e.g. another PDF in Preview, or Terminal) to an open project, plus the front Brave window if it isn't in the project yet, and the Claude chat if it has none, and saves the window layout. Shows what it'll add first. Also in Edit Projects as **Add Open Windows**.
- **Settings** (gear at the bottom of the Edit Projects sidebar) opens its own window with tabs: General, Screens, Integrations (Claude, Raycast), Backups and About (version, updates, log).
- **Edit Projects** (the gear in the panel): the name as a title with an **Open**/**Close** button (⌘↩), icon and colour (click the project's icon: 160 icons by topic, with search), files grouped by the app they open in (Word, Preview, MATLAB…; an app gets a heading once it has two or more), the Claude chat by its name (saved when the project opens or closes; **Change…** to paste a link or use the chat open in Claude), Brave windows (as many as you like), deadline, layouts and time spent. In the sidebar: drag projects to reorder them, right-click a project to open/close it, move it to a group or delete it, and right-click a group to add a project to it, reorder groups or delete it. **+** adds a project, the folder button adds a group, **−** or the Delete key deletes (it asks first). Right-click > **Duplicate** copies a project's setup. Drag files from Finder onto a project to add them. Backup pages, window positions and resetting time are under **More Options**. Brave's window names are fetched in the background, so switching projects doesn't wait on Brave. Each file shows its folder, a menu for what happens on close, and a remove button when you point at it (or right-click for Show in Finder and Remove).
- **Update**: appears in the panel when GitHub has a new version (checked every 4 hours, or by hand in Settings > About). Pulls it, rebuilds and reinstalls.

## Raycast

Project Launcher keeps a Raycast command for each project, so you can search for a project in Raycast and press Enter to open or close it (plus **Close All Projects**). One-time setup:

1. Settings (⌘, from the menu) > Integrations > Raycast > **Copy Path**.
2. In Raycast: Settings > Extensions > **+** > **Add Script Directory**, press Cmd-Shift-G, paste, and choose the folder.

The commands update themselves as you add, rename, archive or delete projects. They use `projectlauncher://` links, e.g. `open "projectlauncher://toggle?name=interim report"` (also `open`, `close` and `closeall`).

## Install or update

From this folder in Terminal:

```bash
./update.command
```

This builds the app, puts it in Applications and opens it. Needs Apple's Command Line Tools (`xcode-select --install`).

## Permissions (first run)

- **Accessibility** (to find, move and close specific windows): System Settings > Privacy & Security > Accessibility > enable Project Launcher.
- **Automation** (Brave, Word, Excel): click Allow when asked.

### Keep permissions between updates (optional, 2 minutes, once)

Each rebuild gets a new ad-hoc signature, so macOS can forget the permissions. Signing with your own certificate fixes that:

1. Open **Keychain Access** > menu **Keychain Access > Certificate Assistant > Create a Certificate...**
2. Name: `Project Launcher Local`. Identity Type: **Self Signed Root**. Certificate Type: **Code Signing**. Click Create.
3. Run `./update.command` again, then re-enable Project Launcher in Accessibility one last time.

`build.sh` uses that certificate automatically if it exists.

## Notes

- Each document (Word, Excel, Preview, Affinity...) can be set in Edit Projects to **Minimise** (its window stays open, minimised, and comes back when the project opens), **Close** (default) or **Quit** (closes the file, then quits the app). Apps on their own offer Minimise, Hide or Quit. Quitting is skipped if another open project uses the same app, and the app still asks about any other unsaved documents.
- Closing a project asks each app to close the project's documents (pressing the window's close button for apps that can't be asked), so apps still ask before discarding unsaved changes. MATLAB can't close a single file, so MATLAB files quit, hide or minimise MATLAB instead.
- MATLAB's current folder is saved when you capture windows or close the project, and MATLAB starts in it next time (shown as "Starts in …" in Edit Projects). MATLAB reopens its own editor files. Set to Minimise, closing the project minimises every MATLAB window, figures included.
- Time is counted while a project is ticked, and pauses while the Mac sleeps or you're away (no keyboard or mouse for 10 minutes by default, back-dated to when you were last active; change it in Settings).
- An app's saved position belongs to one of its windows (matched by title, and for Terminal by its session), so with several Terminal windows open the project's own one is un-minimised and moved, not whichever is in front.
- **Deadlines in Calendar** (Settings > Integrations): every project's deadline as an event ("Interim Report due", with a reminder the day before and a link that opens the project), kept up to date as deadlines change. It goes in its own red "Project Deadlines" calendar in iCloud, or any calendar you pick, including a Google one once your Google account is added in System Settings > Internet Accounts. Turning it off removes the events. **Export .ics…** saves a one-off file to import into Google Calendar or elsewhere.
- Layouts are stored per screen setup (the screens connected), and the right one is used automatically when you open a project, so laptop-only and desk arrangements don't overwrite each other. You're asked to name a setup (e.g. Laptop, Desk) the first time you save for it; rename or delete them in Settings > Screens. Desks with the same kind of screens count as one setup (the laptop plus the same number of monitors from the same maker, e.g. any HP at a shared desk), and windows go to the same place on each screen even if the monitor is a different size or on the other side. Plugging in or unplugging a screen while a project is open moves its windows to their places for the new screens, so closing doesn't save them piled onto the laptop.
- Closing a project minimises Claude straight away, and reopening the project brings it back on the same chat. If you open Claude yourself in between (Dock, Spotlight, Raycast), it switches to a new chat and fills the screen. Turn off in Settings > Integrations.
- Projects are saved in `~/Library/Application Support/ProjectLauncher/projects.json`.
- Backups: your projects, groups and time are backed up once a day to iCloud Drive > Project Launcher Backups (or Application Support if iCloud Drive is off), keeping the last 30. Settings > Backups has **Back Up Now**, **Show in Finder** and **Restore…** (which backs up the current list first).
- Open projects stay ticked (and keep counting time) if Project Launcher restarts, e.g. after an update, but not after the Mac restarts.
- Start at login: Settings > General > **Open at login**.
- Online-only Word, Excel and PowerPoint documents (e.g. shared from someone else's OneDrive, not synced to this Mac) are kept by their web address (shown with a cloud) and opened in the app from there. Documents in your own synced OneDrive folder use the file on your Mac.
- A missing file (moved or renamed) shows **Find...** in Edit Projects: it looks for a file with the same name, or lets you pick it, keeping its settings and layout.

## If the build fails

Copy the error from Terminal and paste it to Claude. Lines saying `warning:` are fine; only `error:` lines stop the build.
