import AppKit
import SwiftUI

/// Modul „Musik“: Now Playing aller Apps, Steuerung, Live Activity in der geschlossenen Notch.
final class MusicModule: NotchModule {
    static let moduleID = "music"
    let id = MusicModule.moduleID
    let title = String(localized: "Musik")
    let icon = "music.note"

    let service: NowPlayingService
    private let activities: LiveActivityCenter

    init(service: NowPlayingService, activities: LiveActivityCenter) {
        self.service = service
        self.activities = activities
        observe({ [service] in _ = (service.info?.isPlaying, service.info?.title, service.artwork) },
                onChange: { [weak self] in self?.updateActivity() })
    }

    func activate() {
        guard !AppInfo.isRunningTests else { return }
        service.start()
    }

    func deactivate() {
        service.stop()
        activities.remove(id)
    }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(MusicView(service: service))
    }

    func handleHorizontalSwipe(_ direction: Int) -> Bool {
        guard service.info != nil else { return false }
        service.send(direction > 0 ? .nextTrack : .previousTrack)
        return true
    }

    private func updateActivity() {
        guard let info = service.info, info.isPlaying else { return activities.remove(id) }
        activities.set(LiveActivity(
            id: id, priority: .music,
            leading: AnyView(ArtworkView(image: service.artwork, size: 22, radius: 6)),
            // In der geschlossenen Notch ohne Dauer-Animation (Akku, Ruhe)
            trailing: AnyView(AudioBars(isPlaying: true, barCount: 4, height: 14, animated: false)),
            expiresAt: nil
        ))
    }
}

private struct MusicView: View {
    let service: NowPlayingService
    @Environment(\.themeStyle) private var style

    var body: some View {
        if let info = service.info {
            HStack(alignment: .center, spacing: Tokens.Spacing.m) {
                ArtworkView(image: service.artwork, size: 84, radius: Tokens.Radius.card)
                    .onTapGesture { service.openSourceApp() }
                    .help("App öffnen")
                VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(info.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(style.primaryText)
                                .lineLimit(1)
                            Text([info.artist, info.album].filter { !$0.isEmpty }.joined(separator: " – "))
                                .font(.subheadline)
                                .foregroundStyle(style.secondaryText)
                                .lineLimit(1)
                        }
                        Spacer(minLength: Tokens.Spacing.s)
                        AudioBars(isPlaying: info.isPlaying, barCount: 5, height: 16)
                            .foregroundStyle(style.accent)
                    }
                    ProgressRow(info: info, service: service)
                    Controls(info: info, service: service)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        } else {
            Label(service.isAvailable ? String(localized: "Gerade läuft nichts") : String(localized: "Musik-Erkennung ist nicht verfügbar"),
                  systemImage: service.isAvailable ? "music.note" : "exclamationmark.circle")
                .font(.subheadline)
                .foregroundStyle(style.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private struct ProgressRow: View {
    let info: NowPlayingInfo
    let service: NowPlayingService
    @Environment(\.themeStyle) private var style
    @State private var dragValue: Double?

    var body: some View {
        // Läuft nur, solange sichtbar und abgespielt wird
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let duration = info.duration ?? 0
            let elapsed = dragValue ?? info.elapsed(at: context.date) ?? 0
            HStack(spacing: Tokens.Spacing.xs) {
                Text(NowPlayingParser.formatTime(elapsed))
                    .frame(width: 40, alignment: .leading)
                GeometryReader { proxy in
                    let fraction = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(style.selectedFill)
                        Capsule().fill(style.primaryText).frame(width: proxy.size.width * fraction)
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard duration > 0 else { return }
                            dragValue = min(max(value.location.x / proxy.size.width, 0), 1) * duration
                        }
                        .onEnded { _ in
                            if let dragValue { service.seek(to: dragValue) }
                            dragValue = nil
                        })
                }
                .frame(height: 12)
                Text(duration > 0 ? "-" + NowPlayingParser.formatTime(max(duration - elapsed, 0)) : "")
                    .frame(width: 44, alignment: .trailing)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(style.secondaryText)
        }
    }
}

private struct Controls: View {
    let info: NowPlayingInfo
    let service: NowPlayingService
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.l) {
            Spacer(minLength: 0)
            ControlButton(symbol: "backward.fill", label: String(localized: "Zurück")) { service.send(.previousTrack) }
            ControlButton(symbol: info.isPlaying ? "pause.fill" : "play.fill",
                          label: info.isPlaying ? String(localized: "Pause") : String(localized: "Abspielen"), prominent: true) { service.send(.togglePlayPause) }
            ControlButton(symbol: "forward.fill", label: String(localized: "Weiter")) { service.send(.nextTrack) }
            Spacer(minLength: 0)
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: info.bundleIdentifier) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false)))
                    .resizable()
                    .frame(width: 18, height: 18)
                    .help(FileManager.default.displayName(atPath: url.path(percentEncoded: false)))
                    .onTapGesture { service.openSourceApp() }
            }
        }
    }
}

private struct ControlButton: View {
    let symbol: String
    let label: String
    var prominent = false
    let action: () -> Void
    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(prominent ? .title3 : .body)
                .foregroundStyle(style.primaryText)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 32, height: 28)
                .background(Circle().fill(isHovering ? style.hoverFill : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .accessibilityLabel(label)
    }
}

/// Cover mit ruhigem Platzhalter
struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.08)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Dezente Pegel-Balken (ohne Audiozugriff, rein dekorativ). Ruhen bei Pause und „Bewegung reduzieren“.
struct AudioBars: View {
    let isPlaying: Bool
    var barCount = 4
    var height: CGFloat = 14
    /// `false` = feste, ruhige Balken (geschlossene Notch)
    var animated = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let restingLevels: [Double] = [0.55, 0.9, 0.7, 0.45, 0.8]

    var body: some View {
        let moving = isPlaying && animated && !reduceMotion
        TimelineView(.animation(minimumInterval: 0.14, paused: !moving)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<barCount, id: \.self) { index in
                    let phase = sin(t * (5 + Double(index) * 1.7) + Double(index) * 1.3)
                    let level = moving ? 0.35 + 0.65 * abs(phase)
                        : (isPlaying ? Self.restingLevels[index % Self.restingLevels.count] : 0.3)
                    Capsule()
                        .frame(width: 3, height: max(3, height * level))
                        .animation(.easeInOut(duration: 0.14), value: level)
                }
            }
            .frame(height: height)
        }
        .foregroundStyle(.white.opacity(0.9))
        .accessibilityHidden(true)
    }
}
