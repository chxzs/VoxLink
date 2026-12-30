import CoreAudio
import Foundation

// Use stable device UIDs, including across device detach/reattach. The receiver
// targets BlackHole directly even when switching the system input is disabled.
enum AudioRouting {
    static let loopback = "BlackHole2ch_UID"
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func property(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: 0)
    }

    static func id(for uid: String) -> AudioDeviceID? {
        var query = property(kAudioHardwarePropertyTranslateUIDToDevice)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        var key = uid as CFString
        let status = withUnsafePointer(to: &key) {
            AudioObjectGetPropertyData(system, &query, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        guard status == noErr, device != kAudioObjectUnknown else { return nil }
        return device
    }

    static func currentInput() -> String? {
        var query = property(kAudioHardwarePropertyDefaultInputDevice)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: device))
        guard AudioObjectGetPropertyData(system, &query, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        query = property(kAudioDevicePropertyDeviceUID)
        var value: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<CFString>.size)
        guard AudioObjectGetPropertyData(device, &query, 0, nil, &size, &value) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    static func selectInput(_ uid: String) -> Bool {
        guard var device = id(for: uid) else { return false }
        var query = property(kAudioHardwarePropertyDefaultInputDevice)
        return AudioObjectSetPropertyData(system, &query, 0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &device) == noErr
    }
}

struct InputOverride {
    private var previous: String?
    private var attempted = false

    mutating func start(enabled: Bool, current: () -> String? = AudioRouting.currentInput,
                        select: (String) -> Bool = AudioRouting.selectInput) {
        guard !attempted, enabled else { return }
        attempted = true
        guard let uid = current(), uid != AudioRouting.loopback, select(AudioRouting.loopback) else { return }
        previous = uid
    }

    mutating func restore(current: () -> String? = AudioRouting.currentInput,
                          select: (String) -> Bool = AudioRouting.selectInput) {
        defer { previous = nil }
        // Respect a new input picked by the user while streaming.
        guard let previous, current() == AudioRouting.loopback else { return }
        _ = select(previous)
    }
}
