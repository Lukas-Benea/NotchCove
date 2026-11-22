import SwiftUI

nonisolated struct QuickNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var updatedAt = Date.now

    var title: String { ShelfLogic.title(forText: text, limit: 24) }
}

/// Schnellnotizen als JSON in Application Support (klein, schnell, ohne Datenbank).
@Observable
final class NotesStore {
    private(set) var notes: [QuickNote] = []
    @ObservationIgnored private let fileURL: URL

    init(baseDirectory: URL = AppInfo.supportDirectory, inMemory: Bool = false) {
        fileURL = baseDirectory.appendingPathComponent("Notes.json")
        if !inMemory, let data = try? Data(contentsOf: fileURL),
           let stored = try? JSONDecoder().decode([QuickNote].self, from: data) {
            notes = stored
        }
        if notes.isEmpty { notes = [QuickNote(text: "")] }
    }

    @discardableResult
    func add() -> QuickNote {
        let note = QuickNote(text: "")
        notes.insert(note, at: 0)
        save()
        return note
    }

    func update(_ id: UUID, text: String) {
        guard let index = notes.firstIndex(where: { $0.id == id }), notes[index].text != text else { return }
        notes[index].text = text
        notes[index].updatedAt = .now
        save()
    }

    func delete(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if notes.isEmpty { notes = [QuickNote(text: "")] }
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(notes).write(to: fileURL, options: .atomic)
    }
}

final class NotesModule: NotchModule {
    static let moduleID = "notes"
    let id = NotesModule.moduleID
    let title = String(localized: "Notizen")
    let icon = "note.text"
    let store: NotesStore

    init(store: NotesStore) { self.store = store }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(NotesView(store: store, island: island))
    }
}

private struct NotesView: View {
    let store: NotesStore
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style
    @State private var selectedID: UUID?
    @State private var text = ""
    @FocusState private var focused: Bool

    private var selected: QuickNote? { store.notes.first { $0.id == selectedID } ?? store.notes.first }

    var body: some View {
        HStack(alignment: .top, spacing: Tokens.Spacing.s) {
            VStack(alignment: .leading, spacing: 2) {
                Button {
                    let note = store.add()
                    select(note)
                    focus()
                } label: {
                    Label("Neue Notiz", systemImage: "square.and.pencil")
                        .font(.caption)
                        .foregroundStyle(style.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(store.notes) { note in
                            NoteRow(note: note, isSelected: note.id == selected?.id) { select(note) }
                                .contextMenu {
                                    Button("Löschen", role: .destructive) { store.delete(note.id) }
                                }
                        }
                    }
                }
            }
            .frame(width: 150)

            TextEditor(text: $text)
                .font(.callout)
                .scrollContentBackground(.hidden)
                .foregroundStyle(style.primaryText)
                .focused($focused)
                .padding(Tokens.Spacing.xs)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(style.hoverFill))
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Schreib etwas …")
                            .font(.callout)
                            .foregroundStyle(style.tertiaryText)
                            .padding(Tokens.Spacing.xs + 5)
                            .allowsHitTesting(false)
                    }
                }
                .simultaneousGesture(TapGesture().onEnded { focus() })
                .onChange(of: text) { _, value in
                    if let id = selected?.id { store.update(id, text: value) }
                }
        }
        .onAppear { if let selected { text = selected.text } }
    }

    private func select(_ note: QuickNote) {
        selectedID = note.id
        text = note.text
    }

    private func focus() {
        island?.requestKeyboard()
        focused = true
    }
}

private struct NoteRow: View {
    let note: QuickNote
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.themeStyle) private var style

    var body: some View {
        Button(action: action) {
            Text(note.text.isEmpty ? String(localized: "Leere Notiz") : note.title)
                .font(.caption)
                .foregroundStyle(isSelected ? style.primaryText : style.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, Tokens.Spacing.xs)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                    .fill(isSelected ? style.selectedFill : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
