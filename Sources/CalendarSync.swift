import AppKit
import EventKit
import UniformTypeIdentifiers

/// Puts every project's deadline in a calendar and keeps it up to date: a deadline added,
/// moved or removed (or the project archived or deleted) changes the event to match.
///
/// Any calendar macOS Calendar can write to works, so a Google calendar does too once the
/// Google account is added in System Settings › Internet Accounts. By default the events go in
/// a calendar of their own, "Project Deadlines", made in iCloud (else on this Mac).
@MainActor
enum CalendarSync {
    static let enabledKey = "calendarSync"
    /// The calendar chosen in Settings; empty = "Project Deadlines" made by the app.
    static let calendarKey = "calendarSyncCalendar"
    private static let ownCalendarKey = "calendarSyncOwnCalendar"
    /// Project id → the event made for it (calendarItemIdentifier).
    private static let eventsKey = "calendarSyncEvents"
    static let ownCalendarName = "Project Deadlines"

    static let store = EKEventStore()
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var hasAccess: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return status == .fullAccess }
        return status == .authorized
    }

    /// Asks for Calendar access (once; after that macOS answers from Settings).
    static func requestAccess(_ done: @escaping @MainActor (Bool) -> Void) {
        let finish: (Bool, Error?) -> Void = { granted, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { done(granted) } }
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents(completion: finish)
        } else {
            store.requestAccess(to: .event, completion: finish)
        }
    }

    /// Calendars events can be added to, by account: ("iCloud", [Home, Work…]).
    static func writableCalendars() -> [(account: String, calendars: [EKCalendar])] {
        guard hasAccess else { return [] }
        let all = store.calendars(for: .event).filter(\.allowsContentModifications)
        let bySource = Dictionary(grouping: all) { $0.source.title }
        return bySource.keys.sorted().map { key in
            (key, bySource[key]!.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending })
        }
    }

    // MARK: Sync

    private static var pending: DispatchWorkItem?

    /// Brings the calendar up to date shortly (changes come in bursts while editing).
    static func syncSoon(_ projects: [Project], groups: [ProjectGroup]) {
        guard enabled else { return }
        pending?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { sync(projects, groups: groups) } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    static func sync(_ projects: [Project], groups: [ProjectGroup]) {
        guard enabled, hasAccess, let calendar = targetCalendar() else { return }
        var map = (UserDefaults.standard.dictionary(forKey: eventsKey) as? [String: String]) ?? [:]
        let wanted = projects.filter { !$0.archived && $0.deadline != nil }
        let wantedIDs = Set(wanted.map(\.id.uuidString))
        var changed = 0

        // Events for projects without a deadline now, or in a calendar no longer chosen.
        for (id, itemID) in map {
            let event = store.calendarItem(withIdentifier: itemID) as? EKEvent
            if !wantedIDs.contains(id) || (event != nil && event!.calendar.calendarIdentifier != calendar.calendarIdentifier) {
                if let event { try? store.remove(event, span: .thisEvent, commit: false); changed += 1 }
                map[id] = nil
            }
        }

        for p in wanted {
            let key = p.id.uuidString
            let event = map[key].flatMap { store.calendarItem(withIdentifier: $0) as? EKEvent }
                ?? EKEvent(eventStore: store)
            let isNew = event.calendar == nil
            let group = groups.first { $0.id == p.groupID }?.name.titleCased
            if fill(event, p, group: group, calendar: calendar) || isNew {
                do {
                    try store.save(event, span: .thisEvent, commit: false)
                    map[key] = event.calendarItemIdentifier
                    changed += 1
                } catch {
                    Log.write("CALENDAR couldn't save \(p.name): \(error.localizedDescription)")
                }
            }
        }
        do { try store.commit() } catch { Log.write("CALENDAR commit failed: \(error.localizedDescription)") }
        UserDefaults.standard.set(map, forKey: eventsKey)
        if changed > 0 { Log.write("CALENDAR updated \(changed) deadline event(s) in \(calendar.title)") }
    }

    /// Sets the event up for the project's deadline. Returns whether anything changed.
    private static func fill(_ e: EKEvent, _ p: Project, group: String?, calendar: EKCalendar) -> Bool {
        let (start, end, allDay) = times(p.deadline!)
        let title = "\(p.name) due"
        let notes = [group, "Added by Project Launcher. Click the link to open the project."]
            .compactMap { $0 }.joined(separator: "\n")
        let url = URL(string: "projectlauncher://open?id=\(p.id.uuidString)")
        if e.calendar?.calendarIdentifier == calendar.calendarIdentifier, e.title == title,
           e.startDate == start, e.endDate == end, e.isAllDay == allDay, e.notes == notes, e.url == url {
            return false
        }
        e.calendar = calendar
        e.title = title
        e.isAllDay = allDay
        e.startDate = start
        e.endDate = end
        e.notes = notes
        e.url = url
        // A reminder the day before; kept if you change it in Calendar.
        if e.alarms?.isEmpty ?? true { e.alarms = [EKAlarm(relativeOffset: -24 * 3600)] }
        return true
    }

    /// A deadline at midnight is a whole-day event; otherwise half an hour ending at the deadline.
    private static func times(_ deadline: Date) -> (Date, Date, Bool) {
        let cal = Calendar.current
        let c = cal.dateComponents([.hour, .minute], from: deadline)
        if c.hour == 0 && c.minute == 0 {
            let day = cal.startOfDay(for: deadline)
            return (day, cal.date(byAdding: .day, value: 1, to: day)!, true)
        }
        return (deadline.addingTimeInterval(-30 * 60), deadline, false)
    }

    /// The chosen calendar, or "Project Deadlines" (made the first time, in iCloud if there is one).
    private static func targetCalendar() -> EKCalendar? {
        let chosen = UserDefaults.standard.string(forKey: calendarKey) ?? ""
        if !chosen.isEmpty, let c = store.calendar(withIdentifier: chosen), c.allowsContentModifications { return c }
        if let id = UserDefaults.standard.string(forKey: ownCalendarKey), let c = store.calendar(withIdentifier: id) { return c }
        let sources = store.sources
        guard let source = sources.first(where: { $0.sourceType == .calDAV && $0.title.lowercased().contains("icloud") })
                ?? store.defaultCalendarForNewEvents?.source
                ?? sources.first(where: { $0.sourceType == .local }) else { return nil }
        let c = EKCalendar(for: .event, eventStore: store)
        c.title = ownCalendarName
        c.source = source
        c.cgColor = NSColor.systemRed.cgColor
        do {
            try store.saveCalendar(c, commit: true)
            UserDefaults.standard.set(c.calendarIdentifier, forKey: ownCalendarKey)
            Log.write("CALENDAR made \"\(ownCalendarName)\" in \(source.title)")
            return c
        } catch {
            Log.write("CALENDAR couldn't make a calendar in \(source.title): \(error.localizedDescription)")
            return store.defaultCalendarForNewEvents
        }
    }

    /// Takes every event this app added out of the calendar (when turned off).
    static func removeAll() {
        guard hasAccess else { return }
        let map = (UserDefaults.standard.dictionary(forKey: eventsKey) as? [String: String]) ?? [:]
        for itemID in map.values {
            if let e = store.calendarItem(withIdentifier: itemID) as? EKEvent {
                try? store.remove(e, span: .thisEvent, commit: false)
            }
        }
        try? store.commit()
        UserDefaults.standard.removeObject(forKey: eventsKey)
        Log.write("CALENDAR removed \(map.count) deadline event(s)")
    }

    // MARK: .ics file

    /// Saves every deadline as an .ics file, to import into Google Calendar or anything else.
    static func exportFile(_ projects: [Project], groups: [ProjectGroup]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Project Deadlines.ics"
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .data]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try ics(projects, groups: groups).write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            Alerts.show("Couldn't save the file", error.localizedDescription)
        }
    }

    static func ics(_ projects: [Project], groups: [ProjectGroup]) -> String {
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX")
        utc.timeZone = TimeZone(identifier: "UTC")
        utc.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyyMMdd"
        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\n", with: "\\n")
        }
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Project Launcher//Deadlines//EN",
                     "CALSCALE:GREGORIAN", "X-WR-CALNAME:\(ownCalendarName)"]
        for p in projects where !p.archived {
            guard let d = p.deadline else { continue }
            let (start, end, allDay) = times(d)
            let group = groups.first { $0.id == p.groupID }?.name.titleCased
            lines += ["BEGIN:VEVENT",
                      "UID:\(p.id.uuidString)@projectlauncher",
                      "DTSTAMP:\(utc.string(from: Date()))",
                      allDay ? "DTSTART;VALUE=DATE:\(day.string(from: start))" : "DTSTART:\(utc.string(from: start))",
                      allDay ? "DTEND;VALUE=DATE:\(day.string(from: end))" : "DTEND:\(utc.string(from: end))",
                      "SUMMARY:\(esc(p.name + " due"))"]
            if let group { lines.append("DESCRIPTION:\(esc(group))") }
            lines += ["BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:\(esc(p.name + " due"))",
                      "TRIGGER:-P1D", "END:VALARM", "END:VEVENT"]
        }
        lines.append("END:VCALENDAR")
        return lines.joined(separator: "\r\n") + "\r\n"
    }
}
