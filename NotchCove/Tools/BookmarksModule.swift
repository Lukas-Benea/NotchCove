import AppKit
import SwiftUI

nonisolated struct Bookmark: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case folder, file, app, website }

    var id = UUID()
    var kind: Kind
    var title: String
    /// Pfad (Ordner/Datei/App) oder URL (Webseite)
    var target: String

    /// Webadresse aus Eingabe, `apple.com` → `https://apple.com`
    static func website(from input: String) -> Bookmark? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(" ") else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let url = URL(string: text), let host = url.host(), host.contains(".") else { return nil }
        return Bookmark(kind: .website, title: ShelfLogic.title(forLink: url), target: url.absoluteString)
    }

    static func local(_ url: URL) -> Bookmark {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isApplicationKey])
        let kind: Kind = values?.isApplication == true ? .app : (values?.isDirectory == true ? .folder : .file)
        return Bookmark(kind: kind, title: FileManager.default.displayName(atPath: url.path(percentEncoded: false)),
                        target: url.path(percentEncoded: false))
    }
}

final class BookmarksModule: NotchModule {
    static let moduleID = "bookmarks"
    let id = BookmarksModule.moduleID
    let title = String(localized: "Lesezeichen")
    let icon = "bookmark"
    var isEnabledByDefault: Bool { false }
    var usesHorizontalScrolling: Bool { true }
    let settings: AppSettings

    init(settings: AppSettings) { self.settings = settings }

    func expandedView(island: NotchViewModel?) -> AnyView { AnyView(BookmarksView(settings: settings, island: island)) }

    static func open(_ bookmark: Bookmark) {
        if bookmark.kind == .website {
            if let url = URL(string: bookmark.target) { NSWorkspace.shared.open(url) }
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: bookmark.target))
        }
    }
}

private struct BookmarksView: View {
    @Bindable var settings: AppSettings
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style
    @State private var addingWebsite = false
    @State private var websiteText = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            HStack(spacing: Tokens.Spacing.xs) {
                if addingWebsite {
                    TextField("Webadresse, z. B. moodle.schule.at", text: $websiteText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                        .padding(.horizontal, Tokens.Spacing.xs)
                        .frame(height: 22)
                        .background(Capsule().fill(style.hoverFill))
                        .focused($focused)
                        .onSubmit(addWebsite)
                        .onExitCommand { addingWebsite = false }
                } else {
                    Spacer()
                }
                Menu {
                    Button("Ordner, Datei oder App …", action: addLocal)
                    Button("Webseite …") {
                        addingWebsite = true
                        island?.requestKeyboard()
                        focused = true
                    }
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(style.secondaryText)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Lesezeichen hinzufügen")
            }
            .frame(height: 22)

            if settings.bookmarks.isEmpty {
                Text("Lieblingsordner, Webseiten und Apps mit + hinzufügen")
                    .font(.caption)
                    .foregroundStyle(style.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Tokens.Spacing.xs) {
                        ForEach(settings.bookmarks) { bookmark in
                            BookmarkTile(bookmark: bookmark) {
                                settings.bookmarks.removeAll { $0.id == bookmark.id }
                            }
                        }
                    }
                }
            }
        }
    }

    private func addWebsite() {
        if let bookmark = Bookmark.website(from: websiteText) { settings.bookmarks.append(bookmark) }
        websiteText = ""
        addingWebsite = false
    }

    private func addLocal() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        island?.close()
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        settings.bookmarks += panel.urls.map(Bookmark.local)
    }
}

private struct BookmarkTile: View {
    let bookmark: Bookmark
    let remove: () -> Void
    @Environment(\.themeStyle) private var style
    @State private var isHovering = false

    var body: some View {
        Button { BookmarksModule.open(bookmark) } label: {
            VStack(spacing: Tokens.Spacing.xxs) {
                icon
                    .frame(width: 40, height: 40)
                Text(bookmark.title)
                    .font(.caption)
                    .foregroundStyle(style.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: 76)
            .padding(.vertical, Tokens.Spacing.xxs + 2)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous)
                .fill(isHovering ? style.hoverFill : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .contextMenu { Button("Entfernen", role: .destructive, action: remove) }
        .help(bookmark.target)
    }

    @ViewBuilder private var icon: some View {
        if bookmark.kind == .website {
            Image(systemName: "globe")
                .font(.title2)
                .foregroundStyle(style.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.control, style: .continuous).fill(style.hoverFill))
        } else {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bookmark.target))
                .resizable()
        }
    }
}
