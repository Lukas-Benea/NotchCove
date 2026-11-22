import EventKit
import SwiftUI

/// Termine und Erinnerungen über EventKit. Lädt nur, wenn das Modul aktiv ist.
@Observable
final class CalendarService {
    @ObservationIgnored let store = EKEventStore()
    private(set) var eventsGranted = false
    private(set) var remindersGranted = false
    private(set) var todayEvents: [EKEvent] = []
    private(set) var tomorrowEvents: [EKEvent] = []
    private(set) var reminders: [EKReminder] = []
    @ObservationIgnored private var observer: NSObjectProtocol?

    var needsPermission: Bool { !eventsGranted && !remindersGranted }

    func refreshAuthorization() {
        eventsGranted = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        remindersGranted = EKEventStore.authorizationStatus(for: .reminder) == .fullAccess
    }

    func activate() {
        refreshAuthorization()
        reload()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
    }

    func deactivate() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        _ = try? await store.requestFullAccessToReminders()
        refreshAuthorization()
        if needsPermission, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
        reload()
    }

    func reload() {
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: .now)
        guard let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday),
              let endOfTomorrow = calendar.date(byAdding: .day, value: 2, to: startOfToday) else { return }

        if eventsGranted {
            let predicate = store.predicateForEvents(withStart: startOfToday, end: endOfTomorrow, calendars: nil)
            let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
            todayEvents = events.filter { $0.startDate < startOfTomorrow && $0.endDate > .now || ($0.isAllDay && $0.startDate < startOfTomorrow) }
            tomorrowEvents = events.filter { $0.startDate >= startOfTomorrow }
        }
        if remindersGranted {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: startOfTomorrow, calendars: nil)
            store.fetchReminders(matching: predicate) { [weak self] result in
                let items = result ?? []
                let ids = items.map(\.calendarItemIdentifier)
                Task { @MainActor in
                    guard let self else { return }
                    self.reminders = ids.compactMap { self.store.calendarItem(withIdentifier: $0) as? EKReminder }
                        .sorted { ($0.dueDateComponents?.date ?? .distantPast) < ($1.dueDateComponents?.date ?? .distantPast) }
                }
            }
        }
    }

    func complete(_ reminder: EKReminder) {
        reminder.isCompleted = true
        try? store.save(reminder, commit: true)
        reminders.removeAll { $0.calendarItemIdentifier == reminder.calendarItemIdentifier }
    }

    /// Nächster Termin (für Dashboard)
    var nextEvent: EKEvent? {
        (todayEvents + tomorrowEvents).first { !$0.isAllDay && $0.endDate > .now } ?? todayEvents.first
    }
}

final class CalendarModule: NotchModule {
    static let moduleID = "calendar"
    let id = CalendarModule.moduleID
    let title = String(localized: "Kalender")
    let icon = "calendar"
    let service: CalendarService

    init(service: CalendarService) { self.service = service }

    func activate() {
        guard !AppInfo.isRunningTests else { return }
        service.activate()
    }

    func deactivate() { service.deactivate() }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(CalendarView(service: service))
    }
}

private struct CalendarView: View {
    let service: CalendarService
    @Environment(\.themeStyle) private var style
    @State private var showTomorrow = false

    var body: some View {
        if service.needsPermission {
            PermissionPrompt(symbol: "calendar",
                             title: String(localized: "Termine und Erinnerungen anzeigen"),
                             detail: String(localized: "NotchCove liest deine Kalender nur auf diesem Mac."),
                             button: String(localized: "Zugriff erlauben …")) {
                Task { await service.requestAccess() }
            }
        } else {
            HStack(alignment: .top, spacing: Tokens.Spacing.l) {
                VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
                    HStack(spacing: Tokens.Spacing.xxs) {
                        DayChip(title: String(localized: "Heute"), isSelected: !showTomorrow) { showTomorrow = false }
                        DayChip(title: String(localized: "Morgen"), isSelected: showTomorrow) { showTomorrow = true }
                    }
                    let events = showTomorrow ? service.tomorrowEvents : service.todayEvents
                    if events.isEmpty {
                        Text(showTomorrow ? String(localized: "Morgen keine Termine") : String(localized: "Heute keine weiteren Termine"))
                            .font(.caption)
                            .foregroundStyle(style.secondaryText)
                            .frame(maxHeight: .infinity)
                    } else {
                        ScrollView(.vertical, showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(events, id: \.calendarItemIdentifier) { EventRow(event: $0) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if service.remindersGranted {
                    VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
                        Text("Erinnerungen")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(style.secondaryText)
                            .frame(height: 22)
                        if service.reminders.isEmpty {
                            Text("Alles erledigt")
                                .font(.caption)
                                .foregroundStyle(style.secondaryText)
                        } else {
                            ScrollView(.vertical, showsIndicators: false) {
                                VStack(alignment: .leading, spacing: 6) {
                                    ForEach(service.reminders, id: \.calendarItemIdentifier) { reminder in
                                        ReminderRow(reminder: reminder) { service.complete(reminder) }
                                    }
                                }
                            }
                        }
                    }
                    .frame(width: 200, alignment: .leading)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct DayChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption)
                .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
                .padding(.horizontal, Tokens.Spacing.xs)
                .frame(height: 22)
                .background(Capsule().fill(isSelected ? style.selectedFill : .clear))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct EventRow: View {
    let event: EKEvent
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            Capsule()
                .fill(Color(nsColor: event.calendar?.color ?? .systemBlue))
                .frame(width: 3, height: 16)
            Text(event.isAllDay ? "ganztags" : event.startDate.formatted(date: .omitted, time: .shortened))
                .font(.caption.monospacedDigit())
                .foregroundStyle(style.secondaryText)
                .frame(width: 56, alignment: .leading)
            Text(event.title ?? String(localized: "Ohne Titel"))
                .font(.caption)
                .foregroundStyle(style.primaryText)
                .lineLimit(1)
        }
        .help([event.title, event.location].compactMap { $0 }.joined(separator: "\n"))
    }
}

private struct ReminderRow: View {
    let reminder: EKReminder
    let complete: () -> Void
    @Environment(\.themeStyle) private var style
    @State private var done = false

    var body: some View {
        HStack(spacing: Tokens.Spacing.xs) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { done = true }
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    complete()
                }
            } label: {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? style.accent : style.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Erledigt")
            Text(reminder.title ?? "")
                .font(.caption)
                .foregroundStyle(style.primaryText)
                .strikethrough(done)
                .lineLimit(1)
        }
    }
}

/// Einheitlicher Hinweis, wenn ein Recht fehlt.
struct PermissionPrompt: View {
    let symbol: String
    let title: String
    let detail: String
    let button: String
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            Image(systemName: symbol)
                .font(.headline)
                .imageScale(.large)
                .foregroundStyle(style.tertiaryText)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xxs) {
                Text(title).foregroundStyle(style.primaryText)
                Text(detail).foregroundStyle(style.secondaryText)
            }
            .font(.subheadline)
            Spacer(minLength: 0)
            Button(button, action: action)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
