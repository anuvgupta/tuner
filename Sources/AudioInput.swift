import AVFoundation
#if os(macOS)
import CoreAudio
#endif

/// A microphone or audio interface the user can choose.
struct AudioInput: Identifiable, Hashable {
    /// Stable across launches and reconnections.
    let id: String
    let name: String

    #if os(macOS)
    /// Posted when the list returned by `available()` may have changed.
    static let changeNotifications: [Notification.Name] = [
        AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification,
    ]

    static func available() -> [AudioInput] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified)
            .devices.map { AudioInput(id: $0.uniqueID, name: $0.localizedName) }
    }

    /// The Core Audio device for this input, or nil if it is no longer connected.
    var deviceID: AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var uid = id as CFString
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let result = withUnsafeMutablePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return result == noErr && device != kAudioObjectUnknown ? device : nil
    }
    #else
    static let changeNotifications: [Notification.Name] = [AVAudioSession.routeChangeNotification]

    /// Only complete once the audio session has been set up for recording.
    static func available() -> [AudioInput] {
        (AVAudioSession.sharedInstance().availableInputs ?? []).map { AudioInput(id: $0.uid, name: $0.portName) }
    }
    #endif
}
