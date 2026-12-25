import AppKit
import AVFoundation
import IOKit.pwr_mgt
import SwiftUI

// MARK: Shelf

/// Files parked in the notch. Only their locations are remembered; the files stay where they are.
@MainActor
final class ShelfService: ObservableObject {
    @Published private(set) var files: [URL] = []
    private let key = "shelf"

    init() {
        files = (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    func add(_ providers: [NSItemProvider]) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { [weak self] url, _ in
                guard let url, url.isFileURL else { return }
                onMain { self?.add(url) }
            }
        }
    }

    func add(_ url: URL) {
        guard !files.contains(url) else { return }
        withAnimation(NotchModel.openSpring) { files.append(url) }
        save()
    }

    func remove(_ url: URL) {
        withAnimation(NotchModel.closeSpring) { files.removeAll { $0 == url } }
        save()
    }

    func clear() {
        withAnimation(NotchModel.closeSpring) { files = [] }
        save()
    }

    func loadDemo(_ urls: [URL]) { files = urls }

    func airDrop() {
        guard !files.isEmpty, let service = NSSharingService(named: .sendViaAirDrop) else { return }
        NSApp.activate(ignoringOtherApps: true)
        service.perform(withItems: files)
    }

    private func save() { UserDefaults.standard.set(files.map(\.path), forKey: key) }
}

// MARK: Clipboard

/// Recent copied text, kept in memory only and never saved.
@MainActor
final class ClipboardService: ObservableObject {
    @Published private(set) var items: [String] = []
    private var timer: Timer?
    private var changeCount = 0

    func setRunning(_ running: Bool) {
        guard running != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard running else {
            items = []
            return
        }
        changeCount = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in onMain { self?.check() } }
    }

    func loadDemo(_ items: [String]) { self.items = items }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func check() {
        let board = NSPasteboard.general
        guard board.changeCount != changeCount else { return }
        changeCount = board.changeCount
        // Password managers mark what they copy with these types.
        let secret = ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"]
        guard board.types?.contains(where: { secret.contains($0.rawValue) }) != true,
              let text = board.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        items = Array(items.prefix(12))
    }
}

// MARK: System stats

@MainActor
final class StatsService: ObservableObject {
    @Published private(set) var cpu = 0.0
    @Published private(set) var memory = 0.0
    private var timer: Timer?
    private var lastTicks: (busy: Double, total: Double)?

    func setRunning(_ running: Bool) {
        guard running != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard running else { return }
        update()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in onMain { self?.update() } }
    }

    func loadDemo() {
        cpu = 0.34
        memory = 0.61
    }

    private func update() {
        if let ticks = Self.cpuTicks() {
            if let last = lastTicks, ticks.total > last.total {
                withAnimation(.smooth) { cpu = (ticks.busy - last.busy) / (ticks.total - last.total) }
            }
            lastTicks = ticks
        }
        if let used = Self.memoryUsed() { withAnimation(.smooth) { memory = used } }
    }

    private static func cpuTicks() -> (busy: Double, total: Double)? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        let idle = Double(ticks.2), busy = Double(ticks.0) + Double(ticks.1) + Double(ticks.3)
        return (busy, busy + idle)
    }

    private static func memoryUsed() -> Double? {
        var info = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let pages = Double(info.active_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return min(1, pages * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory))
    }
}

// MARK: Timer

@MainActor
final class TimerService: ObservableObject {
    @Published private(set) var endDate: Date?
    private(set) var length: TimeInterval = 0
    private var timer: Timer?

    func start(minutes: Int) {
        length = Double(minutes) * 60
        endDate = Date().addingTimeInterval(length)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: length, repeats: false) { [weak self] _ in onMain { self?.finish() } }
    }

    func cancel() {
        timer?.invalidate()
        endDate = nil
    }

    private func finish() {
        endDate = nil
        NSSound(named: "Glass")?.play()
        Services.shared.notch.show(HUD(symbol: "timer", title: "Timer", value: nil, detail: "Done", tint: Ink.timer), for: 6)
    }
}

// MARK: Keep awake

@MainActor
final class AwakeService: ObservableObject {
    @Published private(set) var isOn = false
    private var assertion = IOPMAssertionID(0)

    func toggle() {
        if isOn {
            IOPMAssertionRelease(assertion)
            isOn = false
        } else {
            isOn = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                               IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                               "Islet is keeping the screen on" as CFString, &assertion) == kIOReturnSuccess
        }
    }
}

// MARK: Mirror

/// The camera session lives only while the mirror is on screen.
final class MirrorSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "islet.mirror")

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [self] granted in
            guard granted else { return }
            queue.async { [self] in
                if session.inputs.isEmpty, let camera = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) {
                    session.addInput(input)
                }
                session.startRunning()
            }
        }
    }

    func stop() { queue.async { [self] in session.stopRunning() } }
}
