import AppKit
import Foundation
import PDFKit
import Testing
import UniformTypeIdentifiers
@testable import NotchCove

struct DropActionLogicTests {
    @Test func imagesGetImageActionsButNotTheirOwnFormat() {
        let actions = DropActionLogic.applicable(for: [.init(type: .png)], writableTypes: { _ in true })
        #expect(actions.contains(.toJPEG) && actions.contains(.removeBackground) && actions.contains(.recognizeText))
        #expect(!actions.contains(.toPNG), "PNG nicht in PNG umwandeln")
        #expect(!actions.contains(.unzip) && !actions.contains(.eject))
    }

    @Test func unsupportedFormatsAreHidden() {
        let actions = DropActionLogic.applicable(for: [.init(type: .png)], writableTypes: { $0 != .webP })
        #expect(!actions.contains(.toWebP))
    }

    @Test func zipsVolumesAndMixedInputs() {
        #expect(DropActionLogic.applicable(for: [.init(type: .zip)]).contains(.unzip))
        let volume = DropActionLogic.applicable(for: [.init(type: .folder, isVolume: true, isDirectory: true)])
        #expect(volume == [.eject])
        let mixed = DropActionLogic.applicable(for: [.init(type: .png), .init(type: .pdf)])
        #expect(!mixed.contains(.toJPEG) && mixed.contains(.zip) && !mixed.contains(.openWith))
        #expect(DropActionLogic.applicable(for: []).isEmpty)
    }

    @Test func outputNames() {
        #expect(DropActionLogic.outputName(for: .toJPEG, source: "Foto.png") == "Foto.jpg")
        #expect(DropActionLogic.outputName(for: .removeBackground, source: "Foto.jpg") == "Foto_no_bg.png")
        #expect(DropActionLogic.outputName(for: .zip, source: "Ordner") == "Ordner.zip")
        #expect(DropActionLogic.outputName(for: .unzip, source: "Archiv.zip") == "Archiv")
        #expect(DropActionLogic.outputName(for: .resize, source: "a.heic") == "a klein.heic")
    }

    @Test func scalingNeverEnlarges() {
        #expect(DropActionLogic.scaledSize(CGSize(width: 4000, height: 3000), maxEdge: 2000) == CGSize(width: 2000, height: 1500))
        #expect(DropActionLogic.scaledSize(CGSize(width: 800, height: 600), maxEdge: 2000) == CGSize(width: 800, height: 600))
    }

    @Test func dropTargetsFollowPresentation() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        #expect(DropTarget.current(settings: settings, shelfEnabled: true)
                == [.zone(.shelf), .zone(.airDrop), .zone(.share), .zone(.actions)])
        #expect(settings.dropResultLocation == .besideOriginalAndShelf)
        settings.dropActionPresentation = .separate
        let targets = DropTarget.current(settings: settings, shelfEnabled: false)
        #expect(!targets.contains(.zone(.shelf)) && !targets.contains(.zone(.actions)))
        #expect(targets.contains(.action(.toJPEG)) && !targets.contains(.action(.toTIFF)), "TIFF ist standardmäßig aus")
    }
}

/// Echte Dateioperationen in einem temporären Ordner – Originale bleiben unverändert.
struct DropActionEngineTests {
    let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("NotchCoveEngine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func makePNG(_ name: String = "Foto.png", size: CGSize = CGSize(width: 400, height: 200), text: String? = nil) throws -> URL {
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: rect.width * 0.3, dy: rect.height * 0.2)).fill()
            if let text {
                (text as NSString).draw(at: CGPoint(x: 20, y: rect.midY - 20),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 48, weight: .bold), .foregroundColor: NSColor.black])
            }
            return true
        }
        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let url = directory.appendingPathComponent(name)
        try #require(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    private func contentType(_ url: URL) -> UTType? {
        try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
    }

    @Test func convertPNGtoJPEGKeepsOriginal() throws {
        let png = try makePNG()
        let original = try Data(contentsOf: png)
        let jpeg = try DropActionEngine.convert(png, to: .jpeg, quality: 0.8, into: directory)
        #expect(jpeg.lastPathComponent == "Foto.jpg")
        #expect(contentType(jpeg)?.conforms(to: .jpeg) == true)
        #expect(try Data(contentsOf: png) == original, "Original unverändert")
        // Zweites Mal → eindeutiger Name
        let second = try DropActionEngine.convert(png, to: .jpeg, quality: 0.8, into: directory)
        #expect(second.lastPathComponent == "Foto 2.jpg")
    }

    @Test func resizeLimitsLongestEdge() throws {
        let png = try makePNG(size: CGSize(width: 1000, height: 500))
        let small = try DropActionEngine.resize(png, maxEdge: 200, quality: 0.9, into: directory)
        let rep = try #require(NSImageRep(contentsOf: small))
        #expect(max(rep.pixelsWide, rep.pixelsHigh) <= 201)
    }

    @Test func imagesToPDFOnePagePerImage() throws {
        let a = try makePNG("a.png"), b = try makePNG("b.png")
        let pdf = try DropActionEngine.imagesToPDF([a, b], into: directory)
        #expect(PDFDocument(url: pdf)?.pageCount == 2)
    }

    @Test func zipAndUnzipRoundTrip() throws {
        let a = try makePNG("a.png"), b = try makePNG("b.png")
        let single = try DropActionEngine.zip([a], into: directory)
        #expect(single.lastPathComponent == "a.png.zip")
        let archive = try DropActionEngine.zip([a, b], into: directory)
        #expect(archive.lastPathComponent == "Archiv.zip")
        let output = try DropActionEngine.unzip(archive, into: directory)
        let names = try FileManager.default.contentsOfDirectory(atPath: output.path(percentEncoded: false)).sorted()
        #expect(names == ["a.png", "b.png"])
    }

    @Test func copyAndMoveUseUniqueNames() throws {
        let file = try makePNG("x.png")
        let target = directory.appendingPathComponent("Ziel", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        _ = try DropActionEngine.copy([file], to: target)
        let moved = try DropActionEngine.move([file], to: target)
        #expect(moved.first?.lastPathComponent == "x 2.png")
        #expect(!FileManager.default.fileExists(atPath: file.path(percentEncoded: false)))
    }

    @Test func recognizesText() throws {
        let image = try makePNG("text.png", size: CGSize(width: 900, height: 200), text: "NotchCove 2026")
        let text = try DropActionEngine.recognizeText([image])
        #expect(text.contains("NotchCove"))
    }
}

struct SnapGeometryTests {
    /// Hauptbildschirm 1512 × 982, Menüleiste 32, Dock unten 60
    let visible = CGRect(x: 0, y: 60, width: 1512, height: 890)

    @Test func halvesAndThirds() {
        let left = SnapGeometry.frame(for: SnapLayout.leftHalf.unitRect!, in: visible)
        #expect(left == CGRect(x: 0, y: 60, width: 756, height: 890))
        let right = SnapGeometry.frame(for: SnapLayout.rightHalf.unitRect!, in: visible)
        #expect(right.minX == 756 && right.maxX == 1512)
        let top = SnapGeometry.frame(for: SnapLayout.topHalf.unitRect!, in: visible)
        #expect(top.maxY == visible.maxY && top.height == 445, "oben = AppKit maxY")
        let third = SnapGeometry.frame(for: SnapLayout.centerThird.unitRect!, in: visible)
        #expect(third.minX == 504 && third.width == 504)
    }

    @Test func gapInsetsFrame() {
        let frame = SnapGeometry.frame(for: .full, in: visible, gap: 8)
        #expect(frame == visible.insetBy(dx: 4, dy: 4))
    }

    @Test func axConversionRoundTrip() {
        let rect = CGRect(x: 100, y: 200, width: 300, height: 400)
        let ax = SnapGeometry.toAX(rect, primaryHeight: 982)
        #expect(ax == CGRect(x: 100, y: 382, width: 300, height: 400))
        #expect(SnapGeometry.fromAX(ax, primaryHeight: 982) == rect)
        #expect(SnapGeometry.toAX(point: CGPoint(x: 5, y: 982), primaryHeight: 982) == CGPoint(x: 5, y: 0))
    }

    @Test func resizeIsCenteredAndClamped() {
        let frame = CGRect(x: 400, y: 300, width: 600, height: 400)
        let bigger = SnapGeometry.resized(frame, by: 0.1, within: visible)
        #expect(bigger.width == 660 && bigger.height == 440)
        #expect(abs(bigger.midX - frame.midX) <= 1 && abs(bigger.midY - frame.midY) <= 1)
        let huge = SnapGeometry.resized(visible, by: 0.5, within: visible)
        #expect(visible.contains(huge))
        let tiny = SnapGeometry.resized(CGRect(x: 0, y: 60, width: 330, height: 210), by: -0.5, within: visible)
        #expect(tiny.width == 320 && tiny.height == 200, "Mindestgröße")
    }

    @Test func moveToOtherScreenKeepsRelativeFrame() {
        let external = CGRect(x: 1512, y: 0, width: 2560, height: 1415)
        let left = SnapGeometry.frame(for: SnapLayout.leftHalf.unitRect!, in: visible)
        let moved = SnapGeometry.moved(left, from: visible, to: external)
        #expect(moved == CGRect(x: 1512, y: 0, width: 1280, height: 1415))
    }

    @Test func customZoneFromCells() {
        let zone = CustomSnapZone.from(start: (4, 3), end: (1, 0), name: "Breit")
        #expect(zone.column == 1 && zone.row == 0 && zone.columnSpan == 4 && zone.rowSpan == 4)
        #expect(zone.unitRect == UnitRect(x: 1.0 / 6, y: 0, width: 4.0 / 6, height: 1))
        let clamped = CustomSnapZone.from(start: (-3, -1), end: (99, 99), name: "x")
        #expect(clamped.unitRect == .full)
    }

    @Test func activationZoneSitsAtTheTop() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let island = CGRect(x: 436, y: 792, width: 640, height: 190)
        let zone = SnapGeometry.activationZone(island: island, screen: screen, menuBarHeight: 32)
        #expect(zone.maxY == screen.maxY && zone.height == 56)
        #expect(zone.contains(CGPoint(x: 756, y: 975)))
        #expect(!zone.contains(CGPoint(x: 756, y: 800)))
    }

    @Test func snapDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        #expect(settings.snapEnabled && settings.snapDelay == 0.35 && settings.snapShowPreview)
        settings.customSnapZones = [CustomSnapZone.from(start: (0, 0), end: (1, 1), name: "Ecke")]
        #expect(AppSettings(defaults: defaults).customSnapZones.first?.name == "Ecke")
    }
}
