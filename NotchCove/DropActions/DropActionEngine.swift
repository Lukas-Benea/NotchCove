import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Die eigentliche Arbeit der Drop-Aktionen. Läuft im Hintergrund, schreibt nie über Originale.
nonisolated enum DropActionEngine {

    enum Failure: LocalizedError {
        case cannotRead(String)
        case cannotWrite(String)
        case noForeground
        case noText
        case iCloudUnavailable
        case processFailed(String)

        var errorDescription: String? {
            switch self {
            case .cannotRead(let name): String(localized: "„\(name)“ konnte nicht gelesen werden")
            case .cannotWrite(let name): String(localized: "„\(name)“ konnte nicht gespeichert werden")
            case .noForeground: String(localized: "Kein Motiv im Bild gefunden")
            case .noText: String(localized: "Kein Text im Bild gefunden")
            case .iCloudUnavailable: String(localized: "iCloud Drive ist nicht eingerichtet")
            case .processFailed(let detail): detail
            }
        }
    }

    // MARK: Ziele

    /// Freier Zielpfad im Ordner, z. B. `Foto 2.jpg`, falls `Foto.jpg` schon existiert.
    static func destination(named name: String, in directory: URL) -> URL {
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? [])
        return directory.appendingPathComponent(ShelfLogic.uniqueFileName(name, existing: existing))
    }

    static var iCloudDriveDirectory: URL? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    // MARK: Bilder

    /// Formatwandlung über ImageIO; Metadaten und Ausrichtung bleiben erhalten.
    static func convert(_ url: URL, to type: UTType, quality: Double, into directory: URL) throws -> URL {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw Failure.cannotRead(url.lastPathComponent) }
        let name = DropActionLogic.outputName(for: action(for: type), source: url.lastPathComponent)
        let target = destination(named: name, in: directory)
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, type.identifier as CFString, 1, nil) else {
            throw Failure.cannotWrite(target.lastPathComponent)
        }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImageFromSource(destination, source, 0, options)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotWrite(target.lastPathComponent) }
        return target
    }

    private static func action(for type: UTType) -> DropAction {
        DropAction.allCases.first { $0.targetType == type } ?? .toPNG
    }

    /// Verkleinern mit Lanczos (Core Image), Format bleibt gleich.
    static func resize(_ url: URL, maxEdge: CGFloat, quality: Double, into directory: URL) throws -> URL {
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            throw Failure.cannotRead(url.lastPathComponent)
        }
        let size = DropActionLogic.scaledSize(image.extent.size, maxEdge: maxEdge)
        let scale = image.extent.width > 0 ? size.width / image.extent.width : 1
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = image
        filter.scale = Float(scale)
        filter.aspectRatio = 1
        guard let output = filter.outputImage,
              let cgImage = CIContext().createCGImage(output, from: output.extent.integral) else {
            throw Failure.cannotRead(url.lastPathComponent)
        }
        let type = UTType(filenameExtension: url.pathExtension).flatMap { DropActionLogic.canWrite($0) ? $0 : nil } ?? .png
        let name = DropActionLogic.outputName(for: .resize, source: url.lastPathComponent)
        let target = destination(named: type == .png && url.pathExtension.lowercased() != "png"
                                    ? (name as NSString).deletingPathExtension + ".png" : name,
                                 in: directory)
        try write(cgImage, to: target, type: type, quality: quality)
        return target
    }

    /// Hintergrund entfernen (Vision, ab macOS 14). Ergebnis immer als PNG mit Transparenz.
    static func removeBackground(_ url: URL, into directory: URL) throws -> URL {
        let handler = VNImageRequestHandler(url: url)
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { throw Failure.noForeground }
        let buffer = try result.generateMaskedImage(ofInstances: result.allInstances, from: handler,
                                                    croppedToInstancesExtent: false)
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = CIContext().createCGImage(image, from: image.extent) else {
            throw Failure.cannotWrite(url.lastPathComponent)
        }
        let target = destination(named: DropActionLogic.outputName(for: .removeBackground, source: url.lastPathComponent),
                                 in: directory)
        try write(cgImage, to: target, type: .png, quality: 1)
        return target
    }

    private static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw Failure.cannotWrite(url.lastPathComponent)
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.cannotWrite(url.lastPathComponent) }
    }

    /// Bilder zu einem PDF (eine Seite pro Bild, Reihenfolge wie gezogen).
    static func imagesToPDF(_ urls: [URL], into directory: URL) throws -> URL {
        let document = PDFDocument()
        for url in urls {
            guard let image = NSImage(contentsOf: url), let page = PDFPage(image: image) else {
                throw Failure.cannotRead(url.lastPathComponent)
            }
            document.insert(page, at: document.pageCount)
        }
        let first = urls.first?.lastPathComponent ?? String(localized: "Bilder")
        let name = urls.count == 1 ? DropActionLogic.outputName(for: .imagesToPDF, source: first) : "Bilder.pdf"
        let target = destination(named: name, in: directory)
        guard document.write(to: target) else { throw Failure.cannotWrite(target.lastPathComponent) }
        return target
    }

    /// Texterkennung (Deutsch + Englisch).
    static func recognizeText(_ urls: [URL]) throws -> String {
        var blocks: [String] = []
        for url in urls {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.recognitionLanguages = ["de-DE", "en-US"]
            try VNImageRequestHandler(url: url).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            if !lines.isEmpty { blocks.append(lines.joined(separator: "\n")) }
        }
        guard !blocks.isEmpty else { throw Failure.noText }
        return blocks.joined(separator: "\n\n")
    }

    // MARK: Archive

    /// Zippen mit `ditto` (wie der Finder). Mehrere Dateien → `Archiv.zip`.
    static func zip(_ urls: [URL], into directory: URL) throws -> URL {
        guard let first = urls.first else { throw Failure.cannotRead("") }
        if urls.count == 1 {
            let target = destination(named: DropActionLogic.outputName(for: .zip, source: first.lastPathComponent), in: directory)
            try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent",
                                       first.path(percentEncoded: false), target.path(percentEncoded: false)])
            return target
        }
        // Mehrere Dateien: in einen temporären Ordner klonen (APFS: kostet keinen Platz) und den zippen
        let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = staging.appendingPathComponent("Archiv", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for url in urls {
            try FileManager.default.copyItem(at: url, to: destination(named: url.lastPathComponent, in: folder))
        }
        let target = destination(named: "Archiv.zip", in: directory)
        try run("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent",
                                   folder.path(percentEncoded: false), target.path(percentEncoded: false)])
        return target
    }

    static func unzip(_ url: URL, into directory: URL) throws -> URL {
        let target = destination(named: DropActionLogic.outputName(for: .unzip, source: url.lastPathComponent), in: directory)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try run("/usr/bin/ditto", ["-x", "-k", url.path(percentEncoded: false), target.path(percentEncoded: false)])
        // Enthält das Archiv genau einen Ordner, diesen direkt verwenden
        let items = (try? FileManager.default.contentsOfDirectory(at: target, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return items.count == 1 ? items[0] : target
    }

    // MARK: Dateien

    static func copy(_ urls: [URL], to directory: URL) throws -> [URL] {
        try urls.map { url in
            let target = destination(named: url.lastPathComponent, in: directory)
            try FileManager.default.copyItem(at: url, to: target)
            return target
        }
    }

    static func move(_ urls: [URL], to directory: URL) throws -> [URL] {
        try urls.map { url in
            let target = destination(named: url.lastPathComponent, in: directory)
            try FileManager.default.moveItem(at: url, to: target)
            return target
        }
    }

    private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let errorPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw Failure.processFailed(message.isEmpty ? String(localized: "Vorgang fehlgeschlagen") : message.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}
