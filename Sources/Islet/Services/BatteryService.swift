import Foundation
import IOKit.ps
import SwiftUI

@MainActor
final class BatteryService: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var isPluggedIn = false
    private var warnedAt: Int?

    var symbol: String {
        if isPluggedIn { return "battery.100percent.bolt" }
        switch percent ?? 100 {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }

    /// `nil` when there is nothing to point out.
    var tint: Color? {
        if isPluggedIn { return Ink.good }
        return (percent ?? 100) <= 20 ? Ink.alert : nil
    }

    func start() {
        read(announce: false)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue()
            onMain { service.read(announce: true) }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func loadDemo() {
        percent = 82
        isPluggedIn = false
    }

    private func read(announce: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for source in list {
            guard let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = details[kIOPSCurrentCapacityKey] as? Int else { continue }
            let plugged = details[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let changed = plugged != isPluggedIn
            percent = level
            isPluggedIn = plugged
            if announce, changed {
                show(title: plugged ? "Charging" : "On battery")
            } else if announce, !plugged, [20, 10, 5].contains(level), warnedAt != level {
                warnedAt = level
                show(title: "Battery low")
            }
            if plugged { warnedAt = nil }
        }
    }

    private func show(title: String) {
        Services.shared.notch.show(HUD(symbol: symbol, title: title, value: nil, detail: "\(percent ?? 0)%", tint: tint), for: 2.4)
    }
}
