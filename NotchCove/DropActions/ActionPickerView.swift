import SwiftUI

/// Variante A: Nach dem Ablegen auf „Aktionen“ erscheinen nur die passenden Aktionen.
struct ActionPickerView: View {
    let pending: PendingActions
    let island: NotchViewModel

    @Environment(\.themeStyle) private var style

    private var summary: String {
        let count = pending.inputs.count
        if count == 1 { return pending.inputs[0].url.lastPathComponent }
        let images = pending.inputs.allSatisfy { $0.descriptor.type.conforms(to: .image) }
        return images ? String(localized: "\(count) Bilder") : String(localized: "\(count) Dateien")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            HStack(spacing: Tokens.Spacing.xs) {
                if let first = pending.inputs.first {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first.url.path(percentEncoded: false)))
                        .resizable()
                        .frame(width: 18, height: 18)
                }
                Text(summary)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Abbrechen") { island.pendingActions = nil }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
            }
            .frame(height: 18)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Tokens.Spacing.xs), count: 6),
                      alignment: .leading, spacing: Tokens.Spacing.xs) {
                ForEach(pending.applicable) { action in
                    ActionButton(action: action, pending: pending, island: island)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

private struct ActionButton: View {
    let action: DropAction
    let pending: PendingActions
    let island: NotchViewModel

    @Environment(\.themeStyle) private var style
    @State private var isHovering = false
    @State private var anchor = ViewAnchor()

    private var isRunning: Bool { AppModel.shared.dropActions.running.contains(action) }

    var body: some View {
        Button {
            Task {
                await AppModel.shared.dropActions.run(action, on: pending.inputs, anchor: anchor.view)
                // Menü-Aktionen (Ordner, Öffnen mit) lassen die Auswahl offen, bis etwas gewählt wurde
                if ![.copyToFolder, .moveToFolder, .openWith].contains(action) {
                    island.pendingActions = nil
                }
            }
        } label: {
            VStack(spacing: 3) {
                Group {
                    if isRunning {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: action.symbol)
                    }
                }
                .frame(height: 16)
                Text(action.shortTitle)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.caption)
            .foregroundStyle(style.primaryText)
            .padding(.horizontal, Tokens.Spacing.xxs)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
            .background {
                RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                    .fill(isHovering ? style.selectedFill : style.hoverFill)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(ViewAnchorRepresentable(anchor: anchor))
        .disabled(isRunning)
        .onHover { hovering in withAnimation(Tokens.Motion.hover) { isHovering = hovering } }
        .help(action.title)
        .accessibilityLabel(action.title)
    }
}
