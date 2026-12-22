import CoreAudio
import Foundation

/// Inspects the Mac's default audio output device to detect whether speakers are muted.
/// Used solely to show a subtle confirmation badge ("Speakers muted") so users know sound
/// is genuinely originating from the trackpad rather than the speakers.
public enum AudioOutputMonitor {
    /// Returns `true` if the default output device is muted or at near-zero volume,
    /// `false` if unmuted, or `nil` if the state cannot be determined.
    public static func areSpeakersMuted() -> Bool? {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr,
            0,
            nil,
            &size,
            &device
        ) == noErr else {
            return nil
        }

        var known = false
        var muted: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )

        if AudioObjectHasProperty(device, &addr),
           AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &muted) == noErr {
            known = true
            if muted != 0 { return true }
        }

        for element in [kAudioObjectPropertyElementMain, AudioObjectPropertyElement(1)] {
            var volume: Float32 = 1.0
            size = UInt32(MemoryLayout<Float32>.size)
            addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: kAudioObjectPropertyScopeOutput,
                mElement: element
            )
            if AudioObjectHasProperty(device, &addr),
               AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &volume) == noErr {
                return volume < 0.001
            }
        }

        return known ? false : nil
    }
}
