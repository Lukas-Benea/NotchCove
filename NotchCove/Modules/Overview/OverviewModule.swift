import SwiftUI
import IOKit.ps

struct BatteryStatus: Equatable {
    var level: Int
    var isCharging: Bool
    var onPower: Bool

    var symbolName: String {
        if isCharging || onPower { return "battery.100.bolt" }
        switch level {
        case 88...: return "battery.100"
        case 63...: return "battery.75"
        case 38...: return "battery.50"
        case 13...: return "battery.25"
        default: return "battery.0"
        }
    }

    /// `nil` auf Macs ohne Akku
    static func read() -> BatteryStatus? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description["Type"] as? String == "InternalBattery",
                  let current = description["Current Capacity"] as? Int,
                  let max = description["Max Capacity"] as? Int, max > 0
            else { continue }
            return BatteryStatus(
                level: Int((Double(current) / Double(max) * 100).rounded()),
                isCharging: description["Is Charging"] as? Bool ?? false,
                onPower: description["Power Source State"] as? String == "AC Power"
            )
        }
        return nil
    }
}
