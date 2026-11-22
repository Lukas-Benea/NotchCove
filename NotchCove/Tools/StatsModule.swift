import Darwin
import SwiftUI

/// Reine Rechenlogik der System-Stats – testbar.
nonisolated enum StatsLogic {
    struct CPUTicks: Equatable {
        var user: UInt64, system: UInt64, idle: UInt64, nice: UInt64
        var busy: UInt64 { user + system + nice }
        var total: UInt64 { busy + idle }
    }

    /// Auslastung zwischen zwei Messungen (0…1)
    static func cpuUsage(previous: CPUTicks, current: CPUTicks) -> Double {
        let total = current.total &- previous.total
        guard total > 0, current.total >= previous.total else { return 0 }
        return min(max(Double(current.busy &- previous.busy) / Double(total), 0), 1)
    }

    /// Bytes pro Sekunde
    static func rate(previous: UInt64, current: UInt64, interval: TimeInterval) -> Double {
        guard interval > 0, current >= previous else { return 0 }
        return Double(current - previous) / interval
    }

    static func formatRate(_ bytesPerSecond: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond), countStyle: .binary) + "/s"
    }

    /// Verlauf auf eine feste Länge begrenzen
    static func append(_ value: Double, to history: [Double], limit: Int = 30) -> [Double] {
        Array((history + [value]).suffix(limit))
    }
}

/// Misst CPU, Speicher und Netzwerk – nur solange die Ansicht sichtbar ist.
@Observable
final class SystemStats {
    private(set) var cpu: Double = 0
    private(set) var memoryUsed: Double = 0
    private(set) var memoryTotal: Double = Double(ProcessInfo.processInfo.physicalMemory)
    private(set) var download: Double = 0
    private(set) var upload: Double = 0
    private(set) var cpuHistory: [Double] = []

    @ObservationIgnored private var lastTicks: StatsLogic.CPUTicks?
    @ObservationIgnored private var lastNetwork: (received: UInt64, sent: UInt64, date: Date)?

    var memoryFraction: Double { memoryTotal > 0 ? memoryUsed / memoryTotal : 0 }

    func sample() {
        if let ticks = Self.cpuTicks() {
            if let lastTicks { cpu = StatsLogic.cpuUsage(previous: lastTicks, current: ticks) }
            lastTicks = ticks
            cpuHistory = StatsLogic.append(cpu, to: cpuHistory)
        }
        memoryUsed = Self.memoryUsed() ?? memoryUsed
        let network = Self.networkBytes()
        let now = Date.now
        if let last = lastNetwork {
            let interval = now.timeIntervalSince(last.date)
            download = StatsLogic.rate(previous: last.received, current: network.received, interval: interval)
            upload = StatsLogic.rate(previous: last.sent, current: network.sent, interval: interval)
        }
        lastNetwork = (network.received, network.sent, now)
    }

    private static func cpuTicks() -> StatsLogic.CPUTicks? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return StatsLogic.CPUTicks(user: UInt64(info.cpu_ticks.0), system: UInt64(info.cpu_ticks.1),
                                   idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
    }

    private static func memoryUsed() -> Double? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let page = Double(sysconf(_SC_PAGESIZE))
        // Wie die Aktivitätsanzeige: aktiv + gesperrt + komprimiert
        return (Double(stats.active_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)) * page
    }

    private static func networkBytes() -> (received: UInt64, sent: UInt64) {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return (0, 0) }
        defer { freeifaddrs(addresses) }
        var received: UInt64 = 0, sent: UInt64 = 0
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            let name = String(cString: interface.ifa_name)
            guard !name.hasPrefix("lo") else { continue }
            received += UInt64(data.pointee.ifi_ibytes)
            sent += UInt64(data.pointee.ifi_obytes)
        }
        return (received, sent)
    }
}

final class StatsModule: NotchModule {
    static let moduleID = "stats"
    let id = StatsModule.moduleID
    let title = String(localized: "System")
    let icon = "gauge.with.dots.needle.33percent"
    var isEnabledByDefault: Bool { false }
    let stats = SystemStats()

    func expandedView(island: NotchViewModel?) -> AnyView { AnyView(StatsView(stats: stats)) }
}

private struct StatsView: View {
    let stats: SystemStats
    @Environment(\.themeStyle) private var style

    var body: some View {
        HStack(spacing: Tokens.Spacing.m) {
            StatTile(title: "CPU", value: stats.cpu.formatted(.percent.precision(.fractionLength(0))),
                     fraction: stats.cpu, history: stats.cpuHistory)
            StatTile(title: String(localized: "Speicher"),
                     value: ByteCountFormatter.string(fromByteCount: Int64(stats.memoryUsed), countStyle: .memory),
                     fraction: stats.memoryFraction, history: nil)
            VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
                Text("Netzwerk")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.secondaryText)
                Label(StatsLogic.formatRate(stats.download), systemImage: "arrow.down")
                Label(StatsLogic.formatRate(stats.upload), systemImage: "arrow.up")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(style.primaryText)
            .padding(Tokens.Spacing.s)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(style.hoverFill))
        }
        // Messen nur, solange sichtbar (alle 2 s)
        .task {
            while !Task.isCancelled {
                stats.sample()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let fraction: Double
    let history: [Double]?
    @Environment(\.themeStyle) private var style

    var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Spacing.xs) {
            HStack {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(style.secondaryText)
                Spacer()
                Text(value)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(style.primaryText)
            }
            if let history, history.count > 1 {
                Sparkline(values: history)
                    .stroke(style.accent, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    .frame(maxHeight: .infinity)
            } else {
                Spacer(minLength: 0)
            }
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(style.selectedFill)
                    Capsule().fill(style.accent).frame(width: proxy.size.width * min(max(fraction, 0), 1))
                }
            }
            .frame(height: 4)
        }
        .padding(Tokens.Spacing.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous).fill(style.hoverFill))
        .animation(.easeInOut(duration: 0.4), value: fraction)
    }
}

private nonisolated struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1 else { return path }
        let step = rect.width / CGFloat(values.count - 1)
        for (index, value) in values.enumerated() {
            let point = CGPoint(x: CGFloat(index) * step, y: rect.maxY - rect.height * CGFloat(min(max(value, 0), 1)))
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        return path
    }
}
