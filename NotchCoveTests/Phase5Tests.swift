import Foundation
import Testing
@testable import NotchCove

struct NowPlayingTests {
    private func line(_ json: String) -> Data { Data(json.utf8) }

    @Test func fullPayloadThenDiff() throws {
        var state: [String: Any] = [:]
        #expect(NowPlayingParser.apply(line: line(#"{"type":"data","diff":false,"payload":{"title":"Song","artist":"A","bundleIdentifier":"com.spotify.client","playing":true,"duration":200,"elapsedTime":10,"timestamp":"2026-11-22T10:00:00Z"}}"#), to: &state))
        var info = try #require(NowPlayingParser.info(from: state))
        #expect(info.title == "Song" && info.isPlaying && info.duration == 200)

        // Diff: nur „playing“ ändert sich, „artist“ verschwindet
        _ = NowPlayingParser.apply(line: line(#"{"type":"data","diff":true,"payload":{"playing":false,"artist":null}}"#), to: &state)
        info = try #require(NowPlayingParser.info(from: state))
        #expect(!info.isPlaying && info.artist == "" && info.title == "Song")

        // Nicht-Diff ersetzt alles
        _ = NowPlayingParser.apply(line: line(#"{"type":"data","diff":false,"payload":{}}"#), to: &state)
        #expect(NowPlayingParser.info(from: state) == nil)
    }

    @Test func parentBundleWinsForBrowsers() throws {
        var state: [String: Any] = [:]
        _ = NowPlayingParser.apply(line: line(#"{"diff":false,"payload":{"title":"Video","bundleIdentifier":"com.apple.WebKit.GPU","parentApplicationBundleIdentifier":"com.apple.Safari","playing":true}}"#), to: &state)
        #expect(try #require(NowPlayingParser.info(from: state)).bundleIdentifier == "com.apple.Safari")
    }

    @Test func invalidLinesAreIgnored() {
        var state: [String: Any] = ["title": "x"]
        #expect(!NowPlayingParser.apply(line: line("kein json"), to: &state))
        #expect(state["title"] as? String == "x")
    }

    @Test func elapsedIsExtrapolatedWhilePlaying() {
        let start = Date(timeIntervalSince1970: 1000)
        var info = NowPlayingInfo(title: "t", artist: "", album: "", bundleIdentifier: "b", isPlaying: true,
                                  duration: 100, elapsedTime: 10, timestamp: start, playbackRate: 1, artworkData: nil)
        #expect(info.elapsed(at: start.addingTimeInterval(5)) == 15)
        #expect(info.elapsed(at: start.addingTimeInterval(500)) == 100, "nie über die Länge hinaus")
        info.isPlaying = false
        #expect(info.elapsed(at: start.addingTimeInterval(5)) == 10)
    }

    @Test func timeFormatting() {
        #expect(NowPlayingParser.formatTime(187) == "3:07")
        #expect(NowPlayingParser.formatTime(3765) == "1:02:45")
        #expect(NowPlayingParser.formatTime(.nan) == "0:00")
    }
}

struct TimerTests {
    @Test func pomodoroCycle() {
        let d = PomodoroLogic.Durations()
        #expect(PomodoroLogic.next(after: .work, completedWork: 1, durations: d) == .shortBreak)
        #expect(PomodoroLogic.next(after: .work, completedWork: 4, durations: d) == .longBreak)
        #expect(PomodoroLogic.next(after: .shortBreak, completedWork: 1, durations: d) == .work)
        #expect(PomodoroLogic.next(after: .longBreak, completedWork: 4, durations: d) == .work)
        #expect(PomodoroLogic.duration(of: .longBreak, d) == 15 * 60)
    }

    @Test func formatting() {
        #expect(PomodoroLogic.format(25 * 60) == "25:00")
        #expect(PomodoroLogic.format(59.2) == "01:00", "aufrunden, damit 0:00 erst am Ende erscheint")
        #expect(PomodoroLogic.format(3700) == "1:01:40")
        #expect(PomodoroLogic.remaining(until: .distantPast, now: .now) == 0)
    }

    @Test func engineStartPauseResumeReset() {
        let engine = TimerEngine()
        engine.mode = .timer
        engine.timerMinutes = 5
        engine.start()
        #expect(engine.isRunning)
        engine.pause()
        #expect(engine.isPaused && !engine.isRunning)
        let paused = engine.remaining(at: .now)
        #expect(paused > 290 && paused <= 300)
        engine.start()
        #expect(engine.isRunning)
        engine.reset()
        #expect(!engine.isActive && engine.remaining(at: .now) == 300)
    }

    @Test func skipAdvancesPhase() {
        let engine = TimerEngine()
        engine.skip()
        #expect(engine.phase == .shortBreak && engine.completedWork == 1)
        engine.skip()
        #expect(engine.phase == .work)
    }
}

struct StatsTests {
    @Test func cpuUsageFromTicks() {
        let a = StatsLogic.CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = StatsLogic.CPUTicks(user: 150, system: 75, idle: 925, nice: 0)
        #expect(StatsLogic.cpuUsage(previous: a, current: b) == 0.5)
        #expect(StatsLogic.cpuUsage(previous: b, current: a) == 0, "Zähler zurückgesetzt → 0 statt Unsinn")
    }

    @Test func ratesAndHistory() {
        #expect(StatsLogic.rate(previous: 1000, current: 3000, interval: 2) == 1000)
        #expect(StatsLogic.rate(previous: 3000, current: 1000, interval: 2) == 0)
        let history = (0..<40).reduce([Double]()) { StatsLogic.append(Double($1), to: $0) }
        #expect(history.count == 30 && history.last == 39)
    }
}

struct ProfileTests {
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return calendar
    }

    private func date(_ string: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.date(from: string)!
    }

    @Test func schoolSchedule() {
        let school = ProfileSchedule(weekdays: [2, 3, 4, 5, 6], startMinutes: 7 * 60 + 30, endMinutes: 15 * 60)
        #expect(school.matches(date("2026-11-23 08:00"), calendar: calendar)) // Montag
        #expect(!school.matches(date("2026-11-23 15:00"), calendar: calendar), "Ende ist exklusiv")
        #expect(!school.matches(date("2026-11-22 10:00"), calendar: calendar)) // Sonntag
    }

    @Test func overnightSchedule() {
        let night = ProfileSchedule(weekdays: [6], startMinutes: 22 * 60, endMinutes: 6 * 60) // Freitag 22–6
        #expect(night.matches(date("2026-11-27 23:00"), calendar: calendar)) // Freitag
        #expect(night.matches(date("2026-11-28 05:00"), calendar: calendar)) // Samstag früh
        #expect(!night.matches(date("2026-11-28 07:00"), calendar: calendar))
    }

    @Test func firstMatchingProfileWins() {
        let profiles = NotchProfile.templates
        #expect(ProfileLogic.scheduledProfile(profiles, at: date("2026-11-24 09:00"), calendar: calendar)?.name == "Schule")
        #expect(ProfileLogic.scheduledProfile(profiles, at: date("2026-11-24 20:00"), calendar: calendar) == nil)
    }

    @Test func registryFiltersByProfile() {
        let registry = AppModel.shared.modules
        let fokus = NotchProfile(name: "Fokus", symbol: "moon", modules: ["timer", "notes"], schedule: nil)
        let ids = registry.visibleModules(profile: fokus).map(\.id)
        #expect(ids == ["timer", "notes"])
        let empty = NotchProfile(name: "Leer", symbol: "x", modules: ["gibtsnicht"], schedule: nil)
        #expect(!registry.visibleModules(profile: empty).isEmpty, "Nie eine leere Insel")
    }
}

struct DashboardAndHeaderTests {
    @Test func dashboardFitsFourUnits() {
        let slots = [DashboardSlot(widget: .clock, span: 2), DashboardSlot(widget: .music, span: 2),
                     DashboardSlot(widget: .cpu, span: 1), DashboardSlot(widget: .note, span: 7)]
        let fitted = DashboardLogic.fitted(slots)
        #expect(fitted.map(\.widget) == [.clock, .music])
        #expect(DashboardLogic.usedUnits(DashboardLogic.defaultSlots) == 4)
    }

    @Test func headerSplitsAroundNotch() {
        // 640 breite Insel minus Innenabstand ≈ 570 Inhalt, Notch 185
        let few = HeaderLayout.split(count: 4, width: 570, notchWidth: 185)
        #expect(few.left == 4 && few.right == 0)
        let many = HeaderLayout.split(count: 8, width: 570, notchWidth: 185)
        #expect(many.left + many.right == 8)
        let tooMany = HeaderLayout.split(count: 20, width: 570, notchWidth: 185)
        #expect(tooMany.left + tooMany.right < 20, "Rest kommt ins Überlaufmenü")
    }

    @Test func liveActivityPriority() {
        let now = Date.now
        let candidates = [
            LiveActivityLogic.Candidate(id: "music", priority: 10, expiresAt: nil),
            LiveActivityLogic.Candidate(id: "hud", priority: 100, expiresAt: now.addingTimeInterval(-1)),
            LiveActivityLogic.Candidate(id: "charging", priority: 50, expiresAt: now.addingTimeInterval(2)),
        ]
        #expect(LiveActivityLogic.mostImportantID(candidates, now: now) == "charging", "abgelaufenes HUD zählt nicht")
        #expect(LiveActivityLogic.mostImportantID([], now: now) == nil)
    }

    @Test func bookmarksAndDownloads() {
        #expect(Bookmark.website(from: "moodle.schule.at")?.target == "https://moodle.schule.at")
        #expect(Bookmark.website(from: "kein link") == nil)
        #expect(Bookmark.website(from: "localhost") == nil)
        #expect(DownloadLogic.isInProgress("Film.mp4.crdownload"))
        #expect(DownloadLogic.isInProgress("Datei.zip.download"))
        #expect(!DownloadLogic.isInProgress("Datei.zip"))
    }

    @Test func phase5Defaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "NotchCoveTests-\(UUID().uuidString)"))
        let settings = AppSettings(defaults: defaults)
        #expect(!settings.hudEnabled && settings.liveActivitiesEnabled && !settings.downloadActivityEnabled)
        #expect(settings.profiles.map(\.name) == ["Schule", "Privat", "Fokus"])
        #expect(settings.activeProfile == nil && !settings.profileAutoSwitch)
    }
}
