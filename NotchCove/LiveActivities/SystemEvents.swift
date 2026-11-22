import AppKit
import CoreAudio
import IOKit.ps
import SwiftUI

/// Kurze Live Activities für System-Ereignisse: Laden, Kopfhörer verbunden, Downloads.
final class SystemEventsMonitor {
    private let center: LiveActivityCenter
    private let settings: AppSettings
    private var powerSource: CFRunLoopSource?
    private var wasOnPower: Bool?
    private var lastOutputDevice: AudioDeviceID?
    private var downloadsSource: DispatchSourceFileSystemObject?

    init(center: LiveActivityCenter, settings: AppSettings) {
        self.center = center
        self.settings = settings
    }

    func start() {
        startPowerMonitoring()
        startAudioMonitoring()
        updateDownloads()
        observe({ [settings] in _ = settings.downloadActivityEnabled }, onChange: { [weak self] in self?.updateDownloads() })
    }

    // MARK: Laden

    private func startPowerMonitoring() {
        wasOnPower = BatteryStatus.read()?.onPower
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemEventsMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.powerChanged() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }

    private func powerChanged() {
        guard let status = BatteryStatus.read() else { return }
        defer { wasOnPower = status.onPower }
        guard status.onPower, wasOnPower == false else { return }
        center.flash(LiveActivity(
            id: "charging", priority: .event,
            leading: AnyView(Image(systemName: "bolt.fill").font(.caption.weight(.semibold)).foregroundStyle(.green)),
            trailing: AnyView(Text(verbatim: "\(status.level) %").font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)),
            expiresAt: nil
        ), for: 3)
    }

    // MARK: Kopfhörer / AirPods

    private func startAudioMonitoring() {
        lastOutputDevice = Self.defaultOutputDevice()
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.outputDeviceChanged() }
        }
    }

    private func outputDeviceChanged() {
        guard let device = Self.defaultOutputDevice(), device != lastOutputDevice else { return }
        lastOutputDevice = device
        guard Self.isBluetooth(device) else { return }
        let name = Self.name(of: device) ?? String(localized: "Kopfhörer")
        let symbol = name.localizedCaseInsensitiveContains("AirPods Max") ? "airpodsmax"
            : name.localizedCaseInsensitiveContains("AirPods") ? "airpodspro" : "headphones"
        center.flash(LiveActivity(
            id: "headphones", priority: .event,
            leading: AnyView(Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.white)),
            trailing: AnyView(Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                .help(name)),
            expiresAt: nil
        ), for: 3)
    }

    static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != 0 ? device : nil
    }

    private static func isBluetooth(_ device: AudioDeviceID) -> Bool {
        var transport = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else { return false }
        return transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
    }

    private static func name(of device: AudioDeviceID) -> String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    // MARK: Downloads (optional, fragt nach Zugriff auf den Download-Ordner)

    private func updateDownloads() {
        downloadsSource?.cancel()
        downloadsSource = nil
        center.remove("download")
        guard settings.downloadActivityEnabled else { return }
        let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        let descriptor = open(directory.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.scanDownloads(directory) } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        downloadsSource = source
        scanDownloads(directory)
    }

    private func scanDownloads(_ directory: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        let active = names.filter(DownloadLogic.isInProgress).count
        guard active > 0 else { return center.remove("download") }
        center.set(LiveActivity(
            id: "download", priority: .download,
            leading: AnyView(Image(systemName: "arrow.down.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(.blue)),
            trailing: AnyView(Text(verbatim: "\(active)").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.white)),
            expiresAt: nil
        ))
    }
}

nonisolated enum DownloadLogic {
    /// Unfertige Downloads von Safari, Chrome, Firefox, Edge
    static func isInProgress(_ name: String) -> Bool {
        let lower = name.lowercased()
        return [".download", ".crdownload", ".part", ".partial"].contains { lower.hasSuffix($0) }
    }
}
