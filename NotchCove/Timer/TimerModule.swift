import AppKit
import SwiftUI

/// Reine Pomodoro-/Timer-Logik – testbar.
nonisolated enum PomodoroLogic {
    enum Phase: String, Codable, Equatable {
        case work, shortBreak, longBreak

        var title: String {
            switch self {
            case .work: String(localized: "Fokus")
            case .shortBreak: String(localized: "Kurze Pause")
            case .longBreak: String(localized: "Lange Pause")
            }
        }
    }

    struct Durations: Equatable {
        var work: TimeInterval = 25 * 60
        var shortBreak: TimeInterval = 5 * 60
        var longBreak: TimeInterval = 15 * 60
        /// Nach so vielen Fokus-Runden kommt die lange Pause
        var cycles = 4
    }

    static func duration(of phase: Phase, _ durations: Durations) -> TimeInterval {
        switch phase {
        case .work: durations.work
        case .shortBreak: durations.shortBreak
        case .longBreak: durations.longBreak
        }
    }

    /// Nächste Phase. `completedWork` = abgeschlossene Fokus-Runden inkl. der gerade beendeten.
    static func next(after phase: Phase, completedWork: Int, durations: Durations) -> Phase {
        switch phase {
        case .work: completedWork > 0 && completedWork % max(durations.cycles, 1) == 0 ? .longBreak : .shortBreak
        case .shortBreak, .longBreak: .work
        }
    }

    static func remaining(until end: Date, now: Date) -> TimeInterval {
        max(0, end.timeIntervalSince(now))
    }

    /// `25:00`, `1:05:00`
    static func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        let (h, m, s) = (total / 3600, (total % 3600) / 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

/// Timer und Pomodoro. Kein Dauer-Timer: Das Ende wird einmal geplant.
@Observable
final class TimerEngine {
    enum Mode: String { case timer, pomodoro }

    var mode: Mode = .pomodoro
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?
    private(set) var total: TimeInterval = 25 * 60
    private(set) var phase: PomodoroLogic.Phase = .work
    private(set) var completedWork = 0
    var timerMinutes = 10
    let durations = PomodoroLogic.Durations()

    var onFinish: (String) -> Void = { _ in }
    @ObservationIgnored private var finishTask: Task<Void, Never>?

    var isRunning: Bool { endDate != nil }
    var isPaused: Bool { pausedRemaining != nil }
    var isActive: Bool { isRunning || isPaused }

    func remaining(at now: Date) -> TimeInterval {
        if let endDate { return PomodoroLogic.remaining(until: endDate, now: now) }
        return pausedRemaining ?? (mode == .pomodoro ? PomodoroLogic.duration(of: phase, durations) : TimeInterval(timerMinutes * 60))
    }

    var title: String { mode == .pomodoro ? phase.title : String(localized: "Timer") }

    func start() {
        let seconds = pausedRemaining ?? (mode == .pomodoro ? PomodoroLogic.duration(of: phase, durations) : TimeInterval(timerMinutes * 60))
        if pausedRemaining == nil { total = seconds }
        pausedRemaining = nil
        schedule(seconds)
    }

    func pause() {
        guard let endDate else { return }
        pausedRemaining = PomodoroLogic.remaining(until: endDate, now: .now)
        self.endDate = nil
        finishTask?.cancel()
    }

    func reset() {
        finishTask?.cancel()
        endDate = nil
        pausedRemaining = nil
        phase = .work
        completedWork = 0
    }

    func skip() {
        finishTask?.cancel()
        advance(notify: false)
    }

    private func schedule(_ seconds: TimeInterval) {
        endDate = .now.addingTimeInterval(seconds)
        finishTask?.cancel()
        finishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finished()
        }
    }

    private func finished() {
        NSSound(named: "Glass")?.play()
        if mode == .timer {
            endDate = nil
            onFinish(String(localized: "Timer abgelaufen"))
        } else {
            advance(notify: true)
        }
    }

    private func advance(notify: Bool) {
        if phase == .work { completedWork += 1 }
        let next = PomodoroLogic.next(after: phase, completedWork: completedWork, durations: durations)
        if notify { onFinish(next == .work ? String(localized: "Pause vorbei – weiter geht's") : String(localized: "\(phase.title) geschafft – \(next.title)")) }
        phase = next
        pausedRemaining = nil
        total = PomodoroLogic.duration(of: next, durations)
        if notify || isRunning { schedule(total) } else { endDate = nil }
    }
}

final class TimerModule: NotchModule {
    static let moduleID = "timer"
    let id = TimerModule.moduleID
    let title = String(localized: "Timer")
    let icon = "timer"
    let engine: TimerEngine
    private let activities: LiveActivityCenter

    init(engine: TimerEngine, activities: LiveActivityCenter) {
        self.engine = engine
        self.activities = activities
        observe({ [engine] in _ = (engine.endDate, engine.pausedRemaining) },
                onChange: { [weak self] in self?.updateActivity() })
    }

    func deactivate() {
        engine.reset()
        activities.remove(id)
    }

    func expandedView(island: NotchViewModel?) -> AnyView { AnyView(TimerView(engine: engine)) }

    private func updateActivity() {
        guard engine.isRunning else { return activities.remove(id) }
        let engine = engine
        activities.set(LiveActivity(
            id: id, priority: .timer,
            leading: AnyView(Image(systemName: engine.mode == .pomodoro && engine.phase != .work ? "cup.and.saucer.fill" : "timer")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.orange)),
            trailing: AnyView(TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(PomodoroLogic.format(engine.remaining(at: context.date)))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }),
            expiresAt: nil
        ))
    }
}

private struct TimerView: View {
    let engine: TimerEngine
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.l) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = engine.remaining(at: context.date)
                let fraction = engine.total > 0 && engine.isActive ? remaining / engine.total : 1
                ZStack {
                    Circle().stroke(style.selectedFill, lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(style.accent, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: fraction)
                    Text(PomodoroLogic.format(remaining))
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(style.primaryText)
                }
                .frame(width: 92, height: 92)
            }

            VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
                HStack(spacing: Tokens.Spacing.xxs) {
                    ModeChip(title: String(localized: "Pomodoro"), isSelected: engine.mode == .pomodoro) { engine.reset(); engine.mode = .pomodoro }
                    ModeChip(title: String(localized: "Timer"), isSelected: engine.mode == .timer) { engine.reset(); engine.mode = .timer }
                }
                if engine.mode == .pomodoro {
                    Text("\(engine.phase.title) · Runde \(engine.completedWork % engine.durations.cycles + 1) von \(engine.durations.cycles)")
                        .font(.caption)
                        .foregroundStyle(style.secondaryText)
                } else {
                    HStack(spacing: Tokens.Spacing.xxs) {
                        ForEach([1, 5, 10, 15, 30, 60], id: \.self) { minutes in
                            ModeChip(title: minutes < 60 ? "\(minutes) min" : String(localized: "1 h"), isSelected: engine.timerMinutes == minutes) {
                                engine.reset()
                                engine.timerMinutes = minutes
                            }
                            .disabled(engine.isActive)
                        }
                    }
                }
                HStack(spacing: Tokens.Spacing.xs) {
                    Button {
                        engine.isRunning ? engine.pause() : engine.start()
                    } label: {
                        Label(engine.isRunning ? String(localized: "Pause") : (engine.isPaused ? String(localized: "Weiter") : String(localized: "Start")),
                              systemImage: engine.isRunning ? "pause.fill" : "play.fill")
                            .frame(minWidth: 72)
                    }
                    .controlSize(.small)
                    .keyboardShortcut(.space, modifiers: [])
                    Button("Zurücksetzen", action: engine.reset)
                        .controlSize(.small)
                        .disabled(!engine.isActive && engine.completedWork == 0)
                    if engine.mode == .pomodoro {
                        Button("Überspringen", action: engine.skip)
                            .controlSize(.small)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }
}

private struct ModeChip: View {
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
