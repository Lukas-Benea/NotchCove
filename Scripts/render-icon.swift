// Zeichnet das NotchCove-App-Icon („Bucht“) als 1024×1024 PNG.
// Aufruf: swift Scripts/render-icon.swift <Ausgabe.png>
import AppKit

let size: CGFloat = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
    guard let context = NSGraphicsContext.current?.cgContext else { return false }

    // macOS-Icon-Raster: Fläche 824×824 mit kontinuierlichen Ecken, 100 px Rand
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

    // Schatten wie bei Apple-Icons
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    color(0x15181D).setFill()
    squircle.fill()
    context.restoreGState()

    squircle.addClip()

    // Hintergrund: ruhiges Graphit, oben minimal heller
    NSGradient(colors: [color(0x23272E), color(0x15181D)])!.draw(in: body, angle: 90)

    // Wasser der Bucht: ein Farbton (Systemblau), nach unten tiefer
    let waterTop: CGFloat = 500
    let water = NSBezierPath()
    water.move(to: CGPoint(x: body.minX, y: waterTop - 40))
    // sanfte, nach innen gewölbte Uferlinie – die Bucht
    water.curve(to: CGPoint(x: body.midX, y: waterTop + 95),
                controlPoint1: CGPoint(x: body.minX + 230, y: waterTop - 40),
                controlPoint2: CGPoint(x: body.midX - 150, y: waterTop + 95))
    water.curve(to: CGPoint(x: body.maxX, y: waterTop - 40),
                controlPoint1: CGPoint(x: body.midX + 150, y: waterTop + 95),
                controlPoint2: CGPoint(x: body.maxX - 230, y: waterTop - 40))
    water.line(to: CGPoint(x: body.maxX, y: body.maxY))
    water.line(to: CGPoint(x: body.minX, y: body.maxY))
    water.close()
    NSGradient(colors: [color(0x2E95FF), color(0x0A6BE0), color(0x0752B8)])!.draw(in: water, angle: 90)

    // feine Lichtkante an der Uferlinie
    let crest = NSBezierPath()
    crest.move(to: CGPoint(x: body.minX, y: waterTop - 40))
    crest.curve(to: CGPoint(x: body.midX, y: waterTop + 95),
                controlPoint1: CGPoint(x: body.minX + 230, y: waterTop - 40),
                controlPoint2: CGPoint(x: body.midX - 150, y: waterTop + 95))
    crest.curve(to: CGPoint(x: body.maxX, y: waterTop - 40),
                controlPoint1: CGPoint(x: body.midX + 150, y: waterTop + 95),
                controlPoint2: CGPoint(x: body.maxX - 230, y: waterTop - 40))
    crest.lineWidth = 5
    color(0xFFFFFF, 0.55).setStroke()
    crest.stroke()

    // Die Insel: schwarze Notch-Form, die oben aus der Kante wächst
    let islandWidth: CGFloat = 380, islandHeight: CGFloat = 128, ear: CGFloat = 26, radius: CGFloat = 62
    let left = body.midX - islandWidth / 2, right = body.midX + islandWidth / 2, top = body.minY
    let island = NSBezierPath()
    island.move(to: CGPoint(x: left - ear, y: top))
    island.curve(to: CGPoint(x: left, y: top + ear), controlPoint1: CGPoint(x: left, y: top), controlPoint2: CGPoint(x: left, y: top))
    island.line(to: CGPoint(x: left, y: top + islandHeight - radius))
    island.curve(to: CGPoint(x: left + radius, y: top + islandHeight),
                 controlPoint1: CGPoint(x: left, y: top + islandHeight), controlPoint2: CGPoint(x: left, y: top + islandHeight))
    island.line(to: CGPoint(x: right - radius, y: top + islandHeight))
    island.curve(to: CGPoint(x: right, y: top + islandHeight - radius),
                 controlPoint1: CGPoint(x: right, y: top + islandHeight), controlPoint2: CGPoint(x: right, y: top + islandHeight))
    island.line(to: CGPoint(x: right, y: top + ear))
    island.curve(to: CGPoint(x: right + ear, y: top), controlPoint1: CGPoint(x: right, y: top), controlPoint2: CGPoint(x: right, y: top))
    island.close()
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: 8), blur: 24, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor.black.setFill()
    island.fill()
    context.restoreGState()

    // dezente Lichtkante oben am Icon
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), xRadius: 185, yRadius: 185)
    rim.lineWidth = 3
    color(0xFFFFFF, 0.10).setStroke()
    rim.stroke()
    return true
}

guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else { fatalError("Rendern fehlgeschlagen") }
try png.write(to: URL(fileURLWithPath: output))
print("OK: \(output)")
