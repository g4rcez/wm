import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation

/// The volume of the default output device, and a call each time it or the device changes.
@MainActor
public final class VolumeWatcher {
    public struct State: Equatable, Sendable {
        /// 0 to 100.
        public var volume: Int
        public var muted: Bool
    }

    private let onChange: @MainActor (State) -> Void
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var last: State?
    /// The level to put back after the key that shows the panel of macOS (`show`).
    private var restore: Int?
    private var restoreTimeout: Timer?
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.changed() }
    }

    public init(onChange: @escaping @MainActor (State) -> Void) {
        self.onChange = onChange
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main, listener)
        watchDevice()
        last = Self.read()
    }

    /// `nil` when there is no output device or it has no volume of its own (an HDMI display, for one).
    public nonisolated static func read() -> State? {
        let device = defaultDevice()
        guard let volume: Float32 = value(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume) else { return nil }
        let muted: UInt32 = value(device, kAudioDevicePropertyMute) ?? 0
        return State(volume: Int((volume * 100).rounded()), muted: muted != 0)
    }

    /// Sets the volume (0 to 100) or the mute of the default output device. `false` when the device has no such control.
    @discardableResult
    public nonisolated static func set(volume: Int? = nil, muted: Bool? = nil) -> Bool {
        let device = defaultDevice()
        var done = true
        if let volume {
            var value = Float32(max(0, min(100, volume))) / 100
            done = write(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, &value) && done
            // A volume above 0 is heard again.
            if volume > 0, muted == nil { var off: UInt32 = 0; _ = write(device, kAudioDevicePropertyMute, &off) }
        }
        if let muted {
            var value: UInt32 = muted ? 1 : 0
            done = write(device, kAudioDevicePropertyMute, &value) && done
        }
        return done
    }

    /// Sets the volume, and shows the volume panel of macOS as the volume keys do. macOS has no API for the panel (`OSDManager` shows nothing
    /// on macOS 26), and only a media key opens it: wm presses volume down, and puts the level back when that key has changed it.
    public func show(volume: Int) -> Bool {
        guard Self.set(volume: volume) else { return false }
        guard CGPreflightPostEventAccess() else { return true }
        // At 0 the key changes nothing. The device can round the level, so read it back.
        restore = Self.read().map(\.volume).flatMap { $0 > 0 ? $0 : nil }
        restoreTimeout?.invalidate()
        restoreTimeout = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.restore = nil }
        }
        Self.pressMediaKey("volume_down")
        return true
    }

    /// Mutes or unmutes with the mute key, which shows the volume panel of macOS.
    public func show(muted: Bool) -> Bool {
        let now: UInt32? = Self.value(Self.defaultDevice(), kAudioDevicePropertyMute)
        guard let now, CGPreflightPostEventAccess() else { return Self.set(muted: muted) }
        if (now != 0) != muted { Self.pressMediaKey("mute") }
        return true
    }

    private static func pressMediaKey(_ name: String) {
        guard let key = KeyCodes.mediaKey(for: name) else { return }
        EventTap.postMedia(key: key, down: true)
        EventTap.postMedia(key: key, down: false)
    }

    private nonisolated static func write<Value: Numeric>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ value: inout Value) -> Bool {
        var address = address(selector)
        return withUnsafeBytes(of: &value) { bytes in
            AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(bytes.count), bytes.baseAddress!) == noErr
        }
    }

    private func watchDevice() {
        let next = Self.defaultDevice()
        guard next != device else { return }
        for selector in [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute] {
            var address = Self.address(selector)
            if device != kAudioObjectUnknown { AudioObjectRemovePropertyListenerBlock(device, &address, .main, listener) }
            AudioObjectAddPropertyListenerBlock(next, &address, .main, listener)
        }
        device = next
    }

    private func changed() {
        watchDevice()
        guard let state = Self.read() else { return }
        if let level = restore, state.volume < level {
            restore = nil
            Self.set(volume: level)
            return
        }
        guard state != last else { return }
        last = state
        onChange(state)
    }

    private nonisolated static func address(
        _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput
    ) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private nonisolated static func defaultDevice() -> AudioObjectID {
        value(
            AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
            scope: kAudioObjectPropertyScopeGlobal) ?? AudioObjectID(kAudioObjectUnknown)
    }

    private nonisolated static func value<Value: Numeric>(
        _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeOutput
    ) -> Value? {
        var address = address(selector, scope: scope)
        var result = Value.zero
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutableBytes(of: &result) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!) }
        return status == noErr ? result : nil
    }
}
