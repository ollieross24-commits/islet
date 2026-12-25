import AudioToolbox
import CoreAudio
import Foundation
import NotchCore

/// Listens to the Mac's own sound output and turns it into bar heights. Nothing is stored.
@MainActor
final class AudioTap: ObservableObject {
    enum Status { case off, waiting, listening, failed }
    @Published private(set) var status: Status = .off

    /// Shared with the audio queue, so it guards itself with a lock.
    final class Levels: @unchecked Sendable {
        private let lock = NSLock()
        private var bars = [Float](repeating: 0, count: 6)
        private var heard = false

        func set(_ new: [Float], heard isHeard: Bool) {
            lock.lock()
            defer { lock.unlock() }
            bars = new
            heard = heard || isHeard
        }

        func clear() {
            lock.lock()
            defer { lock.unlock() }
            bars = Array(repeating: 0, count: bars.count)
        }

        /// True once any real sound came through, which proves permission was given.
        var hasHeardSound: Bool {
            lock.lock()
            defer { lock.unlock() }
            return heard
        }

        func bar(_ index: Int) -> Float {
            lock.lock()
            defer { lock.unlock() }
            return bars[index % bars.count]
        }
    }

    let levels = Levels()
    private lazy var engine = TapEngine(levels: levels)
    private var outputListener: AudioObjectPropertyListenerBlock?
    private var stopWork: DispatchWorkItem?

    func setRunning(_ running: Bool) {
        stopWork?.cancel()
        stopWork = nil
        if running {
            if status == .off { start() }
        } else if status != .off {
            // Short pauses are common, and rebuilding the tap is slow.
            let work = DispatchWorkItem { [weak self] in onMain { self?.stop() } }
            stopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
        }
    }

    func stop() {
        engine.stop()
        if let outputListener {
            var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, outputListener)
        }
        outputListener = nil
        status = .off
    }

    private func start() {
        status = .waiting
        engine.start { [weak self] error in
            NSLog("Islet: live sound waves unavailable: \(error.localizedDescription)")
            onMain { if self?.status == .waiting { self?.status = .failed } }
        }
        checkForSound()
        guard outputListener == nil else { return }
        // Headphones coming or going leaves the old tap silent, so start over.
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            onMain {
                guard let self, self.status != .off else { return }
                self.engine.stop()
                self.start()
            }
        }
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        outputListener = listener
    }

    private func checkForSound() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            onMain {
                guard let self, self.status == .waiting else { return }
                if self.levels.hasHeardSound { self.status = .listening } else { self.checkForSound() }
            }
        }
    }

    nonisolated static func address(_ selector: AudioObjectPropertySelector,
                        scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}

/// Owns the Core Audio objects. Everything runs on its own queue, because starting the tap
/// blocks until the person answers the macOS permission prompt.
private final class TapEngine: @unchecked Sendable {
    private let levels: AudioTap.Levels
    private let control = DispatchQueue(label: "islet.audio.control")
    private let reader = DispatchQueue(label: "islet.audio.reader", qos: .userInteractive)
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var deviceID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?

    init(levels: AudioTap.Levels) { self.levels = levels }

    func start(onFailure: @escaping @Sendable (Error) -> Void) {
        control.async { [self] in
            tearDown()
            do { try build() } catch {
                tearDown()
                onFailure(error)
            }
        }
    }

    func stop() { control.async { [self] in tearDown() } }

    private func build() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.uuid = UUID()
        description.name = "Islet"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(description, &tapID), "create tap")

        var output = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioTap.address(kAudioHardwarePropertyDefaultOutputDevice)
        try check(AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &output), "find output")

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address = AudioTap.address(kAudioDevicePropertyDeviceUID)
        try check(AudioObjectGetPropertyData(output, &address, 0, nil, &size, &uid), "read output")
        let outputUID = uid?.takeRetainedValue() as String? ?? ""

        var format = AudioStreamBasicDescription()
        size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        address = AudioTap.address(kAudioTapPropertyFormat)
        try check(AudioObjectGetPropertyData(tapID, &address, 0, nil, &size, &format), "read format")

        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Islet",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "create device")

        let analyzer = SpectrumAnalyzer(), levels = levels
        let sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 48_000
        try check(AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, reader) { _, input, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            // The tap's stream comes after any inputs of the output device itself.
            guard let buffer = buffers.last, let data = buffer.mData else { return }
            let samples = data.assumingMemoryBound(to: Float.self)
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let channels = max(1, Int(buffer.mNumberChannels))
            var heard = false, i = 0
            while i < count {
                let sample = samples[i]
                if abs(sample) > 0.000_01 { heard = true }
                if analyzer.add(sample, sampleRate: sampleRate) { levels.set(analyzer.levels, heard: heard) }
                i += channels
            }
        }, "create reader")
        try check(AudioDeviceStart(deviceID, procID), "start")
    }

    private func tearDown() {
        if deviceID != kAudioObjectUnknown {
            if let procID {
                AudioDeviceStop(deviceID, procID)
                AudioDeviceDestroyIOProcID(deviceID, procID)
            }
            AudioHardwareDestroyAggregateDevice(deviceID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        procID = nil
        deviceID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
        levels.clear()
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        guard status == noErr else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: [NSLocalizedDescriptionKey: "\(step) failed (\(status))"])
        }
    }
}
