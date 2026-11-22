import AppKit
import SwiftUI

/// Farbpipette: Farbe vom Bildschirm aufnehmen, als HEX oder RGB kopieren.
final class ColorPickerModule: NotchModule {
    static let moduleID = "colorPicker"
    let id = ColorPickerModule.moduleID
    let title = String(localized: "Farbpipette")
    let icon = "eyedropper"
    var isEnabledByDefault: Bool { false }
    let settings: AppSettings
    let paste: PasteService

    init(settings: AppSettings, paste: PasteService) {
        self.settings = settings
        self.paste = paste
    }

    func expandedView(island: NotchViewModel?) -> AnyView {
        AnyView(ColorPickerView(module: self, island: island))
    }

    func sample(island: NotchViewModel?) {
        island?.close()
        NSColorSampler().show { [weak self] color in
            guard let self, let color = color?.usingColorSpace(.sRGB) else { return }
            let rgba = RGBAColor(red: color.redComponent, green: color.greenComponent, blue: color.blueComponent,
                                 alpha: color.alphaComponent)
            self.settings.recentColors.removeAll { $0 == rgba.hex }
            self.settings.recentColors.insert(rgba.hex, at: 0)
            self.settings.recentColors = Array(self.settings.recentColors.prefix(10))
            self.copy(rgba)
        }
    }

    func copy(_ rgba: RGBAColor) {
        let text = settings.colorFormatRGB ? rgba.rgbString : rgba.hex
        paste.copy(text: text, message: "\(text) kopiert")
    }
}

private struct ColorPickerView: View {
    let module: ColorPickerModule
    let island: NotchViewModel?
    @Environment(\.themeStyle) private var style

    var body: some View {
        @Bindable var settings = module.settings
        HStack(spacing: Tokens.Spacing.l) {
            Button {
                module.sample(island: island)
            } label: {
                VStack(spacing: Tokens.Spacing.xs) {
                    Image(systemName: "eyedropper.halffull")
                        .font(.title2)
                    Text("Farbe aufnehmen")
                        .font(.caption)
                }
                .foregroundStyle(style.primaryText)
                .frame(width: 120, height: 84)
                .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(style.hoverFill))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: Tokens.Spacing.s) {
                HStack {
                    Text("Zuletzt")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(style.secondaryText)
                    Spacer()
                    Picker("Format", selection: $settings.colorFormatRGB) {
                        Text("HEX").tag(false)
                        Text("RGB").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 110)
                    .controlSize(.small)
                }
                if module.settings.recentColors.isEmpty {
                    Text("Noch keine Farben aufgenommen")
                        .font(.caption)
                        .foregroundStyle(style.tertiaryText)
                } else {
                    HStack(spacing: Tokens.Spacing.xs) {
                        ForEach(module.settings.recentColors, id: \.self) { hex in
                            if let rgba = ClipboardLogic.parseColor(hex) {
                                Button { module.copy(rgba) } label: {
                                    Circle()
                                        .fill(Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue))
                                        .overlay(Circle().strokeBorder(style.separator.opacity(3), lineWidth: 0.5))
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                                .help(module.settings.colorFormatRGB ? rgba.rgbString : hex)
                            }
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }
}
