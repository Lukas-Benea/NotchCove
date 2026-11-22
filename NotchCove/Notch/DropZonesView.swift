import SwiftUI
import UniformTypeIdentifiers

/// Zielzonen, die beim Ziehen über die Notch erscheinen.
enum DropZoneKind: String, CaseIterable, Identifiable {
    case shelf, airDrop, share, actions
    var id: String { rawValue }

    var title: String {
        switch self {
        case .shelf: String(localized: "Ablage")
        case .airDrop: "AirDrop"
        case .share: String(localized: "Teilen")
        case .actions: String(localized: "Aktionen")
        }
    }

    var symbol: String {
        switch self {
        case .shelf: "tray.and.arrow.down"
        case .airDrop: "dot.radiowaves.left.and.right"
        case .share: "square.and.arrow.up"
        case .actions: "wand.and.stars"
        }
    }

    static let acceptedTypes: [UTType] = [.fileURL, .url, .plainText, .image, .data]
}

/// Ein Feld beim Ziehen: feste Zone oder (Variante B) eine einzelne Aktion.
enum DropTarget: Hashable, Identifiable {
    case zone(DropZoneKind)
    case action(DropAction)

    var id: String {
        switch self {
        case .zone(let zone): "zone.\(zone.rawValue)"
        case .action(let action): "action.\(action.rawValue)"
        }
    }

    var title: String {
        switch self {
        case .zone(let zone): zone.title
        case .action(let action): action.shortTitle
        }
    }

    var symbol: String {
        switch self {
        case .zone(let zone): zone.symbol
        case .action(let action): action.symbol
        }
    }

    /// Felder in der eingestellten Reihenfolge; „Aktionen“ wird in Variante B aufgefächert –
    /// dann nur mit Aktionen, die zum gerade gezogenen Inhalt passen (`dragged`, falls bekannt).
    static func current(settings: AppSettings, shelfEnabled: Bool,
                        dragged: [DropActionLogic.Input]? = nil) -> [DropTarget] {
        settings.enabledDropZones.flatMap { zone -> [DropTarget] in
            switch zone {
            case .shelf: return shelfEnabled ? [.zone(.shelf)] : []
            case .actions:
                if settings.dropActionPresentation == .grouped { return [.zone(.actions)] }
                var actions = settings.enabledDropActions.filter { $0.targetType.map(DropActionLogic.canWrite) ?? true }
                if let dragged {
                    let possible = Set(DropActionLogic.applicable(for: dragged))
                    actions = actions.filter(possible.contains)
                }
                return actions.map { .action($0) }
            default: return [.zone(zone)]
            }
        }
    }

    /// Was gerade gezogen wird (aus dem Drag-Pasteboard gelesen), `nil` wenn unbekannt.
    static func currentDragInputs() -> [DropActionLogic.Input]? {
        let pasteboard = NSPasteboard(name: .drag)
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return urls.map { ActionInput(url: $0, isTemporary: false).descriptor }
        }
        let types = pasteboard.types ?? []
        if types.contains(.png) || types.contains(.tiff) { return [DropActionLogic.Input(type: .png)] }
        return nil
    }
}

struct DropZonesView: View {
    let targets: [DropTarget]
    let island: NotchViewModel?

    var body: some View {
        // Viele Felder (Variante B) → kompakter, ab 7 Feldern in zwei Reihen
        let compact = targets.count > 4
        Group {
            if targets.count > 6 {
                let perRow = Int((Double(targets.count) / 2).rounded(.up))
                VStack(spacing: Tokens.Spacing.xs) {
                    row(Array(targets.prefix(perRow)), compact: compact)
                    row(Array(targets.dropFirst(perRow)), compact: compact, fillTo: perRow)
                }
            } else {
                row(targets, compact: compact)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func row(_ items: [DropTarget], compact: Bool, fillTo count: Int? = nil) -> some View {
        HStack(spacing: compact ? Tokens.Spacing.xs : Tokens.Spacing.s) {
            ForEach(items) { target in
                DropZoneTile(target: target, island: island, compact: compact)
            }
            // gleiche Breite wie die obere Reihe
            ForEach(0..<max(0, (count ?? items.count) - items.count), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity)
            }
        }
    }
}

private struct DropZoneTile: View {
    let target: DropTarget
    let island: NotchViewModel?
    let compact: Bool

    @Environment(\.themeStyle) private var style
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isTargeted = false
    @State private var anchor = ViewAnchor()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous)
        VStack(spacing: compact ? Tokens.Spacing.xxs : Tokens.Spacing.xs) {
            Image(systemName: target.symbol)
                .font(compact ? .body : .title2)
                .symbolEffect(.bounce, value: isTargeted && !reduceMotion)
            Text(target.title)
                .font(compact ? .caption : .subheadline.weight(.medium))
                .lineLimit(1)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, Tokens.Spacing.xxs)
        .foregroundStyle(isTargeted ? style.accent : style.secondaryText)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape.fill(isTargeted ? style.accent.opacity(0.14) : style.hoverFill)
        }
        .overlay {
            shape.strokeBorder(
                isTargeted ? style.accent : style.separator.opacity(2.5),
                style: StrokeStyle(lineWidth: 1.5, dash: isTargeted ? [] : [5, 4])
            )
        }
        .background(ViewAnchorRepresentable(anchor: anchor))
        .scaleEffect(isTargeted && !reduceMotion ? 1.03 : 1)
        .animation(Tokens.Motion.hover, value: isTargeted)
        .onDrop(of: DropZoneKind.acceptedTypes, isTargeted: $isTargeted) { providers in
            handle(providers)
            return true
        }
        .help(target.title)
        .accessibilityLabel("\(target.title): hier ablegen")
    }

    private func handle(_ providers: [NSItemProvider]) {
        let model = AppModel.shared
        switch target {
        case .zone(.shelf):
            Task {
                let added = await model.shelf.add(providers: providers)
                island?.dropFinished(showing: added.isEmpty ? nil : ShelfModule.moduleID)
                if added.isEmpty {
                    island?.show(IslandMessage(text: String(localized: "Dieser Inhalt kann nicht abgelegt werden")))
                }
            }
        case .zone(.airDrop):
            Task {
                let items = ShelfActions.shareableItems(from: await ShelfIngest.drafts(from: providers))
                island?.dropFinished(showing: nil)
                model.shelfActions.airDrop(items)
            }
        case .zone(.share):
            Task {
                let items = ShelfActions.shareableItems(from: await ShelfIngest.drafts(from: providers))
                island?.dropFinished(showing: nil)
                if let view = anchor.view {
                    model.shelfActions.share(items, from: view, rect: view.bounds)
                }
            }
        case .zone(.actions):
            // Variante A: passende Aktionen zur Auswahl zeigen
            Task {
                let inputs = ActionInput.from(await ShelfIngest.drafts(from: providers))
                island?.dropFinished(showing: nil)
                let actions = model.dropActions.applicableActions(for: inputs)
                if inputs.isEmpty || actions.isEmpty {
                    island?.show(IslandMessage(text: String(localized: "Keine passenden Aktionen für diesen Inhalt")))
                } else {
                    island?.pendingActions = PendingActions(inputs: inputs, applicable: actions)
                }
            }
        case .action(let action):
            // Variante B: Aktion sofort ausführen
            Task {
                let inputs = ActionInput.from(await ShelfIngest.drafts(from: providers))
                island?.dropFinished(showing: nil)
                await model.dropActions.run(action, on: inputs, anchor: anchor.view)
            }
        }
    }
}

/// Hält eine Referenz auf das NSView unter einer SwiftUI-Ansicht (Anker für Menüs/Popover).
final class ViewAnchor {
    weak var view: NSView?
}

struct ViewAnchorRepresentable: NSViewRepresentable {
    let anchor: ViewAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}
