import AppKit
import Observation

/// Was gerade läuft – aus dem MediaRemote-Adapter (alle Apps, auch Browser).
nonisolated struct NowPlayingInfo: Equatable {
    var title: String
    var artist: String
    var album: String
    var bundleIdentifier: String
    var isPlaying: Bool
    var duration: Double?
    /// Abspielposition zum Zeitpunkt `timestamp`
    var elapsedTime: Double?
    var timestamp: Date?
    var playbackRate: Double
    var artworkData: Data?

    /// Aktuelle Position, aus Position + verstrichener Zeit hochgerechnet.
    func elapsed(at now: Date) -> Double? {
        guard let elapsedTime else { return nil }
        guard isPlaying, let timestamp else { return elapsedTime }
        let value = elapsedTime + now.timeIntervalSince(timestamp) * (playbackRate == 0 ? 1 : playbackRate)
        return duration.map { min(value, $0) } ?? value
    }

    var progress: Double? {
        guard let duration, duration > 0, let elapsedTime else { return nil }
        return min(max(elapsedTime / duration, 0), 1)
    }
}

/// Liest den JSON-Strom des Adapters. Reine Logik, testbar.
nonisolated enum NowPlayingParser {
    nonisolated(unsafe) private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let isoFormatterNoFraction = ISO8601DateFormatter()

    /// Eine Zeile `{"type":"data","diff":…,"payload":{…}}` in den Zustand einarbeiten.
    static func apply(line: Data, to state: inout [String: Any]) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = object["payload"] as? [String: Any] else { return false }
        let isDiff = object["diff"] as? Bool ?? false
        if !isDiff { state = [:] }
        for (key, value) in payload {
            if value is NSNull { state[key] = nil } else { state[key] = value }
        }
        return true
    }

    static func info(from state: [String: Any]) -> NowPlayingInfo? {
        guard let title = state["title"] as? String, !title.isEmpty,
              let bundle = state["bundleIdentifier"] as? String else { return nil }
        let timestamp = (state["timestamp"] as? String).flatMap {
            isoFormatter.date(from: $0) ?? isoFormatterNoFraction.date(from: $0)
        }
        return NowPlayingInfo(
            title: title,
            artist: state["artist"] as? String ?? "",
            album: state["album"] as? String ?? "",
            bundleIdentifier: (state["parentApplicationBundleIdentifier"] as? String) ?? bundle,
            isPlaying: state["playing"] as? Bool ?? false,
            duration: (state["duration"] as? NSNumber)?.doubleValue,
            elapsedTime: (state["elapsedTime"] as? NSNumber)?.doubleValue,
            timestamp: timestamp,
            playbackRate: (state["playbackRate"] as? NSNumber)?.doubleValue ?? 1,
            artworkData: (state["artworkData"] as? String).flatMap { Data(base64Encoded: $0) }
        )
    }

    /// `3:07`, `1:02:45`
    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

/// Startet den Adapter (`/usr/bin/perl … stream`) und hält den Zustand aktuell.
/// Läuft nur, solange das Musik-Modul eingeschaltet ist.
@Observable
final class NowPlayingService {
    private(set) var info: NowPlayingInfo?
    private(set) var artwork: NSImage?
    private(set) var isAvailable = true

    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var state: [String: Any] = [:]
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var lastArtworkData: Data?

    private var resources: (script: URL, framework: URL)? {
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("MediaRemote", isDirectory: true) else { return nil }
        let script = base.appendingPathComponent("mediaremote-adapter.pl")
        let framework = base.appendingPathComponent("MediaRemoteAdapter.framework")
        guard FileManager.default.fileExists(atPath: script.path(percentEncoded: false)) else { return nil }
        return (script, framework)
    }

    var isRunning: Bool { process?.isRunning == true }

    func start() {
        guard process == nil, let resources else {
            if resources == nil { isAvailable = false }
            return
        }
        Self.terminateStaleAdapters(script: resources.script)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [resources.script.path(percentEncoded: false), resources.framework.path(percentEncoded: false),
                             "stream", "--debounce=150"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            Task { @MainActor in self?.receive(data) }
        }
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.processEnded() }
        }
        do {
            try process.run()
            self.process = process
            isAvailable = true
        } catch {
            isAvailable = false
        }
    }

    func stop() {
        (process?.standardOutput as? Pipe)?.fileHandleForReading.readabilityHandler = nil
        process?.terminationHandler = nil
        process?.terminate()
        process = nil
        info = nil
        artwork = nil
        state = [:]
        buffer.removeAll()
    }

    /// Adapter einer früheren, hart beendeten Sitzung aufräumen (nur unsere eigenen).
    private static func terminateStaleAdapters(script: URL) {
        let pkill = Process()
        pkill.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        pkill.arguments = ["-f", "\(script.path(percentEncoded: false)) .* stream"]
        pkill.standardOutput = FileHandle.nullDevice
        pkill.standardError = FileHandle.nullDevice
        try? pkill.run()
        pkill.waitUntilExit()
    }

    private func processEnded() {
        process = nil
        // Adapter abgestürzt oder von macOS beendet: kurz warten, neu starten
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.start()
        }
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard NowPlayingParser.apply(line: Data(line), to: &state) else { continue }
            let newInfo = NowPlayingParser.info(from: state)
            if let data = newInfo?.artworkData, data != lastArtworkData {
                lastArtworkData = data
                artwork = NSImage(data: data)
            } else if newInfo == nil {
                lastArtworkData = nil
                artwork = nil
            }
            info = newInfo
        }
    }

    // MARK: Steuerung (MRCommand-IDs)

    enum Command: Int {
        case play = 0, pause = 1, togglePlayPause = 2, nextTrack = 4, previousTrack = 5
    }

    func send(_ command: Command) {
        run(["send", String(command.rawValue)])
    }

    func seek(to seconds: Double) {
        run(["seek", String(Int(seconds * 1_000_000))])
    }

    private func run(_ arguments: [String]) {
        guard let resources else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [resources.script.path(percentEncoded: false), resources.framework.path(percentEncoded: false)] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    func openSourceApp() {
        guard let id = info?.bundleIdentifier,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
