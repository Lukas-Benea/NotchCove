import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

/// HUD-Ersatz (optional, standardmäßig aus): Lautstärke- und Helligkeitstasten
/// werden abgefangen und in der Notch angezeigt statt im System-Fenster.
/// Braucht „Bedienungshilfen“. Tastaturbeleuchtung wird an macOS durchgereicht.
final class HUDController {
    private let center: LiveActivityCenter
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(center: LiveActivityCenter) { self.center = center }

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil, AccessibilityPermission.isGranted else { return }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<HUDController>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated { controller.reenable() }
                return Unmanaged.passUnretained(event)
            }
            let handled = MainActor.assumeIsolated { controller.handle(event) }
            return handled ? nil : Unmanaged.passUnretained(event)
        }, userInfo: context) else { return }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        runLoopSource = source
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        tap = nil
        runLoopSource = nil
    }

    private func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// `true` = Ereignis verbraucht (System-HUD erscheint nicht)
    private func handle(_ cgEvent: CGEvent) -> Bool {
        guard let event = NSEvent(cgEvent: cgEvent), event.subtype.rawValue == 8 else { return false }
        let keyCode = (event.data1 & 0xFFFF0000) >> 16
        let isDown = ((event.data1 & 0x0000FF00) >> 8) == 0x0A
        let fineStep = event.modifierFlags.contains(.option) && event.modifierFlags.contains(.shift)
        let step: Float = fineStep ? 1.0 / 64 : 1.0 / 16

        switch keyCode {
        case 0, 1: // Lauter / Leiser
            if isDown, let volume = SystemVolume.get() {
                let new = min(max(volume + (keyCode == 0 ? step : -step), 0), 1)
                SystemVolume.set(new)
                SystemVolume.setMuted(new == 0)
                show(symbol: new == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill", level: Double(new))
            }
            return true
        case 7: // Stumm
            if isDown {
                let muted = !(SystemVolume.isMuted() ?? false)
                SystemVolume.setMuted(muted)
                show(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill", level: muted ? 0 : Double(SystemVolume.get() ?? 0))
            }
            return true
        case 2, 3: // Helligkeit
            guard let brightness = DisplayBrightness.get() else { return false } // nicht steuerbar → System übernimmt
            if isDown {
                let new = min(max(brightness + (keyCode == 2 ? step : -step), 0), 1)
                DisplayBrightness.set(new)
                show(symbol: "sun.max.fill", level: Double(new))
            }
            return true
        default:
            return false
        }
    }

    private func show(symbol: String, level: Double) {
        center.flash(LiveActivity(
            id: "hud", priority: .hud,
            leading: AnyView(Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(.white)),
            trailing: AnyView(HUDLevelBar(level: level)),
            expiresAt: nil
        ), for: 1.5)
    }
}

private struct HUDLevelBar: View {
    let level: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(.white).frame(width: proxy.size.width * min(max(level, 0), 1))
            }
        }
        .frame(width: 30, height: 4)
        .animation(.easeOut(duration: 0.12), value: level)
        .accessibilityLabel("\(Int(level * 100)) Prozent")
    }
}

/// Lautstärke über CoreAudio (öffentliche API).
enum SystemVolume {
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    static func get() -> Float? {
        guard let device = SystemEventsMonitor.defaultOutputDevice() else { return nil }
        var volume = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr ? volume : nil
    }

    static func set(_ value: Float) {
        guard let device = SystemEventsMonitor.defaultOutputDevice() else { return }
        var volume = Float32(value)
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)
    }

    static func isMuted() -> Bool? {
        guard let device = SystemEventsMonitor.defaultOutputDevice() else { return nil }
        var muted = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = address(kAudioDevicePropertyMute)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &muted) == noErr ? muted != 0 : nil
    }

    static func setMuted(_ muted: Bool) {
        guard let device = SystemEventsMonitor.defaultOutputDevice() else { return }
        var value = UInt32(muted ? 1 : 0)
        var address = address(kAudioDevicePropertyMute)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}

/// Helligkeit des eingebauten Displays über DisplayServices (wird zur Laufzeit geladen).
/// Ist die Funktion nicht verfügbar, übernimmt macOS die Taste wie gewohnt.
enum DisplayBrightness {
    private typealias GetFunction = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFunction = @convention(c) (CGDirectDisplayID, Float) -> Int32

    nonisolated(unsafe) private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)

    private static var display: CGDirectDisplayID {
        NSScreen.screens.first { $0.localizedName.localizedCaseInsensitiveContains("built") || CGDisplayIsBuiltin($0.displayID ?? 0) != 0 }?
            .displayID ?? CGMainDisplayID()
    }

    static func get() -> Float? {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesGetBrightness") else { return nil }
        var value: Float = 0
        let function = unsafeBitCast(symbol, to: GetFunction.self)
        return function(display, &value) == 0 ? value : nil
    }

    static func set(_ value: Float) {
        guard let handle, let symbol = dlsym(handle, "DisplayServicesSetBrightness") else { return }
        _ = unsafeBitCast(symbol, to: SetFunction.self)(display, value)
    }
}
