import SwiftUI

/// Live-Vorschau der geöffneten Insel vor dem eigenen Schreibtischbild.
struct ThemePreview: View {
    let settings: AppSettings
    let modules: ModuleRegistry

    @Environment(\.colorScheme) private var systemScheme
    @State private var wallpaper: NSImage?
    @State private var selectedID: String?

    private let previewHeight: CGFloat = 200

    var body: some View {
        let style = ThemeStyle.resolve(settings.theme, accent: settings.accent, system: systemScheme)
        let notch = CGSize(width: 185, height: 32)
        let size = NotchGeometry.openSize(width: settings.openWidth, height: settings.openHeight, notch: notch)
        let scale = min(1, (previewHeight - 24) / size.height, 480 / size.width)

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                IslandBackground(style: style, shape: NotchShape.open, isOpen: true, opacity: settings.backgroundOpacity)
                IslandContent(modules: modules, selectedID: $selectedID,
                              notchWidth: notch.width, headerHeight: notch.height)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(NotchShape.open)
            .shadow(color: .black.opacity(Tokens.Opacity.shadow), radius: 12, y: 4)
            .environment(\.themeStyle, style)
            .environment(\.colorScheme, style.colorScheme)
            .scaleEffect(scale, anchor: .top)
            .frame(width: size.width * scale, height: size.height * scale, alignment: .top)
            .allowsHitTesting(false)
            Spacer(minLength: 0)
        }
        .frame(height: previewHeight)
        .frame(maxWidth: .infinity)
        .background { backdrop }
        .frame(maxWidth: .infinity)
        .clipped()
        .animation(.easeInOut(duration: 0.2), value: style)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Vorschau der Insel im Theme \(settings.theme.title)")
        .task { wallpaper = Self.loadWallpaper() }
    }

    private var backdrop: some View {
        ZStack(alignment: .top) {
            if let wallpaper {
                Image(nsImage: wallpaper)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Rectangle().fill(.quaternary)
            }
            // angedeutete Menüleiste
            Rectangle()
                .fill(.ultraThinMaterial)
                .frame(height: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    private static func loadWallpaper() -> NSImage? {
        guard let screen = NSScreen.main,
              let url = NSWorkspace.shared.desktopImageURL(for: screen),
              !url.hasDirectoryPath
        else { return nil }
        return NSImage(contentsOf: url)
    }
}
