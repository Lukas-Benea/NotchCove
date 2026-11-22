import EventKit
import SwiftUI

nonisolated enum DashboardWidget: String, Codable, CaseIterable, Identifiable {
    case clock, battery, music, nextEvent, timer, note, cpu
    var id: String { rawValue }

    var title: String {
        switch self {
        case .clock: String(localized: "Uhr & Datum")
        case .battery: String(localized: "Akku")
        case .music: String(localized: "Musik")
        case .nextEvent: String(localized: "Nächster Termin")
        case .timer: String(localized: "Timer")
        case .note: String(localized: "Notiz")
        case .cpu: "CPU"
        }
    }

    var symbol: String {
        switch self {
        case .clock: "clock"
        case .battery: "battery.75"
        case .music: "music.note"
        case .nextEvent: "calendar"
        case .timer: "timer"
        case .note: "note.text"
        case .cpu: "cpu"
        }
    }
}

nonisolated struct DashboardSlot: Codable, Hashable, Identifiable {
    var id = UUID()
    var widget: DashboardWidget
    /// 1 = klein, 2 = breit
    var span: Int
}

nonisolated enum DashboardLogic {
    static let capacity = 4

    static let defaultSlots: [DashboardSlot] = [
        DashboardSlot(widget: .clock, span: 1),
        DashboardSlot(widget: .music, span: 2),
        DashboardSlot(widget: .nextEvent, span: 1),
    ]

    /// Spannen auf 1…2 begrenzen und nur so viele Slots behalten, wie in 4 Einheiten passen.
    static func fitted(_ slots: [DashboardSlot]) -> [DashboardSlot] {
        var used = 0
        var result: [DashboardSlot] = []
        for var slot in slots {
            slot.span = min(max(slot.span, 1), 2)
            guard used + slot.span <= capacity else { continue }
            used += slot.span
            result.append(slot)
        }
        return result
    }

    static func usedUnits(_ slots: [DashboardSlot]) -> Int { slots.reduce(0) { $0 + $1.span } }
}

/// Startansicht mit frei belegbaren Widgets (ersetzt die einfache Übersicht).
final class DashboardModule: NotchModule {
    let id = "overview"
    let title = String(localized: "Übersicht")
    let icon = "square.grid.2x2"

    let settings: AppSettings
    let music: NowPlayingService
    let calendar: CalendarService
    let timer: TimerEngine
    let notes: NotesStore

    init(settings: AppSettings, music: NowPlayingService, calendar: CalendarService, timer: TimerEngine, notes: NotesStore) {
        self.settings = settings
        self.music = music
        self.calendar = calendar
        self.timer = timer
        self.notes = notes
    }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(DashboardView(module: self, island: island))
    }
}

private struct DashboardView: View {
    let module: DashboardModule
    let island: NotchViewModel?

    var body: some View {
        GeometryReader { proxy in
            let slots = DashboardLogic.fitted(module.settings.dashboardSlots)
            let spacing = Tokens.Spacing.xs
            let unit = (proxy.size.width - spacing * CGFloat(DashboardLogic.capacity - 1)) / CGFloat(DashboardLogic.capacity)
            HStack(spacing: spacing) {
                ForEach(slots) { slot in
                    WidgetCard {
                        widget(slot.widget, wide: slot.span > 1)
                    }
                    .frame(width: unit * CGFloat(slot.span) + spacing * CGFloat(slot.span - 1))
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private func widget(_ widget: DashboardWidget, wide: Bool) -> some View {
        switch widget {
        case .clock: ClockWidget()
        case .battery: BatteryWidget()
        case .music: MusicWidget(service: module.music, wide: wide)
        case .nextEvent: EventWidget(service: module.calendar)
        case .timer: TimerWidget(engine: module.timer)
        case .note: NoteWidget(store: module.notes) { island?.selectedModuleID = NotesModule.moduleID }
        case .cpu: CPUWidget()
        }
    }
}

private struct WidgetCard<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.themeStyle) private var style

    var body: some View {
        content
            .padding(Tokens.Spacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(style.hoverFill))
    }
}

private struct WidgetCaption: View {
    let text: String
    @Environment(\.themeStyle) private var style

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(style.secondaryText)
            .lineLimit(1)
    }
}

private struct ClockWidget: View {
    @Environment(\.themeStyle) private var style

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                WidgetCaption(text: context.date.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))
                Spacer(minLength: 0)
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.title.weight(.semibold).monospacedDigit())
                    .foregroundStyle(style.primaryText)
                    .minimumScaleFactor(0.7)
            }
        }
    }
}

private struct BatteryWidget: View {
    @Environment(\.themeStyle) private var style

    var body: some View {
        TimelineView(.everyMinute) { _ in
            VStack(alignment: .leading, spacing: 2) {
                WidgetCaption(text: String(localized: "Akku"))
                Spacer(minLength: 0)
                if let status = BatteryStatus.read() {
                    Label {
                        Text(verbatim: "\(status.level) %").monospacedDigit()
                    } icon: {
                        Image(systemName: status.symbolName)
                    }
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                } else {
                    Text("Kein Akku").font(.caption).foregroundStyle(style.secondaryText)
                }
            }
        }
    }
}

private struct MusicWidget: View {
    let service: NowPlayingService
    let wide: Bool
    @Environment(\.themeStyle) private var style

    var body: some View {
        if let info = service.info {
            HStack(spacing: Tokens.Spacing.s) {
                if wide { ArtworkView(image: service.artwork, size: 64, radius: Tokens.Radius.control) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.primaryText)
                        .lineLimit(2)
                    Text(info.artist)
                        .font(.caption)
                        .foregroundStyle(style.secondaryText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    HStack(spacing: Tokens.Spacing.m) {
                        WidgetButton(symbol: "backward.fill") { service.send(.previousTrack) }
                        WidgetButton(symbol: info.isPlaying ? "pause.fill" : "play.fill") { service.send(.togglePlayPause) }
                        WidgetButton(symbol: "forward.fill") { service.send(.nextTrack) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading) {
                WidgetCaption(text: String(localized: "Musik"))
                Spacer(minLength: 0)
                Label("Nichts läuft", systemImage: "music.note")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
            }
        }
    }
}

private struct WidgetButton: View {
    let symbol: String
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption)
                .foregroundStyle(style.primaryText)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct EventWidget: View {
    let service: CalendarService
    @Environment(\.themeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetCaption(text: String(localized: "Nächster Termin"))
            Spacer(minLength: 0)
            if service.needsPermission {
                Text("Kalender im Tab „Kalender“ erlauben")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
            } else if let event = service.nextEvent {
                Text(event.isAllDay ? "ganztags" : event.startDate.formatted(date: .omitted, time: .shortened))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color(nsColor: event.calendar?.color ?? .systemBlue))
                Text(event.title ?? "")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(2)
            } else {
                Text("Keine Termine")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
            }
        }
    }
}

private struct TimerWidget: View {
    let engine: TimerEngine
    @Environment(\.themeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetCaption(text: engine.title)
            Spacer(minLength: 0)
            HStack {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(PomodoroLogic.format(engine.remaining(at: context.date)))
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .foregroundStyle(style.primaryText)
                }
                Spacer(minLength: 0)
                WidgetButton(symbol: engine.isRunning ? "pause.fill" : "play.fill") {
                    engine.isRunning ? engine.pause() : engine.start()
                }
            }
        }
    }
}

private struct NoteWidget: View {
    let store: NotesStore
    let open: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetCaption(text: String(localized: "Notiz"))
            Text(store.notes.first?.text.isEmpty == false ? store.notes.first!.text : String(localized: "Leer – tippen zum Schreiben"))
                .font(.caption)
                .foregroundStyle(style.primaryText)
                .lineLimit(4)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }
}

private struct CPUWidget: View {
    @State private var stats = SystemStats()
    @Environment(\.themeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetCaption(text: "CPU")
            Spacer(minLength: 0)
            Text(stats.cpu, format: .percent.precision(.fractionLength(0)))
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(style.primaryText)
        }
        .task {
            while !Task.isCancelled {
                stats.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
