import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Alle Aktionen, die man auf gezogene Dateien anwenden kann.
nonisolated enum DropAction: String, CaseIterable, Identifiable, Codable {
    case toJPEG, toPNG, toHEIC, toWebP, toTIFF
    case resize, removeBackground, imagesToPDF, recognizeText
    case zip, unzip
    case saveToICloud, copyToFolder, moveToFolder, openWith
    case moveToTrash, eject

    var id: String { rawValue }

    var title: String {
        switch self {
        case .toJPEG: "JPEG"
        case .toPNG: "PNG"
        case .toHEIC: "HEIC"
        case .toWebP: "WebP"
        case .toTIFF: "TIFF"
        case .resize: String(localized: "Verkleinern")
        case .removeBackground: String(localized: "Hintergrund entfernen")
        case .imagesToPDF: String(localized: "Als PDF")
        case .recognizeText: String(localized: "Text erkennen")
        case .zip: String(localized: "Zippen")
        case .unzip: String(localized: "Entpacken")
        case .saveToICloud: String(localized: "iCloud Drive")
        case .copyToFolder: String(localized: "Kopieren nach …")
        case .moveToFolder: String(localized: "Verschieben nach …")
        case .openWith: String(localized: "Öffnen mit …")
        case .moveToTrash: String(localized: "Papierkorb")
        case .eject: String(localized: "Auswerfen")
        }
    }

    /// Kurzer Titel für Knöpfe und Felder
    var shortTitle: String {
        switch self {
        case .removeBackground: String(localized: "Freistellen")
        case .imagesToPDF: "PDF"
        case .saveToICloud: "iCloud"
        case .copyToFolder: String(localized: "Kopieren nach")
        case .moveToFolder: String(localized: "Verschieben nach")
        case .openWith: String(localized: "Öffnen mit")
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .toJPEG, .toPNG, .toHEIC, .toWebP, .toTIFF: "photo.on.rectangle.angled"
        case .resize: "arrow.down.right.and.arrow.up.left"
        case .removeBackground: "person.crop.rectangle"
        case .imagesToPDF: "doc.richtext"
        case .recognizeText: "text.viewfinder"
        case .zip: "doc.zipper"
        case .unzip: "archivebox"
        case .saveToICloud: "icloud.and.arrow.up"
        case .copyToFolder: "folder.badge.plus"
        case .moveToFolder: "folder"
        case .openWith: "arrow.up.forward.app"
        case .moveToTrash: "trash"
        case .eject: "eject"
        }
    }

    /// Bildformat-Ziel, falls es eine Umwandlung ist
    var targetType: UTType? {
        switch self {
        case .toJPEG: .jpeg
        case .toPNG: .png
        case .toHEIC: .heic
        case .toWebP: .webP
        case .toTIFF: .tiff
        default: nil
        }
    }

    /// Standardmäßig eingeschaltet (für die Einzel-Felder-Ansicht und das Auswahlmenü)
    var isEnabledByDefault: Bool {
        switch self {
        case .toTIFF, .moveToFolder, .eject: false
        default: true
        }
    }
}

/// Wohin Ergebnisse gelegt werden
nonisolated enum DropResultLocation: String, CaseIterable, Identifiable, Codable {
    case besideOriginalAndShelf, besideOriginal, shelfOnly
    var id: String { rawValue }

    var title: String {
        switch self {
        case .besideOriginalAndShelf: String(localized: "Neben das Original und in die Ablage")
        case .besideOriginal: String(localized: "Nur neben das Original")
        case .shelfOnly: String(localized: "Nur in die Ablage")
        }
    }
}

/// Wie Aktionen beim Ziehen erscheinen
nonisolated enum DropActionPresentation: String, CaseIterable, Identifiable, Codable {
    /// Variante A: ein Feld „Aktionen“, danach Auswahl passender Aktionen
    case grouped
    /// Variante B: jede Aktion als eigenes Feld
    case separate
    var id: String { rawValue }

    var title: String {
        switch self {
        case .grouped: String(localized: "Ein Feld „Aktionen“")
        case .separate: String(localized: "Jede Aktion als eigenes Feld")
        }
    }
}

/// Reine Logik der Drop-Aktionen – testbar.
nonisolated enum DropActionLogic {

    struct Input: Equatable {
        var type: UTType
        var isVolume: Bool = false
        var isDirectory: Bool = false
    }

    /// Kann ImageIO dieses Format schreiben? (WebP z. B. nicht auf jedem System)
    static func canWrite(_ type: UTType) -> Bool {
        let identifiers = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        return identifiers.contains(type.identifier)
    }

    /// Aktionen, die zu allen Eingaben passen.
    static func applicable(for inputs: [Input], writableTypes: (UTType) -> Bool = canWrite) -> [DropAction] {
        guard !inputs.isEmpty else { return [] }
        let allImages = inputs.allSatisfy { $0.type.conforms(to: .image) && !$0.isDirectory }
        let allZips = inputs.allSatisfy { $0.type.conforms(to: .zip) }
        let allVolumes = inputs.allSatisfy(\.isVolume)

        return DropAction.allCases.filter { action in
            switch action {
            case .toJPEG, .toPNG, .toHEIC, .toWebP, .toTIFF:
                guard allImages, let target = action.targetType, writableTypes(target) else { return false }
                // Nicht ins gleiche Format umwandeln (bei nur einem Typ)
                return !inputs.allSatisfy { $0.type.conforms(to: target) }
            case .resize, .removeBackground, .imagesToPDF, .recognizeText:
                return allImages
            case .unzip:
                return allZips
            case .eject:
                return allVolumes
            case .openWith:
                return inputs.count == 1 && !allVolumes
            case .zip, .saveToICloud, .copyToFolder, .moveToFolder, .moveToTrash:
                return !allVolumes
            }
        }
    }

    /// Name des Ergebnisses, z. B. `Foto.png` → `Foto.jpg`, Hintergrund → `Foto_no_bg.png`.
    static func outputName(for action: DropAction, source: String) -> String {
        let base = (source as NSString).deletingPathExtension
        let ext = (source as NSString).pathExtension
        switch action {
        case .toJPEG: return "\(base).jpg"
        case .toPNG: return "\(base).png"
        case .toHEIC: return "\(base).heic"
        case .toWebP: return "\(base).webp"
        case .toTIFF: return "\(base).tiff"
        case .resize: return ext.isEmpty ? "\(base) klein" : "\(base) klein.\(ext)"
        case .removeBackground: return "\(base)_no_bg.png"
        case .imagesToPDF: return "\(base).pdf"
        case .recognizeText: return "\(base).txt"
        case .zip: return "\(source).zip"
        case .unzip: return base
        default: return source
        }
    }

    /// Größe beim Verkleinern: längste Kante auf `maxEdge`, nie vergrößern.
    static func scaledSize(_ size: CGSize, maxEdge: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        guard longest > maxEdge, longest > 0 else { return size }
        let factor = maxEdge / longest
        return CGSize(width: (size.width * factor).rounded(), height: (size.height * factor).rounded())
    }
}
