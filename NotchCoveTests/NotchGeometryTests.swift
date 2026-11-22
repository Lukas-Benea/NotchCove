import CoreGraphics
import Testing
@testable import NotchCove

struct NotchGeometryTests {
    /// 14"-MacBook Pro: 1512 × 982 pt, Notch 185 × 32 pt
    let notchScreen = ScreenMetrics(
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
        safeAreaTop: 32,
        auxiliaryTopLeftWidth: 663.5,
        auxiliaryTopRightWidth: 663.5
    )

    /// Externer Monitor rechts daneben, ohne Notch
    let externalScreen = ScreenMetrics(
        frame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        visibleFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1415),
        safeAreaTop: 0,
        auxiliaryTopLeftWidth: nil,
        auxiliaryTopRightWidth: nil
    )

    @Test func detectsPhysicalNotch() {
        let notch = NotchGeometry.notch(for: notchScreen)
        #expect(notch.isPhysical)
        #expect(notch.size == CGSize(width: 185, height: 32))
    }

    @Test func simulatesNotchWithoutHardware() {
        let notch = NotchGeometry.notch(for: externalScreen)
        #expect(!notch.isPhysical)
        #expect(notch.size.width == Tokens.Size.simulatedNotchWidth)
        #expect(notch.size.height == 25)
    }

    @Test func fallsBackWhenMenuBarIsHidden() {
        var screen = externalScreen
        screen.visibleFrame = screen.frame
        #expect(NotchGeometry.notch(for: screen).size.height == Tokens.Size.fallbackMenuBarHeight)
    }

    @Test func physicalNotchIgnoresFloatingPosition() {
        #expect(NotchGeometry.alignment(for: .left, hasPhysicalNotch: true) == .center)
        #expect(NotchGeometry.alignment(for: .left, hasPhysicalNotch: false) == .leading)
        #expect(NotchGeometry.alignment(for: .right, hasPhysicalNotch: false) == .trailing)
    }

    @Test func panelIsCenteredAndTouchesTopEdge() {
        let open = CGSize(width: 640, height: 190)
        let panel = NotchGeometry.panelFrame(screen: notchScreen.frame, openSize: open, alignment: .center)
        #expect(panel.maxY == notchScreen.frame.maxY)
        #expect(abs(panel.midX - notchScreen.frame.midX) <= 0.5)
        #expect(panel.width == open.width + 2 * Tokens.Size.shadowPadding)
    }

    @Test func islandRectSitsInsidePanelOnEveryAlignment() {
        let open = CGSize(width: 640, height: 190)
        for alignment in [IslandAlignment.center, .leading, .trailing] {
            let panel = NotchGeometry.panelFrame(screen: externalScreen.frame, openSize: open, alignment: alignment)
            let island = NotchGeometry.islandRect(panel: panel, islandSize: open, alignment: alignment)
            #expect(panel.contains(island), "alignment \(alignment)")
            #expect(island.maxY == externalScreen.frame.maxY)
            #expect(externalScreen.frame.contains(island))
        }
    }

    @Test func closedIslandCoversNotchExactly() {
        let notch = CGSize(width: 185, height: 32)
        let closed = NotchGeometry.closedSize(notch: notch)
        // Körper = Notch, die Ohren oben kommen links und rechts dazu
        #expect(closed.width - 2 * Tokens.Radius.closedTop == notch.width)
        #expect(closed.height == notch.height)
        let popping = NotchGeometry.poppingSize(notch: notch)
        #expect(popping.width > closed.width && popping.height > closed.height)
    }

    @Test func openSizeNeverSmallerThanNotchPlusHeader() {
        let notch = CGSize(width: 185, height: 32)
        let size = NotchGeometry.openSize(width: 100, height: 50, notch: notch)
        #expect(size.width > notch.width + 200)
        #expect(size.height >= notch.height + 100)
    }
}

struct NotchShapeTests {
    @Test func pathStaysInsideRect() {
        let rect = CGRect(x: 0, y: 0, width: 640, height: 190)
        let path = NotchShape.open.path(in: rect)
        #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(path.boundingRect))
        #expect(!path.isEmpty)
    }

    @Test func handlesTinyRectsWithoutCrashing() {
        let path = NotchShape.open.path(in: CGRect(x: 0, y: 0, width: 10, height: 4))
        #expect(!path.isEmpty)
    }
}
