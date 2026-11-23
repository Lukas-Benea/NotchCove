import CoreGraphics
import Foundation
import Testing
@testable import NotchCove

struct FullscreenTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func detectsWindowCoveringWholeScreen() {
        #expect(FullscreenLogic.isFullscreen(windowBounds: [CGRect(x: 0, y: 0, width: 1512, height: 982)], screen: screen))
        // normales, maximiertes Fenster lässt die Menüleiste frei → kein Vollbild
        #expect(!FullscreenLogic.isFullscreen(windowBounds: [CGRect(x: 0, y: 32, width: 1512, height: 950)], screen: screen))
        #expect(!FullscreenLogic.isFullscreen(windowBounds: [], screen: screen))
    }

    @Test func secondScreenCoordinates() {
        // Externer Monitor rechts, AppKit unten links → CG oben links
        let external = CGRect(x: 1512, y: -200, width: 2560, height: 1440)
        let cg = FullscreenLogic.cgFrame(of: external, primaryHeight: 982)
        #expect(cg == CGRect(x: 1512, y: 982 - 1240, width: 2560, height: 1440))
        #expect(FullscreenLogic.isFullscreen(windowBounds: [cg], screen: cg))
    }

    @Test func hideInFullscreenIsDefault() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)"))
        #expect(AppSettings(defaults: defaults).hideActivitiesInFullscreen)
    }
}

struct Windows11SnapTests {
    @Test func layoutsMatchWindows11() {
        let groups = SnapLayoutGroup.windows11
        #expect(groups.map(\.id) == ["halves", "twoThirds", "thirds", "halfQuarters", "quarters", "maximize"])
        #expect(groups.map { $0.zones.count } == [2, 2, 3, 3, 4, 1])
    }

    @Test func zoneIDsAreUniqueAcrossCards() {
        let ids = SnapLayoutGroup.windows11.flatMap(\.zones).map(\.id)
        #expect(Set(ids).count == ids.count, "linke Hälfte kommt in zwei Karten vor – IDs müssen trotzdem eindeutig sein")
    }

    @Test func eachCardFillsTheScreen() {
        for group in SnapLayoutGroup.windows11 {
            let area = group.zones.compactMap(\.unitRect).reduce(0) { $0 + $1.width * $1.height }
            #expect(abs(area - 1) < 0.001, "\(group.id) deckt den Bildschirm ganz ab")
        }
    }

    @Test func customZonesAddOneCard() {
        let zone = CustomSnapZone.from(start: (0, 0), end: (1, 1), name: "Ecke")
        let groups = SnapLayoutGroup.barGroups(custom: [zone])
        #expect(groups.count == 7)
        #expect(groups.last?.zones.first?.id == zone.layout.id)
    }
}
