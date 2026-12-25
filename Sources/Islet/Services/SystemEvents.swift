import AppKit
import AudioToolbox
import CoreAudio
import SwiftUI

/// Volume, brightness and audio output changes, shown in the notch.
@MainActor
final class SystemEvents: ObservableObject {
    @Published private(set) var needsAccessibility = false

    private var device = AudioObjectID(kAudioObjectUnknown)
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var lastVolume: Double?
    private var lastMuted = false
    private var tap: CFMachPort?
    private var wantsTap = false

    func start() {
        var address = AudioTap.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
            onMain { self?.outputChanged(announce: true) }
        }
        outputChanged(announce: false)
    }

    // MARK: Audio output

    private func outputChanged(announce: Bool) {
        let selectors = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]
        if let volumeListener, device != kAudioObjectUnknown {
            for selector in selectors {
                var address = AudioTap.address(selector, scope: kAudioDevicePropertyScopeOutput)
                AudioObjectRemovePropertyListenerBlock(device, &address, .main, volumeListener)
            }
        }
        let previous = device
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioTap.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)

        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in onMain { self?.volumeChanged() } }
        for selector in selectors {
            var address = AudioTap.address(selector, scope: kAudioDevicePropertyScopeOutput)
            AudioObjectAddPropertyListenerBlock(device, &address, .main, listener)
        }
        volumeListener = listener
        lastVolume = volume
        lastMuted = isMuted
        if announce, device != previous, let name = deviceName {
            let lower = name.lowercased()
            let symbol = lower.contains("airpods max") ? "airpodsmax" : lower.contains("airpods pro") ? "airpodspro"
                : lower.contains("airpods") ? "airpods" : lower.contains("speaker") ? "laptopcomputer" : "headphones"
            Services.shared.notch.show(HUD(symbol: symbol, title: name, value: nil, detail: "Connected"), for: 2.4)
        }
    }

    private var deviceName: String? {
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        var address = AudioTap.address(kAudioObjectPropertyName)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private var volume: Double? {
        var value: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        var address = AudioTap.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return Double(value)
    }

    private var isMuted: Bool {
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioTap.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr && value != 0
    }

    private func setVolume(_ new: Double) {
        var value = Float32(min(1, max(0, new)))
        var address = AudioTap.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        if isMuted, new > 0 { setMuted(false) }
    }

    private func setMuted(_ muted: Bool) {
        var value: UInt32 = muted ? 1 : 0
        var address = AudioTap.address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    private func volumeChanged() {
        let now = volume, muted = isMuted
        guard now != lastVolume || muted != lastMuted else { return }
        lastVolume = now
        lastMuted = muted
        if Services.shared.settings.volumeHUD { showVolume() }
    }

    private func showVolume() {
        let value = isMuted ? 0 : volume ?? 0
        let symbol = value == 0 ? "speaker.slash.fill" : value < 0.34 ? "speaker.wave.1.fill"
            : value < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        Services.shared.notch.show(HUD(symbol: symbol, title: "Volume", value: value))
    }

    // MARK: Replacing the system pop-ups

    /// Catches the volume and brightness keys, which needs Accessibility permission.
    func setReplacesSystemHUD(_ enabled: Bool) {
        guard enabled != wantsTap else { return }
        wantsTap = enabled
        if enabled {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            installTap()
        } else {
            if let tap {
                CGEvent.tapEnable(tap: tap, enable: false)
                CFMachPortInvalidate(tap)
            }
            tap = nil
            needsAccessibility = false
        }
    }

    private func installTap() {
        guard wantsTap, tap == nil else { return }
        guard AXIsProcessTrusted() else {
            needsAccessibility = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in onMain { self?.installTap() } }
            return
        }
        needsAccessibility = false
        let systemDefined = 14
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<SystemEvents>.fromOpaque(context).takeUnretainedValue()
            // The tap runs on the main run loop.
            let handled = MainActor.assumeIsolated { owner.handle(type: type, event: event) }
            return handled ? nil : Unmanaged.passUnretained(event)
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: CGEventMask(1 << systemDefined), callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        tap = port
    }

    private func handle(type: CGEventType, event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let key = NSEvent(cgEvent: event), key.type == .systemDefined, key.subtype.rawValue == 8 else { return false }
        let code = (key.data1 & 0xFFFF_0000) >> 16
        let isDown = (key.data1 & 0xFF00) >> 8 == 0x0A
        // Option and Shift Option keep their usual meaning in macOS.
        guard !key.modifierFlags.contains(.option) else { return false }
        let step = 1.0 / 16
        switch code {
        case 0, 1:
            guard let volume else { return false }
            if isDown {
                setVolume(volume + (code == 0 ? step : -step))
                showVolume()
            }
        case 7:
            guard volume != nil else { return false }
            if isDown {
                setMuted(!isMuted)
                showVolume()
            }
        case 2, 3:
            guard let brightness = DisplayBrightness.value else { return false }
            if isDown {
                let new = min(1, max(0, brightness + (code == 2 ? step : -step)))
                DisplayBrightness.set(new)
                Services.shared.notch.show(HUD(symbol: new < 0.5 ? "sun.min.fill" : "sun.max.fill", title: "Brightness", value: new))
            }
        default:
            return false
        }
        return true
    }
}

/// Built-in display brightness, through a private framework because no public call exists.
enum DisplayBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static func symbol(_ name: String) -> UnsafeMutableRawPointer? {
        dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW).flatMap { dlsym($0, name) }
    }

    static var value: Double? {
        guard let symbol = symbol("DisplayServicesGetBrightness") else { return nil }
        var result: Float = 0
        return unsafeBitCast(symbol, to: Get.self)(CGMainDisplayID(), &result) == 0 ? Double(result) : nil
    }

    static func set(_ value: Double) {
        guard let symbol = symbol("DisplayServicesSetBrightness") else { return }
        _ = unsafeBitCast(symbol, to: Set.self)(CGMainDisplayID(), Float(value))
    }
}
